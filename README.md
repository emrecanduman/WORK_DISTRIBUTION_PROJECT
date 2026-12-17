# GörevAkış — AhsaTech Kurum İçi Proje ve Görev Yönetimi Sistemi

**BZ 313 Ekip 9 — %100 Kurum İçi (Self-Hosted) Modüler Monolit & Flutter Web/Mobile**

GörevAkış; AhsaTech'in tüm proje, görev kartı, alt görev, yorum, bildirim ve şifreli proje notlarını dış bulut veya dış push servisine bağımlı olmadan kurum içi sunucuda yönetmesi için tasarlanmıştır.

---

## 1. Mimari Özet (4 Servisli Docker Compose)

| Servis | İmaj / Teknoloji | Ağ / Port | Görev |
|---|---|---|---|
| `db` | `postgres:16-alpine` | Yalnız iç ağ (`5432` dışa kapalı) | 9 tablo, 36 `FORCE RLS` politikası, `pgcrypto`, `pg_trgm`, durum makinesi trigger'ları |
| `mailpit` | `axllent/mailpit:v1.21` | `127.0.0.1:8025` (Web UI), iç ağ `1025` | Kurum içi SMTP (davet, şifre sıfırlama, 24s teslim hatırlatma) |
| `backend` | Python 3.12 + FastAPI + `psycopg3` + `argon2-cffi` | `127.0.0.1:8000` (`healthy`) | Modüler monolit `/api/v1` REST + biletli WebSocket Hub |
| `web` | `nginx:alpine` + Flutter Web (`release`) | `127.0.0.1:8080` (`healthy`) | 12 onaylı responsive ekran + `/api/` ve `/api/v1/ws/` reverse proxy |

---

## 2. Sıfırdan `< 15 dk` Kurulum Rehberi (R8)

### Ön Koşullar
- Docker Desktop (Compose v2)
- (Yalnızca istemciyi yeniden derlemek veya test çalıştırmak için) Python 3.12+ ve Flutter 3.x

### Adım 1 — Ortam Dosyasını Hazırlayın
```powershell
Copy-Item infra\.env.example infra\.env
```
*(Zorunlu: Sistem varsayılan gizli anahtar olmadan açılmaz. `infra/.env` içindeki `POSTGRES_PASSWORD`, `APP_DB_PASSWORD`, `NOTES_ENC_KEY` ve `JWT_SECRET` değerlerini `CHANGE_ME` içermeyen güçlü anahtarlarla değiştirin. `.env` asla git'e eklenmez.)*

### Adım 2 — 4 Servisi Tek Komutla Ayağa Kaldırın
```powershell
docker compose -f infra/docker-compose.yml --profile app up -d --build --wait
```

### Adım 3 — Veritabanı Şeması (`001..006`) ve Demo Verisini (`demo_seed.sql`) Yükleyin
```powershell
$migrations = @(
  '/db/migrations/001_extensions_and_types.sql',
  '/db/migrations/002_core_tables.sql',
  '/db/migrations/003_state_machine_and_rank.sql',
  '/db/migrations/004_search_indexes.sql',
  '/db/migrations/005_rls_policies.sql',
  '/db/migrations/006_auth_security_definer.sql'
)
foreach ($f in $migrations) {
  docker compose -f infra/docker-compose.yml exec -T db sh -c "psql -v ON_ERROR_STOP=1 -U `$POSTGRES_USER -d `$POSTGRES_DB -f $f"
}
@'
SELECT format('ALTER ROLE gorevakis_app WITH LOGIN PASSWORD %L', :'app_pw') \gexec
SELECT set_config('app.enc_key', :'enc_key', false) IS NOT NULL AS enc_key_loaded;
\i /db/seed/demo_seed.sql
'@ | docker compose -f infra/docker-compose.yml exec -T db sh -c 'psql -v ON_ERROR_STOP=1 -U "$POSTGRES_USER" -d "$POSTGRES_DB" -v app_pw="$APP_DB_PASSWORD" -v enc_key="$NOTES_ENC_KEY"'
```

---

## 3. Erişim Adresleri

- **GörevAkış Web Uygulaması:** `http://127.0.0.1:8080`
- **API Sağlık Kontrolü (Nginx üzerinden):** `http://127.0.0.1:8080/api/v1/health`
- **Mailpit E-posta Gelen Kutusu (Kurum İçi SMTP):** `http://127.0.0.1:8025`

---

## 4. AhsaTech Demo Kullanıcıları ve Proje Rol Matrisi

| Ad Soyad | E-posta | Parola | Kurum Rolü | Destek ve Bakım | Müşteri A Web Paneli | Mobil Uygulama 2.0 |
|---|---|---|---|---|---|---|
| Mehmet Akif Akdöl | `makif@ahsatech.local` | `AhsaAdmin2026!` | `Yonetici` | Yönetici | Yönetici | Yönetici |
| Yazılımcı 1 | `yazilimci1@ahsatech.local` | `AhsaDev12026!` | `Standart` | Proje Üyesi | Proje Üyesi | İzleyici |
| Yazılımcı 2 | `yazilimci2@ahsatech.local` | `AhsaDev22026!` | `Standart` | Proje Üyesi | İzleyici | Proje Üyesi |
| Yazılımcı 3 | `yazilimci3@ahsatech.local` | `AhsaDev32026!` | `Standart` | Proje Üyesi | Proje Üyesi | **İzleyici** |

---

## 5. Otomatik Testler ve Yedekleme / Geri Yükleme

### Backend, RLS, Performans, Realtime & Nginx E2E Testleri
```powershell
python -m pytest -v -s tests/
```

### Flutter Statik Analiz, Widget & Responsive (`15/15`) Testleri ve Web Derleme
```powershell
Set-Location app
flutter analyze
flutter test -r expanded
flutter build web --release
```

### Kurum İçi Yedekleme ve Geri Yükleme (`İOG-12`, `< 60 dk`)
```powershell
# Yedek alma (backups/ altina .sql.gz uretir)
docker compose -f infra/docker-compose.yml exec -T db sh /scripts/backup.sh

# Yedekten geri yukleme ve 9 tablo dogrulamasi
docker compose -f infra/docker-compose.yml exec -T db sh /scripts/restore.sh /backups/<yedek_dosyasi>.sql.gz [hedef_db]
```
