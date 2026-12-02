from fastapi import APIRouter, Depends, HTTPException, Response
from pydantic import BaseModel

from auth_utils import (
    clear_session_cookie,
    create_session_cookie,
    verify_google_token,
    verify_session_cookie,
)
from config import settings

router = APIRouter()


class GoogleCredential(BaseModel):
    credential: str


@router.post("/auth/google")
def auth_google(body: GoogleCredential, response: Response):
    """
    Authenticate user with Google credential and create session cookie.
    
    Args:
        body: Google credential payload
        response: FastAPI response object to set cookie
        
    Returns:
        User information (email, name, picture)
        
    Raises:
        HTTPException: If authentication fails or domain not allowed
    """
    user = verify_google_token(body.credential)

    # Restrict to allowed email domain if configured
    # TODO: I figured we don't have a google workspace account from UWO, so this doesn't work as imagined, need to figure out a better way to restrict access
    if settings.ALLOWED_EMAIL_DOMAIN:
        domain = user["email"].rsplit("@", 1)[-1].lower()
        if domain != settings.ALLOWED_EMAIL_DOMAIN.lower():
            raise HTTPException(
                status_code=403,
                detail=f"Only @{settings.ALLOWED_EMAIL_DOMAIN} accounts are allowed",
            )

    create_session_cookie(response, user)
    return {"email": user["email"], "name": user["name"], "picture": user["picture"]}


@router.post("/auth/logout")
def auth_logout(response: Response):
    clear_session_cookie(response)
    return {"success": True, "detail": "Logged out"}


@router.get("/api/me")
def me(user: dict = Depends(verify_session_cookie)):
    is_admin = user["email"].lower() in settings.admin_emails_set
    return {
        "email": user["email"],
        "name": user["name"],
        "picture": user["picture"],
        "is_admin": is_admin,
    }
