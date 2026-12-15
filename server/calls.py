"""Room authorization for native LiveKit WebRTC. TURN/SFU runs outside Render."""
import os,secrets,base64,json,hmac,hashlib
from fastapi import Header,BackgroundTasks
from pydantic import BaseModel
from chat_v3 import blocked,direct_allowed

def init_calls(c):
    c.execute("CREATE TABLE IF NOT EXISTS calls(id TEXT PRIMARY KEY,caller INTEGER NOT NULL REFERENCES users(id),kind TEXT NOT NULL,peer INTEGER NOT NULL,video INTEGER NOT NULL,created INTEGER NOT NULL,ended INTEGER NOT NULL DEFAULT 0)")
    c.execute("CREATE TABLE IF NOT EXISTS call_members(cid TEXT NOT NULL REFERENCES calls(id),uid INTEGER NOT NULL REFERENCES users(id),state TEXT NOT NULL,PRIMARY KEY(cid,uid))")
def configured():return bool(os.getenv("LIVEKIT_URL","").startswith("wss://") and os.getenv("LIVEKIT_API_KEY") and os.getenv("LIVEKIT_API_SECRET"))
def jwt(room,uid,name,now,video):
    def enc(o):return base64.urlsafe_b64encode(json.dumps(o,separators=(",",":")).encode()).decode().rstrip("=")
    a=enc({"alg":"HS256","typ":"JWT"})+"."+enc({"iss":os.environ["LIVEKIT_API_KEY"],"sub":"user-"+str(uid),"name":name,"nbf":now-5,"exp":now+120,"video":{"roomJoin":True,"room":room,"canPublish":True,"canPublishSources":["microphone","camera"] if video else ["microphone"],"canSubscribe":True,"canPublishData":False}})
    return a+"."+base64.urlsafe_b64encode(hmac.new(os.environ["LIVEKIT_API_SECRET"].encode(),a.encode(),hashlib.sha256).digest()).decode().rstrip("=")
class Start(BaseModel):
    kind:str
    peer:int
    video:bool=False
class Response(BaseModel):
    accept:bool
def register_calls(app,tx,user,fail,now,push):
    def get(c,uid,cid):
        r=c.execute("SELECT c.*,m.state FROM calls c JOIN call_members m ON m.cid=c.id WHERE c.id=? AND m.uid=?",(cid,uid)).fetchone()
        if not r or r["ended"] or r["created"]<now()-7200:fail(404,"Звонок завершён.")
        if r["kind"]=="group" and not c.execute("SELECT 1 FROM group_members WHERE gid=? AND uid=? AND state='active'",(r["peer"],uid)).fetchone():fail(403,"Нет доступа.")
        if r["kind"]=="direct" and blocked(c,r["caller"],r["peer"]):fail(403,"Нет доступа.")
        return r
    @app.post("/v3/calls")
    def start(data:Start,background:BackgroundTasks,authorization:str=Header(default="")):
        if not configured():fail(503,"Сервис звонков ещё не настроен.")
        with tx() as c:
            u=user(c,authorization);uid=u["id"]
            if u["muted_until"]>now():fail(403,"Ограничение.")
            if c.execute("SELECT COUNT(*) FROM calls WHERE caller=? AND created>?",(uid,now()-60)).fetchone()[0]>=6:fail(429,"Слишком много звонков.")
            if data.kind=="direct" and data.peer!=uid and direct_allowed(c,uid,data.peer):targets=[data.peer]
            elif data.kind=="group" and c.execute("SELECT 1 FROM group_members m JOIN chat_groups g ON g.id=m.gid WHERE m.gid=? AND m.uid=? AND m.state='active' AND g.kind='group'",(data.peer,uid)).fetchone():
                targets=[r[0] for r in c.execute("SELECT uid FROM group_members WHERE gid=? AND uid<>? AND state='active'",(data.peer,uid)) if not blocked(c,uid,r[0])]
            else:fail(403,"Звонок недоступен.")
            if not targets:fail(400,"Нет участников.")
            cid=secrets.token_urlsafe(24)
            c.execute("INSERT INTO calls(id,caller,kind,peer,video,created) VALUES(?,?,?,?,?,?)",(cid,uid,data.kind,data.peer,int(data.video),now()))
            c.execute("INSERT INTO call_members VALUES(?,?,'joined')",(cid,uid))
            c.executemany("INSERT INTO call_members VALUES(?,?,'invited')",[(cid,t) for t in targets])
        background.add_task(push,targets,"Класс+","Входящий звонок")
        return {"id":cid,"url":os.environ["LIVEKIT_URL"],"token":jwt(cid,uid,u["name"],now(),data.video),"video":data.video}
    @app.get("/v3/calls/incoming")
    def incoming(authorization:str=Header(default="")):
        with tx() as c:
            uid=user(c,authorization)["id"]
            rows=c.execute("SELECT c.id,c.video,c.created,u.name AS caller_name FROM calls c JOIN call_members m ON m.cid=c.id JOIN users u ON u.id=c.caller WHERE m.uid=? AND m.state='invited' AND c.ended=0 AND c.created>? ORDER BY c.created DESC LIMIT 10",(uid,now()-120)).fetchall()
            return [dict(r) for r in rows]
    @app.post("/v3/calls/{cid}/respond")
    def respond(cid:str,data:Response,authorization:str=Header(default="")):
        if not configured():fail(503,"Сервис звонков недоступен.")
        with tx() as c:
            u=user(c,authorization);uid=u["id"];r=get(c,uid,cid)
            if r["state"]!="invited" or r["created"]<now()-120:fail(409,"Приглашение истекло.")
            c.execute("UPDATE call_members SET state=? WHERE cid=? AND uid=?",("joined" if data.accept else "declined",cid,uid))
            if not data.accept:
                if r["kind"]=="direct":c.execute("UPDATE calls SET ended=1 WHERE id=?",(cid,))
                return {"ok":True}
            return {"id":cid,"url":os.environ["LIVEKIT_URL"],"token":jwt(cid,uid,u["name"],now(),bool(r["video"])),"video":bool(r["video"])}
    @app.get("/v3/calls/{cid}/status")
    def status(cid:str,authorization:str=Header(default="")):
        with tx() as c:
            uid=user(c,authorization)["id"];r=get(c,uid,cid)
            if r["state"]!="joined":fail(403,"Звонок недоступен.")
            return {"joined":c.execute("SELECT COUNT(*) FROM call_members WHERE cid=? AND state='joined'",(cid,)).fetchone()[0]}
    @app.post("/v3/calls/{cid}/leave")
    def leave(cid:str,authorization:str=Header(default="")):
        with tx() as c:
            uid=user(c,authorization)["id"];r=get(c,uid,cid)
            c.execute("UPDATE call_members SET state='left' WHERE cid=? AND uid=?",(cid,uid))
            if r["caller"]==uid or r["kind"]=="direct":c.execute("UPDATE calls SET ended=1 WHERE id=?",(cid,))
            return {"ok":True}
