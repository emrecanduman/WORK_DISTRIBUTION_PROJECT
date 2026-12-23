"""Geçici veritabanına bağlı ek senaryolar. bash tests/teslim/run-local.sh ile çalıştırın."""

import json
import os
import time
import uuid
from collections import Counter
from concurrent.futures import ThreadPoolExecutor

import httpx
import psycopg
import pytest
from websockets.sync.client import connect

from tests.conftest import USERS, PROJECTS

if os.environ.get("GA_TEMP_DB") != "yes":
    pytest.skip("Yalnızca run-local.sh ile çalıştırın.", allow_module_level=True)

base = "http://127.0.0.1:18000/api/v1"
client = httpx.Client(base_url=base, trust_env=False, timeout=8)


def teardown_module():
    client.close()


def login(key, bad=False):
    u = USERS[key]
    return client.post(
        "/auth/login",
        json={
            "eposta": u["eposta"],
            "parola": "DemoInvalid_45!" if bad else u["parola"],
        },
    )


def auth(key):
    r = login(key)
    assert r.status_code == 200, r.status_code
    return {"Authorization": "Bearer " + r.json()["access_token"]}


def test_session():
    h = auth("MA")
    assert client.get("/auth/me", headers=h).status_code == 200
    assert client.get("/projects", headers=h).status_code == 200
    assert client.post("/auth/logout", headers=h).status_code == 200
    assert client.get("/auth/me", headers=h).status_code == 401


def test_assignment_ws_and_duplicate():
    a, b = auth("MA"), auth("Y1")
    project = PROJECTS["DESTEK"]
    url = "/projects/" + project + "/cards"
    name = "Integration" + uuid.uuid4().hex[:10]
    payload = dict(
        baslik=name, sorumlu_id=USERS["Y1"]["id"], client_request_id=str(uuid.uuid4())
    )
    ticket = client.post("/ws/ticket", headers=b).json()["ticket"]
    with connect(
        base.replace("http:", "ws:") + "/ws/projects/" + project + "?ticket=" + ticket,
        proxy=None,
    ) as ws:
        assert json.loads(ws.recv(timeout=4))["type"] == "connected"
        r = client.post(url, headers=a, json=payload)
        assert r.status_code == 201, r.text
        c = r.json()
        event = json.loads(ws.recv(timeout=4))
        assert event["type"] == "card_created" and event["card"]["id"] == c["id"]
    repeat = client.post(url, headers=a, json=payload)
    assert repeat.status_code == 200 and repeat.json()["id"] == c["id"]

    def count(items):
        return sum(x["id"] == c["id"] for x in items)

    assert count(client.get(url, headers=b).json()["items"]) == 1
    assert (
        count(client.get("/search", headers=b, params={"q": name}).json()["cards"]) == 1
    )
    notices = client.get("/notifications", headers=b).json()["items"]
    assert sum(x["kart_id"] == c["id"] for x in notices) == 1


def test_move_and_stale_version():
    a, b = auth("MA"), auth("Y1")
    r = client.post(
        "/projects/" + PROJECTS["DESTEK"] + "/cards",
        headers=a,
        json=dict(baslik="VersionTest", sorumlu_id=USERS["Y1"]["id"]),
    )
    assert r.status_code == 201
    c = r.json()
    url = "/cards/" + c["id"]
    body = dict(hedef_durum="Devam Ediyor", expected_version=c["versiyon"])
    moved = client.post(url + "/move", headers=b, json=body)
    assert moved.status_code == 200, moved.text
    assert moved.json()["versiyon"] > c["versiyon"]
    stale = client.post(
        url + "/move", headers=a, json=dict(body, hedef_durum="Tamamlandi")
    )
    assert stale.status_code == 409 and stale.json()["code"] == "VERSION_CONFLICT"
    assert client.get(url, headers=a).json()["durum"] == "Devam Ediyor"


def test_lockout():
    with psycopg.connect(
        "host=127.0.0.1 port=55439 dbname=gorevakis user=gorevakis_admin",
        autocommit=True,
    ) as db:
        uid = USERS["Y2"]["id"]

        def state():
            return db.execute(
                "select hatali_giris_sayisi,kilit_bitis_tarihi,extract(epoch from kilit_bitis_tarihi-now()) from kullanici where id=%s",
                (uid,),
            ).fetchone()

        assert login("Y2").status_code == 200
        for i in range(1, 5):
            r = login("Y2", True)
            assert r.status_code == 401 and state()[:2] == (i, None)
        assert login("Y2").status_code == 200 and state()[:2] == (0, None)
        results = [login("Y2", True) for _ in range(5)]
        print("login", [r.status_code for r in results])
        assert [r.status_code for r in results] == [401] * 4 + [403]
        assert results[-1].json()["code"] == "ACCOUNT_LOCKED"
        n, expiry, seconds = state()
        print("remaining seconds", round(seconds, 2))
        assert n == 5 and 890 < seconds <= 900
        try:
            assert login("Y2").status_code == 403
            assert login("Y2", True).status_code == 401
            assert state()[:2] == (5, expiry)
            assert login("Y3").status_code == 200
        finally:
            db.execute(
                "update kullanici set kilit_bitis_tarihi=now()-interval '1 second' where id=%s",
                (uid,),
            )
        assert login("Y2").status_code == 200 and state()[:2] == (0, None)


def test_http_observation():
    observed_429 = []
    h = auth("Y3")
    for path in ["/projects", "/auth/me"]:
        t = time.monotonic()
        replies = [client.get(path, headers=h) for _ in range(60)]
        print(
            path,
            round(time.monotonic() - t, 3),
            Counter(r.status_code for r in replies),
            "Retry-After",
            sum("retry-after" in r.headers for r in replies),
        )
        observed_429.extend(r for r in replies if r.status_code == 429)
        assert all(r.status_code in (200, 429) for r in replies)

    if not observed_429:
        pytest.skip("No HTTP 429 in 120 requests. General rate limit unverified.")


def test_viewer_cannot_create():
    url = "/projects/" + PROJECTS["MOBIL"] + "/cards"
    h = auth("Y1")
    assert client.get(url, headers=h).status_code == 200
    r = client.post(url, headers=h, json={"baslik": "ViewerCheck"})
    assert r.status_code == 403 and r.json()["code"] == "VIEWER_FORBIDDEN"
    assert all(
        x["baslik"] != "ViewerCheck"
        for x in client.get(url, headers=auth("MA")).json()["items"]
    )


def test_ratelimit_parallel():

    assert login("Y3").status_code == 200
    with ThreadPoolExecutor(max_workers=5) as pool:
        codes = sorted(pool.map(lambda _: login("Y3", True).status_code, range(5)))
    print("parallel login", codes)
    assert codes == [401] * 4 + [403]
    r = login("Y3")
    assert r.status_code == 403 and r.json()["code"] == "ACCOUNT_LOCKED"
