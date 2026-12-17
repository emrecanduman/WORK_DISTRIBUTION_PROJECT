import jwt
import pytest

from app.config import settings
from app.errors import AppError
from app.security import create_access_token, decode_access_token


def test_gecerli_token_cozulur_ve_bilgiler_dogru_gelir():
    token = create_access_token("u-1", "Yonetici", 3)
    icerik = decode_access_token(token)
    assert icerik["sub"] == "u-1"
    assert icerik["rol"] == "Yonetici"
    assert icerik["ver"] == 3


def test_token_suresi_12_saattir():
    token = create_access_token("u-1", "Standart", 1)
    icerik = decode_access_token(token)
    assert icerik["exp"] - icerik["iat"] == 12 * 60 * 60


BASKA_ANAHTARLA_IMZALI = jwt.encode(
    {"sub": "u-1", "rol": "Yonetici", "ver": 1, "exp": 4102444800},
    "saldirganin-anahtari",
    algorithm="HS256",
)
SURESI_DOLMUS = jwt.encode(
    {"sub": "u-1", "rol": "Standart", "ver": 1, "exp": 1000000000},
    settings.jwt_secret,
    algorithm="HS256",
)
KULLANICISIZ = jwt.encode(
    {"rol": "Standart", "ver": 1, "exp": 4102444800},
    settings.jwt_secret,
    algorithm="HS256",
)


@pytest.mark.parametrize("token", [
    BASKA_ANAHTARLA_IMZALI,
    SURESI_DOLMUS,
    KULLANICISIZ,
    "rastgele-metin",
    "",
], ids=["sahte-imza", "suresi-dolmus", "kullanicisiz", "rastgele-metin", "bos"])
def test_gecersiz_token_reddedilir(token):
    with pytest.raises(AppError) as hata:
        decode_access_token(token)
    assert hata.value.status_code == 401
    assert hata.value.code == "UNAUTHORIZED"
