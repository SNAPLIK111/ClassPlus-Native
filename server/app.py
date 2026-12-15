"""Class+ online service. SQLite prototype requiring a persistent disk."""
from contextlib import contextmanager, asynccontextmanager
from datetime import datetime, timezone
from pathlib import Path
import os, sqlite3, hashlib, hmac, secrets, time, threading
from collections import defaultdict, deque
from fastapi import FastAPI, Header, HTTPException, Request
from pydantic import BaseModel, Field
from games import init_games, register_games
from messenger import init_messenger, register_messenger
from chat_v3 import init_v3, register_v3, direct_allowed
from email_auth import init_email, register_email, configured as email_configured
from calls import init_calls, register_calls, configured as calls_configured
from push import init_push, register_push
from web_push import init_web_push, register_web_push

DB = Path(os.environ.get("CLASSPLUS_DB", "./classplus.sqlite3"))
TTL = 7 * 86400
_rate_lock=threading.Lock()
_rate=defaultdict(deque)
def rate_limit(request, scope, limit, seconds):
    key=(scope,request.client.host if request.client else "unknown")
    t=time.monotonic()
    with _rate_lock:
        # Keep the in-memory limiter bounded even with changing client addresses.
        if len(_rate)>10000:
            for k in list(_rate):
                if not _rate[k] or _rate[k][-1]<t-600:_rate.pop(k,None)
            if len(_rate)>10000:fail(429,"Попробуй позже.")
        q=_rate[key]
        while q and q[0]<t-seconds:q.popleft()
        if len(q)>=limit:fail(429,"Слишком много попыток. Попробуй позже.")
        q.append(t)

def now(): return int(time.time())
def fail(code, message): raise HTTPException(code, message)
@contextmanager
def tx():
    DB.parent.mkdir(parents=True, exist_ok=True)
    conn = sqlite3.connect(DB, timeout=10)
    conn.row_factory = sqlite3.Row
    conn.create_function("cf",1,lambda v:(v or "").casefold())
    conn.execute("PRAGMA foreign_keys=ON")
    try:
        conn.execute("BEGIN IMMEDIATE")
        yield conn
        conn.commit()
    except Exception:
        conn.rollback()
        raise
    finally:
        conn.close()
def hash_password(password, salt):
    return hashlib.scrypt(password.encode(), salt=bytes.fromhex(salt), n=16384, r=8, p=1).hex()
def make_account(c, login, name, password, role="user"):
    salt=secrets.token_hex(24)
    return c.execute("INSERT INTO users(login,name,salt,digest,role) VALUES(?,?,?,?,?)",
                     (login,name,salt,hash_password(password,salt),role)).lastrowid
def init():
    with tx() as c:
        c.executescript("""
        CREATE TABLE IF NOT EXISTS users(id INTEGER PRIMARY KEY, login TEXT UNIQUE NOT NULL, name TEXT NOT NULL, salt TEXT NOT NULL, digest TEXT NOT NULL, role TEXT NOT NULL DEFAULT 'user', muted_until INTEGER NOT NULL DEFAULT 0);
        CREATE TABLE IF NOT EXISTS sessions(token_hash TEXT PRIMARY KEY, uid INTEGER NOT NULL REFERENCES users(id), expires INTEGER NOT NULL);
        CREATE TABLE IF NOT EXISTS messages(id INTEGER PRIMARY KEY, sender INTEGER NOT NULL REFERENCES users(id), recipient INTEGER NOT NULL REFERENCES users(id), text TEXT NOT NULL, created INTEGER NOT NULL);
        CREATE TABLE IF NOT EXISTS reports(id INTEGER PRIMARY KEY, message_id INTEGER NOT NULL REFERENCES messages(id), reporter INTEGER NOT NULL REFERENCES users(id), reason TEXT NOT NULL, status TEXT NOT NULL DEFAULT 'open', created INTEGER NOT NULL, UNIQUE(message_id,reporter));
        CREATE TABLE IF NOT EXISTS sanctions(id INTEGER PRIMARY KEY, uid INTEGER NOT NULL REFERENCES users(id), actor INTEGER NOT NULL REFERENCES users(id), report INTEGER NOT NULL UNIQUE REFERENCES reports(id), reason TEXT NOT NULL, until INTEGER NOT NULL, revoked INTEGER NOT NULL DEFAULT 0);
        CREATE TABLE IF NOT EXISTS appeals(id INTEGER PRIMARY KEY, sanction INTEGER UNIQUE NOT NULL REFERENCES sanctions(id), uid INTEGER NOT NULL REFERENCES users(id), text TEXT NOT NULL, status TEXT NOT NULL DEFAULT 'open', resolution TEXT NOT NULL DEFAULT '');
        CREATE TABLE IF NOT EXISTS audit(id INTEGER PRIMARY KEY, actor INTEGER NOT NULL REFERENCES users(id), action TEXT NOT NULL, target INTEGER NOT NULL, detail TEXT NOT NULL, created INTEGER NOT NULL);
        CREATE INDEX IF NOT EXISTS messages_recipient ON messages(recipient,id);
        CREATE INDEX IF NOT EXISTS messages_sender ON messages(sender,id);
        """)
        init_games(c)
        init_messenger(c)
        init_v3(c)
        init_email(c)
        init_calls(c)
        init_push(c)
        init_web_push(c)
        owner=os.environ.get("OWNER_LOGIN","").strip().lower()
        password=os.environ.get("OWNER_PASSWORD","")
        if owner and password and not c.execute("SELECT id FROM users WHERE role='owner'").fetchone():
            if len(password)<16 or not valid_login(owner):
                raise RuntimeError("OWNER_PASSWORD must have 16+ characters and OWNER_LOGIN must be valid.")
            if c.execute("SELECT id FROM users WHERE login=?",(owner,)).fetchone():
                raise RuntimeError("Owner login already exists; choose an unused login.")
            make_account(c,owner,"Владелец",password,"owner")
        moderator=os.environ.get("MODERATOR_LOGIN","").strip().lower()
        moderator_password=os.environ.get("MODERATOR_PASSWORD","")
        # Only provision a new account. Existing users must be promoted by owner via API.
        if moderator and moderator_password:
            if len(moderator_password)<12 or not valid_login(moderator):
                raise RuntimeError("MODERATOR_PASSWORD must have 12+ characters and MODERATOR_LOGIN must be valid.")
            existing=c.execute("SELECT id,role FROM users WHERE login=?",(moderator,)).fetchone()
            if not existing:
                owner_row=c.execute("SELECT id FROM users WHERE role='owner'").fetchone()
                if not owner_row:raise RuntimeError("Provision an owner before a moderator.")
                uid=make_account(c,moderator,"Модератор",moderator_password,"moderator")
                audit(c,owner_row["id"],"bootstrap_moderator",uid,"Provisioned through hosting secrets")
            # Deliberately never promote or reset a previously registered account.

def valid_login(s):
    return 3<=len(s)<=24 and s.isascii() and all(ch.isalnum() or ch=="_" for ch in s)
def user(c, token):
    if not token or not token.startswith("Bearer "): fail(401,"Требуется вход.")
    digest=hashlib.sha256(token[7:].encode()).hexdigest()
    row=c.execute("SELECT u.* FROM users u JOIN sessions s ON s.uid=u.id WHERE s.token_hash=? AND s.expires>?",(digest,now())).fetchone()
    if not row: fail(401,"Сессия истекла.")
    return row
def public(row): return {"id":row["id"],"login":row["login"],"name":row["name"],"role":row["role"],"muted_until":row["muted_until"],"avatar":row["avatar"]}
def issue(c, row):
    token=secrets.token_urlsafe(36)
    c.execute("DELETE FROM sessions WHERE expires<=?",(now(),))
    c.execute("INSERT INTO sessions VALUES(?,?,?)",(hashlib.sha256(token.encode()).hexdigest(),row["id"],now()+TTL))
    return {"token":token,"user":public(row)}
def audit(c,actor,action,target,detail):
    c.execute("INSERT INTO audit(actor,action,target,detail,created) VALUES(?,?,?,?,?)",(actor,action,target,detail,now()))
def staff(u):
    if u["role"] not in ("owner","moderator"): fail(403,"Недостаточно прав.")
def owner(u):
    if u["role"]!="owner": fail(403,"Доступно только владельцу.")
def recompute_mute(c, uid):
    end=c.execute("SELECT COALESCE(MAX(until),0) AS until FROM sanctions WHERE uid=? AND revoked=0",(uid,)).fetchone()["until"]
    c.execute("UPDATE users SET muted_until=? WHERE id=?",(end,uid))
@asynccontextmanager
async def lifespan(app):
    init()
    yield
app=FastAPI(title="Class+ API",version="3.0.0",lifespan=lifespan)

class Registration(BaseModel):
    login:str=Field(min_length=3,max_length=24)
    name:str=Field(min_length=2,max_length=32)
    password:str=Field(min_length=8,max_length=128)
class Login(BaseModel):
    login:str=Field(min_length=1,max_length=24)
    password:str=Field(min_length=1,max_length=128)
class Message(BaseModel):
    recipient:int
    text:str=Field(min_length=1,max_length=1500)
class Report(BaseModel):
    message_id:int
    reason:str=Field(min_length=3,max_length=500)
class Decision(BaseModel):
    action:str
    reason:str=Field(min_length=3,max_length=500)
    minutes:int=Field(default=60,ge=1,le=1440)
class Appeal(BaseModel):
    sanction:int
    text:str=Field(min_length=3,max_length=500)
class Review(BaseModel):
    accept:bool
    reason:str=Field(min_length=3,max_length=500)
class Role(BaseModel):
    role:str

@app.get("/health")
def health():return {"ok":True,"version":"3.0.0","messenger_v3":True,"email":email_configured(),"calls":calls_configured(),"online_games":True,"groups":True,"avatars":True}
@app.post("/register")
def register(data:Registration,request:Request):
    rate_limit(request,"register",15,300)
    if os.getenv("ALLOW_LEGACY_REGISTER")!="1":fail(403,"Зарегистрируйтесь через подтверждение почты в версии 3.0.")
    login=data.login.lower().strip()
    if not valid_login(login) or len(data.name.strip())<2:fail(400,"Некорректный логин или имя.")
    with tx() as c:
        if c.execute("SELECT 1 FROM users WHERE login=?",(login,)).fetchone():fail(409,"Логин занят.")
        uid=make_account(c,login,data.name.strip(),data.password)
        return issue(c,c.execute("SELECT * FROM users WHERE id=?",(uid,)).fetchone())
@app.post("/login")
def login(data:Login,request:Request):
    rate_limit(request,"login",20,60)
    with tx() as c:
        row=c.execute("SELECT * FROM users WHERE login=?",(data.login.strip().lower().removeprefix("@"),)).fetchone()
        salt=row["salt"] if row else "00"*24
        calculated=hash_password(data.password,salt)
        if not row or not hmac.compare_digest(calculated,row["digest"]):fail(401,"Неверный логин или пароль.")
        return issue(c,row)
@app.post("/logout")
def logout(authorization:str=Header(default="")):
    with tx() as c:
        user(c,authorization)
        c.execute("DELETE FROM push_devices WHERE session_hash=?",(hashlib.sha256(authorization[7:].encode()).hexdigest(),))
        c.execute("DELETE FROM sessions WHERE token_hash=?",(hashlib.sha256(authorization[7:].encode()).hexdigest(),))
        return {"ok":True}
@app.get("/me")
def me(authorization:str=Header(default="")):
    with tx() as c:return public(user(c,authorization))
@app.get("/people")
def people(authorization:str=Header(default=""),q:str=""):
    with tx() as c:
        u=user(c,authorization)
        return [public(r) for r in c.execute("SELECT * FROM users WHERE id<>? AND (instr(cf(login),cf(?))>0 OR instr(cf(name),cf(?))>0) ORDER BY login LIMIT 40",(u["id"],q.strip().removeprefix("@")[:32],q.strip().removeprefix("@")[:32]))]
@app.get("/messages/{peer}")
def messages(peer:int,authorization:str=Header(default="")):
    with tx() as c:
        u=user(c,authorization)
        return [dict(r) for r in reversed(c.execute("SELECT * FROM messages WHERE deleted=0 AND group_id IS NULL AND ((sender=? AND recipient=?) OR (sender=? AND recipient=?)) ORDER BY id DESC LIMIT 100",(u["id"],peer,peer,u["id"])).fetchall())]
@app.post("/messages")
def send(data:Message,authorization:str=Header(default="")):
    with tx() as c:
        u=user(c,authorization)
        if u["muted_until"]>now():fail(403,"Отправка сообщений временно ограничена.")
        if data.recipient==u["id"] or not c.execute("SELECT id FROM users WHERE id=?",(data.recipient,)).fetchone():fail(404,"Получатель не найден.")
        if not direct_allowed(c,u["id"],data.recipient):fail(403,"Получатель не принимает сообщения.")
        if not data.text.strip():fail(400,"Пустое сообщение.")
        if c.execute("SELECT COUNT(*) FROM messages WHERE sender=? AND created>?",(u["id"],now()-60)).fetchone()[0]>=30:fail(429,"Слишком много сообщений.")
        mid=c.execute("INSERT INTO messages(sender,recipient,text,created) VALUES(?,?,?,?)",(u["id"],data.recipient,data.text.strip(),now())).lastrowid
        return {"id":mid}
@app.post("/reports")
def report(data:Report,authorization:str=Header(default="")):
    with tx() as c:
        u=user(c,authorization)
        m=c.execute("""SELECT * FROM messages WHERE id=? AND sender<>? AND
            ((group_id IS NULL AND recipient=?) OR (group_id IS NOT NULL AND EXISTS
            (SELECT 1 FROM group_members WHERE gid=messages.group_id AND uid=? AND state='active')))""",
            (data.message_id,u["id"],u["id"],u["id"])).fetchone()
        if not m:fail(404,"Доступное для жалобы сообщение не найдено.")
        if c.execute("SELECT id FROM reports WHERE message_id=? AND reporter=?",(data.message_id,u["id"])).fetchone():fail(409,"Жалоба уже отправлена.")
        rid=c.execute("INSERT INTO reports(message_id,reporter,reason,created) VALUES(?,?,?,?)",(m["id"],u["id"],data.reason,now())).lastrowid
        return {"id":rid}
@app.get("/moderation/reports")
def reports(authorization:str=Header(default="")):
    with tx() as c:
        u=user(c,authorization);staff(u)
        return [dict(r) for r in c.execute("SELECT r.id,r.reason,r.created,m.text,m.sender,u.login,u.role FROM reports r JOIN messages m ON m.id=r.message_id JOIN users u ON u.id=m.sender WHERE r.status='open' ORDER BY r.id LIMIT 100")]
@app.post("/moderation/reports/{rid}")
def decide(rid:int,data:Decision,authorization:str=Header(default="")):
    with tx() as c:
        u=user(c,authorization);staff(u)
        r=c.execute("SELECT r.*,m.sender AS target,t.role AS target_role FROM reports r JOIN messages m ON m.id=r.message_id JOIN users t ON t.id=m.sender WHERE r.id=? AND r.status='open'",(rid,)).fetchone()
        if not r:fail(404,"Открытая жалоба не найдена.")
        if r["target"]==u["id"] or r["reporter"]==u["id"]:fail(403,"Конфликт интересов.")
        if u["role"]=="moderator" and r["target_role"]!="user":fail(403,"Жалобы на сотрудников проверяет владелец.")
        if data.action not in ("dismiss","mute"):fail(400,"Неизвестное действие.")
        if data.action=="mute":
            if r["target_role"]=="owner" or (u["role"]=="moderator" and r["target_role"]!="user"):fail(403,"Нельзя наказать пользователя с равной или более высокой ролью.")
            c.execute("INSERT INTO sanctions(uid,actor,report,reason,until) VALUES(?,?,?,?,?)",(r["target"],u["id"],rid,data.reason,now()+data.minutes*60))
            recompute_mute(c,r["target"])
        c.execute("UPDATE reports SET status=? WHERE id=?",(data.action,rid))
        audit(c,u["id"],"report_"+data.action,rid,data.reason)
        return {"ok":True}
@app.get("/sanctions")
def sanctions(authorization:str=Header(default="")):
    with tx() as c:
        u=user(c,authorization)
        return [dict(r) for r in c.execute("SELECT s.id,s.reason,s.until,s.revoked,a.status AS appeal_status,a.resolution FROM sanctions s LEFT JOIN appeals a ON a.sanction=s.id WHERE s.uid=? ORDER BY s.id DESC LIMIT 100",(u["id"],))]
@app.post("/appeals")
def appeal(data:Appeal,authorization:str=Header(default="")):
    with tx() as c:
        u=user(c,authorization)
        if not c.execute("SELECT id FROM sanctions WHERE id=? AND uid=? AND revoked=0",(data.sanction,u["id"])).fetchone():fail(404,"Наказание не найдено.")
        if c.execute("SELECT id FROM appeals WHERE sanction=?",(data.sanction,)).fetchone():fail(409,"Апелляция уже подана.")
        aid=c.execute("INSERT INTO appeals(sanction,uid,text) VALUES(?,?,?)",(data.sanction,u["id"],data.text)).lastrowid
        return {"id":aid}
@app.get("/moderation/appeals")
def appeals(authorization:str=Header(default="")):
    with tx() as c:
        u=user(c,authorization);owner(u)
        return [dict(r) for r in c.execute("SELECT a.id,a.text,a.uid,s.reason,s.actor,s.until FROM appeals a JOIN sanctions s ON s.id=a.sanction WHERE a.status='open' ORDER BY a.id LIMIT 100")]
@app.post("/moderation/appeals/{aid}")
def review(aid:int,data:Review,authorization:str=Header(default="")):
    with tx() as c:
        u=user(c,authorization);owner(u)
        r=c.execute("SELECT a.*,s.actor FROM appeals a JOIN sanctions s ON s.id=a.sanction WHERE a.id=? AND a.status='open'",(aid,)).fetchone()
        if not r:fail(404,"Апелляция не найдена.")
        # Owner may revoke their own action, but not reject an appeal against it.
        if r["actor"]==u["id"] and not data.accept:fail(403,"Нельзя отклонить апелляцию на собственное решение.")
        if data.accept:
            c.execute("UPDATE sanctions SET revoked=1 WHERE id=?",(r["sanction"],))
            recompute_mute(c,r["uid"])
        c.execute("UPDATE appeals SET status=?,resolution=? WHERE id=?",("accepted" if data.accept else "rejected",data.reason,aid))
        audit(c,u["id"],"appeal_accept" if data.accept else "appeal_reject",aid,data.reason)
        return {"ok":True}
@app.post("/owner/roles/{uid}")
def set_role(uid:int,data:Role,authorization:str=Header(default="")):
    with tx() as c:
        u=user(c,authorization);owner(u)
        target=c.execute("SELECT * FROM users WHERE id=?",(uid,)).fetchone()
        if not target or target["role"]=="owner" or data.role not in ("user","moderator"):fail(400,"Роль изменить нельзя.")
        c.execute("UPDATE users SET role=? WHERE id=?",(data.role,uid))
        audit(c,u["id"],"change_role",uid,data.role)
        return {"ok":True}
@app.get("/owner/audit")
def journal(authorization:str=Header(default="")):
    with tx() as c:
        u=user(c,authorization);owner(u)
        return [dict(r) for r in c.execute("SELECT a.*,u.login FROM audit a JOIN users u ON u.id=a.actor ORDER BY a.id DESC LIMIT 200")]

register_games(app,tx,user,fail,now)

register_messenger(app,tx,user,public,fail,now)

register_web_push(app,tx,user,fail,now,rate_limit)
push=register_push(app,tx,user,fail,now)
register_v3(app,tx,user,public,fail,now,push)
register_email(app,tx,user,fail,now,rate_limit,valid_login,make_account,issue,hash_password)
register_calls(app,tx,user,fail,now,push)
