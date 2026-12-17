from __future__ import annotations

import os
from dataclasses import dataclass


def _require_env(name: str, *, min_len: int = 1) -> str:
    val = os.environ.get(name, "").strip()
    if not val:
        raise RuntimeError(f"Zorunlu ortam değişkeni tanımlı değil: {name}")
    if "CHANGE_ME" in val.upper():
        raise RuntimeError(f"Ortam değişkeni varsayılan yer tutucu içeremez: {name}")
    if len(val) < min_len:
        raise RuntimeError(f"Ortam değişkeni en az {min_len} karakter olmalıdır: {name}")
    return val


@dataclass(frozen=True)
class Settings:
    database_url: str
    notes_enc_key: str
    jwt_secret: str
    jwt_algorithm: str
    session_idle_timeout_minutes: int
    login_max_attempts: int
    login_lockout_minutes: int
    smtp_host: str
    smtp_port: int
    smtp_from: str
    app_base_url: str


def load_settings() -> Settings:
    return Settings(
        database_url=_require_env("DATABASE_URL"),
        notes_enc_key=_require_env("NOTES_ENC_KEY", min_len=16),
        jwt_secret=_require_env("JWT_SECRET", min_len=32),
        jwt_algorithm="HS256",
        session_idle_timeout_minutes=int(os.environ.get("SESSION_IDLE_TIMEOUT_MINUTES", "30")),
        login_max_attempts=int(os.environ.get("LOGIN_MAX_ATTEMPTS", "5")),
        login_lockout_minutes=int(os.environ.get("LOGIN_LOCKOUT_MINUTES", "15")),
        smtp_host=os.environ.get("SMTP_HOST", "mailpit"),
        smtp_port=int(os.environ.get("SMTP_PORT", "1025")),
        smtp_from=os.environ.get("SMTP_FROM", "bildirim@ahsatech.local"),
        app_base_url=os.environ.get("APP_BASE_URL", "http://localhost:8080"),
    )


settings = load_settings()
