from __future__ import annotations

import json
from fastapi import APIRouter, Depends, status
from pydantic import BaseModel, Field

from app.db import get_rls_conn
from app.deps import CurrentUser, check_project_access, get_current_user, require_admin
from app.errors import AppError
from app.modules.realtime.hub import hub

router = APIRouter(prefix="/projects", tags=["projects"])

REQUIRED_COLUMNS = {"Yapılacak", "Devam Ediyor", "Tamamlandı"}


class ProjectCreateRequest(BaseModel):
    baslik: str = Field(default="")
    amac_konu: str = Field(default="")


class ProjectUpdateRequest(BaseModel):
    baslik: str | None = Field(default=None, max_length=150)
    amac_konu: str | None = None


class ColumnsOrderRequest(BaseModel):
    sutun_sirasi: list[str]


class AddMemberRequest(BaseModel):
    kullanici_id: str
    gorev_alani: str = Field(default="", max_length=150)


@router.get("")
async def list_projects(user: CurrentUser = Depends(get_current_user)) -> dict:
    async with get_rls_conn(user.id, user.rol) as conn:
        cur = await conn.execute(
            """
            SELECT p.id, p.baslik, p.amac_konu, p.sutun_sirasi, p.olusturma_tarihi, p.arsivlendi_mi,
                   EXISTS (
                       SELECT 1 FROM proje_uyesi pu
                       WHERE pu.proje_id = p.id
                         AND pu.kullanici_id = %s::uuid
                         AND pu.ayrilma_tarihi IS NULL
                   ) AS uye_mi,
                   (SELECT count(*) FROM gorev_karti gk WHERE gk.proje_id = p.id AND gk.sutun = 'Yapilacak' AND gk.arsivlendi_mi = FALSE) AS yapilacak_sayisi,
                   (SELECT count(*) FROM gorev_karti gk WHERE gk.proje_id = p.id AND gk.sutun = 'Devam Ediyor' AND gk.arsivlendi_mi = FALSE) AS devam_ediyor_sayisi,
                   (SELECT count(*) FROM gorev_karti gk WHERE gk.proje_id = p.id AND gk.sutun = 'Tamamlandi' AND gk.arsivlendi_mi = FALSE) AS tamamlandi_sayisi
            FROM proje p
            ORDER BY p.arsivlendi_mi ASC, p.olusturma_tarihi ASC
            """,
            (user.id,),
        )
        rows = await cur.fetchall()

        wcur = await conn.execute(
            """
            SELECT count(*) AS cnt
            FROM gorev_karti gk
            JOIN proje p ON p.id = gk.proje_id
            WHERE gk.sorumlu_id = %s::uuid
              AND gk.arsivlendi_mi = FALSE
              AND p.arsivlendi_mi = FALSE
              AND gk.durum IN ('Yapilacak', 'Devam Ediyor')
            """,
            (user.id,),
        )
        waiting_count = int((await wcur.fetchone())["cnt"])

    items = []
    for r in rows:
        is_member = (user.rol == "Yonetici") or bool(r["uye_mi"])
        items.append(
            {
                "id": str(r["id"]),
                "baslik": r["baslik"],
                "amac_konu": r["amac_konu"],
                "sutun_sirasi": r["sutun_sirasi"],
                "olusturma_tarihi": r["olusturma_tarihi"].isoformat(),
                "arsivlendi_mi": bool(r["arsivlendi_mi"]),
                "proje_rolu": "Üyesin" if is_member else "İzleyicisin",
                "uye_mi": is_member,
                "sayaclar": {
                    "Yapilacak": int(r["yapilacak_sayisi"]),
                    "Devam Ediyor": int(r["devam_ediyor_sayisi"]),
                    "Tamamlandi": int(r["tamamlandi_sayisi"]),
                },
            }
        )

    return {
        "bekleyen_is_sayisi": waiting_count,
        "bekleyen_ozet": f"{waiting_count} iş seni bekliyor",
        "items": items,
    }


@router.post("", status_code=status.HTTP_201_CREATED)
async def create_project(
    body: ProjectCreateRequest,
    admin: CurrentUser = Depends(require_admin),
) -> dict:
    baslik = (body.baslik or "").strip()
    if not baslik:
        raise AppError(
            status_code=400,
            message="Proje başlığı zorunludur.",
            reason="Boş başlıkla yeni proje oluşturulamaz.",
            action="Geçerli bir proje başlığı girip tekrar deneyin.",
            code="PROJECT_TITLE_REQUIRED",
        )
    if len(baslik) > 150:
        raise AppError(
            status_code=400,
            message="Proje başlığı en fazla 150 karakter olabilir.",
            reason="Başlık uzunluk sınırını aşıyor.",
            action="Daha kısa bir proje başlığı girin.",
            code="PROJECT_TITLE_TOO_LONG",
        )

    async with get_rls_conn(admin.id, admin.rol) as conn:
        cur = await conn.execute(
            """
            INSERT INTO proje (baslik, amac_konu)
            VALUES (%s, %s)
            RETURNING id, baslik, amac_konu, sutun_sirasi, olusturma_tarihi, arsivlendi_mi
            """,
            (baslik, (body.amac_konu or "").strip()),
        )
        p = await cur.fetchone()
        await conn.execute(
            """
            INSERT INTO proje_uyesi (proje_id, kullanici_id, gorev_alani)
            VALUES (%s::uuid, %s::uuid, %s)
            """,
            (str(p["id"]), admin.id, "Proje Yönetimi"),
        )

    return {
        "id": str(p["id"]),
        "baslik": p["baslik"],
        "amac_konu": p["amac_konu"],
        "sutun_sirasi": p["sutun_sirasi"],
        "olusturma_tarihi": p["olusturma_tarihi"].isoformat(),
        "arsivlendi_mi": bool(p["arsivlendi_mi"]),
    }


@router.get("/{project_id}")
async def get_project(
    project_id: str,
    user: CurrentUser = Depends(get_current_user),
) -> dict:
    async with get_rls_conn(user.id, user.rol) as conn:
        access = await check_project_access(conn, project_id, user)
        proje = access["proje"]
        mcur = await conn.execute(
            """
            SELECT pu.id, pu.kullanici_id, pu.gorev_alani, pu.atanma_tarihi,
                   k.ad_soyad, k.eposta, k.rol, k.aktif_mi
            FROM proje_uyesi pu
            JOIN kullanici k ON k.id = pu.kullanici_id
            WHERE pu.proje_id = %s::uuid
              AND pu.ayrilma_tarihi IS NULL
            ORDER BY pu.atanma_tarihi ASC
            """,
            (project_id,),
        )
        members = await mcur.fetchall()

    return {
        "id": str(proje["id"]),
        "baslik": proje["baslik"],
        "amac_konu": proje["amac_konu"],
        "sutun_sirasi": proje["sutun_sirasi"],
        "olusturma_tarihi": proje["olusturma_tarihi"].isoformat(),
        "arsivlendi_mi": bool(proje["arsivlendi_mi"]),
        "proje_rolu": "Üyesin" if access["is_member"] else "İzleyicisin",
        "uye_mi": access["is_member"],
        "uyeler": [
            {
                "id": str(m["id"]),
                "kullanici_id": str(m["kullanici_id"]),
                "ad_soyad": m["ad_soyad"],
                "eposta": m["eposta"],
                "rol": m["rol"],
                "aktif_mi": bool(m["aktif_mi"]),
                "gorev_alani": m["gorev_alani"],
                "atanma_tarihi": m["atanma_tarihi"].isoformat(),
            }
            for m in members
        ],
    }


@router.patch("/{project_id}")
async def update_project(
    project_id: str,
    body: ProjectUpdateRequest,
    admin: CurrentUser = Depends(require_admin),
) -> dict:
    async with get_rls_conn(admin.id, admin.rol) as conn:
        access = await check_project_access(conn, project_id, admin, require_unarchived=True)
        proje = access["proje"]
        new_baslik = body.baslik.strip() if body.baslik is not None else proje["baslik"]
        if not new_baslik:
            raise AppError(
                status_code=400,
                message="Proje başlığı zorunludur.",
                reason="Proje başlığı boş bırakılamaz.",
                action="Geçerli bir başlık girin.",
                code="PROJECT_TITLE_REQUIRED",
            )
        new_amac = body.amac_konu.strip() if body.amac_konu is not None else proje["amac_konu"]
        cur = await conn.execute(
            """
            UPDATE proje
            SET baslik = %s, amac_konu = %s
            WHERE id = %s::uuid
            RETURNING id, baslik, amac_konu, sutun_sirasi, olusturma_tarihi, arsivlendi_mi
            """,
            (new_baslik, new_amac, project_id),
        )
        updated = await cur.fetchone()

    return {
        "id": str(updated["id"]),
        "baslik": updated["baslik"],
        "amac_konu": updated["amac_konu"],
        "sutun_sirasi": updated["sutun_sirasi"],
        "olusturma_tarihi": updated["olusturma_tarihi"].isoformat(),
        "arsivlendi_mi": bool(updated["arsivlendi_mi"]),
    }


@router.patch("/{project_id}/columns-order")
async def update_columns_order(
    project_id: str,
    body: ColumnsOrderRequest,
    admin: CurrentUser = Depends(require_admin),
) -> dict:
    if len(body.sutun_sirasi) != 3 or set(body.sutun_sirasi) != REQUIRED_COLUMNS:
        raise AppError(
            status_code=400,
            message="Sütun sırası yalnızca sabit 3 sütundan oluşmalıdır: Yapılacak, Devam Ediyor, Tamamlandı.",
            reason="Yeni sütun eklenemez, mevcut sütunlar silinemez veya yeniden adlandırılamaz.",
            action="Sadece mevcut 3 sütunun görünüm sırasını değiştirin.",
            code="INVALID_COLUMNS_ORDER",
        )

    async with get_rls_conn(admin.id, admin.rol) as conn:
        await check_project_access(conn, project_id, admin, require_unarchived=True)
        cur = await conn.execute(
            """
            UPDATE proje
            SET sutun_sirasi = %s::jsonb
            WHERE id = %s::uuid
            RETURNING id, sutun_sirasi
            """,
            (json.dumps(body.sutun_sirasi, ensure_ascii=False), project_id),
        )
        updated = await cur.fetchone()

    await hub.broadcast(
        project_id,
        {"type": "columns_reordered", "sutun_sirasi": updated["sutun_sirasi"]},
    )
    return {"id": str(updated["id"]), "sutun_sirasi": updated["sutun_sirasi"]}


@router.post("/{project_id}/archive")
async def archive_project(
    project_id: str,
    admin: CurrentUser = Depends(require_admin),
) -> dict:
    async with get_rls_conn(admin.id, admin.rol) as conn:
        access = await check_project_access(conn, project_id, admin)
        if access["proje"]["arsivlendi_mi"]:
            raise AppError(
                status_code=409,
                message="Bu proje zaten arşivlenmiş.",
                reason="Aynı proje ikinci kez arşivlenemez.",
                action="Arşiv sekmesinden projeyi salt okunur görüntüleyebilirsiniz.",
                code="PROJECT_ALREADY_ARCHIVED",
            )
        await conn.execute(
            "UPDATE proje SET arsivlendi_mi = TRUE WHERE id = %s::uuid",
            (project_id,),
        )
    await hub.broadcast(project_id, {"type": "project_archived"})
    return {"id": project_id, "arsivlendi_mi": True, "message": "Proje salt okunur arşive alındı."}


@router.post("/{project_id}/members", status_code=status.HTTP_201_CREATED)
async def add_project_member(
    project_id: str,
    body: AddMemberRequest,
    admin: CurrentUser = Depends(require_admin),
) -> dict:
    async with get_rls_conn(admin.id, admin.rol) as conn:
        await check_project_access(conn, project_id, admin, require_unarchived=True)
        ucur = await conn.execute(
            "SELECT id, ad_soyad, aktif_mi FROM kullanici WHERE id = %s::uuid",
            (body.kullanici_id,),
        )
        u = await ucur.fetchone()
        if not u:
            raise AppError(
                status_code=404,
                message="Kullanıcı bulunamadı.",
                reason="Projeye eklenmek istenen kullanıcı sistemde yok.",
                action="Geçerli bir ekip üyesi seçin.",
                code="USER_NOT_FOUND",
            )
        if not u["aktif_mi"]:
            raise AppError(
                status_code=400,
                message="Pasif kullanıcı projeye eklenemez.",
                reason="Yalnızca aktif kullanıcılar proje üyesi olabilir.",
                action="Önce kullanıcının hesabını yeniden açın.",
                code="INACTIVE_USER",
            )

        ecur = await conn.execute(
            """
            SELECT id FROM proje_uyesi
            WHERE proje_id = %s::uuid AND kullanici_id = %s::uuid AND ayrilma_tarihi IS NULL
            LIMIT 1
            """,
            (project_id, body.kullanici_id),
        )
        if await ecur.fetchone():
            raise AppError(
                status_code=409,
                message="Bu kullanıcı projede zaten etkin üye.",
                reason="Aynı kullanıcı aynı projede tek etkin üyeliğe sahip olabilir.",
                action="Üye listesini kontrol edin.",
                code="MEMBER_ALREADY_ACTIVE",
            )

        icur = await conn.execute(
            """
            INSERT INTO proje_uyesi (proje_id, kullanici_id, gorev_alani)
            VALUES (%s::uuid, %s::uuid, %s)
            RETURNING id, proje_id, kullanici_id, gorev_alani, atanma_tarihi
            """,
            (project_id, body.kullanici_id, body.gorev_alani.strip()),
        )
        m = await icur.fetchone()

    return {
        "id": str(m["id"]),
        "proje_id": str(m["proje_id"]),
        "kullanici_id": str(m["kullanici_id"]),
        "ad_soyad": u["ad_soyad"],
        "gorev_alani": m["gorev_alani"],
        "atanma_tarihi": m["atanma_tarihi"].isoformat(),
    }


@router.delete("/{project_id}/members/{user_id}")
async def remove_project_member(
    project_id: str,
    user_id: str,
    admin: CurrentUser = Depends(require_admin),
) -> dict:
    async with get_rls_conn(admin.id, admin.rol) as conn:
        await check_project_access(conn, project_id, admin, require_unarchived=True)
        cur = await conn.execute(
            """
            UPDATE proje_uyesi
            SET ayrilma_tarihi = NOW()
            WHERE proje_id = %s::uuid AND kullanici_id = %s::uuid AND ayrilma_tarihi IS NULL
            RETURNING id, ayrilma_tarihi
            """,
            (project_id, user_id),
        )
        row = await cur.fetchone()
        if not row:
            raise AppError(
                status_code=404,
                message="Etkin proje üyeliği bulunamadı.",
                reason="Bu kullanıcı bu projede etkin üye değil.",
                action="Proje üyeleri listesini kontrol edin.",
                code="MEMBER_NOT_FOUND",
            )
    await hub.broadcast(project_id, {"type": "project_updated"})
    return {
        "id": str(row["id"]),
        "ayrilma_tarihi": row["ayrilma_tarihi"].isoformat(),
        "message": "Üye projeden çıkarıldı (geçmiş kayıt korundu).",
    }
