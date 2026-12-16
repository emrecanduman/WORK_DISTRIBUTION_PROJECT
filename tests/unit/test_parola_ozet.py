from app.security import hash_password, verify_password


def test_dogru_sifre_dogrulanir():
    ozet = hash_password("Ahsa2026x")
    assert verify_password("Ahsa2026x", ozet) is True


def test_yanlis_sifre_reddedilir():
    ozet = hash_password("Ahsa2026x")
    assert verify_password("Yanlis2026", ozet) is False


def test_bozuk_ozet_cokmeden_reddedilir():
    assert verify_password("Ahsa2026x", "bozuk-ozet") is False


def test_ozet_argon2id_bicimindedir():
    ozet = hash_password("Ahsa2026x")
    assert ozet.startswith("$argon2id$")


def test_ayni_sifre_her_seferinde_farkli_ozetlenir():
    ozet1 = hash_password("Ahsa2026x")
    ozet2 = hash_password("Ahsa2026x")
    assert ozet1 != ozet2
