import os
import sys
from pathlib import Path

# Birim testler veritabani/prod ortami gerektirmeden app.config'i yukleyebilsin diye
# yalnizca test kapsaminda gecici degiskenler atanir (B2 zorunlulugu korunur).
os.environ.setdefault("DATABASE_URL", "postgresql://unit_test:unit_test_pw@localhost:5432/unit_test")
os.environ.setdefault("NOTES_ENC_KEY", "unit_test_notes_key_16_plus_chars")
os.environ.setdefault("JWT_SECRET", "unit_test_jwt_secret_minimum_32_characters_long")

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "backend"))
