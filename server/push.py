"""Optional FCM HTTP v1 and APNs delivery; no message text is sent to providers."""
import os,json,time,hashlib,re,logging
from web_push import send_web
from fastapi import Header
from pydantic import BaseModel,Field
def init_push(c):
    c.execute("CREATE TABLE IF NOT EXISTS push_devices(token TEXT PRIMARY KEY,uid INTEGER NOT NULL REFERENCES users(id),platform TEXT NOT NULL,updated INTEGER NOT NULL,session_hash TEXT NOT NULL DEFAULT '')")
    if "session_hash" not in {r["name"] for r in c.execute("PRAGMA table_info(push_devices)")}:c.execute("ALTER TABLE push_devices ADD COLUMN session_hash TEXT NOT NULL DEFAULT ''")
class Device(BaseModel):
    token:str=Field(min_length=16,max_length=4096)
    platform:str
def register_push(app,tx,user,fail,now):
    @app.get("/v3/push/config")
    def config():
        try:
            info=json.loads(os.getenv("FCM_SERVICE_ACCOUNT_JSON",""))
            fcm=bool(info.get("project_id") and info.get("private_key") and info.get("client_email"))
        except (ValueError,TypeError,AttributeError):fcm=False
        return {"android":fcm}
    @app.post("/v3/push/register")
    def register(data:Device,authorization:str=Header(default="")):
        if data.platform=="ios" and not re.fullmatch(r"[a-fA-F0-9]{32,512}",data.token):fail(400,"Некорректный APNs токен.")
        if data.platform not in ("ios","android"):fail(400,"Неизвестная платформа.")
        with tx() as c:
            uid=user(c,authorization)["id"]
            c.execute("INSERT OR REPLACE INTO push_devices(token,uid,platform,updated,session_hash) VALUES(?,?,?,?,?)",(data.token,uid,data.platform,now(),hashlib.sha256(authorization[7:].encode()).hexdigest()))
            c.execute("DELETE FROM push_devices WHERE uid=? AND token NOT IN (SELECT token FROM push_devices WHERE uid=? ORDER BY updated DESC LIMIT 10)",(uid,uid))
            return {"ok":True}
    @app.post("/v3/push/remove")
    def remove(data:Device,authorization:str=Header(default="")):
        with tx() as c:
            uid=user(c,authorization)["id"];c.execute("DELETE FROM push_devices WHERE uid=? AND token=?",(uid,data.token));return {"ok":True}
    def send(targets,title,body):
        if not targets:return
        try:send_web(tx,now,targets,title,body)
        except Exception as error:logging.getLogger(__name__).warning("Web Push dispatch failed: %s",type(error).__name__)
        with tx() as c:
            devices=c.execute("SELECT d.* FROM push_devices d JOIN sessions s ON d.session_hash=s.token_hash AND s.expires>? WHERE d.uid IN ("+",".join("?" for _ in targets)+")",(now(),*targets)).fetchall()
        for d in devices:
            try:
                if d["platform"]=="android" and os.getenv("FCM_SERVICE_ACCOUNT_JSON"):
                    from google.oauth2 import service_account
                    from google.auth.transport.requests import Request
                    import httpx
                    info=json.loads(os.environ["FCM_SERVICE_ACCOUNT_JSON"])
                    cred=service_account.Credentials.from_service_account_info(info,scopes=["https://www.googleapis.com/auth/firebase.messaging"]);cred.refresh(Request())
                    r=httpx.post(f"https://fcm.googleapis.com/v1/projects/{info['project_id']}/messages:send",headers={"Authorization":"Bearer "+cred.token},json={"message":{"token":d["token"],"notification":{"title":title,"body":body},"android":{"priority":"HIGH","notification":{"channel_id":"classplus_chats"}}}},timeout=10)
                    if r.status_code>=400:logging.getLogger(__name__).warning("FCM delivery failed: status %s",r.status_code)
                    if r.status_code==404:
                        # Only delete explicitly unregistered device tokens, not a bad project URL.
                        if not any(x.get("errorCode")=="UNREGISTERED" for x in r.json().get("error",{}).get("details",[])):continue
                        with tx() as c:c.execute("DELETE FROM push_devices WHERE token=?",(d["token"],))
                elif d["platform"]=="ios" and all(os.getenv(k) for k in ("APNS_KEY","APNS_KEY_ID","APNS_TEAM_ID")):
                    import jwt,httpx
                    token=jwt.encode({"iss":os.environ["APNS_TEAM_ID"],"iat":int(time.time())},os.environ["APNS_KEY"].replace("\\n","\n"),algorithm="ES256",headers={"kid":os.environ["APNS_KEY_ID"]})
                    host="api.sandbox.push.apple.com" if os.getenv("APNS_SANDBOX")=="1" else "api.push.apple.com"
                    with httpx.Client(http2=True,timeout=10) as client:
                        r=client.post("https://"+host+"/3/device/"+d["token"],headers={"authorization":"bearer "+token,"apns-topic":os.getenv("APNS_TOPIC","app.classplus.native"),"apns-push-type":"alert"},json={"aps":{"alert":{"title":title,"body":body},"sound":"default"}})
                    if r.status_code==410:
                        with tx() as c:c.execute("DELETE FROM push_devices WHERE token=?",(d["token"],))
            except Exception as error:
                # A delivery failure must never roll back a stored chat message.
                logging.getLogger(__name__).warning("Push delivery failed (%s): %s",d["platform"],type(error).__name__)
    return send
