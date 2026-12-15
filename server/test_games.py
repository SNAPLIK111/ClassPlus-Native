import os,tempfile
os.environ["CLASSPLUS_DB"]=tempfile.mkdtemp()+"/games.sqlite3"
from fastapi.testclient import TestClient
os.environ["ALLOW_LEGACY_REGISTER"]="1"
from app import app
with TestClient(app) as c:
    def reg(login):
        r=c.post("/register",json={"login":login,"name":login,"password":"password-test123"})
        assert r.status_code==200,r.text
        x=r.json();return x["user"]["id"],{"Authorization":"Bearer "+x["token"]}
    a,ha=reg("alice");b,hb=reg("boris");d,hd=reg("third")
    def post(path,h,body,code=200):
        r=c.post(path,headers=h,json=body);assert r.status_code==code,(path,r.status_code,r.text);return r.json()
    g=post("/games",ha,{"peer":b});path="/games/"+str(g["id"])
    assert post("/games",ha,{"peer":b})["id"]==g["id"]
    assert c.get(path,headers=hd).status_code==404
    assert c.get("/games",headers=hd).json()==[]
    post(path+"/move",ha,{"cell":0,"board":g["board"]},409)
    post(path+"/respond",ha,{"accept":True},409)
    g=post(path+"/respond",hb,{"accept":True})
    post(path+"/move",hb,{"cell":0,"board":g["board"]},409)
    for i,h in [(0,ha),(3,hb),(1,ha),(4,hb),(2,ha)]:
        old=g["board"];g=post(path+"/move",h,{"cell":i,"board":old})
        post(path+"/move",h,{"cell":i,"board":old},409)
    assert g["result"]=="X" and g["status"]=="finished"
    assert c.get(path,headers=hb).json()==g
    g2=post("/games",hb,{"peer":a});p2="/games/"+str(g2["id"])
    assert post(p2+"/respond",ha,{"accept":False})["status"]=="declined"
    print("PASS: online games invitation, privacy, acceptance, server turns, stale moves, victory, decline.")
