from __future__ import annotations

from datetime import datetime, timezone
from typing import Any
from uuid import UUID

from fastapi import APIRouter, Depends, Query, Response, status
from pydantic import BaseModel, Field

from app.db import get_rls_conn
from app.deps import CurrentUser, check_project_access, get_current_user
from app.errors import AppError
from app.modules.realtime.hub import hub

router = APIRouter(tags=["cards"])

ALLOWED_TRANSITIONS: dict[str, list[str]] = {
    "Olusturuldu": ["Yapilacak", "Silindi"],
    "Yapilacak": ["Devam Ediyor", "Silindi"],
    "Devam Ediyor": ["Yapilacak", "Tamamlandi"],
    "Tamamlandi": ["Devam Ediyor", "Arsivlendi"],
    "Arsivlendi": ["Tamamlandi", "Silindi"],
}

STATUS_NORMALIZE = {
    "Yapılacak": "Yapilacak",
    "Yapilacak": "Yapilacak",
    "Devam Ediyor": "Devam Ediyor",
    "Tamamlandı": "Tamamlandi",
    "Tamamlandi": "Tamamlandi",
    "Arşivlendi": "Arsivlendi",
    "Arsivlendi": "Arsivlendi",
    "Oluşturuldu": "Olusturuldu",
    "Olusturuldu": "Olusturuldu",
    "Silindi": "Silindi",
}


class CardCreateRequest(BaseModel):
    baslik: str = Field(default="")
    not_metni: str = Field(default="")
    sorumlu_id: str | None = None
    son_tarih: datetime | None = None
    add_to_board: bool = True
    client_request_id: UUID | None = None


class CardUpdateRequest(BaseModel):
    baslik: str | None = None
    not_metni: str | None = None
    sorumlu_id: str | None = None
    clear_sorumlu: bool = False
    son_tarih: datetime | None = None
    clear_son_tarih: bool = False
    expected_version: int | None = None


class CardMoveRequest(BaseModel):
    hedef_durum: str | None = None
    hedef_sutun: str | None = None
    ust_sira: float | None = None
    alt_sira: float | None = None
    expected_version: int | None = None


class SubtaskCreateRequest(BaseModel):
    baslik: str = Field(default="")


class SubtaskUpdateRequest(BaseModel):
    baslik: str | None = None
    tamamlandi_mi: bool | None = None


class CommentCreateRequest(BaseModel):
    icerik: str = Field(default="")


class CommentUpdateRequest(BaseModel):
    icerik: str = Field(default="")


def _ensure_card_unarchived(card_or_flag: dict[str, Any] | bool, action_msg: str = "Değişiklik yapmak için önce kartı arşivden geri alın.") -> None:
    is_archived = bool(card_or_flag["arsivlendi_mi"]) if isinstance(card_or_flag, dict) else bool(card_or_flag)
    if is_archived:
        raise AppError(
            status_code=409,
            message="Arşivlenmiş kartta bu işlem yapılamaz; önce geri yüklenmelidir.",
            reason="Arşivli kartlar salt okunurdur.",
            action=action_msg,
            code="CARD_ARCHIVED",
        )


def _serialize_card(row: dict[str, Any]) -> dict[str, Any]:
    return {
        "id": str(row["id"]),
        "proje_id": str(row["proje_id"]),
        "sorumlu_id": str(row["sorumlu_id"]) if row.get("sorumlu_id") else None,
        "sorumlu_ad": row.get("sorumlu_ad"),
        "baslik": row["baslik"],
        "not_metni": row["not_metni"],
        "durum": row["durum"],
        "sutun": row["sutun"],
        "sira": float(row["sira"]),
        "versiyon": int(row["versiyon"]),
        "son_tarih": row["son_tarih"].isoformat() if row.get("son_tarih") else None,
        "olusturma_tarihi": row["olusturma_tarihi"].isoformat(),
        "arsivlendi_mi": bool(row["arsivlendi_mi"]),
        "client_request_id": str(row["client_request_id"]) if row.get("client_request_id") else None,
    }


async def _fetch_card(conn: Any, card_id: str) -> dict[str, Any]:
    cur = await conn.execute(
        """
        SELECT gk.*, k.ad_soyad AS sorumlu_ad
        FROM gorev_karti gk
        LEFT JOIN kullanici k ON k.id = gk.sorumlu_id
        WHERE gk.id = %s::uuid
        """,
        (card_id,),
    )
    card = await cur.fetchone()
    if not card:
        raise AppError(
            status_code=404,
            message="Görev kartı bulunamadı.",
            reason="İstenen görev kartı sistemde mevcut değil veya silinmiş.",
            action="Panoyu yenileyip tekrar kontrol edin.",
            code="CARD_NOT_FOUND",
        )
    return card


async def _maybe_notify_assignment(
    conn: Any,
    actor_id: str,
    sorumlu_id: str | None,
    card_id: str,
    card_title: str,
) -> None:
    if not sorumlu_id or str(sorumlu_id) == str(actor_id):
        return
    ucur = await conn.execute(
        "SELECT atama_bildirimi_acik FROM kullanici WHERE id = %s::uuid AND aktif_mi = TRUE",
        (sorumlu_id,),
    )
    urow = await ucur.fetchone()
    if urow and urow["atama_bildirimi_acik"]:
        await conn.execute(
            """
            INSERT INTO bildirim (kullanici_id, kart_id, tur, mesaj, okundu_mu)
            VALUES (%s::uuid, %s::uuid, 'atama', %s, FALSE)
            """,
            (sorumlu_id, card_id, f"Size yeni görev atandı: {card_title}"),
        )


@router.get("/projects/{project_id}/cards")
async def list_project_cards(
    project_id: str,
    assignee_id: str | None = Query(default=None),
    include_archived: bool = Query(default=False),
    user: CurrentUser = Depends(get_current_user),
) -> dict:
    async with get_rls_conn(user.id, user.rol) as conn:
        await check_project_access(conn, project_id, user)
        if assignee_id:
            cur = await conn.execute(
                """
                SELECT gk.*, k.ad_soyad AS sorumlu_ad,
                       (SELECT count(*) FROM alt_gorev ag WHERE ag.kart_id = gk.id) AS alt_gorev_sayisi,
                       (SELECT count(*) FROM alt_gorev ag WHERE ag.kart_id = gk.id AND ag.tamamlandi_mi = TRUE) AS tamamlanan_alt_gorev_sayisi,
                       (SELECT count(*) FROM yorum y WHERE y.kart_id = gk.id) AS yorum_sayisi
                FROM gorev_karti gk
                LEFT JOIN kullanici k ON k.id = gk.sorumlu_id
                WHERE gk.proje_id = %s::uuid
                  AND gk.sorumlu_id = %s::uuid
                  AND (%s OR gk.arsivlendi_mi = FALSE)
                ORDER BY gk.sira ASC, gk.olusturma_tarihi ASC
                """,
                (project_id, assignee_id, include_archived),
            )
        else:
            cur = await conn.execute(
                """
                SELECT gk.*, k.ad_soyad AS sorumlu_ad,
                       (SELECT count(*) FROM alt_gorev ag WHERE ag.kart_id = gk.id) AS alt_gorev_sayisi,
                       (SELECT count(*) FROM alt_gorev ag WHERE ag.kart_id = gk.id AND ag.tamamlandi_mi = TRUE) AS tamamlanan_alt_gorev_sayisi,
                       (SELECT count(*) FROM yorum y WHERE y.kart_id = gk.id) AS yorum_sayisi
                FROM gorev_karti gk
                LEFT JOIN kullanici k ON k.id = gk.sorumlu_id
                WHERE gk.proje_id = %s::uuid
                  AND (%s OR gk.arsivlendi_mi = FALSE)
                ORDER BY gk.sira ASC, gk.olusturma_tarihi ASC
                """,
                (project_id, include_archived),
            )
        rows = await cur.fetchall()

    items = []
    for r in rows:
        item = _serialize_card(r)
        item["alt_gorev_sayisi"] = int(r["alt_gorev_sayisi"])
        item["tamamlanan_alt_gorev_sayisi"] = int(r["tamamlanan_alt_gorev_sayisi"])
        item["yorum_sayisi"] = int(r["yorum_sayisi"])
        items.append(item)
    return {"items": items}


@router.post("/projects/{project_id}/cards", status_code=status.HTTP_201_CREATED)
async def create_card(
    project_id: str,
    body: CardCreateRequest,
    response: Response,
    user: CurrentUser = Depends(get_current_user),
) -> dict:
    baslik = (body.baslik or "").strip()
    if not baslik:
        raise AppError(
            status_code=400,
            message="Görev başlığı zorunludur.",
            reason="Boş başlıkla görev kartı oluşturulamaz.",
            action="En fazla 100 karakterlik bir görev başlığı girin.",
            code="CARD_TITLE_REQUIRED",
        )
    if len(baslik) > 100:
        raise AppError(
            status_code=400,
            message="Görev başlığı en fazla 100 karakter olabilir.",
            reason="Başlık uzunluk sınırını aşıyor.",
            action="Görev başlığını 100 karakter veya daha kısa olacak şekilde düzenleyin.",
            code="CARD_TITLE_TOO_LONG",
        )

    if body.son_tarih is not None:
        due = body.son_tarih if body.son_tarih.tzinfo else body.son_tarih.replace(tzinfo=timezone.utc)
        if due < datetime.now(timezone.utc):
            raise AppError(
                status_code=400,
                message="Son tarih geçmiş bir zaman olamaz.",
                reason="Yeni görev kartı için geçmiş tarih seçildi.",
                action="Şimdiki zamandan ileri bir son tarih seçin.",
                code="PAST_DUE_DATE",
            )

    durum = "Yapilacak" if body.add_to_board else "Olusturuldu"
    sutun = "Yapilacak" if body.add_to_board else None
    req_id = str(body.client_request_id) if body.client_request_id else None

    created_new = False
    async with get_rls_conn(user.id, user.rol) as conn:
        await check_project_access(conn, project_id, user, require_member=True, require_unarchived=True)

        if req_id:
            ecur = await conn.execute(
                """
                SELECT gk.*, k.ad_soyad AS sorumlu_ad
                FROM gorev_karti gk
                LEFT JOIN kullanici k ON k.id = gk.sorumlu_id
                WHERE gk.client_request_id = %s::uuid AND gk.proje_id = %s::uuid
                """,
                (req_id, project_id),
            )
            existing = await ecur.fetchone()
            if existing:
                response.status_code = status.HTTP_200_OK
                return _serialize_card(existing)

        if body.sorumlu_id:
            vcur = await conn.execute(
                "SELECT fn_sorumlu_gecerli_mi(%s::uuid, %s::uuid) AS ok",
                (project_id, body.sorumlu_id),
            )
            if not (await vcur.fetchone())["ok"]:
                raise AppError(
                    status_code=400,
                    message="Sorumlu yalnızca aktif ve bu projenin etkin bir Proje Üyesi veya Yönetici olabilir.",
                    reason="Seçilen kullanıcı pasif veya bu projenin üyesi değil.",
                    action="Projenin etkin üyelerinden birini seçin veya sahipsiz bırakın.",
                    code="INVALID_ASSIGNEE",
                )

        mcur = await conn.execute(
            """
            SELECT COALESCE(MAX(sira), 0.0) + 1000.0 AS next_sira
            FROM gorev_karti
            WHERE proje_id = %s::uuid AND sutun IS NOT DISTINCT FROM %s AND arsivlendi_mi = FALSE
            """,
            (project_id, sutun),
        )
        next_sira = float((await mcur.fetchone())["next_sira"])

        if req_id:
            icur = await conn.execute(
                """
                INSERT INTO gorev_karti (
                    proje_id, sorumlu_id, baslik, not_metni, durum, sutun, sira, son_tarih, client_request_id
                )
                VALUES (%s::uuid, %s::uuid, %s, %s, %s, %s, %s, %s, %s::uuid)
                ON CONFLICT (client_request_id) DO NOTHING
                RETURNING id
                """,
                (
                    project_id,
                    body.sorumlu_id,
                    baslik,
                    (body.not_metni or "").strip(),
                    durum,
                    sutun,
                    next_sira,
                    body.son_tarih,
                    req_id,
                ),
            )
            inserted = await icur.fetchone()
            if inserted:
                created_new = True
                card = await _fetch_card(conn, str(inserted["id"]))
            else:
                ecur2 = await conn.execute(
                    """
                    SELECT gk.*, k.ad_soyad AS sorumlu_ad
                    FROM gorev_karti gk
                    LEFT JOIN kullanici k ON k.id = gk.sorumlu_id
                    WHERE gk.client_request_id = %s::uuid AND gk.proje_id = %s::uuid
                    """,
                    (req_id, project_id),
                )
                card = await ecur2.fetchone()
                if not card:
                    raise AppError(
                        status_code=409,
                        message="Bu istek kimliği başka bir projede zaten kullanılmış.",
                        reason="Tekil istemci istek kimliği çakıştı.",
                        action="Sayfayı yenileyip yeni bir istek kimliği ile tekrar deneyin.",
                        code="UNIQUE_CONFLICT",
                    )
                response.status_code = status.HTTP_200_OK
        else:
            icur = await conn.execute(
                """
                INSERT INTO gorev_karti (
                    proje_id, sorumlu_id, baslik, not_metni, durum, sutun, sira, son_tarih
                )
                VALUES (%s::uuid, %s::uuid, %s, %s, %s, %s, %s, %s)
                RETURNING id
                """,
                (
                    project_id,
                    body.sorumlu_id,
                    baslik,
                    (body.not_metni or "").strip(),
                    durum,
                    sutun,
                    next_sira,
                    body.son_tarih,
                ),
            )
            inserted = await icur.fetchone()
            created_new = True
            card = await _fetch_card(conn, str(inserted["id"]))

        if created_new:
            await _maybe_notify_assignment(conn, user.id, body.sorumlu_id, str(card["id"]), card["baslik"])

    serialized = _serialize_card(card)
    if created_new:
        await hub.broadcast(project_id, {"type": "card_created", "card": serialized})
    return serialized


@router.post("/cards/{card_id}/add-to-board")
async def add_card_to_board(
    card_id: str,
    user: CurrentUser = Depends(get_current_user),
) -> dict:
    async with get_rls_conn(user.id, user.rol) as conn:
        card = await _fetch_card(conn, card_id)
        project_id = str(card["proje_id"])
        await check_project_access(conn, project_id, user, require_member=True, require_unarchived=True)
        if card["durum"] != "Olusturuldu":
            raise AppError(
                status_code=409,
                message="Yalnızca 'Oluşturuldu' durumundaki kartlar panoya eklenebilir.",
                reason=f"Kart şu anda '{card['durum']}' durumundadır.",
                action="Kart zaten panoda veya arşivde bulunuyor.",
                code="INVALID_STATE_TRANSITION",
            )
        mcur = await conn.execute(
            """
            SELECT COALESCE(MAX(sira), 0.0) + 1000.0 AS next_sira
            FROM gorev_karti
            WHERE proje_id = %s::uuid AND sutun = 'Yapilacak' AND arsivlendi_mi = FALSE
            """,
            (project_id,),
        )
        next_sira = float((await mcur.fetchone())["next_sira"])
        ucur = await conn.execute(
            """
            UPDATE gorev_karti
            SET durum = 'Yapilacak', sutun = 'Yapilacak', sira = %s
            WHERE id = %s::uuid AND durum = 'Olusturuldu'
            RETURNING id
            """,
            (next_sira, card_id),
        )
        if not await ucur.fetchone():
            raise AppError(
                status_code=409,
                message="Yalnızca 'Oluşturuldu' durumundaki kartlar panoya eklenebilir.",
                reason="Kart durumu eşzamanlı olarak değişmiş.",
                action="Panoyu yenileyip kartın güncel durumunu kontrol edin.",
                code="INVALID_STATE_TRANSITION",
            )
        updated = await _fetch_card(conn, card_id)

    serialized = _serialize_card(updated)
    await hub.broadcast(project_id, {"type": "card_moved", "card": serialized})
    return serialized


@router.get("/cards/{card_id}")
async def get_card(
    card_id: str,
    user: CurrentUser = Depends(get_current_user),
) -> dict:
    async with get_rls_conn(user.id, user.rol) as conn:
        card = await _fetch_card(conn, card_id)
        scur = await conn.execute(
            "SELECT id, kart_id, baslik, tamamlandi_mi FROM alt_gorev WHERE kart_id = %s::uuid ORDER BY id ASC",
            (card_id,),
        )
        subtasks = await scur.fetchall()
        ccur = await conn.execute(
            """
            SELECT y.id, y.kart_id, y.yazan_id, y.icerik, y.tarih, k.ad_soyad AS yazan_ad
            FROM yorum y
            JOIN kullanici k ON k.id = y.yazan_id
            WHERE y.kart_id = %s::uuid
            ORDER BY y.tarih ASC
            """,
            (card_id,),
        )
        comments = await ccur.fetchall()

    result = _serialize_card(card)
    result["izinli_gecisler"] = ALLOWED_TRANSITIONS.get(card["durum"], [])
    result["alt_gorevler"] = [
        {
            "id": str(s["id"]),
            "kart_id": str(s["kart_id"]),
            "baslik": s["baslik"],
            "tamamlandi_mi": bool(s["tamamlandi_mi"]),
        }
        for s in subtasks
    ]
    result["yorumlar"] = [
        {
            "id": str(c["id"]),
            "kart_id": str(c["kart_id"]),
            "yazan_id": str(c["yazan_id"]),
            "yazan_ad": c["yazan_ad"],
            "icerik": c["icerik"],
            "tarih": c["tarih"].isoformat(),
        }
        for c in comments
    ]
    return result


@router.patch("/cards/{card_id}")
async def update_card(
    card_id: str,
    body: CardUpdateRequest,
    user: CurrentUser = Depends(get_current_user),
) -> dict:
    async with get_rls_conn(user.id, user.rol) as conn:
        card = await _fetch_card(conn, card_id)
        project_id = str(card["proje_id"])
        await check_project_access(conn, project_id, user, require_member=True, require_unarchived=True)

        if card["durum"] == "Arsivlendi":
            raise AppError(
                status_code=409,
                message="Arşivlenmiş kart düzenlenemez; önce geri yüklenmelidir.",
                reason="Arşivli kartlar salt okunurdur.",
                action="Düzenlemek için önce 'Geri al' işlemini kullanın.",
                code="CARD_ARCHIVED",
            )

        if body.expected_version is not None and int(card["versiyon"]) != int(body.expected_version):
            raise AppError(
                status_code=409,
                message="Kart başka bir kullanıcı tarafından güncellenmiş.",
                reason="Gönderilen sürüm numarası güncel kayıtla uyuşmuyor.",
                action="Güncel kart bilgilerini inceleyip işleminizi tekrar deneyin.",
                code="VERSION_CONFLICT",
                extra={"current_card": _serialize_card(card)},
            )

        new_baslik = body.baslik.strip() if body.baslik is not None else card["baslik"]
        if not new_baslik or len(new_baslik) > 100:
            raise AppError(
                status_code=400,
                message="Görev başlığı 1 ile 100 karakter arasında olmalıdır.",
                reason="Başlık boş veya 100 karakterden uzun.",
                action="Geçerli bir başlık girip tekrar deneyin.",
                code="INVALID_CARD_TITLE",
            )

        new_not = body.not_metni.strip() if body.not_metni is not None else card["not_metni"]
        if body.clear_sorumlu:
            new_sorumlu = None
        elif body.sorumlu_id is not None:
            new_sorumlu = body.sorumlu_id
        else:
            new_sorumlu = str(card["sorumlu_id"]) if card["sorumlu_id"] else None

        if new_sorumlu is not None and new_sorumlu != (str(card["sorumlu_id"]) if card["sorumlu_id"] else None):
            vcur = await conn.execute(
                "SELECT fn_sorumlu_gecerli_mi(%s::uuid, %s::uuid) AS ok",
                (project_id, new_sorumlu),
            )
            if not (await vcur.fetchone())["ok"]:
                raise AppError(
                    status_code=400,
                    message="Sorumlu yalnızca aktif ve bu projenin etkin bir Proje Üyesi veya Yönetici olabilir.",
                    reason="Seçilen kullanıcı pasif veya bu projenin üyesi değil.",
                    action="Projenin etkin üyelerinden birini seçin.",
                    code="INVALID_ASSIGNEE",
                )

        if body.clear_son_tarih:
            new_son_tarih = None
        elif body.son_tarih is not None:
            due = body.son_tarih if body.son_tarih.tzinfo else body.son_tarih.replace(tzinfo=timezone.utc)
            old_due = card["son_tarih"]
            if old_due is not None and old_due.tzinfo is None:
                old_due = old_due.replace(tzinfo=timezone.utc)
            if (old_due is None or due != old_due) and due < datetime.now(timezone.utc):
                raise AppError(
                    status_code=400,
                    message="Son tarih geçmiş bir zaman olamaz.",
                    reason="Görev kartı için geçmiş tarih seçildi.",
                    action="Şimdiki zamandan ileri bir son tarih seçin.",
                    code="PAST_DUE_DATE",
                )
            new_son_tarih = body.son_tarih
        else:
            new_son_tarih = card["son_tarih"]

        ucur = await conn.execute(
            """
            UPDATE gorev_karti
            SET baslik = %s,
                not_metni = %s,
                sorumlu_id = %s::uuid,
                son_tarih = %s
            WHERE id = %s::uuid AND versiyon = %s
            RETURNING id
            """,
            (new_baslik, new_not, new_sorumlu, new_son_tarih, card_id, int(card["versiyon"])),
        )
        if not await ucur.fetchone():
            fresh = await _fetch_card(conn, card_id)
            raise AppError(
                status_code=409,
                message="Kart başka bir kullanıcı tarafından güncellenmiş.",
                reason="Eşzamanlı güncelleme çakışması oluştu.",
                action="Güncel kart bilgilerini inceleyip tekrar deneyin.",
                code="VERSION_CONFLICT",
                extra={"current_card": _serialize_card(fresh)},
            )

        updated = await _fetch_card(conn, card_id)
        old_sorumlu = str(card["sorumlu_id"]) if card["sorumlu_id"] else None
        if new_sorumlu and new_sorumlu != old_sorumlu:
            await _maybe_notify_assignment(conn, user.id, new_sorumlu, card_id, updated["baslik"])

    serialized = _serialize_card(updated)
    await hub.broadcast(project_id, {"type": "card_updated", "card": serialized})
    return serialized


@router.post("/cards/{card_id}/move")
async def move_card(
    card_id: str,
    body: CardMoveRequest,
    user: CurrentUser = Depends(get_current_user),
) -> dict:
    raw_target = body.hedef_durum or body.hedef_sutun
    if not raw_target or raw_target not in STATUS_NORMALIZE:
        raise AppError(
            status_code=400,
            message="Geçerli bir hedef sütun veya durum belirtilmelidir.",
            reason="Hedef sütun değeri tanınmıyor.",
            action="'Yapilacak', 'Devam Ediyor' veya 'Tamamlandi' değerlerinden birini gönderin.",
            code="INVALID_TARGET_COLUMN",
        )
    target_durum = STATUS_NORMALIZE[raw_target]
    if target_durum not in ("Yapilacak", "Devam Ediyor", "Tamamlandi"):
        raise AppError(
            status_code=400,
            message="Taşıma yalnızca pano sütunlarına (Yapılacak, Devam Ediyor, Tamamlandı) yapılabilir.",
            reason="Arşivleme veya silme için ilgili uç noktalar kullanılmalıdır.",
            action="Geçerli bir pano sütunu seçin.",
            code="INVALID_TARGET_COLUMN",
        )

    async with get_rls_conn(user.id, user.rol) as conn:
        card = await _fetch_card(conn, card_id)
        project_id = str(card["proje_id"])
        await check_project_access(conn, project_id, user, require_member=True, require_unarchived=True)

        if body.expected_version is not None and int(card["versiyon"]) != int(body.expected_version):
            raise AppError(
                status_code=409,
                message="Kart başka bir kullanıcı tarafından taşınmış veya güncellenmiş.",
                reason="Gönderilen sürüm numarası güncel kayıtla uyuşmuyor.",
                action="Pano güncel konumla yenilendi; yeni konumu kontrol edin.",
                code="VERSION_CONFLICT",
                extra={"current_card": _serialize_card(card)},
            )

        if body.ust_sira is not None or body.alt_sira is not None:
            scur = await conn.execute(
                "SELECT fn_gorev_karti_hesapla_sira(%s::uuid, %s, %s, %s) AS yeni_sira",
                (project_id, target_durum, body.ust_sira, body.alt_sira),
            )
            new_sira = float((await scur.fetchone())["yeni_sira"])
        else:
            mcur = await conn.execute(
                """
                SELECT COALESCE(MAX(sira), 0.0) + 1000.0 AS yeni_sira
                FROM gorev_karti
                WHERE proje_id = %s::uuid AND sutun = %s AND arsivlendi_mi = FALSE AND id <> %s::uuid
                """,
                (project_id, target_durum, card_id),
            )
            new_sira = float((await mcur.fetchone())["yeni_sira"])

        ucur = await conn.execute(
            """
            UPDATE gorev_karti
            SET durum = %s, sutun = %s, sira = %s
            WHERE id = %s::uuid AND versiyon = %s
            RETURNING id
            """,
            (target_durum, target_durum, new_sira, card_id, int(card["versiyon"])),
        )
        if not await ucur.fetchone():
            fresh = await _fetch_card(conn, card_id)
            raise AppError(
                status_code=409,
                message="Kart başka bir kullanıcı tarafından taşınmış.",
                reason="Eşzamanlı taşıma çakışması oluştu.",
                action="Güncel kart konumunu kontrol edin.",
                code="VERSION_CONFLICT",
                extra={"current_card": _serialize_card(fresh)},
            )

        updated = await _fetch_card(conn, card_id)

    serialized = _serialize_card(updated)
    await hub.broadcast(project_id, {"type": "card_moved", "card": serialized})
    return serialized


@router.post("/cards/{card_id}/claim")
async def claim_card(
    card_id: str,
    user: CurrentUser = Depends(get_current_user),
) -> dict:
    async with get_rls_conn(user.id, user.rol) as conn:
        card = await _fetch_card(conn, card_id)
        project_id = str(card["proje_id"])
        await check_project_access(conn, project_id, user, require_member=True, require_unarchived=True)
        _ensure_card_unarchived(card, "Kartı geri aldıktan sonra üstlenebilirsiniz.")

        ccur = await conn.execute(
            "SELECT id FROM fn_gorev_karti_ustlen(%s::uuid, %s::uuid)",
            (card_id, user.id),
        )
        claimed = await ccur.fetchone()
        if not claimed:
            fresh = await _fetch_card(conn, card_id)
            raise AppError(
                status_code=409,
                message="Bu iş az önce alındı.",
                reason=f"Görev kartı şu anda '{fresh['sorumlu_ad'] or 'başka bir üye'}' tarafından üstlenilmiş.",
                action="Panodaki diğer sahipsiz işlerden birini seçebilirsiniz.",
                code="CARD_ALREADY_CLAIMED",
                extra={
                    "sorumlu_id": str(fresh["sorumlu_id"]) if fresh["sorumlu_id"] else None,
                    "sorumlu_ad": fresh["sorumlu_ad"],
                    "current_card": _serialize_card(fresh),
                },
            )
        updated = await _fetch_card(conn, card_id)

    serialized = _serialize_card(updated)
    await hub.broadcast(project_id, {"type": "card_claimed", "card": serialized})
    return serialized


@router.post("/cards/{card_id}/archive")
async def archive_card(
    card_id: str,
    user: CurrentUser = Depends(get_current_user),
) -> dict:
    async with get_rls_conn(user.id, user.rol) as conn:
        card = await _fetch_card(conn, card_id)
        project_id = str(card["proje_id"])
        await check_project_access(conn, project_id, user, require_member=True, require_unarchived=True)

        await conn.execute(
            "UPDATE gorev_karti SET durum = 'Arsivlendi' WHERE id = %s::uuid",
            (card_id,),
        )
        updated = await _fetch_card(conn, card_id)

    serialized = _serialize_card(updated)
    await hub.broadcast(project_id, {"type": "card_archived", "card": serialized})
    return serialized


@router.post("/cards/{card_id}/restore")
async def restore_card(
    card_id: str,
    user: CurrentUser = Depends(get_current_user),
) -> dict:
    async with get_rls_conn(user.id, user.rol) as conn:
        card = await _fetch_card(conn, card_id)
        project_id = str(card["proje_id"])
        await check_project_access(conn, project_id, user, require_member=True, require_unarchived=True)

        if card["durum"] != "Arsivlendi":
            raise AppError(
                status_code=409,
                message="Yalnızca arşivlenmiş kartlar geri alınabilir.",
                reason=f"Kart şu anda '{card['durum']}' durumundadır.",
                action="Arşiv sekmesinden bir kart seçin.",
                code="NOT_ARCHIVED",
            )

        await conn.execute(
            "UPDATE gorev_karti SET durum = 'Tamamlandi' WHERE id = %s::uuid",
            (card_id,),
        )
        updated = await _fetch_card(conn, card_id)

    serialized = _serialize_card(updated)
    await hub.broadcast(project_id, {"type": "card_restored", "card": serialized})
    return serialized


@router.delete("/cards/{card_id}")
async def delete_card(
    card_id: str,
    user: CurrentUser = Depends(get_current_user),
) -> dict:
    async with get_rls_conn(user.id, user.rol) as conn:
        card = await _fetch_card(conn, card_id)
        project_id = str(card["proje_id"])
        await check_project_access(conn, project_id, user, require_member=True, require_unarchived=True)

        await conn.execute("DELETE FROM gorev_karti WHERE id = %s::uuid", (card_id,))

    await hub.broadcast(project_id, {"type": "card_deleted", "card_id": card_id})
    return {"id": card_id, "message": "Görev kartı ve bağlı alt görev/yorum kayıtları kalıcı olarak silindi."}


@router.post("/cards/{card_id}/subtasks", status_code=status.HTTP_201_CREATED)
async def create_subtask(
    card_id: str,
    body: SubtaskCreateRequest,
    user: CurrentUser = Depends(get_current_user),
) -> dict:
    baslik = (body.baslik or "").strip()
    if not baslik or len(baslik) > 200:
        raise AppError(
            status_code=400,
            message="Alt görev başlığı 1 ile 200 karakter arasında olmalıdır.",
            reason="Alt görev başlığı boş veya izin verilen sınırdan uzun.",
            action="Geçerli bir alt görev başlığı girin.",
            code="INVALID_SUBTASK_TITLE",
        )

    async with get_rls_conn(user.id, user.rol) as conn:
        card = await _fetch_card(conn, card_id)
        await check_project_access(conn, str(card["proje_id"]), user, require_member=True, require_unarchived=True)
        _ensure_card_unarchived(card, "Alt görev eklemek için önce kartı arşivden geri alın.")
        cur = await conn.execute(
            """
            INSERT INTO alt_gorev (kart_id, baslik, tamamlandi_mi)
            VALUES (%s::uuid, %s, FALSE)
            RETURNING id, kart_id, baslik, tamamlandi_mi
            """,
            (card_id, baslik),
        )
        s = await cur.fetchone()

    return {
        "id": str(s["id"]),
        "kart_id": str(s["kart_id"]),
        "baslik": s["baslik"],
        "tamamlandi_mi": bool(s["tamamlandi_mi"]),
    }


@router.patch("/subtasks/{subtask_id}")
async def update_subtask(
    subtask_id: str,
    body: SubtaskUpdateRequest,
    user: CurrentUser = Depends(get_current_user),
) -> dict:
    async with get_rls_conn(user.id, user.rol) as conn:
        cur = await conn.execute(
            """
            SELECT ag.id, ag.kart_id, ag.baslik, ag.tamamlandi_mi, gk.proje_id, gk.arsivlendi_mi
            FROM alt_gorev ag
            JOIN gorev_karti gk ON gk.id = ag.kart_id
            WHERE ag.id = %s::uuid
            """,
            (subtask_id,),
        )
        existing = await cur.fetchone()
        if not existing:
            raise AppError(
                status_code=404,
                message="Alt görev bulunamadı.",
                reason="İstenen alt görev kaydı mevcut değil.",
                action="Kart detayını yenileyin.",
                code="SUBTASK_NOT_FOUND",
            )
        await check_project_access(conn, str(existing["proje_id"]), user, require_member=True, require_unarchived=True)
        _ensure_card_unarchived(existing)

        new_baslik = body.baslik.strip() if body.baslik is not None else existing["baslik"]
        if not new_baslik or len(new_baslik) > 200:
            raise AppError(
                status_code=400,
                message="Alt görev başlığı geçersiz.",
                reason="Başlık 1 ile 200 karakter arasında olmalıdır.",
                action="Geçerli bir başlık girin.",
                code="INVALID_SUBTASK_TITLE",
            )
        new_done = body.tamamlandi_mi if body.tamamlandi_mi is not None else bool(existing["tamamlandi_mi"])

        ucur = await conn.execute(
            """
            UPDATE alt_gorev
            SET baslik = %s, tamamlandi_mi = %s
            WHERE id = %s::uuid
            RETURNING id, kart_id, baslik, tamamlandi_mi
            """,
            (new_baslik, new_done, subtask_id),
        )
        s = await ucur.fetchone()

    return {
        "id": str(s["id"]),
        "kart_id": str(s["kart_id"]),
        "baslik": s["baslik"],
        "tamamlandi_mi": bool(s["tamamlandi_mi"]),
    }


@router.delete("/subtasks/{subtask_id}")
async def delete_subtask(
    subtask_id: str,
    user: CurrentUser = Depends(get_current_user),
) -> dict:
    async with get_rls_conn(user.id, user.rol) as conn:
        cur = await conn.execute(
            """
            SELECT ag.id, gk.proje_id, gk.arsivlendi_mi
            FROM alt_gorev ag
            JOIN gorev_karti gk ON gk.id = ag.kart_id
            WHERE ag.id = %s::uuid
            """,
            (subtask_id,),
        )
        existing = await cur.fetchone()
        if not existing:
            raise AppError(
                status_code=404,
                message="Alt görev bulunamadı.",
                reason="Silinmek istenen alt görev mevcut değil.",
                action="Kart detayını yenileyin.",
                code="SUBTASK_NOT_FOUND",
            )
        await check_project_access(conn, str(existing["proje_id"]), user, require_member=True, require_unarchived=True)
        _ensure_card_unarchived(existing)
        await conn.execute("DELETE FROM alt_gorev WHERE id = %s::uuid", (subtask_id,))
    return {"id": subtask_id, "message": "Alt görev silindi."}


@router.post("/cards/{card_id}/comments", status_code=status.HTTP_201_CREATED)
async def create_comment(
    card_id: str,
    body: CommentCreateRequest,
    user: CurrentUser = Depends(get_current_user),
) -> dict:
    icerik = (body.icerik or "").strip()
    if not icerik or len(icerik) > 500:
        raise AppError(
            status_code=400,
            message="Yorum metni 1 ile 500 karakter arasında olmalıdır.",
            reason="Yorum boş veya 500 karakter sınırını aşıyor.",
            action="Geçerli uzunlukta bir yorum yazıp tekrar deneyin.",
            code="INVALID_COMMENT",
        )

    async with get_rls_conn(user.id, user.rol) as conn:
        card = await _fetch_card(conn, card_id)
        await check_project_access(conn, str(card["proje_id"]), user, require_member=True, require_unarchived=True)
        _ensure_card_unarchived(card, "Yorum yazmak için önce kartı arşivden geri alın.")
        cur = await conn.execute(
            """
            INSERT INTO yorum (kart_id, yazan_id, icerik)
            VALUES (%s::uuid, %s::uuid, %s)
            RETURNING id, kart_id, yazan_id, icerik, tarih
            """,
            (card_id, user.id, icerik),
        )
        c = await cur.fetchone()

    return {
        "id": str(c["id"]),
        "kart_id": str(c["kart_id"]),
        "yazan_id": str(c["yazan_id"]),
        "yazan_ad": user.ad_soyad,
        "icerik": c["icerik"],
        "tarih": c["tarih"].isoformat(),
    }


@router.patch("/comments/{comment_id}")
async def update_comment(
    comment_id: str,
    body: CommentUpdateRequest,
    user: CurrentUser = Depends(get_current_user),
) -> dict:
    icerik = (body.icerik or "").strip()
    if not icerik or len(icerik) > 500:
        raise AppError(
            status_code=400,
            message="Yorum metni 1 ile 500 karakter arasında olmalıdır.",
            reason="Yorum boş veya 500 karakter sınırını aşıyor.",
            action="Geçerli uzunlukta bir yorum yazın.",
            code="INVALID_COMMENT",
        )

    async with get_rls_conn(user.id, user.rol) as conn:
        cur = await conn.execute(
            """
            SELECT y.id, y.yazan_id, gk.proje_id, gk.arsivlendi_mi
            FROM yorum y
            JOIN gorev_karti gk ON gk.id = y.kart_id
            WHERE y.id = %s::uuid
            """,
            (comment_id,),
        )
        existing = await cur.fetchone()
        if not existing:
            raise AppError(
                status_code=404,
                message="Yorum bulunamadı.",
                reason="Düzenlenmek istenen yorum mevcut değil.",
                action="Kart detayını yenileyin.",
                code="COMMENT_NOT_FOUND",
            )
        await check_project_access(conn, str(existing["proje_id"]), user, require_member=True, require_unarchived=True)
        _ensure_card_unarchived(existing)
        if str(existing["yazan_id"]) != user.id:
            raise AppError(
                status_code=403,
                message="Yalnızca kendi yorumunuzu düzenleyebilirsiniz.",
                reason="Bu yorum başka bir kullanıcıya aittir.",
                action="Sadece kendi eklediğiniz yorumlarda değişiklik yapabilirsiniz.",
                code="COMMENT_OWNER_REQUIRED",
            )

        ucur = await conn.execute(
            """
            UPDATE yorum
            SET icerik = %s
            WHERE id = %s::uuid
            RETURNING id, kart_id, yazan_id, icerik, tarih
            """,
            (icerik, comment_id),
        )
        c = await ucur.fetchone()

    return {
        "id": str(c["id"]),
        "kart_id": str(c["kart_id"]),
        "yazan_id": str(c["yazan_id"]),
        "yazan_ad": user.ad_soyad,
        "icerik": c["icerik"],
        "tarih": c["tarih"].isoformat(),
    }


@router.delete("/comments/{comment_id}")
async def delete_comment(
    comment_id: str,
    user: CurrentUser = Depends(get_current_user),
) -> dict:
    async with get_rls_conn(user.id, user.rol) as conn:
        cur = await conn.execute(
            """
            SELECT y.id, y.yazan_id, gk.proje_id, gk.arsivlendi_mi
            FROM yorum y
            JOIN gorev_karti gk ON gk.id = y.kart_id
            WHERE y.id = %s::uuid
            """,
            (comment_id,),
        )
        existing = await cur.fetchone()
        if not existing:
            raise AppError(
                status_code=404,
                message="Yorum bulunamadı.",
                reason="Silinmek istenen yorum mevcut değil.",
                action="Kart detayını yenileyin.",
                code="COMMENT_NOT_FOUND",
            )
        await check_project_access(conn, str(existing["proje_id"]), user, require_member=True, require_unarchived=True)
        _ensure_card_unarchived(existing)
        if str(existing["yazan_id"]) != user.id:
            raise AppError(
                status_code=403,
                message="Yalnızca kendi yorumunuzu silebilirsiniz.",
                reason="Bu yorum başka bir kullanıcıya aittir.",
                action="Sadece kendi eklediğiniz yorumları silebilirsiniz.",
                code="COMMENT_OWNER_REQUIRED",
            )
        await conn.execute("DELETE FROM yorum WHERE id = %s::uuid", (comment_id,))
    return {"id": comment_id, "message": "Yorum silindi."}
