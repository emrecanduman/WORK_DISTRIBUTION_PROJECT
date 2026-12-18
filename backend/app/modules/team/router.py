from __future__ import annotations

from datetime import datetime, timedelta, timezone
from fastapi import APIRouter, Depends, status
from pydantic import BaseModel, Field

EMAIL_PATTERN = r"^[^@\s]+@[^@\s]+\.[^@\s]+$"

from app.db import get_rls_conn
from app.deps import CurrentUser, require_admin
from app.errors import AppError
from app.modules.mailer.service import send_invite_email
from app.modules.realtime.hub import hub
from app.security import generate_raw_token, hash_token

router = APIRouter(prefix="/team", tags=["team"])


class TeamUserUpdateRequest(BaseModel):
    eposta: str | None = Field(default=None, min_length=3, max_length=255, pattern=EMAIL_PATTERN)
    rol: str | None = Field(default=None)
    ad_soyad: str | None = Field(default=None, min_length=1, max_length=120)
    telefon: str | None = Field(default=None, max_length=30)


class CreateInviteRequest(BaseModel):
    eposta: str = Field(min_length=3, max_length=255, pattern=EMAIL_PATTERN)


@router.get("/users")
async def list_users(admin: CurrentUser = Depends(require_admin)) -> dict:
    async with get_rls_conn(admin.id, admin.rol) as conn:
        cur = await conn.execute(
            """
            SELECT id, ad_soyad, eposta, telefon, rol, aktif_mi, olusturma_tarihi
            FROM kullanici
            ORDER BY aktif_mi DESC, rol DESC, ad_soyad ASC
            """
        )
        rows = await cur.fetchall()
    return {
        "items": [
            {
                "id": str(r["id"]),
                "ad_soyad": r["ad_soyad"],
                "eposta": r["eposta"],
                "telefon": r["telefon"],
                "rol": r["rol"],
                "aktif_mi": bool(r["aktif_mi"]),
                "olusturma_tarihi": r["olusturma_tarihi"].isoformat(),
            }
            for r in rows
        ]
    }


@router.patch("/users/{user_id}")
async def update_user(
    user_id: str,
    body: TeamUserUpdateRequest,
    admin: CurrentUser = Depends(require_admin),
) -> dict:
    if body.rol is not None and body.rol not in ("Yonetici", "Standart"):
        raise AppError(
            status_code=400,
            message="Geçersiz rol değeri.",
            reason="Rol yalnızca 'Yonetici' veya 'Standart' olabilir.",
            action="Geçerli bir kurum rolü seçin.",
            code="INVALID_ROLE",
        )

    async with get_rls_conn(admin.id, admin.rol) as conn:
        cur = await conn.execute(
            "SELECT id, ad_soyad, eposta, telefon, rol, aktif_mi FROM kullanici WHERE id = %s::uuid",
            (user_id,),
        )
        existing = await cur.fetchone()
        if not existing:
            raise AppError(
                status_code=404,
                message="Kullanıcı bulunamadı.",
                reason="Güncellenmek istenen ekip üyesi sistemde yok.",
                action="Ekip listesini yenileyip tekrar deneyin.",
                code="USER_NOT_FOUND",
            )

        new_eposta = str(body.eposta).strip().lower() if body.eposta is not None else existing["eposta"]
        new_rol = body.rol if body.rol is not None else existing["rol"]
        new_ad = body.ad_soyad.strip() if body.ad_soyad is not None else existing["ad_soyad"]
        if not new_ad:
            raise AppError(
                status_code=400,
                message="Ad soyad alanı boş bırakılamaz.",
                reason="Geçerli bir ad soyad girilmelidir.",
                action="Ad soyad bilgisini doldurup tekrar deneyin.",
                code="NAME_REQUIRED",
            )
        new_tel = body.telefon if body.telefon is not None else existing["telefon"]
        role_changed = existing["rol"] != new_rol

        if existing["rol"] == "Yonetici" and new_rol != "Yonetici":
            ccur = await conn.execute(
                "SELECT count(*) AS cnt FROM kullanici WHERE rol = 'Yonetici' AND aktif_mi = TRUE AND id <> %s::uuid",
                (user_id,),
            )
            crow = await ccur.fetchone()
            if int(crow["cnt"]) == 0:
                raise AppError(
                    status_code=409,
                    message="Sistemdeki son aktif yöneticinin rolü düşürülemez.",
                    reason="Sistemde en az bir aktif Yönetici bulunmalıdır.",
                    action="Önce başka bir kullanıcıyı Yönetici yapın.",
                    code="LAST_ADMIN_CONFLICT",
                )

        ucur = await conn.execute(
            """
            UPDATE kullanici
            SET eposta = %s,
                rol = %s,
                ad_soyad = %s,
                telefon = %s,
                oturum_versiyonu = CASE WHEN %s THEN oturum_versiyonu + 1 ELSE oturum_versiyonu END
            WHERE id = %s::uuid
            RETURNING id, ad_soyad, eposta, telefon, rol, aktif_mi
            """,
            (new_eposta, new_rol, new_ad, new_tel, role_changed, user_id),
        )
        updated = await ucur.fetchone()

    if role_changed:
        await hub.disconnect_user(user_id, code=4001)

    return {
        "id": str(updated["id"]),
        "ad_soyad": updated["ad_soyad"],
        "eposta": updated["eposta"],
        "telefon": updated["telefon"],
        "rol": updated["rol"],
        "aktif_mi": bool(updated["aktif_mi"]),
    }


@router.post("/users/{user_id}/deactivate")
async def deactivate_user(
    user_id: str,
    admin: CurrentUser = Depends(require_admin),
) -> dict:
    if str(user_id) == admin.id:
        raise AppError(
            status_code=409,
            message="Kendi hesabınızı pasife alamazsınız.",
            reason="Aktif oturum sahibi yönetici kendi hesabını kapatamaz.",
            action="Gerekirse başka bir yönetici üzerinden işlem yapın.",
            code="SELF_DEACTIVATE_CONFLICT",
        )

    async with get_rls_conn(admin.id, admin.rol) as conn:
        cur = await conn.execute(
            "SELECT id, ad_soyad, eposta, rol, aktif_mi FROM kullanici WHERE id = %s::uuid",
            (user_id,),
        )
        target = await cur.fetchone()
        if not target:
            raise AppError(
                status_code=404,
                message="Kullanıcı bulunamadı.",
                reason="Pasife alınmak istenen kullanıcı sistemde yok.",
                action="Ekip listesini yenileyin.",
                code="USER_NOT_FOUND",
            )
        if not target["aktif_mi"]:
            raise AppError(
                status_code=409,
                message="Bu kullanıcı hesabı zaten pasif.",
                reason="Aynı hesap ikinci kez pasife alınamaz.",
                action="Hesabı yeniden açmak için 'Hesabı yeniden aç' seçeneğini kullanın.",
                code="ALREADY_INACTIVE",
            )
        if target["rol"] == "Yonetici":
            ccur = await conn.execute(
                "SELECT count(*) AS cnt FROM kullanici WHERE rol = 'Yonetici' AND aktif_mi = TRUE AND id <> %s::uuid",
                (user_id,),
            )
            if int((await ccur.fetchone())["cnt"]) == 0:
                raise AppError(
                    status_code=409,
                    message="Son aktif yönetici pasife alınamaz.",
                    reason="Sistemde en az bir aktif Yönetici kalmalıdır.",
                    action="Önce başka bir yönetici atayın.",
                    code="LAST_ADMIN_CONFLICT",
                )

        await conn.execute(
            """
            UPDATE kullanici
            SET aktif_mi = FALSE,
                oturum_versiyonu = oturum_versiyonu + 1
            WHERE id = %s::uuid
            """,
            (user_id,),
        )

    await hub.disconnect_user(user_id, code=4003)

    return {
        "id": str(user_id),
        "aktif_mi": False,
        "message": "Kullanıcı pasife alındı; geçmiş görev ve yorum kayıtları korundu.",
    }


@router.post("/users/{user_id}/reactivate")
async def reactivate_user(
    user_id: str,
    admin: CurrentUser = Depends(require_admin),
) -> dict:
    async with get_rls_conn(admin.id, admin.rol) as conn:
        cur = await conn.execute(
            "SELECT id, ad_soyad, eposta, rol, aktif_mi FROM kullanici WHERE id = %s::uuid",
            (user_id,),
        )
        target = await cur.fetchone()
        if not target:
            raise AppError(
                status_code=404,
                message="Kullanıcı bulunamadı.",
                reason="Yeniden açılmak istenen kullanıcı sistemde yok.",
                action="Ekip listesini yenileyin.",
                code="USER_NOT_FOUND",
            )
        if target["aktif_mi"]:
            raise AppError(
                status_code=409,
                message="Bu kullanıcı hesabı zaten aktif.",
                reason="Aktif hesap yeniden açılamaz.",
                action="Ekip listesinden kullanıcı durumunu kontrol edin.",
                code="ALREADY_ACTIVE",
            )
        await conn.execute(
            """
            UPDATE kullanici
            SET aktif_mi = TRUE,
                hatali_giris_sayisi = 0,
                kilit_bitis_tarihi = NULL
            WHERE id = %s::uuid
            """,
            (user_id,),
        )

    return {
        "id": str(user_id),
        "aktif_mi": True,
        "message": "Kullanıcı hesabı yeniden açıldı.",
    }


@router.get("/invites")
async def list_invites(admin: CurrentUser = Depends(require_admin)) -> dict:
    async with get_rls_conn(admin.id, admin.rol) as conn:
        cur = await conn.execute(
            """
            SELECT id, davet_eden_id, eposta, son_gecerlilik, durum, olusturma_tarihi
            FROM davet
            ORDER BY olusturma_tarihi DESC
            """
        )
        rows = await cur.fetchall()
    return {
        "items": [
            {
                "id": str(r["id"]),
                "davet_eden_id": str(r["davet_eden_id"]),
                "eposta": r["eposta"],
                "son_gecerlilik": r["son_gecerlilik"].isoformat(),
                "durum": r["durum"],
                "olusturma_tarihi": r["olusturma_tarihi"].isoformat(),
            }
            for r in rows
        ]
    }


@router.post("/invites", status_code=status.HTTP_201_CREATED)
async def create_invite(
    body: CreateInviteRequest,
    admin: CurrentUser = Depends(require_admin),
) -> dict:
    email_norm = str(body.eposta).strip().lower()
    raw_token = generate_raw_token()
    token_hash = hash_token(raw_token)
    expires_at = datetime.now(timezone.utc) + timedelta(days=7)

    async with get_rls_conn(admin.id, admin.rol) as conn:
        ucur = await conn.execute(
            "SELECT id, aktif_mi FROM kullanici WHERE lower(eposta) = %s LIMIT 1",
            (email_norm,),
        )
        existing_user = await ucur.fetchone()
        if existing_user:
            if existing_user["aktif_mi"]:
                raise AppError(
                    status_code=409,
                    message="Bu kullanıcı zaten ekipte.",
                    reason="Girilen e-posta adresiyle aktif bir hesap mevcut.",
                    action="Ekip listesinden mevcut kullanıcıyı projeye atayabilirsiniz.",
                    code="USER_ALREADY_IN_TEAM",
                )
            raise AppError(
                status_code=409,
                message="Bu kullanıcı pasif durumda; yeni davet yerine 'Hesabı yeniden aç' seçeneğini kullanın.",
                reason="Aynı e-posta adresiyle pasif bir hesap kaydı zaten var.",
                action="Ekip yönetimi ekranından 'Hesabı yeniden aç' düğmesine tıklayın.",
                code="USER_INACTIVE_REACTIVATE",
                extra={"user_id": str(existing_user["id"]), "suggested_action": "reactivate"},
            )

        icur = await conn.execute(
            """
            SELECT id, durum FROM davet
            WHERE lower(eposta) = %s AND durum IN ('Bekliyor', 'Gonderilemedi')
            LIMIT 1
            """,
            (email_norm,),
        )
        if await icur.fetchone():
            raise AppError(
                status_code=409,
                message="Bu e-posta adresi için bekleyen bir davet zaten mevcut.",
                reason="Aynı e-posta için eşzamanlı ikinci davet açılamaz.",
                action="Mevcut davet kaydında 'Tekrar Gönder' seçeneğini kullanın.",
                code="INVITE_ALREADY_PENDING",
            )

        ccur = await conn.execute(
            """
            INSERT INTO davet (davet_eden_id, eposta, son_gecerlilik, durum, token_ozeti)
            VALUES (%s::uuid, %s, %s, 'Bekliyor', %s)
            RETURNING id, eposta, son_gecerlilik, durum, olusturma_tarihi
            """,
            (admin.id, email_norm, expires_at, token_hash),
        )
        created = await ccur.fetchone()

    # B12: E-posta yalnizca DB kaydi commit edildikten sonra gonderilir
    sent = await send_invite_email(email_norm, raw_token, admin.ad_soyad)
    if not sent:
        async with get_rls_conn(admin.id, admin.rol) as conn:
            ucur = await conn.execute(
                """
                UPDATE davet
                SET durum = 'Gonderilemedi'
                WHERE id = %s::uuid
                RETURNING id, eposta, son_gecerlilik, durum, olusturma_tarihi
                """,
                (str(created["id"]),),
            )
            created = await ucur.fetchone()

    return {
        "id": str(created["id"]),
        "eposta": created["eposta"],
        "son_gecerlilik": created["son_gecerlilik"].isoformat(),
        "durum": created["durum"],
        "olusturma_tarihi": created["olusturma_tarihi"].isoformat(),
        "tekrar_gonder_uygun": created["durum"] in ("Bekliyor", "Gonderilemedi"),
        "message": (
            "Davet bağlantısı e-posta ile gönderildi."
            if sent
            else "Davet kaydedildi ancak e-posta gönderilemedi; 'Tekrar Gönder' ile yeniden deneyebilirsiniz."
        ),
    }


@router.post("/invites/{invite_id}/resend")
async def resend_invite(
    invite_id: str,
    admin: CurrentUser = Depends(require_admin),
) -> dict:
    raw_token = generate_raw_token()
    token_hash = hash_token(raw_token)
    expires_at = datetime.now(timezone.utc) + timedelta(days=7)

    async with get_rls_conn(admin.id, admin.rol) as conn:
        cur = await conn.execute(
            "SELECT id, eposta, durum FROM davet WHERE id = %s::uuid FOR UPDATE",
            (invite_id,),
        )
        inv = await cur.fetchone()
        if not inv:
            raise AppError(
                status_code=404,
                message="Davet kaydı bulunamadı.",
                reason="İstenen davet sistemde mevcut değil.",
                action="Davet listesini yenileyin.",
                code="INVITE_NOT_FOUND",
            )
        if inv["durum"] not in ("Bekliyor", "Gonderilemedi"):
            raise AppError(
                status_code=409,
                message="Bu davet tekrar gönderilemez.",
                reason=f"Davet '{inv['durum']}' durumundadır.",
                action="Gerekirse yeni bir davet oluşturun.",
                code="INVITE_NOT_RESENDABLE",
            )

        ucur = await conn.execute(
            """
            UPDATE davet
            SET durum = 'Bekliyor', token_ozeti = %s, son_gecerlilik = %s
            WHERE id = %s::uuid
            RETURNING id, eposta, durum, son_gecerlilik
            """,
            (token_hash, expires_at, invite_id),
        )
        updated = await ucur.fetchone()

    sent = await send_invite_email(inv["eposta"], raw_token, admin.ad_soyad)
    if not sent:
        async with get_rls_conn(admin.id, admin.rol) as conn:
            ucur = await conn.execute(
                """
                UPDATE davet
                SET durum = 'Gonderilemedi'
                WHERE id = %s::uuid
                RETURNING id, eposta, durum, son_gecerlilik
                """,
                (invite_id,),
            )
            updated = await ucur.fetchone()

    return {
        "id": str(updated["id"]),
        "eposta": updated["eposta"],
        "durum": updated["durum"],
        "son_gecerlilik": updated["son_gecerlilik"].isoformat(),
        "message": "Davet tekrar gönderildi." if sent else "E-posta tekrar gönderilemedi.",
    }
