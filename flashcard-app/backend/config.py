from __future__ import annotations

from pydantic_settings import BaseSettings


class Settings(BaseSettings):
    DATABASE_URL: str
    GOOGLE_CLIENT_ID: str
    JWT_SECRET: str
    JWT_EXPIRE_HOURS: int = 8
    ALLOWED_EMAIL_DOMAIN: str = ""
    ADMIN_EMAILS: str = ""
    ENV: str = "development"

    @property
    def admin_emails_set(self) -> set[str]:
        if not self.ADMIN_EMAILS:
            return set()
        return {e.strip().lower() for e in self.ADMIN_EMAILS.split(",") if e.strip()}

    model_config = {"env_file": "../.env", "extra": "ignore"}


settings = Settings()
