from __future__ import annotations

from fastapi import APIRouter, Depends
from pydantic import BaseModel, ConfigDict, Field

from app.db import get_rls_conn
from app.deps import CurrentUser, get_current_user
from app.errors import AppError
from app.modules.realtime.hub import hub
from app.security import (
    create_access_token,
    hash_password,
    validate_password_strength,
    verify_password,
)

router = APIRouter(prefix="/profile", tags=["profile"])


class ProfileUpdateRequest(BaseModel):
    model_config = ConfigDict(extra="forbid")
    ad_soyad: str | None = Field(default=None, min_length=1, max_length=120)
    telefon: str | None = Field(default=None, max_length=30)
    atama_bildirimi_acik: bool | None = None
    teslim_bildirimi_acik: bool | None = None
    eposta: str | None = None


class ChangePasswordRequest(BaseModel):
    mevcut_parola: str = Field(min_length=1)
    yeni_parola: str = Field(min_length=1)


@router.get("")
async def get_profile(user: CurrentUser = Depends(get_current_user)) -> dict:
    return {
        "id": user.id,
        "ad_soyad": user.ad_soyad,
        "eposta": user.eposta,
        "telefon": user.telefon,
        "rol": user.rol,
        "atama_bildirimi_acik": user.atama_bildirimi_acik,
        "teslim_bildirimi_acik": user.teslim_bildirimi_acik,
    }


@router.patch("")
async def update_profile(
    body: ProfileUpdateRequest,
    user: CurrentUser = Depends(get_current_user),
) -> dict:
    if body.eposta is not None and body.eposta.strip().lower() != user.eposta.lower():
        raise AppError(
            status_code=403,
            message="E-posta adresi profil ekranından değiştirilemez.",
            reason="Kurumsal e-posta adresi yalnızca Yönetici tarafından güncellenebilir.",
            action="E-posta değişikliği için yöneticinizle iletişime geçin.",
            code="EMAIL_LOCKED",
        )

    new_ad = body.ad_soyad.strip() if body.ad_soyad is not None else user.ad_soyad
    if not new_ad:
        raise AppError(
            status_code=400,
            message="Ad soyad alanı boş bırakılamaz.",
            reason="Ad soyad yalnızca boşluklardan oluşamaz.",
            action="Geçerli bir ad soyad girin.",
            code="NAME_REQUIRED",
        )
    new_tel = body.telefon if body.telefon is not None else user.telefon
    new_atama = body.atama_bildirimi_acik if body.atama_bildirimi_acik is not None else user.atama_bildirimi_acik
    new_teslim = body.teslim_bildirimi_acik if body.teslim_bildirimi_acik is not None else user.teslim_bildirimi_acik

    async with get_rls_conn(user.id, user.rol) as conn:
        cur = await conn.execute(
            """
            UPDATE kullanici
            SET ad_soyad = %s,
                telefon = %s,
                atama_bildirimi_acik = %s,
                teslim_bildirimi_acik = %s
            WHERE id = %s::uuid
            RETURNING id, ad_soyad, eposta, telefon, rol, atama_bildirimi_acik, teslim_bildirimi_acik
            """,
            (new_ad, new_tel, new_atama, new_teslim, user.id),
        )
        row = await cur.fetchone()

    return {
        "id": str(row["id"]),
        "ad_soyad": row["ad_soyad"],
        "eposta": row["eposta"],
        "telefon": row["telefon"],
        "rol": row["rol"],
        "atama_bildirimi_acik": bool(row["atama_bildirimi_acik"]),
        "teslim_bildirimi_acik": bool(row["teslim_bildirimi_acik"]),
    }


@router.post("/change-password")
async def change_password(
    body: ChangePasswordRequest,
    user: CurrentUser = Depends(get_current_user),
) -> dict:
    validate_password_strength(body.yeni_parola)
    async with get_rls_conn(user.id, user.rol) as conn:
        cur = await conn.execute("SELECT fn_auth_get_own_password_hash() AS parola_ozeti")
        row = await cur.fetchone()
        if not row or not row["parola_ozeti"] or not verify_password(body.mevcut_parola, row["parola_ozeti"]):
            raise AppError(
                status_code=401,
                message="Mevcut şifreniz hatalı.",
                reason="Girilen mevcut şifre doğrulaması başarısız oldu.",
                action="Mevcut şifrenizi kontrol edip tekrar deneyin.",
                code="INVALID_CURRENT_PASSWORD",
            )
        new_hash = hash_password(body.yeni_parola)
        vcur = await conn.execute("SELECT fn_auth_change_password(%s) AS new_ver", (new_hash,))
        vrow = await vcur.fetchone()
        new_ver = int(vrow["new_ver"])

    await hub.disconnect_user(user.id, code=4001)
    new_token = create_access_token(user.id, user.rol, new_ver)
    return {
        "message": "Şifreniz başarıyla güncellendi.",
        "access_token": new_token,
        "token_type": "bearer",
    }
