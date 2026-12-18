# AUDIT_REPORT_FAZ_5 — Güvenlik Açıkları, Hata Yamaları ve Regresyon Doğrulama Raporu

**Proje:** GörevAkış (AhsaTech Kurum İçi Proje ve Görev Yönetimi Sistemi — BZ 313 Ekip 9)  
**Faz:** FAZ 5 (Açık Tespiti, Derin Güvenlik Denetimi ve Tam Regresyon Doğrulaması)  
**Tarih:** 2026-12-16  
**Kapsam:** `REVIEW_RAPORU.md` içindeki tüm bulgular (**B1–B14**) ve derin kod/veritabanı denetiminde tespit edilen ek açıklar (**Y1–Y8**) + Flutter bağımlılık uyumluluğu

---

## 1. `REVIEW_RAPORU.md` Bulguları (B1–B14) — Çözüm Matrisi

| Kod | Önem | Bulgu | Uygulanan Düzeltme | Değiştirilen Dosyalar |
|---|---|---|---|---|
| **B1** | Yüksek | Şifre değişince diğer oturumlar kapanmıyor | `fn_auth_change_password()` ile `oturum_versiyonu` artırılıyor, aktif WS bağlantıları kapatılıyor, yeni JWT döndürülüyor; `ApiClient.changePassword` yeni token'ı saklıyor | `db/migrations/006_auth_security_definer.sql`, `backend/app/modules/profile/router.py`, `app/lib/core/api_client.dart` |
| **B2** | Yüksek | Repoda varsayılan gizli anahtarlar var | `load_settings()` `_require_env` ile zorunlu ortam değişkeni ve `CHANGE_ME` yer tutucu reddi uyguluyor; `docker-compose.yml` `:?` zorunlu değişken sözdizimine geçti; `001` `NOLOGIN`, `demo_seed.sql` `current_setting('app.enc_key')` kullanıyor | `backend/app/config.py`, `infra/docker-compose.yml`, `db/migrations/001_extensions_and_types.sql`, `db/seed/demo_seed.sql` |
| **B3** | Orta | Kart taşırken haksız 409 hatası | `fn_gorev_karti_yeniden_indeksle` sırasında `app.reindexing = 'on'` ayarlanıyor; `fn_gorev_karti_before_update` salt `sira` değişiminde `versiyon` artırmıyor | `db/migrations/003_state_machine_and_rank.sql` |
| **B4** | Orta | RLS: kullanıcı kendi rolünü yükseltebiliyor | `kullanici` üzerine `SECURITY INVOKER` `trg_kullanici_before_update` trigger'ı eklendi; `gorevakis_app` oturumunda yönetici olmayanlar yalnız `ad_soyad`, `telefon`, `atama_bildirimi_acik`, `teslim_bildirimi_acik` değiştirebilir | `db/migrations/005_rls_policies.sql` |
| **B5** | Orta | RLS: parola ve token özetleri herkese açık | `REVOKE ALL ON kullanici, davet FROM gorevakis_app` + kolon bazlı `GRANT SELECT`; `parola_ozeti`, `sifre_sifirlama_token_ozeti`, `sifre_sifirlama_son_gecerlilik` ve `davet.token_ozeti` okuma yetkisi kaldırıldı; öz şifre okuma dar `fn_auth_get_own_password_hash()` içine alındı | `db/migrations/005_rls_policies.sql`, `db/migrations/006_auth_security_definer.sql` |
| **B6** | Orta | RLS: başkası adına bildirim eklenebiliyor | `p_bildirim_insert` politikası `tur = 'atama'`, `app_is_project_member(gk.proje_id)`, `(gk.sorumlu_id = kullanici_id OR app_is_admin())` ve `fn_sorumlu_gecerli_mi(...)` koşullarına bağlandı | `db/migrations/005_rls_policies.sql` |
| **B7** | Orta | İstemci WebSocket'e yeniden bağlanmıyor | `ProjectRealtimeClient` üstel geri çekilmeli (`1s`–`30s`) otomatik yeniden bağlanma, 30sn `'ping'` nabız kontrolü ve `onReconnected` geri çağrısı eklendi; `BoardScreen` yeniden bağlanmada panoyu sessiz yeniliyor | `app/lib/core/ws_client.dart`, `app/lib/screens/board_screen.dart` |
| **B8** | Orta | WebSocket yetkisi yalnızca bağlanırken kontrol ediliyor | İmzalı tek kullanımlık WS biletleri `ver` taşıyor; bağlanırken ve her mesaj/60sn zaman aşımında DB'den aktiflik, `oturum_versiyonu` ve idle timeout doğrulanıyor; `logout`, `deactivate`, `change-password`, `password-reset/confirm` ve rol değişiminde `hub.disconnect_user()` açık soketleri anında kapatıyor | `backend/app/modules/realtime/hub.py`, `backend/app/modules/realtime/router.py`, `backend/app/modules/auth/router.py`, `backend/app/modules/profile/router.py`, `backend/app/modules/team/router.py` |
| **B9** | Düşük | Kart güncellemede geçmiş tarih kabul ediliyor | `PATCH /cards/{id}` yeni veya değişmiş `son_tarih` değerinde geçmiş zamanı `400 PAST_DUE_DATE` ile reddediyor (mevcut gecikmiş kartın diğer alanlarını düzenlemeye izin verilir) | `backend/app/modules/cards/router.py` |
| **B10** | Düşük | Giriş ekranı hesabın varlığını sızdırıyor | `_DUMMY_PASSWORD_HASH` ile zamanlama eşitlendi; parola doğrulaması pasiflik ve kilit kontrolünden önce çalışıyor; yanlış parolada her durumda aynı `401 INVALID_CREDENTIALS` mesajı dönülüyor | `backend/app/modules/auth/router.py` |
| **B11** | Düşük | Hatırlatma döngüsü hataları gizliyor | DB bildirimleri e-posta göndermeden önce commit ediliyor, başarısız SMTP gönderimi `logger.warning`, istisnalar `logger.exception` ile kaydediliyor | `backend/app/main.py` |
| **B12** | Düşük | Davet e-postası kayıttan önce gönderiliyor | `create_invite`, `resend_invite` ve `password_reset_request` işlemlerinde DB kaydı commit edildikten sonra e-posta gönderiliyor; SMTP başarısız olursa `davet.durum` `Gonderilemedi` olarak güncelleniyor | `backend/app/modules/team/router.py`, `backend/app/modules/auth/router.py` |
| **B13** | Düşük | Realtime yalnızca tek süreçte çalışıyor | `RealtimeHub` biletleri imzalı JWT + `jti` tekrar kullanım koruması ile yönetir ve PostgreSQL `LISTEN/NOTIFY` (`gorevakis_realtime`) üzerinden çoklu worker senkronizasyonu sağlar | `backend/app/modules/realtime/hub.py`, `backend/app/main.py` |
| **B14** | Düşük | `README.md` merge conflict işaretleri | `<<<<<<< HEAD` / `=======` / `>>>>>>> origin/main` işaretleri temizlendi ve zorunlu `.env` uyarısı eklendi | `README.md` |

---

## 2. Derin Denetimde Bulunan Ek Açıklar (Y1–Y8) ve Bağımlılık Düzeltmesi

| Kod | Bulgu | Uygulanan Düzeltme | Dosyalar |
|---|---|---|---|
| **Y1** | `SECURITY DEFINER` sistem fonksiyonları (`fn_auth_get_user_by_email`, `fn_auth_set_reset_token`, `fn_system_due_soon_cards`, `fn_system_insert_due_notification`) aktif kullanıcı oturumu içinden çağrılabiliyordu | `app_current_user_id() IS NOT NULL` durumunda `42501` fırlatılıyor; `fn_system_insert_due_notification` ayrıca kartın aktifliğini ve 24s penceresini doğruluyor | `db/migrations/006_auth_security_definer.sql` |
| **Y2** | Arşivlenmiş kartlarda alt görev/yorum/üstlenme DB ve API katmanında engellenmiyordu | `fn_arsivli_kart_alt_kayit_engelle` kartın `arsivlendi_mi` bayrağını da kontrol ediyor; API'de `claim`, alt görev ve yorum uç noktaları `409 CARD_ARCHIVED` dönüyor (cascade `DELETE` korunur) | `db/migrations/003_state_machine_and_rank.sql`, `backend/app/modules/cards/router.py` |
| **Y3** | Proje arşivleme/üye çıkarma olayları WebSocket üzerinden yayınlanmıyordu; `create_card` `client_request_id` sorgusu proje kapsamlı değildi | `archive_project` (`project_archived`) ve `remove_project_member` (`project_updated`) yayınları eklendi; `client_request_id` sorgusu `proje_id` ile sınırlandı | `backend/app/modules/projects/router.py`, `backend/app/modules/cards/router.py` |
| **Y4** | `ProfileUpdateRequest` `extra="allow"` ile bilinmeyen alanları yoksayıyordu; boşluklu `ad_soyad` kabul edilebiliyordu | `extra="forbid"` aktif edildi; `auth`, `profile` ve `team` uç noktalarında kırpılmış boş ad soyad `400` ile reddediliyor | `backend/app/modules/profile/router.py`, `backend/app/modules/auth/router.py`, `backend/app/modules/team/router.py` |
| **Y5** | Arama sorgularında `LIKE` joker karakterleri (`%`, `_`, `\`) kaçırılmıyordu; `restore.sh` hedef DB adını doğrulamıyordu; Nginx güvenlik başlıkları eksikti; CORS metod/başlıkları `*` idi | Arama `ESCAPE '\'` uyguluyor; `restore.sh` `^[A-Za-z_][A-Za-z0-9_]*$` doğrulaması yapıyor; Nginx `server_tokens off`, `X-Content-Type-Options`, `X-Frame-Options`, `Referrer-Policy`, `Permissions-Policy` eklendi; CORS izin listesi daraltıldı | `backend/app/modules/search/router.py`, `infra/scripts/restore.sh`, `infra/nginx.conf`, `backend/app/main.py` |
| **Y6** | Flutter `ApiClient` non-JSON hata yanıtlarında (502 HTML) `FormatException` verebiliyor, HTTP timeout içermiyor ve `401`/`ACCOUNT_INACTIVE` durumunda oturumu kapatmıyordu; bazı ekranlarda `ApiException` yakalanmıyordu; `SearchScreen` arşivli projeyi düzenlenebilir sanabiliyordu | `15 sn` HTTP zaman aşımı, güvenli JSON çözümleme, `onUnauthorized` oturum düşürme geri çağrısı, ekranlarda `try/catch (ApiException)` ve `archivedProjectIds` kontrolü eklendi | `app/lib/core/api_client.dart`, `app/lib/main.dart`, `app/lib/screens/search_screen.dart`, `app/lib/screens/card_detail_screen.dart`, `app/lib/screens/notifications_screen.dart`, `app/lib/screens/team_screen.dart`, `app/lib/screens/project_info_screen.dart` |
| **Y7** | Yönetici kullanıcının rolünü değiştirdiğinde mevcut oturumu açık kalıyordu | `PATCH /team/users/{id}` rol değiştiğinde `oturum_versiyonu` artırır ve `hub.disconnect_user()` çağırır | `backend/app/modules/team/router.py` |
| **Y8** | `add-to-board` güncellemesinde durum koşulu atomik değildi | `UPDATE gorev_karti ... WHERE id = %s::uuid AND durum = 'Olusturuldu' RETURNING id` ile yarış durumu engellendi | `backend/app/modules/cards/router.py` |
| **Flutter SDK** | `app/pubspec.yaml` Dart `^3.14.2` ve kullanılmayan `material_ui: ^1.1.0` nedeniyle Dart `3.11.5` ortamında çözümlenmiyordu | Kullanılmayan `material_ui` kaldırıldı (`0` kullanım doğrulandı), `sdk: ^3.11.0` olarak güncellendi | `app/pubspec.yaml` |

---

## 3. Doğrulama Sonuçları (Canlı Koşumlar)

### 3.1. `docker compose` Gizli Anahtar Zorunluluğu (`B2`)
```text
error while interpolating services.backend.environment.DATABASE_URL: required variable APP_DB_PASSWORD is missing a value: APP_DB_PASSWORD tanimli olmalidir
...
compose_exit=1
```

### 3.2. Backend, Veritabanı, RLS, Performans & Güvenlik Testleri (`pytest`)
Komut: `.\.venv\Scripts\python.exe -m pytest -v -s tests/ --ignore=tests/test_nginx_e2e_proxy.py`

```text
22 passed in 16.99s
- tests/test_auth_lockout_kvkk.py (3/3 PASSED)
- tests/test_concurrency_claim.py (1/1 PASSED — IOG-08)
- tests/test_delete_cascade_iog09.py (1/1 PASSED — IOG-09)
- tests/test_idempotency_create.py (1/1 PASSED — IOG-07)
- tests/test_realtime_latency_iog01.py (1/1 PASSED — IOG-01: min=14.65 ms, ort=16.39 ms, maks=24.67 ms)
- tests/test_rls_negative.py (3/3 PASSED)
- tests/test_search_perf_iog02.py (1/1 PASSED — IOG-02: min=11.17 ms, ort=13.29 ms, maks=17.62 ms)
- tests/test_security_and_bugfixes.py (10/10 PASSED — B1, B2, B3, B4, B5, B6, B8 logout & deactivate, B9, B10, Y1, Y2, Y4, Y5)
- tests/test_state_machine.py (1/1 PASSED)
```

### 3.3. Flutter Statik Analiz, Widget/Birim Testleri ve Web Derleme
```text
flutter analyze: No issues found! (ran in 3.8s)
flutter test -r expanded: 8/8 All tests passed! (Ekran 1, 2, 4, 5, 7, IOG-05/10 15/15 responsive + B1/Y6 ApiClient + B7 ProjectRealtimeClient)
flutter build web --release: Built build\web (49.1s, exit 0)
```

### 3.4. Nginx Reverse Proxy, Güvenlik Başlıkları ve WebSocket E2E (`127.0.0.1:8088`)
```text
HEADERS: {'server': 'nginx', 'x-content-type-options': 'nosniff', 'x-frame-options': 'DENY', 'referrer-policy': 'no-referrer', 'permissions-policy': 'geolocation=(), microphone=(), camera=()'}
GET /api/v1/health -> 200 {'status': 'ok', 'db': True}
NGINX_WS_OK: {'type': 'connected', 'project_id': '20000000-0000-0000-0000-000000000001'} pong
```

### 3.5. Yedekleme ve Geri Yükleme (`backup.sh` / `restore.sh` + SQL Injection Engeli)
```text
restore.sh "bad'; DROP DATABASE gorevakis;--" -> [RESTORE] Hata: Gecersiz hedef veritabani adi (sqli_exit=1)
backup.sh -> [BACKUP] Tamamlandi: boyut=12556 bayt, sure=0 sn
restore.sh ... gorevakis_restore_test -> 9/9 tablo dogrulandi, sure=0 sn (restore_exit=0)
```
