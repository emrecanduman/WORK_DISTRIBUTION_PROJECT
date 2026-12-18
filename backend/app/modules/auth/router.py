from __future__ import annotations

from datetime import datetime, timezone
from fastapi import APIRouter, Depends
from pydantic import BaseModel, Field

EMAIL_PATTERN = r"^[^@\s]+@[^@\s]+\.[^@\s]+$"

from app.config import settings
from app.db import get_conn, get_rls_conn
from app.deps import CurrentUser, get_current_user
from app.errors import AppError
from app.modules.mailer.service import send_password_reset_email
from app.modules.realtime.hub import hub
from app.security import (
    create_access_token,
    generate_raw_token,
    hash_password,
    hash_token,
    validate_password_strength,
    verify_password,
)

router = APIRouter(tags=["auth"])

# B10: Hesap bulunamayan durumlarda zamanlama farkini esitlemek icin sahte Argon2id ozeti
_DUMMY_PASSWORD_HASH = hash_password("GorevAkisDummyTimingGuard2026!")


def _invalid_credentials_error() -> AppError:
    return AppError(
        status_code=401,
        message="E-posta adresi veya şifre hatalı.",
        reason="Girilen kimlik bilgileri doğrulanamadı.",
        action="Bilgilerinizi kontrol edip tekrar deneyin.",
        code="INVALID_CREDENTIALS",
    )


class LoginRequest(BaseModel):
    eposta: str = Field(min_length=3, max_length=255, pattern=EMAIL_PATTERN)
    parola: str = Field(min_length=1)


class InviteAcceptRequest(BaseModel):
    token: str = Field(min_length=8)
    ad_soyad: str = Field(min_length=1, max_length=120)
    telefon: str | None = Field(default=None, max_length=30)
    parola: str = Field(min_length=1)


class PasswordResetRequest(BaseModel):
    eposta: str = Field(min_length=3, max_length=255, pattern=EMAIL_PATTERN)


class PasswordResetConfirmRequest(BaseModel):
    token: str = Field(min_length=8)
    yeni_parola: str = Field(min_length=1)


@router.get("/health")
async def health() -> dict:
    async with get_conn() as conn:
        cur = await conn.execute("SELECT 1 AS ok")
        row = await cur.fetchone()
    return {"status": "ok", "db": bool(row and row["ok"] == 1)}


@router.get("/kvkk/aydinlatma")
async def kvkk_aydinlatma() -> dict:
    return {
        "veri_sorumlusu": "AhsaTech Yazılım Elektronik Mühendislik San. ve Tic. Ltd. Şti.",
        "sistem_adi": "GörevAkış — Kurum İçi Proje ve Görev Yönetimi Sistemi",
        "isleme_amaci": (
            "Kurum içi proje ve görev takibi, ekip içi sorumluluk ataması, "
            "teslim tarihi hatırlatmaları ve bilgi güvenliği denetimi amacıyla işlenmektedir."
        ),
        "islenen_veriler": ["Ad-soyad", "Kurumsal e-posta adresi", "Telefon numarası", "Görev ve yorum kayıtları"],
        "saklama_suresi": (
            "Çalışma ilişkisi süresince aktif olarak; hesabın pasife alınmasının ardından "
            "iş sürekliliği ve denetim amacıyla kurum içi sunucularda 5 yıl boyunca saklanır."
        ),
        "veri_aktarimi": (
            "Veriler %100 kurum içi sunucularda barındırılır; üçüncü parti bulut veya dış push "
            "servislerine aktarım yapılmaz."
        ),
        "haklar_madde_11": [
            "Kişisel verilerinizin işlenip işlenmediğini öğrenme",
            "İşlenmişse buna ilişkin bilgi talep etme",
            "İşlenme amacını ve amacına uygun kullanılıp kullanılmadığını öğrenme",
            "Eksik veya yanlış işlenmişse düzeltilmesini isteme",
            "6698 sayılı KVKK m.7 kapsamında silinmesini veya yok edilmesini isteme",
            "Kanuna aykırı işleme nedeniyle zarara uğraması halinde zararın giderilmesini talep etme",
        ],
    }


@router.post("/auth/login")
async def login(body: LoginRequest) -> dict:
    async with get_conn() as conn:
        cur = await conn.execute("SELECT * FROM fn_auth_get_user_by_email(%s)", (str(body.eposta),))
        user = await cur.fetchone()
        if not user:
            verify_password(body.parola, _DUMMY_PASSWORD_HASH)
            raise _invalid_credentials_error()

        pw_ok = verify_password(body.parola, user["parola_ozeti"])

        # B10: Hatali parolada hesabın pasif/kilitli olup olmadigini sizdirma
        if not user["aktif_mi"]:
            if not pw_ok:
                raise _invalid_credentials_error()
            raise AppError(
                status_code=403,
                message="Hesabınız pasif duruma alınmıştır.",
                reason="Pasif hesaplar sisteme giriş yapamaz.",
                action="Hesabınızın yeniden açılması için yöneticinize başvurun.",
                code="ACCOUNT_INACTIVE",
            )

        now = datetime.now(timezone.utc)
        lock_until: datetime | None = user["kilit_bitis_tarihi"]
        if lock_until is not None:
            if lock_until.tzinfo is None:
                lock_until = lock_until.replace(tzinfo=timezone.utc)
            if lock_until > now:
                if not pw_ok:
                    raise _invalid_credentials_error()
                remaining_min = max(1, int((lock_until - now).total_seconds() // 60) + 1)
                raise AppError(
                    status_code=403,
                    message=f"Çok fazla hatalı giriş denemesi nedeniyle hesabınız kilitlendi ({remaining_min} dakika kaldı).",
                    reason=f"{settings.login_max_attempts} ardışık hatalı şifre denemesi algılandı.",
                    action="Kilit süresinin dolmasını bekleyin veya 'Şifremi unuttum' akışını kullanın.",
                    code="ACCOUNT_LOCKED",
                    extra={"kilit_bitis_tarihi": lock_until.isoformat()},
                )

        if not pw_ok:
            fcur = await conn.execute(
                "SELECT * FROM fn_auth_record_login_failure(%s::uuid, %s, %s)",
                (str(user["id"]), settings.login_max_attempts, settings.login_lockout_minutes),
            )
            frow = await fcur.fetchone()
            failed_result = (
                int(frow["hatali_giris_sayisi"]) if frow else 0,
                frow["kilit_bitis_tarihi"] if frow else None,
            )
        else:
            failed_result = None
            await conn.execute("SELECT fn_auth_record_login_success(%s::uuid)", (str(user["id"]),))

    if failed_result is not None:
        _, lock_ts = failed_result
        if lock_ts is not None:
            raise AppError(
                status_code=403,
                message=(
                    f"{settings.login_max_attempts} ardışık hatalı giriş nedeniyle hesabınız "
                    f"{settings.login_lockout_minutes} dakika kilitlendi."
                ),
                reason="Hesap güvenliği için geçici kilit uygulandı.",
                action=f"{settings.login_lockout_minutes} dakika sonra tekrar deneyin veya şifrenizi sıfırlayın.",
                code="ACCOUNT_LOCKED",
                extra={"kilit_bitis_tarihi": lock_ts.isoformat()},
            )
        raise _invalid_credentials_error()

    token = create_access_token(str(user["id"]), user["rol"], int(user["oturum_versiyonu"]))
    return {
        "access_token": token,
        "token_type": "bearer",
        "user": {
            "id": str(user["id"]),
            "ad_soyad": user["ad_soyad"],
            "eposta": user["eposta"],
            "telefon": user["telefon"],
            "rol": user["rol"],
            "aktif_mi": bool(user["aktif_mi"]),
            "atama_bildirimi_acik": bool(user["atama_bildirimi_acik"]),
            "teslim_bildirimi_acik": bool(user["teslim_bildirimi_acik"]),
        },
    }


@router.post("/auth/logout")
async def logout(user: CurrentUser = Depends(get_current_user)) -> dict:
    async with get_rls_conn(user.id, user.rol) as conn:
        await conn.execute("SELECT fn_auth_logout()")
    await hub.disconnect_user(user.id, code=4001)
    return {"message": "Oturum güvenli şekilde sonlandırıldı."}


@router.get("/auth/me")
async def me(user: CurrentUser = Depends(get_current_user)) -> dict:
    return {
        "id": user.id,
        "ad_soyad": user.ad_soyad,
        "eposta": user.eposta,
        "telefon": user.telefon,
        "rol": user.rol,
        "aktif_mi": user.aktif_mi,
        "atama_bildirimi_acik": user.atama_bildirimi_acik,
        "teslim_bildirimi_acik": user.teslim_bildirimi_acik,
    }


@router.post("/auth/invite/accept")
async def accept_invite(body: InviteAcceptRequest) -> dict:
    ad_soyad = body.ad_soyad.strip()
    if not ad_soyad:
        raise AppError(
            status_code=400,
            message="Ad soyad alanı boş bırakılamaz.",
            reason="Geçerli bir ad soyad girilmelidir.",
            action="Ad soyad bilginizi yazıp tekrar deneyin.",
            code="NAME_REQUIRED",
        )
    validate_password_strength(body.parola)
    token_hash = hash_token(body.token.strip())
    pw_hash = hash_password(body.parola)

    async with get_conn() as conn:
        cur = await conn.execute(
            "SELECT * FROM fn_auth_accept_invite(%s, %s, %s, %s)",
            (token_hash, ad_soyad, body.telefon, pw_hash),
        )
        row = await cur.fetchone()

    status = row["durum_kodu"] if row else "NOT_FOUND"
    if status == "NOT_FOUND":
        raise AppError(
            status_code=404,
            message="Davet bağlantısı geçersiz.",
            reason="Bu davet kodu sistemde bulunamadı.",
            action="Yöneticinizden yeni bir davet bağlantısı isteyin.",
            code="INVITE_NOT_FOUND",
        )
    if status == "ALREADY_USED":
        raise AppError(
            status_code=409,
            message="Bu davet bağlantısı daha önce kullanılmış.",
            reason="Davet bağlantıları tek kullanımlıktır.",
            action="Mevcut hesabınızla giriş ekranından oturum açabilirsiniz.",
            code="INVITE_ALREADY_USED",
        )
    if status == "EXPIRED":
        raise AppError(
            status_code=409,
            message="Davet bağlantısının süresi dolmuş.",
            reason="Davet bağlantıları 7 gün geçerlidir.",
            action="Yöneticinizden yeni bir davet göndermesini isteyin.",
            code="INVITE_EXPIRED",
        )
    if status == "USER_EXISTS":
        raise AppError(
            status_code=409,
            message="Bu e-posta adresiyle kayıtlı bir hesap zaten mevcut.",
            reason="Aynı e-posta ile ikinci hesap açılamaz.",
            action="Giriş ekranından oturum açmayı deneyin.",
            code="USER_EXISTS",
        )

    token = create_access_token(str(row["kullanici_id"]), row["rol"], 1)
    return {
        "message": "Hesabınız başarıyla etkinleştirildi.",
        "access_token": token,
        "token_type": "bearer",
        "user": {
            "id": str(row["kullanici_id"]),
            "ad_soyad": ad_soyad,
            "eposta": row["eposta"],
            "rol": row["rol"],
            "aktif_mi": True,
        },
    }


@router.post("/auth/password-reset/request")
async def password_reset_request(body: PasswordResetRequest) -> dict:
    email_target: tuple[str, str, str] | None = None
    async with get_conn() as conn:
        cur = await conn.execute("SELECT * FROM fn_auth_get_user_by_email(%s)", (str(body.eposta),))
        user = await cur.fetchone()
        if user and user["aktif_mi"]:
            raw_token = generate_raw_token()
            token_hash = hash_token(raw_token)
            await conn.execute(
                "SELECT fn_auth_set_reset_token(%s::uuid, %s, %s)",
                (str(user["id"]), token_hash, 60),
            )
            email_target = (user["eposta"], raw_token, user["ad_soyad"])

    if email_target is not None:
        await send_password_reset_email(*email_target)

    return {
        "message": "E-posta adresi sistemde kayıtlıysa şifre sıfırlama bağlantısı gönderildi."
    }


@router.post("/auth/password-reset/confirm")
async def password_reset_confirm(body: PasswordResetConfirmRequest) -> dict:
    validate_password_strength(body.yeni_parola)
    token_hash = hash_token(body.token.strip())
    pw_hash = hash_password(body.yeni_parola)

    async with get_conn() as conn:
        cur = await conn.execute(
            "SELECT * FROM fn_auth_confirm_reset(%s, %s)",
            (token_hash, pw_hash),
        )
        row = await cur.fetchone()

    res = row["durum_kodu"] if row else "NOT_FOUND"
    if res == "NOT_FOUND":
        raise AppError(
            status_code=404,
            message="Şifre sıfırlama bağlantısı geçersiz.",
            reason="Sıfırlama kodu bulunamadı veya daha önce kullanıldı.",
            action="Yeni bir şifre sıfırlama talebi oluşturun.",
            code="RESET_NOT_FOUND",
        )
    if res == "EXPIRED":
        raise AppError(
            status_code=409,
            message="Şifre sıfırlama bağlantısının süresi dolmuş.",
            reason="Sıfırlama bağlantıları 60 dakika geçerlidir.",
            action="Yeni bir şifre sıfırlama talebi oluşturun.",
            code="RESET_EXPIRED",
        )
    if res == "INACTIVE":
        raise AppError(
            status_code=403,
            message="Pasif hesabın şifresi sıfırlanamaz.",
            reason="Hesabınız yönetici tarafından pasif duruma alınmış.",
            action="Kurum yöneticinizle iletişime geçin.",
            code="ACCOUNT_INACTIVE",
        )

    if row and row.get("kullanici_id"):
        await hub.disconnect_user(str(row["kullanici_id"]), code=4001)

    return {"message": "Şifreniz başarıyla güncellendi ve hesap kilidi sıfırlandı. Yeni şifrenizle giriş yapabilirsiniz."}
