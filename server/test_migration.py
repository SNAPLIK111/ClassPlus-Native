"""A populated legacy database upgrades without replacing its data."""
import os,tempfile,sqlite3
os.environ["CLASSPLUS_DB"]=tempfile.mkdtemp()+"/legacy.sqlite3"
os.environ.pop("OWNER_LOGIN",None);os.environ.pop("OWNER_PASSWORD",None)
os.environ.pop("MODERATOR_LOGIN",None);os.environ.pop("MODERATOR_PASSWORD",None)
os.environ["ALLOW_LEGACY_REGISTER"]="1"
from app import init,tx
with sqlite3.connect(os.environ["CLASSPLUS_DB"]) as c:
    c.executescript("""
    CREATE TABLE users(id INTEGER PRIMARY KEY, login TEXT UNIQUE NOT NULL, name TEXT NOT NULL, salt TEXT NOT NULL, digest TEXT NOT NULL, role TEXT NOT NULL DEFAULT 'user', muted_until INTEGER NOT NULL DEFAULT 0);
    CREATE TABLE messages(id INTEGER PRIMARY KEY, sender INTEGER NOT NULL REFERENCES users(id), recipient INTEGER NOT NULL REFERENCES users(id), text TEXT NOT NULL, created INTEGER NOT NULL);
    INSERT INTO users VALUES(1,'owner','Owner','s','h','owner',0);
    INSERT INTO users VALUES(2,'friend','Friend','s','h','user',0);
    INSERT INTO messages VALUES(1,1,2,'old private message',123);
    """)
init()
init()
with tx() as c:
    a=c.execute("SELECT * FROM users WHERE id=1").fetchone()
    assert a["role"]=="owner" and a["avatar"]=="" and a["login"]=="owner"
    m=c.execute("SELECT * FROM messages WHERE id=1").fetchone()
    assert m["text"]=="old private message" and m["group_id"] is None
    assert c.execute("PRAGMA integrity_check").fetchone()[0]=="ok"
print("PASS: existing database migration, repeated startup, roles and messages preserved.")
