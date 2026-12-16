import psycopg
import pytest

from app.errors import map_pg_error


@pytest.mark.parametrize("sqlstate, beklenen_http, beklenen_kod", [
    ("42501", 403, "FORBIDDEN"),
    ("P0001", 409, "BUSINESS_RULE_CONFLICT"),
    ("22023", 400, "INVALID_PARAMETER"),
    ("23505", 409, "UNIQUE_CONFLICT"),
    ("22P02", 400, "VALIDATION_ERROR"),
    ("23514", 400, "VALIDATION_ERROR"),
    ("23502", 400, "VALIDATION_ERROR"),
    ("23503", 400, "VALIDATION_ERROR"),
    ("40P01", 500, "INTERNAL_ERROR"),
], ids=["yetki-yok", "is-kurali", "gecersiz-parametre", "tekil-cakisma",
        "bicim-hatasi", "check-ihlali", "zorunlu-alan", "iliskili-kayit", "tanimsiz-kod"])
def test_veritabani_hatasi_dogru_http_koduna_cevrilir(sqlstate, beklenen_http, beklenen_kod):
    veritabani_hatasi = psycopg.errors.lookup(sqlstate)()
    sonuc = map_pg_error(veritabani_hatasi)
    assert sonuc.status_code == beklenen_http
    assert sonuc.code == beklenen_kod


class SahteTeshis:
    def __init__(self, mesaj):
        self.message_primary = mesaj


class SahteVeritabaniHatasi:
    def __init__(self, sqlstate, mesaj):
        self.sqlstate = sqlstate
        self.diag = SahteTeshis(mesaj)


def test_is_kurali_mesaji_kullaniciya_aynen_iletilir():
    hata = SahteVeritabaniHatasi("P0001", "Bu iş önce Devam Ediyor sütununa taşınmalı.")
    sonuc = map_pg_error(hata)
    assert sonuc.message == "Bu iş önce Devam Ediyor sütununa taşınmalı."


def test_is_kurali_mesaji_yoksa_varsayilan_mesaj_doner():
    hata = SahteVeritabaniHatasi("P0001", None)
    sonuc = map_pg_error(hata)
    assert sonuc.message == "İş kuralı nedeniyle işlem gerçekleştirilemedi."


def test_bilinmeyen_hata_veritabani_ayrintisini_sizdirmaz():
    hata = SahteVeritabaniHatasi("XX000", "SELECT parola_ozeti FROM kullanici WHERE ...")
    sonuc = map_pg_error(hata)
    assert "SELECT" not in sonuc.message
    assert sonuc.status_code == 500
