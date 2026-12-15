import os,tempfile,hashlib
from unittest.mock import patch
os.environ.update(CLASSPLUS_DB=tempfile.mkdtemp()+"/web.sqlite3", ALLOW_LEGACY_REGISTER="1",
                  WEB_PUSH_SECRET="test-only-secret-"+"1"*40)
os.environ.pop("FCM_SERVICE_ACCOUNT_JSON",None)
from fastapi.testclient import TestClient
from cryptography.hazmat.primitives import serialization
from cryptography.hazmat.primitives.asymmetric import ec
from app import app, tx, now
from web_push import b64, allowed_endpoint, send_web, deliver_one, vapid_key

def headers(reply):return {"Authorization":"Bearer "+reply["token"]}
def sub(path):
    point=ec.generate_private_key(ec.SECP256R1()).public_key().public_bytes(serialization.Encoding.X962,serialization.PublicFormat.UncompressedPoint)
    return {"endpoint":"https://web.push.apple.com/"+path,"p256dh":b64(point),"auth":b64(b"0123456789abcdef")}

with TestClient(app) as c:
    def post(path,h={},body={},expected=200):
        result=c.post(path,headers=h,json=body)
        assert result.status_code==expected,(path,result.status_code,result.text)
        return result.json()
    a=post("/register",body={"login":"alice","name":"Alice","password":"testing-password-123"})
    b=post("/register",body={"login":"boris","name":"Boris","password":"testing-password-123"})
    ha,hb=headers(a),headers(b); aid,bid=a["user"]["id"],b["user"]["id"]
    for path in ("/notifications/","/notifications/open","/notifications/app.js","/notifications/sw.js","/notifications/manifest.webmanifest","/notifications/icon.png"):
        assert c.get(path).status_code==200,path
    assert c.get("/v3/web-push/config").json()["configured"]
    with patch.dict(os.environ, {"WEB_PUSH_SECRET":""}):
        assert not c.get("/v3/web-push/config").json()["configured"]
        post("/v3/web-push/pair",ha,expected=503)
    post("/v3/web-push/pair",expected=401)
    ticket=post("/v3/web-push/pair",ha)["code"]
    device=sub("test-browser")
    # Exercise real VAPID + aes128gcm encryption; intercept HTTP at the transport, never contact Apple.
    import requests
    response=requests.Response();response.status_code=201;response._content=b""
    with patch.object(requests.Session,"post",return_value=response) as request:
        assert deliver_one(device,"Класс+","Новое сообщение",vapid_key())==201
        assert request.call_args.kwargs["allow_redirects"] is False
        assert request.call_args.kwargs["headers"]["content-encoding"]=="aes128gcm"
        assert request.call_args.kwargs["data"] and "Новое сообщение".encode() not in request.call_args.kwargs["data"]
    assert len(ticket)==32
    for target in ("https://localhost/a","https://web.push.apple.com.evil.example/a","https://evil@web.push.apple.com/a","https://web.push.apple.com:444/a","https://web.push.apple.com/a?redirect=1"):
        assert not allowed_endpoint(target)
        post("/v3/web-push/subscribe",body={**device,"endpoint":target,"code":ticket},expected=400)
    post("/v3/web-push/subscribe",body={**device,"p256dh":"a"*87,"code":ticket},expected=400)
    post("/v3/web-push/subscribe",body={**device,"code":ticket})
    post("/v3/web-push/subscribe",body={**sub("replay"),"code":ticket},expected=400)
    assert post("/v3/web-push/status",body=device)["linked"]
    assert not post("/v3/web-push/status",body={**device,"auth":b64(b"x"*16)})["linked"]
    with patch("web_push.deliver_one",return_value=201) as deliver:
        post("/v3/send",hb,{"kind":"direct","peer":aid,"text":"private chat"})
        assert deliver.call_count==1
        args=deliver.call_args.args
        assert args[0]["endpoint"]==device["endpoint"] and args[1:3]==("Класс+","Новое сообщение")
        post("/v3/send",ha,{"kind":"direct","peer":bid,"text":"not targeting this device"})
        assert deliver.call_count==1
    # Failed delivery does not undo a chat message; 410 removes only the dead subscription.
    with patch("web_push.deliver_one",return_value=410):
        post("/v3/send",hb,{"kind":"direct","peer":aid,"text":"still stored"})
    assert not post("/v3/web-push/status",body=device)["linked"]
    ticket=post("/v3/web-push/pair",ha)["code"]
    post("/v3/web-push/subscribe",body={**device,"code":ticket})
    post("/v3/web-push/unsubscribe",body={**device,"auth":b64(b"x"*16)})
    assert post("/v3/web-push/status",body=device)["linked"]
    post("/v3/web-push/unsubscribe",body=device)
    assert not post("/v3/web-push/status",body=device)["linked"]
    expired=post("/v3/web-push/pair",ha)["code"]
    with tx() as db:db.execute("UPDATE web_push_pairs SET expires=?",(now()-1,))
    post("/v3/web-push/subscribe",body={**device,"code":expired},expected=400)
    ticket=post("/v3/web-push/pair",ha)["code"]
    post("/v3/web-push/subscribe",body={**device,"code":ticket})
    post("/logout",ha)
    with tx() as db:
        assert db.execute("SELECT COUNT(*) FROM web_push_devices").fetchone()[0]==0
        assert db.execute("SELECT COUNT(*) FROM web_push_pairs").fetchone()[0]==0
    assert not post("/v3/web-push/status",body=device)["linked"]
print("PASS: web push setup, safe Apple endpoint, one-time pairing, routing, no chat content, unsubscribe and logout")
