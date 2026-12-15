import os,tempfile,base64,io
os.environ["CLASSPLUS_DB"]=tempfile.mkdtemp()+"/messenger.sqlite3"
os.environ["OWNER_LOGIN"]="owner"
os.environ["OWNER_PASSWORD"]="owner-test-secret-12345"
from fastapi.testclient import TestClient
from PIL import Image
os.environ["ALLOW_LEGACY_REGISTER"]="1"
from app import app
with TestClient(app) as c:
    def post(path,h,body,code=200):
        r=c.post(path,headers=h,json=body);assert r.status_code==code,(path,r.status_code,r.text);return r.json()
    def get(path,h,code=200):
        r=c.get(path,headers=h);assert r.status_code==code,(path,r.status_code,r.text);return r.json()
    def reg(login):
        r=post("/register",{},{"login":login,"name":login,"password":"password-test123"})
        return r["user"]["id"],{"Authorization":"Bearer "+r["token"]}
    a,ha=reg("alice");b,hb=reg("boris");d,hd=reg("third")
    o=post("/login",{},{"login":"owner","password":"owner-test-secret-12345"});ho={"Authorization":"Bearer "+o["token"]}
    # Avatar validation, canonical thumbnail, own identity only.
    out=io.BytesIO();Image.new("RGB",(300,180),"red").save(out,format="JPEG")
    v=base64.b64encode(out.getvalue()).decode()
    post("/profile/avatar",ha,{"image":"not-image"},400)
    assert post("/profile/avatar",ha,{"image":v})["avatar"]
    assert get("/people?q=alice",hb)[0]["avatar"]
    assert get("/me",hb)["avatar"]==""
    # Direct messages isolated from group traffic.
    post("/messages",ha,{"recipient":b,"text":"private"})
    g=post("/groups",ha,{"title":"Test","members":[b]});path="/groups/"+str(g["id"])
    assert get(path,hb)["state"]=="pending"
    get(path+"/messages",hb,404);get(path,hd,404)
    msg=post(path+"/messages",ha,{"text":"group message"})
    assert len(get("/messages/"+str(b),ha))==1
    assert len(get("/dialogs",ha))==1
    get(path+"/messages",hb,404)
    post(path+"/respond",hb,{"accept":True})
    assert get(path+"/messages",hb)[0]["text"]=="group message"
    post(path+"/messages",hd,{"text":"intruder"},404)
    post("/reports",hd,{"message_id":msg["id"],"reason":"testing"},404)
    report=post("/reports",hb,{"message_id":msg["id"],"reason":"testing"})
    post("/moderation/reports/"+str(report["id"]),ho,{"action":"mute","reason":"test","minutes":1})
    post(path+"/messages",ha,{"text":"muted"},403)
    post(path+"/leave",hb,{})
    get(path+"/messages",hb,404)
    post(path+"/invite",ha,{"members":[b]},403)
    post("/profile/avatar",ha,{"image":""})
    assert get("/people?q=alice",hb)[0]["avatar"]==""
    print("PASS: group consent, private isolation, reports, moderation, avatar validation, leave.")
