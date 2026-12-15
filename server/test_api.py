"""Integration test: run with python server/test_api.py."""
import os,tempfile
os.environ["CLASSPLUS_DB"]=tempfile.mkdtemp()+"/test.sqlite3"
os.environ["OWNER_LOGIN"]="owner"
os.environ["OWNER_PASSWORD"]="owner-test-secret-12345"
from fastapi.testclient import TestClient
os.environ["ALLOW_LEGACY_REGISTER"]="1"
from app import app
def auth(token):return {"Authorization":"Bearer "+token}
with TestClient(app) as c:
    def post(path,data,token=None,expect=200):
        r=c.post(path,json=data,headers=auth(token) if token else {})
        assert r.status_code==expect,(path,r.status_code,r.text)
        return r.json()
    def get(path,token,expect=200):
        r=c.get(path,headers=auth(token))
        assert r.status_code==expect,(path,r.status_code,r.text)
        return r.json()
    o=post("/login",{"login":"owner","password":"owner-test-secret-12345"})
    user=post("/register",{"login":"student_a","name":"Алекс","password":"password-123"})
    peer=post("/register",{"login":"student_b","name":"Борис","password":"password-456"})
    mod=post("/register",{"login":"moderator","name":"Модератор","password":"password-789"})
    ot,ut,pt,mt=[item["token"] for item in (o,user,peer,mod)]
    uid,pid,mid=[item["user"]["id"] for item in (user,peer,mod)]
    assert c.get("/health").json()["ok"]
    post("/owner/roles/"+str(mid),{"role":"moderator"},ut,403)
    post("/owner/roles/"+str(mid),{"role":"moderator"},ot)
    get("/owner/audit",mt,403)
    msg=post("/messages",{"recipient":pid,"text":"Проверка сообщения"},ut)
    assert len(get("/messages/"+str(uid),pt))==1
    assert get("/messages/"+str(uid),mt)==[]
    post("/reports",{"message_id":msg["id"],"reason":"Тестовая жалоба"},mt,404)
    report=post("/reports",{"message_id":msg["id"],"reason":"Тестовая жалоба"},pt)
    post("/moderation/reports/"+str(report["id"]),{"action":"mute","reason":"Проверка","minutes":60},ut,403)
    assert get("/moderation/reports",mt)[0]["id"]==report["id"]
    post("/moderation/reports/"+str(report["id"]),{"action":"mute","reason":"Проверка","minutes":60},mt)
    post("/messages",{"recipient":pid,"text":"Не должно уйти"},ut,403)
    sanction=get("/sanctions",ut)[0]
    appeal=post("/appeals",{"sanction":sanction["id"],"text":"Прошу пересмотреть"},ut)
    get("/moderation/appeals",mt,403)
    post("/moderation/appeals/"+str(appeal["id"]),{"accept":True,"reason":"Отмена"},ot)
    post("/messages",{"recipient":pid,"text":"После апелляции"},ut)
    assert len(get("/owner/audit",ot))==3
    post("/logout",{},ut)
    get("/me",ut,401)
    print("API integration: PASS — auth, private messages, role restrictions, reports, mute, appeal, audit, logout.")
