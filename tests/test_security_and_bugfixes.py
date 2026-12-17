from __future__ import annotations

import asyncio
from datetime import datetime, timedelta, timezone
import json
import os
import subprocess
import sys
import uuid

import httpx
import pytest
import websockets

from tests.conftest import (
    BASE_URL,
    PROJECTS,
    USERS,
    WS_BASE_URL,
    auth_headers,
    cleanup_project_admin,
    login,
    psql_admin,
    psql_app,
)


def test_b2_config_rejects_missing_or_placeholder_secrets() -> None:
    env_clean = {k: v for k, v in os.environ.items() if k not in ("DATABASE_URL", "NOTES_ENC_KEY", "JWT_SECRET")}
    res = subprocess.run(
        [sys.executable, "-c", "import sys; sys.path.insert(0, 'backend'); import app.config"],
        env=env_clean,
        capture_output=True,
        text=True,
        check=False,
    )
    assert res.returncode != 0
    assert "RuntimeError" in res.stderr

    env_placeholder = {
        **env_clean,
        "DATABASE_URL": "postgresql://u:p@db:5432/db",
        "NOTES_ENC_KEY": "CHANGE_ME_AHSATECH_NOTES_ENC_KEY_32B",
        "JWT_SECRET": "a" * 64,
    }
    res2 = subprocess.run(
        [sys.executable, "-c", "import sys; sys.path.insert(0, 'backend'); import app.config"],
        env=env_placeholder,
        capture_output=True,
        text=True,
        check=False,
    )
    assert res2.returncode != 0
    assert "RuntimeError" in res2.stderr
    assert "yer tutucu" in res2.stderr


def test_b1_change_password_revokes_old_sessions_and_returns_new_token() -> None:
    y2_login_1 = login("Y2")
    y2_login_2 = login("Y2")
    tok1 = y2_login_1["access_token"]
    tok2 = y2_login_2["access_token"]
    new_pass = "AhsaDev2Temp2026!"

    try:
        r_chg = httpx.post(
            f"{BASE_URL}/profile/change-password",
            headers=auth_headers(tok1),
            json={"mevcut_parola": USERS["Y2"]["parola"], "yeni_parola": new_pass},
            timeout=10.0,
        )
        assert r_chg.status_code == 200, r_chg.text
        new_tok = r_chg.json().get("access_token")
        assert new_tok, "Yeni oturum token'i dondurulmedi"

        # Eski tokenlar gecersiz olmali
        for old_tok in (tok1, tok2):
            r_old = httpx.get(f"{BASE_URL}/auth/me", headers=auth_headers(old_tok), timeout=10.0)
            assert r_old.status_code == 401
            assert r_old.json()["code"] == "SESSION_REVOKED"

        # Yeni token calismali
        r_new = httpx.get(f"{BASE_URL}/auth/me", headers=auth_headers(new_tok), timeout=10.0)
        assert r_new.status_code == 200
    finally:
        # Sifreyi geri yukle
        fresh = httpx.post(
            f"{BASE_URL}/auth/login",
            json={"eposta": USERS["Y2"]["eposta"], "parola": new_pass},
            timeout=10.0,
        )
        if fresh.status_code == 200:
            httpx.post(
                f"{BASE_URL}/profile/change-password",
                headers=auth_headers(fresh.json()["access_token"]),
                json={"mevcut_parola": new_pass, "yeni_parola": USERS["Y2"]["parola"]},
                timeout=10.0,
            )


def test_b3_reindex_does_not_bump_versions_or_cause_false_409() -> None:
    admin_h = auth_headers(login("MA")["access_token"])
    r_proj = httpx.post(
        f"{BASE_URL}/projects",
        headers=admin_h,
        json={"baslik": "B3 Reindex Test Projesi", "amac_konu": "Versiyon cakismasi regresyon testi"},
        timeout=10.0,
    )
    assert r_proj.status_code == 201
    proj_id = r_proj.json()["id"]

    try:
        c1 = httpx.post(f"{BASE_URL}/projects/{proj_id}/cards", headers=admin_h, json={"baslik": "Kart 1"}, timeout=10.0).json()
        c2 = httpx.post(f"{BASE_URL}/projects/{proj_id}/cards", headers=admin_h, json={"baslik": "Kart 2"}, timeout=10.0).json()
        c3 = httpx.post(f"{BASE_URL}/projects/{proj_id}/cards", headers=admin_h, json={"baslik": "Kart 3"}, timeout=10.0).json()

        # C1 ve C2 arasina < 1e-6 sira farki koy
        psql_admin(
            f"""
            UPDATE gorev_karti SET sira = 1000.0 WHERE id = '{c1["id"]}';
            UPDATE gorev_karti SET sira = 1000.0000001 WHERE id = '{c2["id"]}';
            """
        )

        c1_before = httpx.get(f"{BASE_URL}/cards/{c1['id']}", headers=admin_h, timeout=10.0).json()
        c2_before = httpx.get(f"{BASE_URL}/cards/{c2['id']}", headers=admin_h, timeout=10.0).json()
        c3_before = httpx.get(f"{BASE_URL}/cards/{c3['id']}", headers=admin_h, timeout=10.0).json()

        # C3'u C1 ve C2 arasina tasi (yeniden indeksleme tetiklenir)
        r_move = httpx.post(
            f"{BASE_URL}/cards/{c3['id']}/move",
            headers=admin_h,
            json={
                "hedef_durum": "Yapilacak",
                "ust_sira": 1000.0,
                "alt_sira": 1000.0000001,
                "expected_version": c3_before["versiyon"],
            },
            timeout=10.0,
        )
        assert r_move.status_code == 200, f"Haksiz 409 olustu: {r_move.text}"

        # Diger kartlarin versiyonu artmamis olmali
        c1_after = httpx.get(f"{BASE_URL}/cards/{c1['id']}", headers=admin_h, timeout=10.0).json()
        c2_after = httpx.get(f"{BASE_URL}/cards/{c2['id']}", headers=admin_h, timeout=10.0).json()
        assert c1_after["versiyon"] == c1_before["versiyon"]
        assert c2_after["versiyon"] == c2_before["versiyon"]
    finally:
        cleanup_project_admin(proj_id)


def test_b4_b5_y1_db_rls_and_column_privileges() -> None:
    y3_id = USERS["Y3"]["id"]

    # B4: Standart kullanici kendi rolunu veya aktif_mi / eposta alanini yukseltemez
    for stmt in [
        f"UPDATE kullanici SET rol = 'Yonetici' WHERE id = '{y3_id}';",
        f"UPDATE kullanici SET aktif_mi = FALSE WHERE id = '{y3_id}';",
        f"UPDATE kullanici SET eposta = 'hijack@ahsatech.local' WHERE id = '{y3_id}';",
    ]:
        res = psql_app(
            f"""
            SELECT set_config('app.current_user_id', '{y3_id}', false);
            {stmt}
            """
        )
        assert res.returncode != 0 or "ERROR:" in res.stderr, f"Yetkisiz UPDATE engellenmeliydi: {stmt}"

    # B5: Hassas kolonlar (parola_ozeti, sifre_sifirlama_token_ozeti, davet.token_ozeti) okunamaz
    for col_query in [
        "SELECT parola_ozeti FROM kullanici LIMIT 1;",
        "SELECT sifre_sifirlama_token_ozeti FROM kullanici LIMIT 1;",
        "SELECT token_ozeti FROM davet LIMIT 1;",
    ]:
        res = psql_app(
            f"""
            SELECT set_config('app.current_user_id', '{y3_id}', false);
            {col_query}
            """
        )
        assert res.returncode != 0 or "permission denied" in res.stderr.lower(), f"Hassas kolon okunabildi: {col_query}"

    # Y1: Oturum acik kullanici context'inde sistem SECURITY DEFINER fonksiyonlari cagrilamaz
    for fn_query in [
        "SELECT * FROM fn_auth_get_user_by_email('makif@ahsatech.local');",
        f"SELECT fn_system_insert_due_notification('{y3_id}'::uuid, '30000000-0000-0000-0000-000000000001'::uuid, 'sahte');",
    ]:
        res = psql_app(
            f"""
            SELECT set_config('app.current_user_id', '{y3_id}', false);
            {fn_query}
            """
        )
        assert res.returncode != 0 or "ERROR:" in res.stderr, f"Sistem fonksiyonu acik kalmis: {fn_query}"


def test_b6_rls_bildirim_insert_restricted_to_valid_assignment() -> None:
    y3_id = USERS["Y3"]["id"]
    ma_id = USERS["MA"]["id"]
    y1_id = USERS["Y1"]["id"]

    # 1. Y3, uyesi olmadigi MOBIL projesindeki kart icin bildirim ekleyemez
    res_viewer = psql_app(
        f"""
        SELECT set_config('app.current_user_id', '{y3_id}', false);
        INSERT INTO bildirim (kullanici_id, kart_id, tur, mesaj)
        VALUES ('{ma_id}'::uuid, '30000000-0000-0000-0000-000000000010'::uuid, 'atama', 'Sahte bildirim');
        """
    )
    assert res_viewer.returncode != 0 or "row-level security" in res_viewer.stderr.lower()

    # 2. Y3, uyesi oldugu DESTEK projesinde 'teslim' turunde veya kartta sorumlu olmayan kisiye bildirim ekleyemez
    res_wrong_type = psql_app(
        f"""
        SELECT set_config('app.current_user_id', '{y3_id}', false);
        INSERT INTO bildirim (kullanici_id, kart_id, tur, mesaj)
        VALUES ('{y1_id}'::uuid, '30000000-0000-0000-0000-000000000002'::uuid, 'teslim', 'Sahte teslim');
        """
    )
    assert res_wrong_type.returncode != 0 or "row-level security" in res_wrong_type.stderr.lower()

    res_wrong_user = psql_app(
        f"""
        SELECT set_config('app.current_user_id', '{y3_id}', false);
        INSERT INTO bildirim (kullanici_id, kart_id, tur, mesaj)
        VALUES ('{y1_id}'::uuid, '30000000-0000-0000-0000-000000000002'::uuid, 'atama', 'Sorumlu olmayan kisi');
        """
    )
    assert res_wrong_user.returncode != 0 or "row-level security" in res_wrong_user.stderr.lower()


def test_b8_websocket_disconnects_on_logout_and_ticket_is_single_use() -> None:
    y2_login = login("Y2")
    y2_tok = y2_login["access_token"]
    y2_h = auth_headers(y2_tok)
    proj_id = PROJECTS["DESTEK"]

    async def _run() -> None:
        t_resp = httpx.post(f"{BASE_URL}/ws/ticket", headers=y2_h, timeout=10.0)
        assert t_resp.status_code == 200
        ticket = t_resp.json()["ticket"]
        ws_url = f"{WS_BASE_URL}/ws/projects/{proj_id}?ticket={ticket}"

        async with websockets.connect(ws_url) as ws:
            conn_msg = json.loads(await asyncio.wait_for(ws.recv(), timeout=5.0))
            assert conn_msg["type"] == "connected"

            # Ayni bilet ikinci kez kullanilamamali
            with pytest.raises(websockets.exceptions.ConnectionClosed) as exc_reuse:
                async with websockets.connect(ws_url) as ws_dup:
                    await asyncio.wait_for(ws_dup.recv(), timeout=5.0)
            assert exc_reuse.value.rcvd is not None
            assert exc_reuse.value.rcvd.code == 4001

            # Logout yapilinca acik WS baglantisi sunucu tarafindan kapatilmali
            async with httpx.AsyncClient(timeout=10.0) as client:
                r_out = await client.post(f"{BASE_URL}/auth/logout", headers=y2_h)
                assert r_out.status_code == 200

            with pytest.raises(websockets.exceptions.ConnectionClosed) as exc_closed:
                await asyncio.wait_for(ws.recv(), timeout=5.0)
            assert exc_closed.value.rcvd is not None
            assert exc_closed.value.rcvd.code in (4001, 4003)

    asyncio.run(_run())


def test_b8_websocket_disconnects_on_deactivate() -> None:
    admin_h = auth_headers(login("MA")["access_token"])
    y2_tok = login("Y2")["access_token"]
    y2_h = auth_headers(y2_tok)
    y2_id = USERS["Y2"]["id"]
    proj_id = PROJECTS["DESTEK"]

    async def _run() -> None:
        t_resp = httpx.post(f"{BASE_URL}/ws/ticket", headers=y2_h, timeout=10.0)
        assert t_resp.status_code == 200
        ticket = t_resp.json()["ticket"]
        ws_url = f"{WS_BASE_URL}/ws/projects/{proj_id}?ticket={ticket}"

        async with websockets.connect(ws_url) as ws:
            conn_msg = json.loads(await asyncio.wait_for(ws.recv(), timeout=5.0))
            assert conn_msg["type"] == "connected"

            async with httpx.AsyncClient(timeout=10.0) as client:
                r_deact = await client.post(f"{BASE_URL}/team/users/{y2_id}/deactivate", headers=admin_h)
                assert r_deact.status_code == 200

            with pytest.raises(websockets.exceptions.ConnectionClosed) as exc_closed:
                await asyncio.wait_for(ws.recv(), timeout=5.0)
            assert exc_closed.value.rcvd is not None
            assert exc_closed.value.rcvd.code == 4003

    try:
        asyncio.run(_run())
    finally:
        httpx.post(f"{BASE_URL}/team/users/{y2_id}/reactivate", headers=admin_h, timeout=10.0)


def test_b9_card_update_rejects_past_due_date_but_allows_title_edit_on_overdue_card() -> None:
    admin_h = auth_headers(login("MA")["access_token"])
    r_proj = httpx.post(
        f"{BASE_URL}/projects",
        headers=admin_h,
        json={"baslik": "B9 Gecmis Tarih Test Projesi", "amac_konu": "Tarih dogrulamasi"},
        timeout=10.0,
    )
    assert r_proj.status_code == 201
    proj_id = r_proj.json()["id"]

    try:
        future_iso = (datetime.now(timezone.utc) + timedelta(days=2)).isoformat()
        card = httpx.post(
            f"{BASE_URL}/projects/{proj_id}/cards",
            headers=admin_h,
            json={"baslik": "Tarih testi", "son_tarih": future_iso},
            timeout=10.0,
        ).json()

        past_iso = (datetime.now(timezone.utc) - timedelta(days=1)).isoformat()
        r_past = httpx.patch(
            f"{BASE_URL}/cards/{card['id']}",
            headers=admin_h,
            json={"son_tarih": past_iso, "expected_version": card["versiyon"]},
            timeout=10.0,
        )
        assert r_past.status_code == 400
        assert r_past.json()["code"] == "PAST_DUE_DATE"

        # Mevcut gecikmis kartin yalnizca basligini duzenlemek izinli olmali (DESTEK kart #3)
        overdue_card = httpx.get(
            f"{BASE_URL}/cards/30000000-0000-0000-0000-000000000003",
            headers=admin_h,
            timeout=10.0,
        ).json()
        r_title = httpx.patch(
            f"{BASE_URL}/cards/{overdue_card['id']}",
            headers=admin_h,
            json={"baslik": overdue_card["baslik"], "expected_version": overdue_card["versiyon"]},
            timeout=10.0,
        )
        assert r_title.status_code == 200
    finally:
        cleanup_project_admin(proj_id)


def test_b10_login_does_not_enumerate_accounts() -> None:
    admin_h = auth_headers(login("MA")["access_token"])
    y2_id = USERS["Y2"]["id"]

    # 1. Var olmayan e-posta
    r_unknown = httpx.post(
        f"{BASE_URL}/auth/login",
        json={"eposta": f"nonexistent_{uuid.uuid4().hex[:6]}@ahsatech.local", "parola": "WrongPass123!"},
        timeout=10.0,
    )
    assert r_unknown.status_code == 401

    # 2. Aktif kullanicida yanlis parola
    r_active = httpx.post(
        f"{BASE_URL}/auth/login",
        json={"eposta": USERS["Y2"]["eposta"], "parola": "WrongPass123!"},
        timeout=10.0,
    )
    assert r_active.status_code == 401
    assert r_active.json()["message"] == r_unknown.json()["message"]
    assert r_active.json()["reason"] == r_unknown.json()["reason"]

    try:
        # 3. Pasif kullanicida yanlis parola da ayni 401 donmeli (hesap varligini sizdirmaz)
        httpx.post(f"{BASE_URL}/team/users/{y2_id}/deactivate", headers=admin_h, timeout=10.0)
        r_inactive_wrong = httpx.post(
            f"{BASE_URL}/auth/login",
            json={"eposta": USERS["Y2"]["eposta"], "parola": "WrongPass123!"},
            timeout=10.0,
        )
        assert r_inactive_wrong.status_code == 401
        assert r_inactive_wrong.json()["message"] == r_unknown.json()["message"]
        assert r_inactive_wrong.json()["reason"] == r_unknown.json()["reason"]
    finally:
        httpx.post(f"{BASE_URL}/team/users/{y2_id}/reactivate", headers=admin_h, timeout=10.0)


def test_y2_y4_y5_archived_card_mutations_profile_extra_fields_and_search_escape() -> None:
    admin_h = auth_headers(login("MA")["access_token"])
    y2_h = auth_headers(login("Y2")["access_token"])

    # Y4: PATCH /profile fazladan 'rol' alanini reddetmeli
    r_extra = httpx.patch(
        f"{BASE_URL}/profile",
        headers=y2_h,
        json={"rol": "Yonetici"},
        timeout=10.0,
    )
    assert r_extra.status_code == 400

    # Y4: PATCH /profile e-posta degisikligini 403 EMAIL_LOCKED ile reddetmeli
    r_email = httpx.patch(
        f"{BASE_URL}/profile",
        headers=y2_h,
        json={"eposta": "hack@ahsatech.local"},
        timeout=10.0,
    )
    assert r_email.status_code == 403
    assert r_email.json()["code"] == "EMAIL_LOCKED"

    # Y5: Arama wildcard '%' kacisi (tum kartlari dokmemeli)
    r_pct = httpx.get(f"{BASE_URL}/search", params={"q": "%", "scope": "all"}, headers=admin_h, timeout=10.0)
    assert r_pct.status_code == 200
    assert r_pct.json()["total"] == 0

    # Y2: Arsivli kartta alt gorev / yorum / ustlenme engellenir; cascade DELETE calisir
    r_proj = httpx.post(
        f"{BASE_URL}/projects",
        headers=admin_h,
        json={"baslik": "Y2 Arsivli Kart Testi", "amac_konu": "Alt gorev ve yorum kilidi"},
        timeout=10.0,
    )
    assert r_proj.status_code == 201
    proj_id = r_proj.json()["id"]

    try:
        card = httpx.post(
            f"{BASE_URL}/projects/{proj_id}/cards",
            headers=admin_h,
            json={"baslik": "Arsivli kart"},
            timeout=10.0,
        ).json()
        cid = card["id"]

        httpx.post(f"{BASE_URL}/cards/{cid}/subtasks", headers=admin_h, json={"baslik": "Alt 1"}, timeout=10.0)
        httpx.post(f"{BASE_URL}/cards/{cid}/comments", headers=admin_h, json={"icerik": "Yorum 1"}, timeout=10.0)

        m1 = httpx.post(
            f"{BASE_URL}/cards/{cid}/move",
            headers=admin_h,
            json={"hedef_durum": "Devam Ediyor", "expected_version": card["versiyon"]},
            timeout=10.0,
        ).json()
        httpx.post(
            f"{BASE_URL}/cards/{cid}/move",
            headers=admin_h,
            json={"hedef_durum": "Tamamlandi", "expected_version": m1["versiyon"]},
            timeout=10.0,
        )
        r_arch = httpx.post(f"{BASE_URL}/cards/{cid}/archive", headers=admin_h, timeout=10.0)
        assert r_arch.status_code == 200

        r_sub_arch = httpx.post(f"{BASE_URL}/cards/{cid}/subtasks", headers=admin_h, json={"baslik": "Eklenemez"}, timeout=10.0)
        assert r_sub_arch.status_code == 409
        assert r_sub_arch.json()["code"] == "CARD_ARCHIVED"

        r_com_arch = httpx.post(f"{BASE_URL}/cards/{cid}/comments", headers=admin_h, json={"icerik": "Eklenemez"}, timeout=10.0)
        assert r_com_arch.status_code == 409
        assert r_com_arch.json()["code"] == "CARD_ARCHIVED"

        r_claim_arch = httpx.post(f"{BASE_URL}/cards/{cid}/claim", headers=admin_h, timeout=10.0)
        assert r_claim_arch.status_code == 409
        assert r_claim_arch.json()["code"] == "CARD_ARCHIVED"

        # Arsivli kart silinince alt gorev ve yorum cascade silinmeli
        r_del = httpx.delete(f"{BASE_URL}/cards/{cid}", headers=admin_h, timeout=10.0)
        assert r_del.status_code == 200
    finally:
        cleanup_project_admin(proj_id)
