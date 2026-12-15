"""One-use email challenges. Password hashes and existing user IDs are preserved."""
import os,re,secrets,hashlib,hmac,json,urllib.request,smtplib,ssl,logging
from email.message import EmailMessage
from fastapi import Header,Request
from pydantic import BaseModel,Field

def init_email(c):
    c.execute("CREATE TABLE IF NOT EXISTS email_codes(email TEXT NOT NULL,purpose TEXT NOT NULL,uid INTEGER NOT NULL DEFAULT 0,digest TEXT NOT NULL,nonce TEXT NOT NULL,expires INTEGER NOT NULL,attempts INTEGER NOT NULL DEFAULT 0,sent INTEGER NOT NULL,PRIMARY KEY(email,purpose,uid))")

def normalize(email):
    email=email.strip().lower()
    if len(email)>254 or not re.fullmatch(r"[a-z0-9.!#$%&'*+/=?^_`{|}~-]+@[a-z0-9.-]+\.[a-z]{2,63}",email):return None
    return email
def mail_provider():
    """Choose one configured backend; an explicit choice never silently falls back."""
    relay_url=os.getenv("GOOGLE_MAIL_URL","").strip()
    relay=bool(re.fullmatch(r"https://script\.google\.com/macros/s/[A-Za-z0-9_-]+/exec",relay_url)
               and len(os.getenv("GOOGLE_MAIL_TOKEN",""))>=32)
    resend=bool(os.getenv("RESEND_API_KEY") and os.getenv("MAIL_FROM"))
    smtp=bool(os.getenv("SMTP_HOST") and os.getenv("SMTP_USER") and os.getenv("SMTP_PASSWORD")
              and os.getenv("SMTP_PORT","587") in ("465","587"))
    choices={"google_script":relay,"resend":resend,"smtp":smtp}
    selected=os.getenv("MAIL_PROVIDER","").strip().lower()
    if selected:return selected if choices.get(selected) else None
    return next((name for name,ready in choices.items() if ready),None)

def configured():
    return bool(mail_provider() and len(os.getenv("EMAIL_CODE_SECRET",""))>=32)

def digest(email,purpose,uid,nonce,code):
    return hmac.new(os.environ["EMAIL_CODE_SECRET"].encode(),f"{email}:{purpose}:{uid}:{nonce}:{code}".encode(),hashlib.sha256).hexdigest()

def deliver(email,code):
    provider=mail_provider()
    subject="Класс+ — код подтверждения"
    body=f"Ваш код: {code}. Действителен 10 минут. Никому его не сообщайте."
    if provider=="google_script":
        payload=json.dumps({"token":os.environ["GOOGLE_MAIL_TOKEN"],"email":email,"code":code}).encode()
        req=urllib.request.Request(os.environ["GOOGLE_MAIL_URL"].strip(),data=payload,headers={"Content-Type":"application/json","User-Agent":"ClassPlus/3.2"})
        with urllib.request.urlopen(req,timeout=20) as res:
            result=json.loads(res.read(8192))
        if not isinstance(result,dict) or result.get("ok") is not True:
            raise RuntimeError("Google mail relay rejected request")
    elif provider=="resend":
        payload=json.dumps({"from":os.environ["MAIL_FROM"],"to":[email],"subject":subject,"text":body}).encode()
        req=urllib.request.Request("https://api.resend.com/emails",data=payload,headers={"Authorization":"Bearer "+os.environ["RESEND_API_KEY"],"Content-Type":"application/json","User-Agent":"ClassPlus/3.2"})
        with urllib.request.urlopen(req,timeout=12) as res:res.read(8192)
    elif provider=="smtp":
        port=int(os.getenv("SMTP_PORT","587"))
        msg=EmailMessage()
        msg["From"]=os.environ["SMTP_USER"]
        msg["To"]=email
        msg["Subject"]=subject
        msg.set_content(body)
        context=ssl.create_default_context()
        connect=smtplib.SMTP_SSL if port==465 else smtplib.SMTP
        options={"context":context} if port==465 else {}
        with connect(os.environ["SMTP_HOST"],port,timeout=12,**options) as smtp:
            if port==587:
                smtp.ehlo()
                smtp.starttls(context=context)
                smtp.ehlo()
            smtp.login(os.environ["SMTP_USER"],os.environ["SMTP_PASSWORD"])
            smtp.send_message(msg)
    else:
        raise RuntimeError("No email provider configured")

class CodeRequest(BaseModel):
    email:str=Field(max_length=254)
    purpose:str
class Verify(BaseModel):
    email:str=Field(max_length=254)
    purpose:str
    code:str=Field(min_length=6,max_length=6)
    login:str=Field(default="",max_length=24)
    name:str=Field(default="",max_length=32)
    password:str=Field(default="",max_length=128)

def register_email(app,tx,user,fail,now,rate_limit,valid_login,make_account,issue,hash_password):
    def context(c,data,authorization):
        email=normalize(data.email)
        if not email or data.purpose not in ("register","reset","bind"):fail(400,"Некорректная почта или действие.")
        uid=user(c,authorization)["id"] if data.purpose=="bind" else 0
        return email,uid
    @app.post("/v3/email/code")
    def code(data:CodeRequest,request:Request,authorization:str=Header(default="")):
        rate_limit(request,"email-code",8,600)
        if not configured():fail(503,"Почтовый сервис ещё не настроен.")
        code=f"{secrets.randbelow(1000000):06d}";nonce=secrets.token_hex(16)
        with tx() as c:
            email,uid=context(c,data,authorization)
            existing=c.execute("SELECT id FROM users WHERE email=?",(email,)).fetchone()
            # Same response for an unknown reset address. Do not send a code.
            if data.purpose=="reset" and not existing:return {"ok":True}
            if data.purpose=="register" and existing:return {"ok":True}
            if data.purpose=="bind" and existing and existing[0]!=uid:fail(409,"Эта почта недоступна.")
            if data.purpose=="bind" and c.execute("SELECT email FROM users WHERE id=?",(uid,)).fetchone()[0]:fail(409,"Почта уже привязана. Для смены обратитесь к владельцу.")
            old=c.execute("SELECT sent FROM email_codes WHERE email=? AND purpose=? AND uid=?",(email,data.purpose,uid)).fetchone()
            if old and old[0]>now()-60:fail(429,"Повторите через минуту.")
            c.execute("DELETE FROM email_codes WHERE expires<?",(now()-86400,))
            c.execute("INSERT OR REPLACE INTO email_codes VALUES(?,?,?,?,?,?,0,?)",(email,data.purpose,uid,digest(email,data.purpose,uid,nonce,code),nonce,now()+600,now()))
        try:deliver(email,code)
        except Exception as exc:
            logging.getLogger(__name__).warning("Email delivery failed (%s): %s",mail_provider(),type(exc).__name__)
            with tx() as c:c.execute("DELETE FROM email_codes WHERE email=? AND purpose=? AND uid=? AND nonce=?",(email,data.purpose,uid,nonce))
            fail(503,"Письмо не отправлено. Повторите позже.")
        return {"ok":True}
    @app.post("/v3/email/verify")
    def verify(data:Verify,request:Request,authorization:str=Header(default="")):
        rate_limit(request,"email-verify",25,600)
        if not configured():fail(503,"Почтовый сервис ещё не настроен.")
        outcome=None
        with tx() as c:
            email,uid=context(c,data,authorization)
            row=c.execute("SELECT * FROM email_codes WHERE email=? AND purpose=? AND uid=?",(email,data.purpose,uid)).fetchone()
            if row and row["expires"]>now() and row["attempts"]<5:
                if not hmac.compare_digest(row["digest"],digest(email,data.purpose,uid,row["nonce"],data.code)):
                    c.execute("UPDATE email_codes SET attempts=attempts+1 WHERE email=? AND purpose=? AND uid=?",(email,data.purpose,uid))
                else:
                    existing=c.execute("SELECT * FROM users WHERE email=?",(email,)).fetchone()
                    if data.purpose=="register":
                        login=data.login.lower().strip().removeprefix("@")
                        if not valid_login(login) or len(data.name.strip())<2 or len(data.password)<8:fail(400,"Проверьте логин, имя и пароль (8 символов).")
                        if existing or c.execute("SELECT 1 FROM users WHERE login=?",(login,)).fetchone():fail(409,"Логин или почта заняты.")
                        new=make_account(c,login,data.name.strip(),data.password);c.execute("UPDATE users SET email=? WHERE id=?",(email,new));outcome=issue(c,c.execute("SELECT * FROM users WHERE id=?",(new,)).fetchone())
                    elif data.purpose=="reset":
                        if not existing:fail(400,"Код недействителен.")
                        if len(data.password)<8:fail(400,"Пароль должен содержать минимум 8 символов.")
                        salt=secrets.token_hex(24)
                        c.execute("UPDATE users SET salt=?,digest=? WHERE id=?",(salt,hash_password(data.password,salt),existing["id"]))
                        c.execute("DELETE FROM push_devices WHERE uid=?",(existing["id"],));c.execute("DELETE FROM sessions WHERE uid=?",(existing["id"],));outcome={"ok":True}
                    else:
                        if existing or c.execute("SELECT email FROM users WHERE id=?",(uid,)).fetchone()[0]:fail(409,"Почта недоступна.")
                        c.execute("UPDATE users SET email=? WHERE id=?",(email,uid));outcome={"ok":True}
                    c.execute("DELETE FROM email_codes WHERE email=? AND purpose=? AND uid=?",(email,data.purpose,uid))
        if outcome is None:fail(400,"Неверный или истёкший код.")
        return outcome
