from __future__ import annotations

from datetime import datetime, timedelta, timezone

from fastapi import HTTPException, Request, Response
from google.auth.transport import requests as google_requests
from google.oauth2 import id_token
from jose import JWTError, jwt

from config import settings

### Google credential verification
def verify_google_token(credential: str) -> dict:
    """Verify a Google OAuth credential JWT and return the decoded payload."""
    try:
        payload = id_token.verify_oauth2_token(
            credential,
            google_requests.Request(),
            settings.GOOGLE_CLIENT_ID,
        )
        return {
            "email": payload["email"],
            "name": payload.get("name", ""),
            "picture": payload.get("picture", ""),
            "sub": payload["sub"],
        }
    except ValueError as exc:
        raise HTTPException(status_code=401, detail=f"Invalid Google token: {exc}")


### Session JWT cookie helpers
_ALGORITHM = "HS256"
_COOKIE_NAME = "session"


def create_session_cookie(response: Response, user: dict) -> None:
    """Sign a session JWT and set it as an HTTP-only cookie on *response*."""
    expire = datetime.now(timezone.utc) + timedelta(hours=settings.JWT_EXPIRE_HOURS)
    token = jwt.encode(
        {
            "email": user["email"],
            "name": user["name"],
            "picture": user["picture"],
            "exp": expire,
        },
        settings.JWT_SECRET,
        algorithm=_ALGORITHM,
    )
    response.set_cookie(
        key=_COOKIE_NAME,
        value=token,
        httponly=True,
        samesite="lax",
        secure=settings.ENV == "production",
        max_age=settings.JWT_EXPIRE_HOURS * 3600,
    )


def verify_session_cookie(request: Request) -> dict:
    """Verify the session JWT cookie and return the payload, or raise 401."""
    token = request.cookies.get(_COOKIE_NAME)
    if not token:
        raise HTTPException(status_code=401, detail="Not authenticated")
    try:
        payload = jwt.decode(token, settings.JWT_SECRET, algorithms=[_ALGORITHM])
        return {
            "email": payload["email"],
            "name": payload["name"],
            "picture": payload["picture"],
        }
    except JWTError as exc:
        raise HTTPException(status_code=401, detail=f"Invalid session: {exc}")


def clear_session_cookie(response: Response) -> None:
    """Delete the session cookie."""
    response.delete_cookie(key=_COOKIE_NAME)
