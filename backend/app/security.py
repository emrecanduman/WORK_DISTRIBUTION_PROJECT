from __future__ import annotations

import hashlib
import secrets
from datetime import datetime, timedelta, timezone
from typing import Any

from argon2 import PasswordHasher
from argon2.exceptions import InvalidHashError, VerifyMismatchError
import jwt

from app.config import settings
from app.errors import AppError

_ph = PasswordHasher()


def hash_password(plain_password: str) -> str:
    return _ph.hash(plain_password)


def verify_password(plain_password: str, password_hash: str) -> bool:
    try:
        return _ph.verify(password_hash, plain_password)
    except (VerifyMismatchError, InvalidHashError):
        return False


def validate_password_strength(password: str) -> None:
    if not password or len(password) < 8 or not any(ch.isdecimal() for ch in password):
        raise AppError(
            status_code=400,
            message="Şifre en az 8 karakter uzunluğunda olmalı ve en az 1 rakam içermelidir.",
            reason="Belirlenen şifre kurum güvenlik politikasını karşılamıyor.",
            action="En az 8 karakter ve en az 1 rakam içeren yeni bir şifre girin.",
            code="WEAK_PASSWORD",
        )


def generate_raw_token() -> str:
    return secrets.token_urlsafe(32)


def hash_token(raw_token: str) -> str:
    return "sha256:" + hashlib.sha256(raw_token.encode("utf-8")).hexdigest()


def create_access_token(user_id: str, rol: str, oturum_versiyonu: int) -> str:
    now = datetime.now(timezone.utc)
    payload: dict[str, Any] = {
        "sub": str(user_id),
        "rol": rol,
        "ver": int(oturum_versiyonu),
        "iat": int(now.timestamp()),
        "exp": int((now + timedelta(hours=12)).timestamp()),
    }
    return jwt.encode(payload, settings.jwt_secret, algorithm=settings.jwt_algorithm)


def decode_access_token(token: str) -> dict[str, Any]:
    try:
        payload = jwt.decode(
            token,
            settings.jwt_secret,
            algorithms=[settings.jwt_algorithm],
        )
        if not payload.get("sub"):
            raise ValueError("Missing sub")
        return payload
    except Exception:
        raise AppError(
            status_code=401,
            message="Oturum geçersiz veya süresi dolmuş.",
            reason="Kimlik doğrulama belirteci doğrulanamadı.",
            action="Lütfen tekrar giriş yapın.",
            code="UNAUTHORIZED",
        )
