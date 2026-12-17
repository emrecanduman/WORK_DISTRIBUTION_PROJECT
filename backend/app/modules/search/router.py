from __future__ import annotations

from fastapi import APIRouter, Depends, Query

from app.db import get_rls_conn
from app.deps import CurrentUser, get_current_user
from app.errors import AppError

router = APIRouter(prefix="/search", tags=["search"])


@router.get("")
async def search(
    q: str = Query(default=""),
    scope: str = Query(default="all"),
    user: CurrentUser = Depends(get_current_user),
) -> dict:
    term = (q or "").strip()
    if not term:
        raise AppError(
            status_code=400,
            message="Arama kelimesi boş olamaz.",
            reason="Arama yapabilmek için en az bir karakter girilmelidir.",
            action="Aramak istediğiniz proje veya görev kelimesini yazın.",
            code="EMPTY_SEARCH_QUERY",
        )
    if scope not in ("all", "cards", "projects", "archive"):
        raise AppError(
            status_code=400,
            message="Geçersiz arama kapsamı.",
            reason="Kapsam yalnızca 'all', 'cards', 'projects' veya 'archive' olabilir.",
            action="Geçerli bir sekme seçip tekrar deneyin.",
            code="INVALID_SEARCH_SCOPE",
        )

    escaped = term.replace("\\", "\\\\").replace("%", "\\%").replace("_", "\\_")
    pattern = f"%{escaped}%"
    cards_res: list[dict] = []
    projects_res: list[dict] = []

    async with get_rls_conn(user.id, user.rol) as conn:
        if scope in ("all", "cards", "archive"):
            if scope == "archive":
                card_sql = """
                    SELECT gk.id, gk.proje_id, p.baslik AS proje_baslik, gk.baslik, gk.not_metni,
                           gk.durum, gk.sutun, gk.son_tarih, gk.arsivlendi_mi, gk.sorumlu_id,
                           k.ad_soyad AS sorumlu_ad
                    FROM gorev_karti gk
                    JOIN proje p ON p.id = gk.proje_id
                    LEFT JOIN kullanici k ON k.id = gk.sorumlu_id
                    WHERE (gk.arsivlendi_mi = TRUE OR p.arsivlendi_mi = TRUE)
                      AND (gk.baslik ILIKE %s ESCAPE '\' OR gk.not_metni ILIKE %s ESCAPE '\')
                    ORDER BY gk.olusturma_tarihi DESC
                    LIMIT 50
                """
            elif scope == "cards":
                card_sql = """
                    SELECT gk.id, gk.proje_id, p.baslik AS proje_baslik, gk.baslik, gk.not_metni,
                           gk.durum, gk.sutun, gk.son_tarih, gk.arsivlendi_mi, gk.sorumlu_id,
                           k.ad_soyad AS sorumlu_ad
                    FROM gorev_karti gk
                    JOIN proje p ON p.id = gk.proje_id
                    LEFT JOIN kullanici k ON k.id = gk.sorumlu_id
                    WHERE gk.arsivlendi_mi = FALSE
                      AND p.arsivlendi_mi = FALSE
                      AND (gk.baslik ILIKE %s ESCAPE '\' OR gk.not_metni ILIKE %s ESCAPE '\')
                    ORDER BY gk.olusturma_tarihi DESC
                    LIMIT 50
                """
            else:
                card_sql = """
                    SELECT gk.id, gk.proje_id, p.baslik AS proje_baslik, gk.baslik, gk.not_metni,
                           gk.durum, gk.sutun, gk.son_tarih, gk.arsivlendi_mi, gk.sorumlu_id,
                           k.ad_soyad AS sorumlu_ad
                    FROM gorev_karti gk
                    JOIN proje p ON p.id = gk.proje_id
                    LEFT JOIN kullanici k ON k.id = gk.sorumlu_id
                    WHERE (gk.baslik ILIKE %s ESCAPE '\' OR gk.not_metni ILIKE %s ESCAPE '\')
                    ORDER BY gk.olusturma_tarihi DESC
                    LIMIT 50
                """
            ccur = await conn.execute(card_sql, (pattern, pattern))
            for r in await ccur.fetchall():
                cards_res.append(
                    {
                        "id": str(r["id"]),
                        "proje_id": str(r["proje_id"]),
                        "proje_baslik": r["proje_baslik"],
                        "baslik": r["baslik"],
                        "not_metni": r["not_metni"],
                        "durum": r["durum"],
                        "sutun": r["sutun"],
                        "son_tarih": r["son_tarih"].isoformat() if r["son_tarih"] else None,
                        "arsivlendi_mi": bool(r["arsivlendi_mi"]),
                        "sorumlu_id": str(r["sorumlu_id"]) if r["sorumlu_id"] else None,
                        "sorumlu_ad": r["sorumlu_ad"],
                    }
                )

        if scope in ("all", "projects", "archive"):
            if scope == "archive":
                proj_sql = """
                    SELECT id, baslik, amac_konu, arsivlendi_mi, olusturma_tarihi
                    FROM proje
                    WHERE arsivlendi_mi = TRUE
                      AND (baslik ILIKE %s ESCAPE '\' OR amac_konu ILIKE %s ESCAPE '\')
                    ORDER BY olusturma_tarihi DESC
                    LIMIT 30
                """
            elif scope == "projects":
                proj_sql = """
                    SELECT id, baslik, amac_konu, arsivlendi_mi, olusturma_tarihi
                    FROM proje
                    WHERE arsivlendi_mi = FALSE
                      AND (baslik ILIKE %s ESCAPE '\' OR amac_konu ILIKE %s ESCAPE '\')
                    ORDER BY olusturma_tarihi DESC
                    LIMIT 30
                """
            else:
                proj_sql = """
                    SELECT id, baslik, amac_konu, arsivlendi_mi, olusturma_tarihi
                    FROM proje
                    WHERE (baslik ILIKE %s ESCAPE '\' OR amac_konu ILIKE %s ESCAPE '\')
                    ORDER BY olusturma_tarihi DESC
                    LIMIT 30
                """
            pcur = await conn.execute(proj_sql, (pattern, pattern))
            for r in await pcur.fetchall():
                projects_res.append(
                    {
                        "id": str(r["id"]),
                        "baslik": r["baslik"],
                        "amac_konu": r["amac_konu"],
                        "arsivlendi_mi": bool(r["arsivlendi_mi"]),
                        "olusturma_tarihi": r["olusturma_tarihi"].isoformat(),
                    }
                )

    return {
        "q": term,
        "scope": scope,
        "cards": cards_res,
        "projects": projects_res,
        "total": len(cards_res) + len(projects_res),
    }
