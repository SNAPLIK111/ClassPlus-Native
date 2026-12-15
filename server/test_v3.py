import os,tempfile,base64,json
from unittest.mock import patch
os.environ.update(CLASSPLUS_DB=tempfile.mkdtemp()+"/v3.sqlite3",OWNER_LOGIN="owner",OWNER_PASSWORD="owner-secret-test-12345",ALLOW_LEGACY_REGISTER="0",RESEND_API_KEY="test",MAIL_FROM="test@example.com",EMAIL_CODE_SECRET="x"*40,LIVEKIT_URL="wss://test.example.com",LIVEKIT_API_KEY="test-key",LIVEKIT_API_SECRET="test-secret")
from fastapi.testclient import TestClient
from app import app,tx
codes={}
with patch("email_auth.deliver",side_effect=lambda mail,code:codes.update({mail:code})),TestClient(app) as c:
    def post(path,h={},body={},status=200):
        r=c.post(path,headers=h,json=body);assert r.status_code==status,(path,r.status_code,r.text);return r.json()
    def get(path,h={},status=200):
        r=c.get(path,headers=h);assert r.status_code==status,(path,r.status_code,r.text);return r.json()
    def auth(x):return {"Authorization":"Bearer "+x["token"]}
    def reg(login):
        email=login+"@example.com"
        post("/v3/email/code",body={"email":email,"purpose":"register"})
        v={"email":email,"purpose":"register","login":login,"name":login,"password":"password-test123"}
        post("/v3/email/verify",body={**v,"code":"000000" if codes[email]!="000000" else "111111"},status=400)
        r=post("/v3/email/verify",body={**v,"code":codes[email]})
        post("/v3/email/verify",body={**v,"code":codes[email]},status=400)
        return r["user"]["id"],auth(r)
    a,ha=reg("alice");b,hb=reg("boris");d,hd=reg("third")
    assert get("/health")["messenger_v3"]
    post("/register",body={"login":"old","name":"Old","password":"password123"},status=403)
    owner=post("/login",body={"login":"owner","password":"owner-secret-test-12345"});ho=auth(owner)
    post("/v3/email/code",ho,{"email":"owner@example.com","purpose":"bind"})
    post("/v3/email/verify",ho,{"email":"owner@example.com","purpose":"bind","code":codes["owner@example.com"]})
    assert get("/v3/privacy",ho)["has_email"]
    assert "email" not in get("/me",ho)
    ab={"kind":"direct","peer":b};ba={"kind":"direct","peer":a}
    mid=post("/v3/send",ha,{**ab,"text":"Привет МИР"})["id"]
    assert get(f"/v3/thread/direct/{a}?q=мир",hb)["messages"][0]["id"]==mid
    assert get("/v3/inbox?q=МИР",hb)[0]["peer"]==a
    assert not get("/v3/inbox?q=МИР",hd)
    reply=post("/v3/send",hb,{**ba,"text":"Ответ","reply_to":mid})["id"]
    assert get(f"/v3/thread/direct/{b}",ha)["messages"][-1]["reply_text"]=="Привет МИР"
    post("/v3/action",hb,{**ba,"mid":mid,"action":"edit","value":"bad"},403)
    post("/v3/action",ha,{**ab,"mid":mid,"action":"edit","value":"updated"})
    post("/v3/action",hb,{**ba,"mid":mid,"action":"reaction","value":"👍"})
    post("/v3/action",ha,{**ab,"mid":mid,"action":"pin"})
    page=get(f"/v3/thread/direct/{b}",ha)
    assert page["pinned"]==mid and page["messages"][0]["text"]=="updated" and page["messages"][0]["reactions"][0]["count"]==1
    post("/v3/preferences",ha,{**ab,"pinned":True,"archived":True,"folder":"Школа"})
    row=next(x for x in get("/v3/inbox",ha) if x["kind"]=="direct")
    assert row["pinned"]==1 and row["archived"]==1 and row["folder"]=="Школа"
    saved={"kind":"saved","peer":a}
    f=post("/v3/send",ha,{**ab,"file_name":"sample.txt","mime":"text/plain","content":base64.b64encode(b"hello").decode()})["id"]
    assert get(f"/v3/file/{f}",hb)["content"]=="aGVsbG8="
    get(f"/v3/file/{f}",hd,404)
    post("/v3/send",hd,{"kind":"saved","peer":d,"forward":f},404)
    forwarded=post("/v3/send",ha,{**saved,"forward":f})["id"]
    assert get(f"/v3/file/{forwarded}",ha)["content"]=="aGVsbG8="
    post("/v3/action",ha,{**ab,"mid":f,"action":"delete"})
    get(f"/v3/file/{f}",hb,404)
    assert all(x["id"]!=f for x in get(f"/messages/{a}",hb))
    post("/v3/typing",hb,ba)
    assert get(f"/v3/thread/direct/{b}",ha)["typing"]
    post("/v3/privacy",hb,{"show_online":False,"allow_dm":True})
    assert not get(f"/v3/thread/direct/{b}",ha)["typing"]
    post("/v3/block",hb,{"peer":a,"blocked":True})
    post("/v3/send",ha,{**ab,"text":"blocked"},403)
    post("/messages",ha,{"recipient":b,"text":"blocked"},403)
    post("/v3/block",hb,{"peer":a,"blocked":False})
    g=post("/groups",ha,{"title":"Test","members":[b]})["id"]
    get(f"/v3/thread/group/{g}",hb,404)
    post(f"/groups/{g}/respond",hb,{"accept":True})
    post("/v3/send",ha,{"kind":"group","peer":g,"text":"group message"})
    assert get(f"/v3/thread/group/{g}",hb)["messages"][0]["text"]=="group message"
    get(f"/v3/thread/group/{g}",hd,404)
    ch=post("/v3/channels",ha,{"title":"Новости"})["peer"]
    assert get("/v3/channels?q=НОВОСТИ",hb)[0]["id"]==ch
    post(f"/v3/channels/{ch}/join",hb)
    post("/v3/send",ha,{"kind":"channel","peer":ch,"text":"news"})
    assert get(f"/v3/thread/channel/{ch}",hb)["messages"][0]["text"]=="news"
    post("/v3/send",hb,{"kind":"channel","peer":ch,"text":"illegal"},403)
    get(f"/groups/{ch}",hb,404)
    call=post("/v3/calls",ha,{**ab,"video":True})
    claim=json.loads(base64.urlsafe_b64decode(call["token"].split(".")[1]+"==="))
    assert claim["video"]["room"]==call["id"] and claim["video"]["canPublishSources"]==["microphone","camera"]
    assert get("/v3/calls/incoming",hb)[0]["id"]==call["id"]
    post(f"/v3/calls/{call['id']}/respond",hd,{"accept":True},404)
    post(f"/v3/calls/{call['id']}/respond",hb,{"accept":True})
    assert get(f"/v3/calls/{call['id']}/status",ha)["joined"]==2
    post(f"/v3/calls/{call['id']}/leave",hb)
    get(f"/v3/calls/{call['id']}/status",ha,404)
    t="a"*64;post("/v3/push/register",ha,{"token":t,"platform":"ios"})
    with tx() as db:assert db.execute("SELECT COUNT(*) FROM push_devices").fetchone()[0]==1
    post("/v3/email/code",body={"email":"alice@example.com","purpose":"reset"})
    post("/v3/email/verify",body={"email":"alice@example.com","purpose":"reset","code":codes["alice@example.com"],"password":"new-password-123"})
    get("/me",ha,401)
    ha2=auth(post("/login",body={"login":"@alice","password":"new-password-123"}))
    assert get("/me",ha2)["id"]==a
    assert get(f"/v3/thread/direct/{b}",ha2)["messages"][0]["id"]==mid
    with tx() as db:assert db.execute("SELECT COUNT(*) FROM push_devices").fetchone()[0]==0
print("PASS: verified email and reset, sync, Unicode search, ACL, media, reply/forward/reactions/pins/folders, privacy, channels, groups, call authorization, push token cleanup.")

# Verify provider selection and transport with fake credentials, never send real email.
import unittest
from test_email_delivery import EmailDeliveryTests
assert unittest.TextTestRunner(verbosity=1).run(unittest.defaultTestLoader.loadTestsFromTestCase(EmailDeliveryTests)).wasSuccessful()
