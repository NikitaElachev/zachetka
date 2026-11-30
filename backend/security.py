import hashlib
import secrets

from argon2 import PasswordHasher
from argon2.exceptions import VerifyMismatchError
from fastapi import APIRouter, Depends, HTTPException
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer
from pydantic import BaseModel, Field, SecretStr

from db import connect, event, mark_actor

router = APIRouter(prefix="/api")
passwords = PasswordHasher()
bearer = HTTPBearer(auto_error=False)


class Login(BaseModel):
    login: str = Field(min_length=1, max_length=100)
    password: SecretStr


def digest(token):
    return hashlib.sha256(token.encode()).hexdigest()


def current_user(credentials: HTTPAuthorizationCredentials = Depends(bearer)):
    if credentials:
        with connect() as conn:
            user = conn.execute(
                "SELECT * FROM book.session_user(%s)",
                [digest(credentials.credentials)],
            ).fetchone()
            if user:
                return user
    raise HTTPException(401, "Войдите в систему")


def require_dean(user=Depends(current_user)):
    if user["role"] != "dean":
        raise HTTPException(403, "Требуются права сотрудника деканата")
    return user


def require_editor(user=Depends(current_user)):
    if user["role"] not in ("teacher", "dean"):
        raise HTTPException(403, "Нет прав на изменение оценки")
    return user


def require_admin(user=Depends(current_user)):
    if user["role"] != "admin":
        raise HTTPException(403, "Требуются права администратора")
    return user


@router.post("/login")
def login(data: Login):
    with connect() as conn:
        username = data.login.strip()
        mark_actor(conn, username)
        account = conn.execute(
            """
            SELECT *, locked_until > now() AS locked FROM book.account_for_login(%s)
        """,
            [username],
        ).fetchone()
        if account and account["active"] and not account["locked"]:
            try:
                passwords.verify(
                    account["password_hash"], data.password.get_secret_value()
                )
            except VerifyMismatchError:
                conn.execute("SELECT book.failed_login(%s)", [account["id"]])
            else:
                token = secrets.token_urlsafe(32)
                conn.execute(
                    "SELECT book.start_session(%s,%s)", (account["id"], digest(token))
                )
                event(conn, username, "Вход", "account")
                return {"token": token, "role": account["role"], "login": username}
        event(conn, username, "Отказ во входе", "account")
    raise HTTPException(
        401, "Вход отклонён. Проверьте данные или повторите попытку позже"
    )


@router.post("/logout")
def logout(
    credentials: HTTPAuthorizationCredentials = Depends(bearer),
    user=Depends(current_user),
):
    with connect() as conn:
        conn.execute("SELECT book.end_session(%s)", [digest(credentials.credentials)])
        event(conn, user["login"], "Выход", "account")
    return {"ok": True}


@router.get("/me")
def me(user=Depends(current_user)):
    return user
