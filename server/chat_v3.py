"""Messenger 3.0: additive schema; all resources require authenticated membership."""
import base64,binascii,os,re
from fastapi import Header, Query, BackgroundTasks
from pydantic import BaseModel,Field

MAX_FILE=8*1024*1024
REACTIONS=("👍","❤️","😂","🔥","😮","😢","👏","🎉")
def init_v3(c):
    for table,columns in {"chat_groups":{"kind":"TEXT NOT NULL DEFAULT 'group'"},"users":{"email":"TEXT","last_seen":"INTEGER NOT NULL DEFAULT 0","show_online":"INTEGER NOT NULL DEFAULT 1","allow_dm":"INTEGER NOT NULL DEFAULT 1"},"messages":{"edited":"INTEGER","deleted":"INTEGER NOT NULL DEFAULT 0","reply_to":"INTEGER","forwarded":"TEXT","sticker":"TEXT"}}.items():
        existing={r["name"] for r in c.execute("PRAGMA table_info("+table+")")}
        for name,typ in columns.items():
            if name not in existing:c.execute(f"ALTER TABLE {table} ADD COLUMN {name} {typ}")
    for sql in [
      "CREATE UNIQUE INDEX IF NOT EXISTS unique_email ON users(email) WHERE email IS NOT NULL",
      "CREATE TABLE IF NOT EXISTS chat_preferences(uid INTEGER NOT NULL REFERENCES users(id),kind TEXT NOT NULL,peer INTEGER NOT NULL,pinned INTEGER NOT NULL DEFAULT 0,archived INTEGER NOT NULL DEFAULT 0,folder TEXT NOT NULL DEFAULT '',PRIMARY KEY(uid,kind,peer))",
      "CREATE TABLE IF NOT EXISTS chat_blocks(uid INTEGER NOT NULL REFERENCES users(id),blocked INTEGER NOT NULL REFERENCES users(id),PRIMARY KEY(uid,blocked))",
      "CREATE TABLE IF NOT EXISTS chat_reactions(mid INTEGER NOT NULL REFERENCES messages(id),uid INTEGER NOT NULL REFERENCES users(id),emoji TEXT NOT NULL,PRIMARY KEY(mid,uid))",
      "CREATE TABLE IF NOT EXISTS chat_files(mid INTEGER PRIMARY KEY REFERENCES messages(id),name TEXT NOT NULL,mime TEXT NOT NULL,content BLOB NOT NULL)",
      "CREATE TABLE IF NOT EXISTS chat_pins(uid INTEGER NOT NULL REFERENCES users(id),kind TEXT NOT NULL,peer INTEGER NOT NULL,mid INTEGER NOT NULL REFERENCES messages(id),PRIMARY KEY(uid,kind,peer))",
      "CREATE TABLE IF NOT EXISTS chat_typing(uid INTEGER NOT NULL REFERENCES users(id),kind TEXT NOT NULL,peer INTEGER NOT NULL,until INTEGER NOT NULL,PRIMARY KEY(uid,kind,peer))",
      "CREATE INDEX IF NOT EXISTS group_kind ON chat_groups(kind,id)",
      "CREATE INDEX IF NOT EXISTS message_reply ON messages(reply_to)",
    ]: c.execute(sql)

def blocked(c,a,b):
    return bool(c.execute("SELECT 1 FROM chat_blocks WHERE (uid=? AND blocked=?) OR (uid=? AND blocked=?)",(a,b,b,a)).fetchone())
def direct_allowed(c,a,b):
    row=c.execute("SELECT allow_dm FROM users WHERE id=?",(b,)).fetchone()
    return row and row["allow_dm"] and not blocked(c,a,b)

class Target(BaseModel):
    kind:str
    peer:int
class Send(Target):
    text:str=Field(default="",max_length=1500)
    reply_to:int|None=None
    forward:int|None=None
    sticker:str|None=None
    file_name:str|None=Field(default=None,max_length=160)
    mime:str|None=Field(default=None,max_length=100)
    content:str|None=Field(default=None,max_length=11200000)
class Change(Target):
    mid:int
    action:str
    value:str=Field(default="",max_length=1500)
class Pref(Target):
    pinned:bool=False
    archived:bool=False
    folder:str=Field(default="",max_length=32)
class Channel(BaseModel):
    title:str=Field(min_length=1,max_length=64)
class Privacy(BaseModel):
    show_online:bool
    allow_dm:bool
class Block(BaseModel):
    peer:int
    blocked:bool

def register_v3(app,tx,user,public,fail,now,push):
    def auth(c,t):
        u=user(c,t);c.execute("UPDATE users SET last_seen=? WHERE id=?",(now(),u["id"]));return u
    def resolve(c,uid,kind,peer,write=False):
        if kind=="saved":
            if peer!=uid:fail(404,"Чат недоступен.")
            return "group_id IS NULL AND sender=? AND recipient=?",(uid,uid),None
        if kind=="direct":
            if peer==uid or not c.execute("SELECT 1 FROM users WHERE id=?",(peer,)).fetchone():fail(404,"Чат недоступен.")
            if write and not direct_allowed(c,uid,peer):fail(403,"Получатель не принимает сообщения.")
            return "group_id IS NULL AND ((sender=? AND recipient=?) OR (sender=? AND recipient=?))",(uid,peer,peer,uid),None
        if kind in ("group","channel"):
            g=c.execute("SELECT g.* FROM chat_groups g JOIN group_members m ON m.gid=g.id WHERE g.id=? AND g.kind=? AND m.uid=? AND m.state='active'",(peer,kind,uid)).fetchone()
            if not g:fail(404,"Чат недоступен.")
            if write and kind=="channel" and g["owner"]!=uid:fail(403,"Публиковать может только владелец канала.")
            return "group_id=?",(peer,),g
        fail(400,"Неизвестный вид чата.")
    def accessible(c,uid,mid):
        m=c.execute("SELECT * FROM messages WHERE id=? AND deleted=0",(mid,)).fetchone()
        if not m:fail(404,"Сообщение недоступно.")
        if m["group_id"] is None:
            if uid not in (m["sender"],m["recipient"]):fail(404,"Сообщение недоступно.")
        elif not c.execute("SELECT 1 FROM group_members WHERE gid=? AND uid=? AND state='active'",(m["group_id"],uid)).fetchone():fail(404,"Сообщение недоступно.")
        return m
    def within(c,where,args,mid):
        m=c.execute("SELECT * FROM messages WHERE id=? AND deleted=0 AND ("+where+")",(mid,*args)).fetchone()
        if not m:fail(404,"Сообщение не в этом чате.")
        return m
    def format_msg(c,m,uid,where,args):
        obj={k:m[k] for k in ("id","sender","recipient","text","created","edited","reply_to","forwarded","sticker")}
        obj["sender_name"]=c.execute("SELECT name FROM users WHERE id=?",(m["sender"],)).fetchone()[0]
        obj["reply_text"]=None
        if m["reply_to"]:
            r=c.execute("SELECT text FROM messages WHERE id=? AND deleted=0 AND ("+where+")",(m["reply_to"],*args)).fetchone()
            obj["reply_text"]=r[0][:150] if r else None
        obj["file"]=None
        f=c.execute("SELECT name,mime,length(content) AS size FROM chat_files WHERE mid=?",(m["id"],)).fetchone()
        if f:obj["file"]=dict(f)
        obj["reactions"]=[dict(r) for r in c.execute("SELECT emoji,COUNT(*) AS count,MAX(uid=?) AS mine FROM chat_reactions WHERE mid=? GROUP BY emoji",(uid,m["id"]))]
        return obj
    def preferences(c,uid,kind,peer):
        p=c.execute("SELECT pinned,archived,folder FROM chat_preferences WHERE uid=? AND kind=? AND peer=?",(uid,kind,peer)).fetchone()
        return dict(p) if p else {"pinned":0,"archived":0,"folder":""}
    def title_row(c,uid,kind,peer,title,subtitle="",avatar=None,state="active",owner=0):
        obj={"kind":kind,"peer":peer,"title":title,"subtitle":subtitle,"avatar":avatar,"state":state,"owner":owner,"last_text":"","last_created":0,**preferences(c,uid,kind,peer)}
        if state=="active":
            w,a,_=resolve(c,uid,kind,peer)
            m=c.execute("SELECT id,text,created,sticker FROM messages WHERE deleted=0 AND ("+w+") ORDER BY id DESC LIMIT 1",a).fetchone()
            if m:
                f=c.execute("SELECT name FROM chat_files WHERE mid=?",(m["id"],)).fetchone()
                obj.update(last_text=m["text"] or m["sticker"] or (f[0] if f else ""),last_created=m["created"])
        return obj
    @app.get("/v3/inbox")
    def inbox(q:str="",authorization:str=Header(default="")):
        with tx() as c:
            uid=auth(c,authorization)["id"]
            items=[title_row(c,uid,"saved",uid,"Избранное","Личные заметки и файлы")]
            peers=c.execute("SELECT DISTINCT CASE WHEN sender=? THEN recipient ELSE sender END AS peer FROM messages WHERE deleted=0 AND group_id IS NULL AND (sender=? OR recipient=?) ORDER BY peer",(uid,uid,uid)).fetchall()
            ids={r[0] for r in peers}|{r[0] for r in c.execute("SELECT peer FROM chat_preferences WHERE uid=? AND kind='direct'",(uid,))}
            for p in ids-{uid}:
                u=c.execute("SELECT * FROM users WHERE id=?",(p,)).fetchone()
                if u:items.append(title_row(c,uid,"direct",p,u["name"],"@"+u["login"],u["avatar"]))
            for g in c.execute("SELECT g.*,m.state FROM chat_groups g JOIN group_members m ON m.gid=g.id WHERE m.uid=? AND m.state IN ('active','pending')",(uid,)):
                items.append(title_row(c,uid,g["kind"],g["id"],g["title"],"Приглашение" if g["state"]=="pending" else ("Канал" if g["kind"]=="channel" else "Группа"),state=g["state"],owner=g["owner"]))
            if q.strip():
                query=q.strip()[:100];found=[]
                for row in items:
                    if query.casefold() in (row["title"]+" "+row["subtitle"]).casefold():
                        found.append(row);continue
                    if row["state"]!="active":continue
                    w,a,_=resolve(c,uid,row["kind"],row["peer"])
                    match=c.execute("SELECT text,created,(SELECT name FROM chat_files WHERE mid=messages.id) AS filename FROM messages WHERE deleted=0 AND ("+w+") AND (instr(cf(text),cf(?))>0 OR EXISTS(SELECT 1 FROM chat_files WHERE mid=messages.id AND instr(cf(name),cf(?))>0)) ORDER BY id DESC LIMIT 1",(*a,query,query)).fetchone()
                    if match:
                        row.update(last_text=match["text"]+" "+(match["filename"] or ""),last_created=match["created"]);found.append(row)
                items=found
            return sorted(items,key=lambda r:(r["pinned"],r["last_created"]),reverse=True)
    @app.get("/v3/thread/{kind}/{peer}")
    def thread(kind:str,peer:int,before:int=0,q:str="",authorization:str=Header(default="")):
        with tx() as c:
            uid=auth(c,authorization)["id"]
            w,a,g=resolve(c,uid,kind,peer)
            rows=c.execute("SELECT * FROM messages WHERE deleted=0 AND ("+w+") AND (?=0 OR id<?) AND (?='' OR instr(cf(text),cf(?))>0 OR EXISTS(SELECT 1 FROM chat_files WHERE mid=messages.id AND instr(cf(name),cf(?))>0)) ORDER BY id DESC LIMIT 60",(*a,before,before,q[:100],q[:100],q[:100])).fetchall()
            pin=c.execute("SELECT mid FROM chat_pins WHERE uid=? AND kind=? AND peer=?",(uid,kind,peer)).fetchone()
            typing=False;online=False
            if kind=="direct":
                p=c.execute("SELECT show_online,last_seen FROM users WHERE id=?",(peer,)).fetchone()
                if p and p["show_online"] and not blocked(c,uid,peer):
                    online=p["last_seen"]>now()-30
                    typing=bool(c.execute("SELECT 1 FROM chat_typing WHERE uid=? AND kind='direct' AND peer=? AND until>?",(peer,uid,now())).fetchone())
            if kind=="group":
                typing=bool(c.execute("SELECT 1 FROM chat_typing t JOIN group_members m ON m.uid=t.uid AND m.gid=t.peer AND m.state='active' JOIN users u ON u.id=t.uid AND u.show_online=1 WHERE t.kind='group' AND t.peer=? AND t.uid<>? AND t.until>?",(peer,uid,now())).fetchone())
            return {"messages":[format_msg(c,m,uid,w,a) for m in reversed(rows)],"online":online,"typing":typing,"pinned":pin[0] if pin else None,"can_write":(kind!="channel" or g["owner"]==uid) and (kind!="direct" or bool(direct_allowed(c,uid,peer))),"has_more":len(rows)==60}
    @app.post("/v3/send")
    def send(data:Send,background:BackgroundTasks,authorization:str=Header(default="")):
        blob=None;name=None;mime=None
        if data.content is not None:
            try:blob=base64.b64decode(data.content,validate=True)
            except (ValueError,binascii.Error):fail(400,"Некорректный файл.")
            if not blob or len(blob)>MAX_FILE:fail(413,"Максимум 8 МБ на файл.")
            name=(data.file_name or "file").replace("\\","/").split("/")[-1].strip()
            if not name or name in (".","..") or any(ord(x)<32 for x in name):fail(400,"Некорректное имя файла.")
            mime=data.mime or "application/octet-stream"
            if not re.fullmatch(r"[a-zA-Z0-9.+_-]+/[a-zA-Z0-9.+_-]+",mime):mime="application/octet-stream"
        with tx() as c:
            u=auth(c,authorization);uid=u["id"]
            w,a,_=resolve(c,uid,data.kind,data.peer,True)
            if u["muted_until"]>now():fail(403,"Ограничение отправки.")
            if c.execute("SELECT COUNT(*) FROM messages WHERE sender=? AND created>?",(uid,now()-60)).fetchone()[0]>=30:fail(429,"Слишком много сообщений.")
            if data.reply_to:within(c,w,a,data.reply_to)
            text=data.text.strip();sticker=data.sticker;forwarded=None
            if sticker is not None and sticker not in REACTIONS:fail(400,"Стикер недоступен.")
            if data.forward:
                if blob or text or sticker:fail(400,"Пересылка должна быть отдельной.")
                source=accessible(c,uid,data.forward)
                text=source["text"];sticker=source["sticker"];forwarded=source["forwarded"] or c.execute("SELECT name FROM users WHERE id=?",(source["sender"],)).fetchone()[0]
                f=c.execute("SELECT * FROM chat_files WHERE mid=?",(source["id"],)).fetchone()
                if f:blob=f["content"];name=f["name"];mime=f["mime"]
            if not text and not sticker and blob is None:fail(400,"Пустое сообщение.")
            if blob and c.execute("SELECT COALESCE(SUM(length(f.content)),0) FROM chat_files f JOIN messages m ON m.id=f.mid WHERE m.sender=?",(uid,)).fetchone()[0]+len(blob)>64*1024*1024:fail(413,"Лимит хранения файлов 64 МБ на аккаунт.")
            gid=data.peer if data.kind in ("group","channel") else None
            recipient=data.peer if data.kind=="direct" else uid
            mid=c.execute("INSERT INTO messages(sender,recipient,text,created,group_id,reply_to,forwarded,sticker) VALUES(?,?,?,?,?,?,?,?)",(uid,recipient,text,now(),gid,data.reply_to,forwarded,sticker)).lastrowid
            if blob is not None:c.execute("INSERT INTO chat_files VALUES(?,?,?,?)",(mid,name,mime,blob))
            c.execute("DELETE FROM chat_typing WHERE uid=? AND kind=? AND peer=?",(uid,data.kind,data.peer))
            targets=[recipient] if gid is None and recipient!=uid else ([r[0] for r in c.execute("SELECT uid FROM group_members WHERE gid=? AND uid<>? AND state='active'",(gid,uid))] if gid else [])
            targets=[p for p in targets if not blocked(c,uid,p)]
        if targets:background.add_task(push,targets,"Класс+","Новое сообщение")
        return {"id":mid}
    @app.get("/v3/file/{mid}")
    def file(mid:int,authorization:str=Header(default="")):
        with tx() as c:
            uid=auth(c,authorization)["id"];accessible(c,uid,mid)
            f=c.execute("SELECT * FROM chat_files WHERE mid=?",(mid,)).fetchone()
            if not f:fail(404,"Файл не найден.")
            return {"name":f["name"],"mime":f["mime"],"content":base64.b64encode(f["content"]).decode()}
    @app.post("/v3/action")
    def change(data:Change,authorization:str=Header(default="")):
        with tx() as c:
            uid=auth(c,authorization)["id"];w,a,g=resolve(c,uid,data.kind,data.peer)
            m=within(c,w,a,data.mid)
            if data.action=="edit":
                if m["sender"]!=uid:fail(403,"Редактировать может автор.")
                value=data.value.strip()
                if not value:fail(400,"Пустой текст.")
                c.execute("UPDATE messages SET text=?,edited=? WHERE id=?",(value,now(),m["id"]))
            elif data.action=="delete":
                if m["sender"]!=uid and (not g or g["owner"]!=uid):fail(403,"Удалять может автор или владелец.")
                c.execute("UPDATE messages SET deleted=1 WHERE id=?",(m["id"],))
                c.execute("DELETE FROM chat_files WHERE mid=?",(m["id"],))
                c.execute("DELETE FROM chat_pins WHERE mid=?",(m["id"],))
            elif data.action=="reaction":
                if data.value not in REACTIONS:fail(400,"Неизвестная реакция.")
                old=c.execute("SELECT emoji FROM chat_reactions WHERE mid=? AND uid=?",(m["id"],uid)).fetchone()
                if old and old[0]==data.value:c.execute("DELETE FROM chat_reactions WHERE mid=? AND uid=?",(m["id"],uid))
                else:c.execute("INSERT OR REPLACE INTO chat_reactions VALUES(?,?,?)",(m["id"],uid,data.value))
            elif data.action=="pin":c.execute("INSERT OR REPLACE INTO chat_pins VALUES(?,?,?,?)",(uid,data.kind,data.peer,m["id"]))
            elif data.action=="unpin":c.execute("DELETE FROM chat_pins WHERE uid=? AND kind=? AND peer=?",(uid,data.kind,data.peer))
            else:fail(400,"Неизвестное действие.")
            return {"ok":True}
    @app.post("/v3/preferences")
    def pref(data:Pref,authorization:str=Header(default="")):
        with tx() as c:
            uid=auth(c,authorization)["id"];resolve(c,uid,data.kind,data.peer)
            c.execute("INSERT OR REPLACE INTO chat_preferences VALUES(?,?,?,?,?,?)",(uid,data.kind,data.peer,int(data.pinned),int(data.archived),data.folder.strip()))
            return {"ok":True}
    @app.post("/v3/typing")
    def typing(data:Target,authorization:str=Header(default="")):
        with tx() as c:
            uid=auth(c,authorization)["id"];resolve(c,uid,data.kind,data.peer,True)
            c.execute("DELETE FROM chat_typing WHERE until<=?",(now(),))
            c.execute("INSERT OR REPLACE INTO chat_typing VALUES(?,?,?,?)",(uid,data.kind,data.peer,now()+8));return {"ok":True}
    @app.get("/v3/channels")
    def channels(q:str="",authorization:str=Header(default="")):
        with tx() as c:
            uid=auth(c,authorization)["id"]
            return [dict(r) for r in c.execute("SELECT g.id,g.title,g.owner,EXISTS(SELECT 1 FROM group_members m WHERE m.gid=g.id AND m.uid=? AND m.state='active') AS joined FROM chat_groups g WHERE kind='channel' AND (instr(cf(title),cf(?))>0 OR ?='') ORDER BY g.id DESC LIMIT 100",(uid,q[:64],q[:64]))]
    @app.post("/v3/channels")
    def create(data:Channel,authorization:str=Header(default="")):
        with tx() as c:
            u=auth(c,authorization);uid=u["id"]
            if u["muted_until"]>now():fail(403,"Ограничение.")
            if not data.title.strip():fail(400,"Введите название.")
            if c.execute("SELECT COUNT(*) FROM chat_groups WHERE owner=? AND created>?",(uid,now()-86400)).fetchone()[0]>=10:fail(429,"Лимит создания.")
            gid=c.execute("INSERT INTO chat_groups(title,owner,created,kind) VALUES(?,?,?,'channel')",(data.title.strip(),uid,now())).lastrowid
            c.execute("INSERT INTO group_members VALUES(?,?,'active')",(gid,uid))
            return title_row(c,uid,"channel",gid,data.title.strip(),"Канал",owner=uid)
    @app.post("/v3/channels/{gid}/join")
    def join(gid:int,authorization:str=Header(default="")):
        with tx() as c:
            uid=auth(c,authorization)["id"];g=c.execute("SELECT * FROM chat_groups WHERE id=? AND kind='channel'",(gid,)).fetchone()
            if not g:fail(404,"Канал не найден.")
            c.execute("INSERT OR REPLACE INTO group_members VALUES(?,?,'active')",(gid,uid))
            return {"ok":True}
    @app.post("/v3/channels/{gid}/leave")
    def leave(gid:int,authorization:str=Header(default="")):
        with tx() as c:
            uid=auth(c,authorization)["id"];_,_,g=resolve(c,uid,"channel",gid)
            if g["owner"]==uid:fail(409,"Владелец не может покинуть свой канал.")
            c.execute("DELETE FROM group_members WHERE gid=? AND uid=?",(gid,uid));return {"ok":True}
    @app.get("/v3/privacy")
    def privacy(authorization:str=Header(default="")):
        with tx() as c:
            u=auth(c,authorization)
            return {"show_online":bool(u["show_online"]),"allow_dm":bool(u["allow_dm"]),"has_email":bool(u["email"]),"blocked":[public(r) for r in c.execute("SELECT u.* FROM users u JOIN chat_blocks b ON b.blocked=u.id WHERE b.uid=?",(u["id"],))]}
    @app.post("/v3/privacy")
    def update(data:Privacy,authorization:str=Header(default="")):
        with tx() as c:
            uid=auth(c,authorization)["id"];c.execute("UPDATE users SET show_online=?,allow_dm=? WHERE id=?",(int(data.show_online),int(data.allow_dm),uid));return {"ok":True}
    @app.post("/v3/block")
    def block(data:Block,authorization:str=Header(default="")):
        with tx() as c:
            uid=auth(c,authorization)["id"]
            if uid==data.peer or not c.execute("SELECT 1 FROM users WHERE id=?",(data.peer,)).fetchone():fail(404,"Пользователь не найден.")
            if data.blocked:c.execute("INSERT OR IGNORE INTO chat_blocks VALUES(?,?)",(uid,data.peer))
            else:c.execute("DELETE FROM chat_blocks WHERE uid=? AND blocked=?",(uid,data.peer))
            return {"ok":True}
