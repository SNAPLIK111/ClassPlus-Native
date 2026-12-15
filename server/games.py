"""Authenticated, server-authoritative tic-tac-toe."""
from fastapi import Header
from pydantic import BaseModel, Field

LINES=((0,1,2),(3,4,5),(6,7,8),(0,3,6),(1,4,7),(2,5,8),(0,4,8),(2,4,6))

def winner(board):
    for a,b,c in LINES:
        if board[a]!="-" and board[a]==board[b]==board[c]: return board[a]
    return "draw" if "-" not in board else ""

def init_games(c):
    c.execute("""CREATE TABLE IF NOT EXISTS games (
        id INTEGER PRIMARY KEY, x INTEGER NOT NULL REFERENCES users(id),
        o INTEGER NOT NULL REFERENCES users(id), board TEXT NOT NULL DEFAULT '---------',
        turn TEXT NOT NULL DEFAULT 'X', status TEXT NOT NULL DEFAULT 'pending',
        result TEXT NOT NULL DEFAULT '', updated INTEGER NOT NULL, CHECK(x<>o))""")
    c.execute("CREATE INDEX IF NOT EXISTS games_x ON games(x,updated)")
    c.execute("CREATE INDEX IF NOT EXISTS games_o ON games(o,updated)")

class Invite(BaseModel):
    peer:int
class Move(BaseModel):
    cell:int=Field(ge=0,le=8)
    board:str=Field(min_length=9,max_length=9)
class Decision(BaseModel):
    accept:bool

def register_games(app,tx,user,fail,now):
    def get_game(c,gid,uid):
        g=c.execute("SELECT g.*,u.name AS x_name,v.name AS o_name FROM games g JOIN users u ON g.x=u.id JOIN users v ON g.o=v.id WHERE g.id=? AND (g.x=? OR g.o=?)",(gid,uid,uid)).fetchone()
        if not g: fail(404,"Игра не найдена.")
        return dict(g)

    @app.get("/games")
    def games(authorization:str=Header(default="")):
        with tx() as c:
            uid=user(c,authorization)["id"]
            rows=c.execute("SELECT id FROM games WHERE x=? OR o=? ORDER BY CASE WHEN status IN ('pending','active') THEN 0 ELSE 1 END, updated DESC,id DESC LIMIT 50",(uid,uid)).fetchall()
            return [get_game(c,r["id"],uid) for r in rows]

    @app.post("/games")
    def invite(data:Invite,authorization:str=Header(default="")):
        with tx() as c:
            u=user(c,authorization);uid=u["id"]
            if u["muted_until"]>now(): fail(403,"Нельзя отправлять приглашения при ограничении.")
            if uid==data.peer or not c.execute("SELECT 1 FROM users WHERE id=?",(data.peer,)).fetchone():fail(400,"Выберите другого игрока.")
            existing=c.execute("SELECT id FROM games WHERE status IN ('pending','active') AND ((x=? AND o=?) OR (x=? AND o=?))",(uid,data.peer,data.peer,uid)).fetchone()
            if existing:return get_game(c,existing["id"],uid)
            if c.execute("SELECT COUNT(*) FROM games WHERE x=? AND status IN ('pending','active')",(uid,)).fetchone()[0]>=10:fail(429,"Закройте лишние игры.")
            if c.execute("SELECT COUNT(*) FROM games WHERE x=? AND updated>?",(uid,now()-60)).fetchone()[0]>=12:fail(429,"Слишком много приглашений.")
            gid=c.execute("INSERT INTO games(x,o,updated) VALUES(?,?,?)",(uid,data.peer,now())).lastrowid
            return get_game(c,gid,uid)

    @app.get("/games/{gid}")
    def detail(gid:int,authorization:str=Header(default="")):
        with tx() as c:return get_game(c,gid,user(c,authorization)["id"])

    @app.post("/games/{gid}/respond")
    def respond(gid:int,data:Decision,authorization:str=Header(default="")):
        with tx() as c:
            uid=user(c,authorization)["id"];g=get_game(c,gid,uid)
            if uid!=g["o"] or g["status"]!="pending":fail(409,"Приглашение уже обработано или адресовано не вам.")
            c.execute("UPDATE games SET status=?,updated=? WHERE id=?",("active" if data.accept else "declined",now(),gid))
            return get_game(c,gid,uid)

    @app.post("/games/{gid}/move")
    def move(gid:int,data:Move,authorization:str=Header(default="")):
        with tx() as c:
            uid=user(c,authorization)["id"];g=get_game(c,gid,uid)
            mark="X" if uid==g["x"] else "O"
            if g["status"]!="active" or g["turn"]!=mark:fail(409,"Сейчас не ваш ход.")
            if g["board"]!=data.board or g["board"][data.cell]!="-":fail(409,"Поле изменилось. Обновите игру.")
            board=g["board"][:data.cell]+mark+g["board"][data.cell+1:]
            result=winner(board)
            c.execute("UPDATE games SET board=?,turn=?,status=?,result=?,updated=? WHERE id=?",(board,"O" if mark=="X" else "X","finished" if result else "active",result,now(),gid))
            return get_game(c,gid,uid)

    @app.post("/games/{gid}/leave")
    def leave(gid:int,authorization:str=Header(default="")):
        with tx() as c:
            uid=user(c,authorization)["id"];g=get_game(c,gid,uid)
            if g["status"] in ("pending","active"):
                status="cancelled" if g["status"]=="pending" else "finished"
                result="" if status=="cancelled" else ("O" if uid==g["x"] else "X")
                c.execute("UPDATE games SET status=?,result=?,updated=? WHERE id=?",(status,result,now(),gid))
            return get_game(c,gid,uid)
