"""Private group threads, avatars, and an efficient consolidated inbox."""
import base64,binascii,io
from fastapi import Header
from pydantic import BaseModel,Field
from PIL import Image,ImageOps,UnidentifiedImageError
from chat_v3 import blocked

def init_messenger(c):
    c.execute("CREATE TABLE IF NOT EXISTS chat_groups (id INTEGER PRIMARY KEY, title TEXT NOT NULL, owner INTEGER NOT NULL REFERENCES users(id), created INTEGER NOT NULL)")
    c.execute("CREATE TABLE IF NOT EXISTS group_members (gid INTEGER NOT NULL REFERENCES chat_groups(id), uid INTEGER NOT NULL REFERENCES users(id), state TEXT NOT NULL DEFAULT 'pending', PRIMARY KEY(gid,uid))")
    cols={r["name"] for r in c.execute("PRAGMA table_info(messages)")}
    if "group_id" not in cols:c.execute("ALTER TABLE messages ADD COLUMN group_id INTEGER REFERENCES chat_groups(id)")
    cols={r["name"] for r in c.execute("PRAGMA table_info(users)")}
    if "avatar" not in cols:c.execute("ALTER TABLE users ADD COLUMN avatar TEXT NOT NULL DEFAULT ''")
    c.execute("CREATE INDEX IF NOT EXISTS messages_group ON messages(group_id,id)")
    c.execute("CREATE INDEX IF NOT EXISTS members_user ON group_members(uid,state)")
    c.execute("CREATE INDEX IF NOT EXISTS groups_owner ON chat_groups(owner,created)")

class NewGroup(BaseModel):
    title:str=Field(min_length=1,max_length=64)
    members:list[int]=Field(min_length=1,max_length=19)
class GroupInvite(BaseModel):
    members:list[int]=Field(min_length=1,max_length=19)
class Respond(BaseModel):
    accept:bool
class TextMessage(BaseModel):
    text:str=Field(min_length=1,max_length=1500)
class AvatarUpdate(BaseModel):
    image:str=Field(default="",max_length=180000)

def canonical_avatar(value,fail):
    if not value:return ""
    try:
        raw=base64.b64decode(value,validate=True)
        if len(raw)>130000:raise ValueError("too large")
        with Image.open(io.BytesIO(raw)) as im:
            if im.format not in ("JPEG","PNG","WEBP") or im.width<1 or im.height<1 or im.width*im.height>4_000_000:raise ValueError("bad image")
            im=ImageOps.exif_transpose(im).convert("RGB")
            im=ImageOps.fit(im,(192,192),method=Image.Resampling.LANCZOS)
            dest=io.BytesIO();im.save(dest,format="JPEG",quality=82,optimize=True)
            return base64.b64encode(dest.getvalue()).decode("ascii")
    except (ValueError,TypeError,binascii.Error,OSError,UnidentifiedImageError,Image.DecompressionBombError):
        fail(400,"Не удалось обработать фото. Выберите другое изображение.")

def register_messenger(app,tx,user,public,fail,now):
    def group(c,gid,uid,active=False):
        row=c.execute("""SELECT g.id,g.title,g.owner,g.created,m.state,u.name AS owner_name,
            (SELECT COUNT(*) FROM group_members WHERE gid=g.id AND state='active') AS member_count
            FROM chat_groups g JOIN group_members m ON m.gid=g.id JOIN users u ON u.id=g.owner
            WHERE g.kind='group' AND g.id=? AND m.uid=? AND m.state IN ('active','pending')""",(gid,uid)).fetchone()
        if not row or (active and row["state"]!="active"):fail(404,"Группа недоступна.")
        result=dict(row)
        last=c.execute("SELECT text,created FROM messages WHERE deleted=0 AND group_id=? ORDER BY id DESC LIMIT 1",(gid,)).fetchone() if row["state"]=="active" else None
        result.update(last_text=last["text"] if last else "",last_created=last["created"] if last else row["created"])
        return result

    def add_members(c,gid,uid,ids):
        ids=set(ids)-{uid}
        if not ids:fail(400,"Выберите хотя бы одного участника.")
        for member in ids:
            if not c.execute("SELECT 1 FROM users WHERE id=?",(member,)).fetchone() or blocked(c,uid,member):fail(404,"Пользователь недоступен.")
        existing={r["uid"]:r["state"] for r in c.execute("SELECT uid,state FROM group_members WHERE gid=?",(gid,))}
        # A declined or departed user is not re-invited into the same group.
        pending=set(k for k,v in existing.items() if v in ("pending","active"))
        new={i for i in ids if i not in existing}
        if len(pending|new)>20:fail(400,"В группе может быть до 20 участников.")
        if not new:fail(409,"Эти участники уже получили приглашение или покинули группу.")
        for member in new:
            if c.execute("SELECT COUNT(*) FROM group_members WHERE uid=? AND state IN ('active','pending')",(member,)).fetchone()[0]>=100:fail(429,"У одного из участников достигнут лимит групп.")
        c.executemany("INSERT INTO group_members(gid,uid,state) VALUES(?,?,'pending')",[(gid,i) for i in new])

    @app.get("/dialogs")
    def dialogs(authorization:str=Header(default="")):
        with tx() as c:
            uid=user(c,authorization)["id"]
            rows=c.execute("""SELECT MAX(id) AS mid FROM messages WHERE deleted=0 AND group_id IS NULL AND (sender=? OR recipient=?)
            GROUP BY CASE WHEN sender=? THEN recipient ELSE sender END ORDER BY mid DESC LIMIT 100""",(uid,uid,uid)).fetchall()
            result=[]
            for row in rows:
                m=c.execute("SELECT * FROM messages WHERE id=?",(row["mid"],)).fetchone()
                peer=m["recipient"] if m["sender"]==uid else m["sender"]
                p=c.execute("SELECT * FROM users WHERE id=?",(peer,)).fetchone()
                if p:result.append({"person":public(p),"message":dict(m)})
            return result

    @app.post("/profile/avatar")
    def avatar(data:AvatarUpdate,authorization:str=Header(default="")):
        with tx() as c: uid=user(c,authorization)["id"]
        image=canonical_avatar(data.image,fail)
        with tx() as c:
            u=user(c,authorization)
            if u["id"]!=uid:fail(401,"Сессия изменена.")
            c.execute("UPDATE users SET avatar=? WHERE id=?",(image,uid))
            return public(c.execute("SELECT * FROM users WHERE id=?",(uid,)).fetchone())

    @app.get("/groups")
    def groups(authorization:str=Header(default="")):
        with tx() as c:
            uid=user(c,authorization)["id"]
            gids=c.execute("SELECT m.gid FROM group_members m JOIN chat_groups g ON g.id=m.gid WHERE g.kind='group' AND m.uid=? AND m.state IN ('active','pending') LIMIT 100",(uid,)).fetchall()
            return sorted([group(c,r["gid"],uid) for r in gids],key=lambda g:(g["last_created"],g["id"]),reverse=True)

    @app.post("/groups")
    def create(data:NewGroup,authorization:str=Header(default="")):
        with tx() as c:
            u=user(c,authorization);uid=u["id"]
            if u["muted_until"]>now():fail(403,"Нельзя создавать группу при ограничении.")
            title=data.title.strip()
            if not title:fail(400,"Введите название.")
            if c.execute("SELECT COUNT(*) FROM chat_groups WHERE owner=? AND created>?",(uid,now()-86400)).fetchone()[0]>=10:fail(429,"Слишком много новых групп.")
            if c.execute("SELECT COUNT(*) FROM group_members WHERE uid=? AND state IN ('active','pending')",(uid,)).fetchone()[0]>=100:fail(429,"Достигнут лимит групп.")
            gid=c.execute("INSERT INTO chat_groups(title,owner,created) VALUES(?,?,?)",(title,uid,now())).lastrowid
            c.execute("INSERT INTO group_members VALUES(?,?,'active')",(gid,uid))
            add_members(c,gid,uid,data.members)
            return group(c,gid,uid)

    @app.get("/groups/{gid}")
    def detail(gid:int,authorization:str=Header(default="")):
        with tx() as c:return group(c,gid,user(c,authorization)["id"])

    @app.post("/groups/{gid}/respond")
    def respond(gid:int,data:Respond,authorization:str=Header(default="")):
        with tx() as c:
            uid=user(c,authorization)["id"];g=group(c,gid,uid)
            if g["state"]!="pending":fail(409,"Приглашение уже обработано.")
            c.execute("UPDATE group_members SET state=? WHERE gid=? AND uid=?",("active" if data.accept else "declined",gid,uid))
            return {"ok":True}

    @app.post("/groups/{gid}/invite")
    def invite(gid:int,data:GroupInvite,authorization:str=Header(default="")):
        with tx() as c:
            u=user(c,authorization);uid=u["id"];g=group(c,gid,uid,True)
            if g["owner"]!=uid or u["muted_until"]>now():fail(403,"Приглашать может владелец группы.")
            add_members(c,gid,uid,data.members)
            return group(c,gid,uid)

    @app.get("/groups/{gid}/members")
    def members(gid:int,authorization:str=Header(default="")):
        with tx() as c:
            uid=user(c,authorization)["id"];group(c,gid,uid,True)
            return [public(r) for r in c.execute("SELECT u.* FROM users u JOIN group_members m ON m.uid=u.id WHERE m.gid=? AND m.state='active' ORDER BY u.name",(gid,))]

    @app.post("/groups/{gid}/leave")
    def leave(gid:int,authorization:str=Header(default="")):
        with tx() as c:
            uid=user(c,authorization)["id"];g=group(c,gid,uid,True)
            c.execute("UPDATE group_members SET state='left' WHERE gid=? AND uid=?",(gid,uid))
            if g["owner"]==uid:
                row=c.execute("SELECT uid FROM group_members WHERE gid=? AND state='active' ORDER BY uid LIMIT 1",(gid,)).fetchone()
                if row:c.execute("UPDATE chat_groups SET owner=? WHERE id=?",(row["uid"],gid))
                else:c.execute("UPDATE group_members SET state='declined' WHERE gid=? AND state='pending'",(gid,))
            return {"ok":True}

    @app.get("/groups/{gid}/messages")
    def messages(gid:int,authorization:str=Header(default="")):
        with tx() as c:
            uid=user(c,authorization)["id"];group(c,gid,uid,True)
            return [dict(r) for r in reversed(c.execute("SELECT m.id,m.sender,m.text,m.created,u.name AS sender_name FROM messages m JOIN users u ON u.id=m.sender WHERE m.deleted=0 AND m.group_id=? ORDER BY m.id DESC LIMIT 100",(gid,)).fetchall())]

    @app.post("/groups/{gid}/messages")
    def send(gid:int,data:TextMessage,authorization:str=Header(default="")):
        with tx() as c:
            u=user(c,authorization);uid=u["id"];group(c,gid,uid,True)
            if u["muted_until"]>now():fail(403,"Отправка сообщений временно ограничена.")
            text=data.text.strip()
            if not text:fail(400,"Пустое сообщение.")
            if c.execute("SELECT COUNT(*) FROM messages WHERE sender=? AND created>?",(uid,now()-60)).fetchone()[0]>=30:fail(429,"Слишком много сообщений.")
            mid=c.execute("INSERT INTO messages(sender,recipient,text,created,group_id) VALUES(?,?,?,?,?)",(uid,uid,text,now(),gid)).lastrowid
            return {"id":mid}
