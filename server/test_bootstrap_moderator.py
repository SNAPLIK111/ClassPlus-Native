"""Private hosting secrets provision the moderator; clients cannot self-promote."""
import os,tempfile
os.environ.update(CLASSPLUS_DB=tempfile.mkdtemp()+"/test.sqlite3",OWNER_LOGIN="owner",OWNER_PASSWORD="temporary-owner-test-12345",MODERATOR_LOGIN="artem",MODERATOR_PASSWORD="temporary-mod-test-12345")
from fastapi.testclient import TestClient
os.environ["ALLOW_LEGACY_REGISTER"]="1"
from app import app,init
with TestClient(app) as c:
    login=c.post("/login",json={"login":"artem","password":"temporary-mod-test-12345"})
    assert login.status_code==200,login.text
    data=login.json()
    assert data["user"]["role"]=="moderator"
    auth={"Authorization":"Bearer "+data["token"]}
    assert c.get("/moderation/reports",headers=auth).status_code==200
    assert c.get("/owner/audit",headers=auth).status_code==403
    assert c.post("/register",json={"login":"artem","name":"clone","password":"password-1234"}).status_code==409
    # Restart must not create duplicates or reset the password.
    os.environ["MODERATOR_PASSWORD"]="different-password-12345"
    init()
    assert c.post("/login",json={"login":"artem","password":"temporary-mod-test-12345"}).status_code==200
    assert c.post("/login",json={"login":"artem","password":"different-password-12345"}).status_code==401
    print("Moderator bootstrap PASS")
