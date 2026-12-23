# GörevAkış — AhsaTech Kurum İçi Proje ve Görev Yönetimi Sistemi

**BZ 313 Ekip 9 — %100 Kurum İçi (Self-Hosted) Modüler Monolit & Flutter Web/Mobile**

GörevAkış; AhsaTech'in tüm proje, görev kartı, alt görev, yorum, bildirim ve şifreli proje notlarını dış bulut veya dış push servisine bağımlı olmadan kurum içi sunucuda yönetmesi için tasarlanmıştır.

---

## 1. Mimari Özet (4 Servisli Docker Compose)

| Servis | İmaj / Teknoloji | Ağ / Port | Görev |
|---|---|---|---|
| `db` | `postgres:16-alpine` | Yalnız iç ağ (`5432` dışa kapalı) | 9 tablo, 36 `FORCE RLS` politikası, `pgcrypto`, `pg_trgm`, durum makinesi trigger'ları |
| `mailpit` | `axllent/mailpit:v1.21` | `127.0.0.1:8025` (Web UI), iç ağ `1025` | Kurum içi SMTP (davet, şifre sıfırlama, 24s teslim hatırlatma) |
| `backend` | Python 3.12 + FastAPI + `psycopg3` + `argon2-cffi` | `8000:8000` (yerel ağ) | Modüler monolit `/api/v1` REST + biletli WebSocket Hub |
| `web` | `nginx:alpine` + Flutter Web (`release`) | `127.0.0.1:8080` (`healthy`) | 12 onaylı responsive ekran + `/api/` ve `/api/v1/ws/` reverse proxy |

---

## 2. Sıfırdan `< 15 dk` Kurulum Rehberi (R8)

### Ön Koşullar
- Docker Desktop (Compose v2)
- Flutter SDK (Dart 3.11 veya uyumlu daha yeni bir 3.x sürümü), sunucu testleri için Python 3.12 ve pip
- Komutları proje kökünde PowerShell 7 ile çalıştırın. İlk kurulumda boş bir test veritabanı kullanın. Demo verilerini gerçek veritabanına yüklemeyin.
- 8000 portu tüm ağ arayüzlerinde açılır. Yalnızca güvenilir, yalıtılmış test ağında kullanın. Güvenlik duvarında erişimi test cihazlarıyla sınırlandırın.

### Adım 1 — Ortam Dosyasını Hazırlayın
```powershell
Copy-Item infra\.env.example infra\.env
```
*(Zorunlu: Sistem varsayılan gizli anahtar olmadan açılmaz. `infra/.env` içindeki `POSTGRES_PASSWORD`, `APP_DB_PASSWORD`, `NOTES_ENC_KEY` ve `JWT_SECRET` değerlerini `CHANGE_ME` içermeyen güçlü anahtarlarla değiştirin. `.env` asla git'e eklenmez.)*

Veritabanı kullanıcı adlarını örnekteki gibi bırakın. Bağlantı adresine yazıldığı için APP_DB_PASSWORD değerinde URL açısından güvenli karakterler kullanın.

### Web arayüzünü hazırlayın

Nginx, `app/build/web` klasörünü kullanır. İlk açılıştan önce ve istemci güncellemelerinden sonra derleyin.

```powershell
cd app
flutter pub get
flutter build web --release
cd ..
```

### Adım 2 — Önce veritabanını ve posta servisini başlatın

```powershell
docker compose -f infra/docker-compose.yml up -d --wait db mailpit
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
  if ($LASTEXITCODE -ne 0) { throw "Şema yüklenemedi $f" }
}
@'
SELECT format('ALTER ROLE gorevakis_app WITH LOGIN PASSWORD %L', :'app_pw') \gexec
SELECT set_config('app.enc_key', :'enc_key', false) IS NOT NULL AS enc_key_loaded;
\i /db/seed/demo_seed.sql
'@ | docker compose -f infra/docker-compose.yml exec -T db sh -c 'psql -v ON_ERROR_STOP=1 -U "$POSTGRES_USER" -d "$POSTGRES_DB" -v app_pw="$APP_DB_PASSWORD" -v enc_key="$NOTES_ENC_KEY"'
if ($LASTEXITCODE -ne 0) { throw "Demo verileri yüklenemedi." }
```

### Adım 4 — Uygulamayı başlatın

Rol ve şema hazır olduğunda API bağlantı havuzu açılabilir. Sonraki açılışlarda şema ve demo adımlarını tekrarlamayın.

```powershell
docker compose -f infra/docker-compose.yml --profile app up -d --build --wait
docker compose -f infra/docker-compose.yml --profile app ps
Invoke-RestMethod http://127.0.0.1:8080/api/v1/health
```

Dört servis sağlıklı olmalı. Sağlık yanıtında `status=ok` ve `db=true` değerlerini, ardından web giriş ekranını kontrol edin.

---

## 3. Erişim Adresleri

- **GörevAkış Web Uygulaması:** `http://127.0.0.1:8080`
- **API Sağlık Kontrolü (Nginx üzerinden):** `http://127.0.0.1:8080/api/v1/health`
- **Mailpit E-posta Gelen Kutusu (Kurum İçi SMTP):** `http://127.0.0.1:8025`

---

### Fiziksel Android cihazda yerel deneme

Bilgisayar ve telefonu aynı güvenilir ağa bağlayın. `ipconfig` ile bilgisayarın yerel IPv4 adresini bulun. Örnek IP'yi değiştirin. Telefon tarayıcısında önce `http://192.168.1.20:8000/api/v1/health` adresini açın. USB hata ayıklaması açık test cihazını bağlayın.

```powershell
cd app
flutter run --debug --dart-define=API_BASE_URL=http://192.168.1.20:8000/api/v1
cd ..
```

HTTP izni yalnızca hata ayıklama derlemesindedir. Gerçek hesap kullanmayın. Dağıtımda geçerli sertifikalı HTTPS adresini API_BASE_URL olarak verin.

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
python -m venv .venv
.\.venv\Scripts\Activate.ps1
python -m pip install -r backend/requirements.txt pytest httpx websockets
python -m pytest -v -s tests/
```

### İzole entegrasyon ve hız sınırı senaryoları

Linux veya WSL üzerinde, proje kökünde ve Python sanal ortamı etkin durumdayken aşağıdaki komutları çalıştırın. Normal kullanıcı, Bash, OpenSSL, curl ve boş 55439 ve 18000 portları gerekir. Bu senaryolar ayrı bir PostgreSQL 16 ve API başlatır. Geçici veritabanını çıkışta siler. Normal testlerin kullandığı veritabanını değiştirmez.

```bash
python -m pip install -r backend/requirements.txt pytest httpx 'websockets>=15' postgresql-binaries==16.15.0
bash tests/teslim/run-local.sh
```

Hesap kilidi için 15 dakikalık süre kayıttan ölçülür. Süre bitimi sadece geçici veritabanında taklit edilir. Genel hız sınırı için aynı oturumla iki uç noktaya 60'ar istek gönderilir. HTTP 429 gözlenmezse sonuç SKIPPED olur. Bu gözlem belirli bir kotanın uygulandığını kanıtlamaz.

### Flutter Statik Analiz, Widget & Responsive Testleri ve Web Derleme
```powershell
Set-Location app
flutter analyze
flutter test -r expanded
flutter build web --release
cd ..
```

### Kurum İçi Yedekleme ve Geri Yükleme (`İOG-12`, `< 60 dk`)
```powershell
# Yedek alma (backups/ altina .sql.gz uretir)
docker compose -f infra/docker-compose.yml exec -T db sh /scripts/backup.sh

# Yedekten geri yukleme ve 9 tablo dogrulamasi
docker compose -f infra/docker-compose.yml exec -T db sh /scripts/restore.sh /backups/<yedek_dosyasi>.sql.gz [hedef_db]
```
