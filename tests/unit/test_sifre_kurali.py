import pytest

from app.errors import AppError
from app.security import validate_password_strength


@pytest.mark.parametrize("sifre", [
    "Ahsa2026x",
    "Abc12345",
    "12345678",
    "Şifreğı2026",
])
def test_gecerli_sifre_kabul_edilir(sifre):
    validate_password_strength(sifre)


@pytest.mark.parametrize("sifre", [
    "Abc1234",
    "Abcdefghij",
    "Abcdefg²",  # Üst simge, ondalık rakam değildir.
    "",
])
def test_zayif_sifre_reddedilir(sifre):
    with pytest.raises(AppError) as hata:
        validate_password_strength(sifre)
    assert hata.value.status_code == 400
    assert hata.value.code == "WEAK_PASSWORD"
