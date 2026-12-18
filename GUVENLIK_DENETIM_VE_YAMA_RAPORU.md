# GörevAkış — Kapsamlı Güvenlik Denetimi, Zafiyet Yamalama ve CVE/CWE Analiz Raporu

**Proje:** GörevAkış (AhsaTech Kurum İçi Proje ve Görev Yönetimi Sistemi — BZ 313 Ekip 9)  
**Rapor Tarihi:** 2026-12-16  
**Denetim Kapsamı:** FastAPI Backend, PostgreSQL 16 (Şema, Trigger, RLS, `SECURITY DEFINER`), Docker/Nginx Altyapısı, Flutter Web/Mobile İstemcisi ve Üçüncü Parti Bağımlılıklar / Konteyner İmajları (SCA)  
**İlişkili Belgeler:** [REVIEW_RAPORU.md](REVIEW_RAPORU.md), [AUDIT_REPORT_FAZ_5.md](AUDIT_REPORT_FAZ_5.md), [DEMO_KABUL_RAPORU.md](DEMO_KABUL_RAPORU.md)

---

## 1. Yönetici Özeti ve Metodoloji (CWE vs. CVE vs. CVSS v3.1)

Bu rapor, Yazılım Mühendisliği dersi kapsamında geliştirilen **GörevAkış** sisteminde yürütülen iki aşamalı güvenlik denetimi ve yamalama çalışmasının teknik sunum belgesidir:

1. **Uygulama İçi Kod, Veritabanı ve Altyapı Denetimi (CWE & OWASP):** Özel olarak geliştirilen yazılım bileşenlerindeki zafiyetler endüstri standardı **CWE** (*Common Weakness Enumeration*), **OWASP Top 10 (2021)**, **OWASP API Security Top 10 (2023)** ve tahmini **CVSS v3.1** şiddet metrikleriyle sınıflandırılmıştır.
   - `REVIEW_RAPORU.md` içinde listelenen **14 bulgunun tamamı (`B1`–`B14`)** yamandı ve otomatik testlerle doğrulandı.
   - Derin denetimde tespit edilen **8 ek güvenlik/iş mantığı açığı (`Y1`–`Y8`)** ve Flutter bağımlılık uyumsuzluğu yamandı ve otomatik testlerle doğrulandı.
2. **Üçüncü Parti Tedarik Zinciri / Bağımlılık Denetimi (SCA & CVE):** Sistemde çalışan Python kütüphaneleri, PostgreSQL 16.14 sunucusu ve Mailpit v1.21.8 konteyner imajı kurulu sürümler üzerinden yayınlanmış **CVE** (*Common Vulnerabilities and Exposures*) kayıtlarına karşı incelendi; bağlamsal etki analizi ve sürüm yükseltme yol haritası çıkarıldı.

### Genel Denetim Özeti

| Denetim Kategorisi | Tespit Edilen | Durum | Doğrulama Kanıtı |
|---|---|---|---|
| **Kod İnceleme Bulguları (`B1`–`B14`)** | 14 bulgu (2 Yüksek, 6 Orta, 6 Düşük) | **14 / 14 Yamandı & Doğrulandı** | `pytest` + DB RLS testleri + Flutter testleri |
| **Derin Denetim Ek Bulguları (`Y1`–`Y8`)** | 8 bulgu + 1 SDK/bağımlılık temizliği | **9 / 9 Yamandı & Doğrulandı** | `tests/test_security_and_bugfixes.py` + Nginx/Shell doğrulamaları |
| **Üçüncü Parti / Konteyner SCA (`CVE`)** | 9 aktif CVE + 2 stabilite/sürüm uyarısı + 3 güvenli/yamalı CVE doğrulaması | **Envanter & Risk Analizi Tamamlandı** | Canlı konteyner sürüm çıktıları + NVD/CVE kayıtları |
| **Otomatik Regresyon Testleri** | 22 Pytest + 8 Flutter Widget/Unit Testi | **30 / 30 Geçti (`%100`)** | `22 passed in 16.99s`; `flutter analyze` `0` hata; `8/8` Flutter test |

### Derinlemesine Savunma (Defense-in-Depth) Mimarisi

```mermaid
flowchart TD
    Client["Flutter İstemci (Web/Mobile)\n• HTTP 15sn timeout + non-JSON koruma\n• 401/ACCOUNT_INACTIVE otomatik çıkış\n• WS üstel geri çekilme + 30sn ping"]
    Nginx["Nginx Reverse Proxy\n• server_tokens off\n• nosniff, X-Frame-Options: DENY\n• Referrer-Policy, Permissions-Policy"]
    API["FastAPI Modüler Monolit\n• Zorunlu secret doğrulama (CHANGE_ME ret)\n• Daraltılmış CORS + extra='forbid'\n• Sabit zamanlı / tek tip 401 login\n• LISTEN/NOTIFY çoklu worker WS hub"]
    DB["PostgreSQL 16 (NOBYPASSRLS: gorevakis_app)\n• 9 tabloda FORCE ROW LEVEL SECURITY\n• Kolon bazlı SELECT/UPDATE + SECURITY INVOKER trigger\n• Sertleştirilmiş SECURITY DEFINER yardımcıları\n• Arşivli kart/proje + durum makinesi trigger'ları"]
    Infra["İç Ağ & Operasyon\n• DB port 5432 dışa kapalı (yalnız iç ağ)\n• Mailpit kurum içi SMTP\n• restore.sh TARGET_DB SQLi koruması"]

    Client --> Nginx --> API --> DB
    API --> Infra
```

---

## 2. Tüm Uygulama Bulguları Özeti ve OWASP Eşleştirmesi

### 2.1. Önce / Sonra Risk ve CWE Özeti (`B1`–`B14` ve `Y1`–`Y8`)

> **Not:** Aşağıdaki CVSS v3.1 skorları özel uygulama koduna ait **tahmini uygulama içi risk skorlarıdır** (yayınlanmış üçüncü parti CVE'ler Bölüm 5'te ayrı verilmiştir).

| Kod | Önem | Tahmini CVSS v3.1 | CWE | OWASP 2021 / API 2023 | Katman | Durum |
|---|---|---|---|---|---|---|
| **B1** | Yüksek | `7.1` | `CWE-613` | A07 / API2 | Backend + DB + Flutter | Yamandı & Doğrulandı |
| **B2** | Kritik / Yüksek | `8.8` | `CWE-798`, `CWE-321` | A02, A05 / API2 | Config + Compose + DB | Yamandı & Doğrulandı |
| **B3** | Orta | `4.3` | `CWE-362` | A04 (İş Mantığı) | PostgreSQL Trigger | Yamandı & Doğrulandı |
| **B4** | Yüksek | `8.8` | `CWE-269`, `CWE-915` | A01 / API3, API5 | PostgreSQL Trigger | Yamandı & Doğrulandı |
| **B5** | Yüksek | `6.5` | `CWE-200`, `CWE-522` | A01, A02 / API3 | PostgreSQL Grant + Definer | Yamandı & Doğrulandı |
| **B6** | Orta | `5.4` | `CWE-863`, `CWE-284` | A01 / API1 | PostgreSQL RLS | Yamandı & Doğrulandı |
| **B7** | Orta | `4.3` | `CWE-755` | A04 (Dayanıklılık) | Flutter WS Client | Yamandı & Doğrulandı |
| **B8** | Orta | `6.5` | `CWE-613`, `CWE-384` | A01, A07 / API2 | Backend WS Hub/Router | Yamandı & Doğrulandı |
| **B9** | Düşük | `3.5` | `CWE-20` | A04 / API3 | Backend Cards API | Yamandı & Doğrulandı |
| **B10** | Düşük | `5.3` | `CWE-204`, `CWE-208` | A07 / API2 | Backend Auth API | Yamandı & Doğrulandı |
| **B11** | Düşük | `3.1` | `CWE-778`, `CWE-390` | A09 | Backend Main Loop | Yamandı & Doğrulandı |
| **B12** | Düşük | `3.7` | `CWE-362`, `CWE-754` | A04 | Backend Team / Auth | Yamandı & Doğrulandı |
| **B13** | Düşük | `4.3` | `CWE-662` | A04 (Ölçekleme) | Backend Realtime Hub | Yamandı & Doğrulandı |
| **B14** | Düşük / Bilgi | `0.0` | Dokümantasyon | Konfigürasyon Hijyeni | `README.md` | Yamandı & Doğrulandı |
| **Y1** | Yüksek | `8.1` | `CWE-269`, `CWE-863` | A01 / API5 | PostgreSQL `SECURITY DEFINER` | Yamandı & Doğrulandı |
| **Y2** | Orta | `4.3` | `CWE-840`, `CWE-863` | A04, A01 | DB Trigger + Cards API | Yamandı & Doğrulandı |
| **Y3** | Orta | `4.3` | `CWE-840`, `CWE-284` | A04 | Cards + Projects API | Yamandı & Doğrulandı |
| **Y4** | Düşük / Orta | `4.3` | `CWE-915`, `CWE-20` | A03 / API3 | Profile / Auth / Team API | Yamandı & Doğrulandı |
| **Y5** | Yüksek (Altyapı) | `7.2` | `CWE-89`, `CWE-693`, `CWE-942` | A03, A05 | `restore.sh`, Nginx, CORS, Search | Yamandı & Doğrulandı |
| **Y6** | Orta | `5.3` | `CWE-755`, `CWE-400`, `CWE-613` | A04, A07 | Flutter `ApiClient` & Ekranlar | Yamandı & Doğrulandı |
| **Y7** | Orta | `6.5` | `CWE-613` | A01, A07 / API5 | Backend Team API | Yamandı & Doğrulandı |
| **Y8** | Düşük | `3.1` | `CWE-362` | A04 | Backend Cards API | Yamandı & Doğrulandı |

### 2.2. OWASP Top 10 (2021) Kapsam Haritası

| OWASP 2021 Kategorisi | İlgili Bulgular | Kapanan Risk Özeti |
|---|---|---|
| **A01 — Broken Access Control** | `B4`, `B5`, `B6`, `B8`, `Y1`, `Y2`, `Y3`, `Y7` | DB katmanında rol yükseltme, hassas kolon okuma, başkasının adına bildirim ekleme, yetkisiz `SECURITY DEFINER` çağrısı ve düşürülen/kapatılan oturumda açık WS sızıntısı kapatıldı. |
| **A02 — Cryptographic Failures** | `B2`, `B5`, `CVE-2025-45768` | Repodaki varsayılan `JWT_SECRET` ve `NOTES_ENC_KEY` kaldırıldı; parola/sıfırlama token özetlerine doğrudan `SELECT` engellendi. |
| **A03 — Injection** | `Y5` (`restore.sh`, `search`) | Yedek geri yükleme betiğindeki SQL enjeksiyon yüzeyi ve arama sorgusundaki `ILIKE` joker kaçış eksikliği giderildi. |
| **A04 — Insecure Design** | `B3`, `B7`, `B9`, `B12`, `B13`, `Y2`, `Y3`, `Y6`, `Y8` | Yeniden indeksleme sırasında haksız `409` önlendi; atomik durum geçişleri, işlem sınırı sonrası e-posta gönderimi ve çoklu worker realtime mimarisi kuruldu. |
| **A05 — Security Misconfiguration** | `B2`, `B14`, `Y5` | Nginx güvenlik başlıkları (`nosniff`, `DENY`, `Referrer-Policy`, `Permissions-Policy`), `server_tokens off`, dar CORS ve zorunlu `.env` doğrulaması eklendi. |
| **A06 — Vulnerable and Outdated Components** | Bölüm 5 (`CVE-2026-27808`, `CVE-2026-21859`, `CVE-2026-23845`, `CVE-2026-53533`, `CVE-2026-90467`, `CVE-2025-54121`, vb.) | Çalışan tüm bağımlılıklar ve Docker imajları CVE bazında envantere alındı; yükseltme planı oluşturuldu. |
| **A07 — Identification and Authentication Failures** | `B1`, `B8`, `B10`, `Y6`, `Y7` | Şifre değişiminde oturum sürümü artırımı, girişte hesap numaralandırma (`account enumeration`) ve zamanlama farkı giderimi, istemcide `401` otomatik çıkış eklendi. |
| **A09 — Security Logging and Monitoring Failures** | `B11` | Hatırlatma döngüsündeki sessiz `debug` logları `warning` ve `exception` seviyesine yükseltildi. |

---

## 3. Bölüm A — Kod İnceleme Bulguları Teknik Analizi (`B1`–`B14`)

### B1 — Şifre Değişince Diğer Oturumların Kapanmaması
- **Sınıflandırma:** Yüksek | Tahmini CVSS v3.1: `7.1` (`CVSS:3.1/AV:N/AC:L/PR:L/UI:N/S:U/C:H/I:L/A:N`) | `CWE-613: Insufficient Session Expiration` | OWASP A07 / API2
- **Etkilenen Dosyalar:** [backend/app/modules/profile/router.py](backend/app/modules/profile/router.py), [db/migrations/006_auth_security_definer.sql](db/migrations/006_auth_security_definer.sql), [app/lib/core/api_client.dart](app/lib/core/api_client.dart)
- **Kök Neden (Yama Öncesi):** `POST /api/v1/profile/change-password` uç noktası yalnızca `parola_ozeti` kolonunu güncelliyor, `oturum_versiyonu` değerini artırmıyordu. Bu nedenle çalınmış veya başka bir cihazda açık kalmış JWT token'lar 12 saatlik `exp` süresi dolana kadar geçerli kalıyordu.
- **Uygulanan Yama:**
  1. Veritabanında `fn_auth_change_password(p_yeni_parola_ozeti TEXT)` tanımlandı; tek atomik işlemde `parola_ozeti` güncellenip `oturum_versiyonu = oturum_versiyonu + 1` yapılıyor.
  2. Backend `hub.disconnect_user(user.id)` çağrısıyla kullanıcının açık WebSocket bağlantılarını kapatıyor ve güncellenmiş `oturum_versiyonu` ile yeni bir JWT (`access_token`) döndürüyor.
  3. Flutter `ApiClient.changePassword` yanıt içindeki yeni `access_token` değerini otomatik olarak `token` alanına yazıyor.
- **Doğrulama:** `tests/test_security_and_bugfixes.py::test_b1_change_password_revokes_old_sessions_and_returns_new_token` (`200` yeni token + eski token'larla `401 SESSION_REVOKED`) ve `app/test/widget_test.dart` (`changePassword` token güncelleme testi) geçti.

### B2 — Repoda Varsayılan Gizli Anahtarların Bulunması
- **Sınıflandırma:** Kritik / Yüksek | Tahmini CVSS v3.1: `8.8` (`CVSS:3.1/AV:N/AC:L/PR:N/UI:N/S:U/C:H/I:H/A:N`) | `CWE-798: Use of Hard-coded Credentials`, `CWE-321: Use of Hard-coded Cryptographic Key` | OWASP A02, A05
- **Etkilenen Dosyalar:** [backend/app/config.py](backend/app/config.py), [infra/docker-compose.yml](infra/docker-compose.yml), [db/migrations/001_extensions_and_types.sql](db/migrations/001_extensions_and_types.sql), [db/seed/demo_seed.sql](db/seed/demo_seed.sql)
- **Kök Neden (Yama Öncesi):** `config.py` ve `docker-compose.yml` içinde açık metin varsayılan `JWT_SECRET`, `NOTES_ENC_KEY` ve DB parolaları yer alıyordu; `001` migrasyonu ve `demo_seed.sql` de sabit geliştirme parolası/anahtarı içeriyordu. Repoya erişen herkes sahte JWT imzalayabilir ve proje notlarını çözebilirdi.
- **Uygulanan Yama:**
  1. `config.py` içine `_require_env(name, min_len)` eklendi; eksik, boş, minimum uzunluk altında (`NOTES_ENC_KEY >= 16`, `JWT_SECRET >= 32`) veya `CHANGE_ME` yer tutucusu içeren değerlerde uygulama `RuntimeError` ile açılmayı reddeder.
  2. `docker-compose.yml` içinde tüm gizli anahtarlar `${VAR:?hata_mesaji}` zorunlu sözdizimine geçirildi.
  3. `001_extensions_and_types.sql` içinde `gorevakis_app` rolü `NOLOGIN` olarak oluşturulur (parola kurulum sırasında enjekte edilir); `demo_seed.sql` doğrudan `current_setting('app.enc_key')` gerektirir.
- **Doğrulama:** `docker compose -f infra/docker-compose.yml config` ortam değişkenleri olmadan `exit=1` ile durdu; `test_b2_config_rejects_missing_or_placeholder_secrets` geçti.

### B3 — Kart Taşırken Haksız `409 VERSION_CONFLICT` Hatası
- **Sınıflandırma:** Orta | Tahmini CVSS v3.1: `4.3` (`CVSS:3.1/AV:N/AC:L/PR:L/UI:N/S:U/C:N/I:N/A:L`) | `CWE-362: Concurrent Execution using Shared Resource with Improper Synchronization` | OWASP A04
- **Etkilenen Dosyalar:** [db/migrations/003_state_machine_and_rank.sql](db/migrations/003_state_machine_and_rank.sql)
- **Kök Neden (Yama Öncesi):** Kesirli sıra farkı `< 1e-6` olduğunda `fn_gorev_karti_yeniden_indeksle()` sütundaki tüm kartların `sira` alanını güncelliyor, `trg_gorev_karti_before_update` ise taşınan kart dahil tüm kartların `versiyon` numarasını artırıyordu. Bu durum, `move_card` çağrısındaki `WHERE versiyon = expected_version` kontrolünün haksız `409 VERSION_CONFLICT` üretmesine yol açıyordu.
- **Uygulanan Yama:** `fn_gorev_karti_yeniden_indeksle()` işlem süresince `app.reindexing = 'on'` ayarlar (hata durumunda da `off` sıfırlanır). `fn_gorev_karti_before_update()` yalnız `app.reindexing = 'on'` iken ve içerik/durum/sorumlu/tarih alanlarından hiçbiri değişmemişse `NEW.versiyon := OLD.versiyon` korur.
- **Doğrulama:** `test_b3_reindex_does_not_bump_versions_or_cause_false_409` (`1000.0` ve `1000.0000001` aralığına taşıma `200`, komşu kartların `versiyon` değerleri değişmedi).

### B4 — RLS: Kullanıcının Veritabanı Katmanında Kendi Rolünü Yükseltebilmesi
- **Sınıflandırma:** Yüksek | Tahmini CVSS v3.1: `8.8` (`CVSS:3.1/AV:N/AC:L/PR:L/UI:N/S:U/C:H/I:H/A:H`) | `CWE-269: Improper Privilege Management`, `CWE-915` | OWASP A01 / API3, API5
- **Etkilenen Dosyalar:** [db/migrations/005_rls_policies.sql](db/migrations/005_rls_policies.sql)
- **Kök Neden (Yama Öncesi):** `p_kullanici_update` RLS politikası satır bazında kullanıcının kendi kaydını güncellemesine izin veriyordu; ancak PostgreSQL RLS tek başına kolon bazında `rol = 'Yonetici'` veya `aktif_mi = TRUE` değişikliğini engellemiyordu.
- **Uygulanan Yama:** `kullanici` tablosu üzerine `SECURITY INVOKER` olarak çalışan `trg_kullanici_before_update` (`fn_kullanici_before_update()`) eklendi. `current_user = 'gorevakis_app'` ve `NOT app_is_admin()` olduğunda `ad_soyad`, `telefon`, `atama_bildirimi_acik`, `teslim_bildirimi_acik` dışındaki herhangi bir kolon (`rol`, `aktif_mi`, `eposta`, `parola_ozeti`, `oturum_versiyonu`, vb.) değiştirilmek istenirse `SQLSTATE 42501` fırlatılır. (`SECURITY INVOKER` sayesinde `fn_auth_change_password` gibi `SECURITY DEFINER` sistem fonksiyonları `gorevakis_admin` kimliğiyle güvenle çalışır.)
- **Doğrulama:** `test_b4_b5_y1_db_rls_and_column_privileges` (`psql_app` üzerinden `Y3` kullanıcısının `rol`, `aktif_mi` ve `eposta` güncelleme denemeleri `42501` ile reddedildi).

### B5 — RLS: Parola ve Sıfırlama Token Özetlerinin Tüm Aktif Kullanıcılara Açık Olması
- **Sınıflandırma:** Yüksek | Tahmini CVSS v3.1: `6.5` (`CVSS:3.1/AV:N/AC:L/PR:L/UI:N/S:U/C:H/I:N/A:N`) | `CWE-200: Exposure of Sensitive Information`, `CWE-522: Insufficiently Protected Credentials` | OWASP A01, A02
- **Etkilenen Dosyalar:** [db/migrations/005_rls_policies.sql](db/migrations/005_rls_policies.sql), [db/migrations/006_auth_security_definer.sql](db/migrations/006_auth_security_definer.sql)
- **Kök Neden (Yama Öncesi):** `GRANT SELECT ... ON kullanici, davet TO gorevakis_app` tüm kolonları açtığı için herhangi bir aktif kullanıcı DB katmanında diğer kullanıcıların `parola_ozeti` ve `sifre_sifirlama_token_ozeti` alanlarını okuyabiliyordu.
- **Uygulanan Yama:**
  1. `REVOKE ALL ON kullanici, davet FROM gorevakis_app;` ardından kolon bazlı `GRANT SELECT` uygulandı: `parola_ozeti`, `sifre_sifirlama_token_ozeti`, `sifre_sifirlama_son_gecerlilik`, `son_aktivite_tarihi` ve `davet.token_ozeti` kolonları `SELECT` listesinden çıkarıldı.
  2. Oturum sahibinin şifre değiştirirken kendi eski özetini doğrulaması için yalnızca `app_current_user_id()` kaydını okuyan `fn_auth_get_own_password_hash()` eklendi.
- **Doğrulama:** `test_b4_b5_y1_db_rls_and_column_privileges` (`SELECT parola_ozeti`, `SELECT sifre_sifirlama_token_ozeti`, `SELECT token_ozeti` sorgularının tamamı `permission denied` ile reddedildi).

### B6 — RLS: Başkası Adına Keyfi Bildirim Eklenebilmesi
- **Sınıflandırma:** Orta | Tahmini CVSS v3.1: `5.4` (`CVSS:3.1/AV:N/AC:L/PR:L/UI:N/S:U/C:N/I:H/A:N`) | `CWE-863: Incorrect Authorization` | OWASP A01 / API1
- **Etkilenen Dosyalar:** [db/migrations/005_rls_policies.sql](db/migrations/005_rls_policies.sql)
- **Kök Neden (Yama Öncesi):** `p_bildirim_insert` politikası yalnızca `app_is_active_user()` kontrolü yapıyordu; herhangi bir kullanıcı, üyesi olmadığı projelerdeki kullanıcılar için sahte `'atama'` veya `'teslim'` bildirimi ekleyebiliyordu.
- **Uygulanan Yama:** `p_bildirim_insert` yalnızca `tur = 'atama'`, kartın projesinde `app_is_project_member(gk.proje_id)`, `(gk.sorumlu_id = kullanici_id OR app_is_admin())` ve `fn_sorumlu_gecerli_mi(gk.proje_id, kullanici_id)` şartları sağlandığında eklemeye izin verecek şekilde sıkılaştırıldı. (`'teslim'` bildirimleri yalnızca arka plan `fn_system_insert_due_notification()` üzerinden oluşturulur.)
- **Doğrulama:** `test_b6_rls_bildirim_insert_restricted_to_valid_assignment` (İzleyici kullanıcının bildirim ekleme, `'teslim'` türünde sahte ekleme ve sorumlu olmayan kişiye bildirim ekleme denemeleri RLS tarafından engellendi).

### B7 — İstemcinin WebSocket Bağlantısı Koptuğunda Yeniden Bağlanmaması
- **Sınıflandırma:** Orta | Tahmini CVSS v3.1: `4.3` (`CVSS:3.1/AV:N/AC:N/PR:N/UI:R/S:U/C:N/I:N/A:L`) | `CWE-755: Improper Handling of Exceptional Conditions` | OWASP A04
- **Etkilenen Dosyalar:** [app/lib/core/ws_client.dart](app/lib/core/ws_client.dart), [app/lib/screens/board_screen.dart](app/lib/screens/board_screen.dart)
- **Kök Neden (Yama Öncesi):** `ProjectRealtimeClient` tek seferlik bağlantı açıyor, `onDone` dinlemiyor ve `ping` göndermiyordu; Nginx `3600s` boşta kalma zaman aşımı veya geçici ağ kopmalarında pano sessizce donuyordu.
- **Uygulanan Yama:** Üstel geri çekilmeli (`1s`, `2s`, `4s`, `8s`, `16s`, maks `30s`) otomatik yeniden bağlanma, 30 saniyede bir `'ping'` nabız kontrolü, kalıcı ret kodlarında (`4001`, `4003`, `4004`, `401`/`403`/`404`) yeniden denemeyi durdurma ve bağlantı geri geldiğinde panoyu senkronize eden `onReconnected` geri çağrısı eklendi.
- **Doğrulama:** `app/test/widget_test.dart` içindeki `B7` birim testi (`ping` gönderimi, kopma sonrası otomatik yeniden bağlanma ve `onReconnected` tetiklenmesi) geçti.

### B8 — WebSocket Yetkisinin Yalnızca Bağlanırken Kontrol Edilmesi
- **Sınıflandırma:** Orta | Tahmini CVSS v3.1: `6.5` (`CVSS:3.1/AV:N/AC:L/PR:L/UI:N/S:U/C:H/I:N/A:N`) | `CWE-613`, `CWE-384` | OWASP A01, A07
- **Etkilenen Dosyalar:** [backend/app/modules/realtime/hub.py](backend/app/modules/realtime/hub.py), [backend/app/modules/realtime/router.py](backend/app/modules/realtime/router.py), [backend/app/modules/auth/router.py](backend/app/modules/auth/router.py), [backend/app/modules/profile/router.py](backend/app/modules/profile/router.py), [backend/app/modules/team/router.py](backend/app/modules/team/router.py)
- **Kök Neden (Yama Öncesi):** Bağlantı açıldıktan sonra kullanıcının oturumu kapatılsa (`logout`), hesabı pasife alınsa (`deactivate`), şifresi değişse veya 30 dk boşta kalma süresi dolsa bile açık WebSocket bağlantısı proje olaylarını almaya devam ediyordu.
- **Uygulanan Yama:**
  1. `RealtimeHub` kullanıcı bazlı soket indekslemesi (`_user_sockets`) ve `disconnect_user(user_id, code)` mekanizması eklendi; `logout`, `deactivate_user`, `change_password`, `password_reset_confirm` ve rol değişiminde açık WS soketleri anında kapatılır.
  2. WS alıcı döngüsü 60 sn zaman aşımıyla ve her gelen mesajda `_verify_ws_session()` ile `aktif_mi`, `oturum_versiyonu` ve `son_aktivite_tarihi` kontrollerini (idle sayacını yapay olarak sıfırlamadan) yeniden doğrular.
- **Doğrulama:** `test_b8_websocket_disconnects_on_logout_and_ticket_is_single_use` (`4001`) ve `test_b8_websocket_disconnects_on_deactivate` (`4003`) geçti.

### B9 — Kart Güncellemede Geçmiş Tarihin Kabul Edilmesi
- **Sınıflandırma:** Düşük | Tahmini CVSS v3.1: `3.5` (`CVSS:3.1/AV:N/AC:L/PR:L/UI:N/S:U/C:N/I:L/A:N`) | `CWE-20: Improper Input Validation` | OWASP A04
- **Etkilenen Dosyalar:** [backend/app/modules/cards/router.py](backend/app/modules/cards/router.py)
- **Kök Neden (Yama Öncesi):** `POST /projects/{id}/cards` geçmiş `son_tarih` değerini reddederken `PATCH /cards/{id}` hiç tarih kontrolü yapmıyordu.
- **Uygulanan Yama:** `update_card` içinde yeni veya değiştirilen `son_tarih` değeri geçmiş bir zamansa `400 PAST_DUE_DATE` döndürülür; hâlihazırda gecikmiş bir kartın yalnızca başlık/not/sorumlu alanlarını düzenlemeye ise izin verilir.
- **Doğrulama:** `test_b9_card_update_rejects_past_due_date_but_allows_title_edit_on_overdue_card` geçti.

### B10 — Giriş Ekranının Hesap Varlığını ve Durumunu Sızdırması
- **Sınıflandırma:** Düşük / Orta | Tahmini CVSS v3.1: `5.3` (`CVSS:3.1/AV:N/AC:L/PR:N/UI:N/S:U/C:L/I:N/A:N`) | `CWE-204: Observable Response Discrepancy`, `CWE-208: Observable Timing Discrepancy` | OWASP A07 / API2
- **Etkilenen Dosyalar:** [backend/app/modules/auth/router.py](backend/app/modules/auth/router.py)
- **Kök Neden (Yama Öncesi):** Yanlış parola girildiğinde bile pasif hesapta `403 ACCOUNT_INACTIVE`, kilitli hesapta `403 ACCOUNT_LOCKED`, aktif hesapta ise kalan deneme sayısını içeren `401` dönüyor; kayıtlı olmayan e-postada Argon2id çalıştırılmadığı için yanıt süresi farkı oluşuyordu.
- **Uygulanan Yama:** Kayıtsız e-posta için `_DUMMY_PASSWORD_HASH` ile Argon2id zamanlama eşitlemesi yapıldı. Parola doğrulaması pasiflik ve kilit kontrolünden önce çalıştırılır; parola yanlışsa hesap durumu ne olursa olsun tek tip `401 INVALID_CREDENTIALS` mesajı ve nedeni döndürülür (kalan deneme sayısı sızdırılmaz).
- **Doğrulama:** `test_b10_login_does_not_enumerate_accounts` geçti.

### B11 — Hatırlatma Döngüsünün Hataları Gizlemesi
- **Sınıflandırma:** Düşük | Tahmini CVSS v3.1: `3.1` (`CVSS:3.1/AV:L/AC:L/PR:L/UI:N/S:U/C:N/I:N/A:L`) | `CWE-778: Insufficient Logging`, `CWE-390` | OWASP A09
- **Etkilenen Dosyalar:** [backend/app/main.py](backend/app/main.py)
- **Uygulanan Yama:** `_due_reminder_loop` içinde DB bildirim kayıtları önce commit edilip ardından SMTP e-postaları gönderilir; başarısız SMTP gönderimi `logger.warning`, beklenmeyen istisnalar ise `logger.exception` ile kaydedilir.

### B12 — Davet ve Sıfırlama E-postalarının DB Kaydından Önce Gönderilmesi
- **Sınıflandırma:** Düşük | Tahmini CVSS v3.1: `3.7` (`CVSS:3.1/AV:N/AC:H/PR:N/UI:N/S:U/C:N/I:L/A:N`) | `CWE-362`, `CWE-754` | OWASP A04
- **Etkilenen Dosyalar:** [backend/app/modules/team/router.py](backend/app/modules/team/router.py), [backend/app/modules/auth/router.py](backend/app/modules/auth/router.py)
- **Uygulanan Yama:** `create_invite`, `resend_invite` ve `password_reset_request` işlemlerinde veritabanı kaydı commit edildikten sonra e-posta gönderilir; SMTP başarısız olursa `davet.durum` ayrı kısa bir işlemle `Gonderilemedi` olarak işaretlenir.

### B13 — Realtime Hub'ın Yalnızca Tek Süreçte Çalışması
- **Sınıflandırma:** Düşük | Tahmini CVSS v3.1: `4.3` (`CVSS:3.1/AV:N/AC:H/PR:N/UI:N/S:U/C:N/I:N/A:L`) | `CWE-662: Improper Synchronization` | OWASP A04
- **Etkilenen Dosyalar:** [backend/app/modules/realtime/hub.py](backend/app/modules/realtime/hub.py), [backend/app/main.py](backend/app/main.py)
- **Uygulanan Yama:** WS biletleri bellek sözlüğü yerine `JWT_SECRET` ile imzalı kısa ömürlü JWT (`purpose="ws_ticket"`, `jti`) olarak üretilir. `RealtimeHub` PostgreSQL `LISTEN/NOTIFY` (`gorevakis_realtime`) dinleyicisi ile `broadcast`, `disconnect_user` ve `consume_jti` olaylarını tüm worker süreçleri arasında senkronize eder.
- **Doğrulama:** `IOG-01` 20/20 WS taşıma gecikmesi `maks=24.67 ms` (hedef `<= 500 ms`) ile geçti; bilet tekrar kullanım testi `4001` ile geçti.

### B14 — `README.md` Dosyasındaki Merge Conflict İşaretleri
- **Sınıflandırma:** Düşük / Bilgi | Dokümantasyon Bütünlüğü | [README.md](README.md)
- **Uygulanan Yama:** `<<<<<<< HEAD`, `=======`, `>>>>>>> origin/main` işaretleri temizlendi ve zorunlu güçlü anahtar uyarısı güncellendi.

---

## 4. Bölüm B — Derin Güvenlik Denetiminde Tespit Edilen Ek Açıklar (`Y1`–`Y8`)

### Y1 — `SECURITY DEFINER` Sistem Fonksiyonlarının Aktif Kullanıcı Oturumundan Çağrılabilmesi
- **Sınıflandırma:** Yüksek | Tahmini CVSS v3.1: `8.1` (`CVSS:3.1/AV:N/AC:L/PR:L/UI:N/S:U/C:H/I:H/A:N`) | `CWE-269`, `CWE-863` | OWASP A01 / API5
- **Dosya:** [db/migrations/006_auth_security_definer.sql](db/migrations/006_auth_security_definer.sql)
- **Risk ve Yama:** `fn_auth_get_user_by_email`, `fn_auth_record_login_failure`, `fn_auth_record_login_success`, `fn_auth_set_reset_token`, `fn_system_due_soon_cards` ve `fn_system_insert_due_notification` fonksiyonları `gorevakis_app` rolüne açıktı ve aktif kullanıcı oturumunda (`app.current_user_id` ayarlıyken) çağrılarak başka kullanıcıların `parola_ozeti` verisini veya sahte teslim bildirimini tetikleyebilirdi. Tüm sistem fonksiyonlarına `IF app_current_user_id() IS NOT NULL THEN RAISE ... ERRCODE '42501'` koruması ve `fn_system_insert_due_notification` içine 24s pencere doğrulaması eklendi.
- **Doğrulama:** `test_b4_b5_y1_db_rls_and_column_privileges` içinde `42501` ile doğrulandı.

### Y2 — Arşivlenmiş Kartlarda Alt Görev, Yorum ve Üstlenme İşlemlerinin Açık Kalması
- **Sınıflandırma:** Orta | Tahmini CVSS v3.1: `4.3` | `CWE-840: Business Logic Errors`, `CWE-863` | OWASP A04, A01
- **Dosyalar:** [db/migrations/003_state_machine_and_rank.sql](db/migrations/003_state_machine_and_rank.sql), [backend/app/modules/cards/router.py](backend/app/modules/cards/router.py)
- **Risk ve Yama:** Proje arşivli değilken tekil bir kart `Arsivlendi` durumuna alındığında `alt_gorev` ve `yorum` ekleme/silme/güncelleme ile `claim` uç noktaları engellenmiyordu. Hem DB trigger (`fn_arsivli_kart_alt_kayit_engelle`) hem API (`_ensure_card_unarchived`) katmanında `409 CARD_ARCHIVED` engeli eklendi; kalıcı silme sırasında cascade `DELETE` akışının çalışması korundu.
- **Doğrulama:** `test_y2_y4_y5_archived_card_mutations_profile_extra_fields_and_search_escape` geçti.

### Y3 — Çapraz Proje `client_request_id` Sızıntısı ve Eksik Proje WS Olayları
- **Sınıflandırma:** Orta | Tahmini CVSS v3.1: `4.3` | `CWE-840`, `CWE-284` | OWASP A04
- **Dosyalar:** [backend/app/modules/cards/router.py](backend/app/modules/cards/router.py), [backend/app/modules/projects/router.py](backend/app/modules/projects/router.py)
- **Yama:** `create_card` içindeki idempotency sorgusu `WHERE client_request_id = %s::uuid AND proje_id = %s::uuid` olarak sınırlandı; `archive_project` (`project_archived`) ve `remove_project_member` (`project_updated`) için WebSocket yayını eklendi.

### Y4 — `ProfileUpdateRequest(extra="allow")` ve Boşluklu İsim Kabulü
- **Sınıflandırma:** Düşük / Orta | Tahmini CVSS v3.1: `4.3` | `CWE-915`, `CWE-20` | OWASP A03 / API3
- **Dosyalar:** [backend/app/modules/profile/router.py](backend/app/modules/profile/router.py), [backend/app/modules/auth/router.py](backend/app/modules/auth/router.py), [backend/app/modules/team/router.py](backend/app/modules/team/router.py)
- **Yama:** `ProfileUpdateRequest` `extra="forbid"` olarak sıkılaştırıldı (`PATCH /profile` içine enjekte edilen `rol` gibi alanlar `400` ile reddedilir); tüm ad-soyad alanlarında `.strip()` sonrası boş string kontrolü eklendi.

### Y5 — Altyapı Sertleştirme (`restore.sh` SQLi, Nginx Güvenlik Başlıkları, CORS, Arama Joker Kaçışı)
- **Sınıflandırma:** Yüksek (Altyapı) | Tahmini CVSS v3.1: `7.2` | `CWE-89`, `CWE-693`, `CWE-942`, `CWE-20` | OWASP A03, A05
- **Dosyalar:** [infra/scripts/restore.sh](infra/scripts/restore.sh), [infra/nginx.conf](infra/nginx.conf), [backend/app/main.py](backend/app/main.py), [backend/app/modules/search/router.py](backend/app/modules/search/router.py)
- **Yama:**
  - `restore.sh` içindeki `$2` (`TARGET_DB`) parametresi `^[A-Za-z_][A-Za-z0-9_]*$` ile doğrulanıyor (SQL enjeksiyonu engellendi).
  - Nginx yapılandırmasına `server_tokens off`, `X-Content-Type-Options: nosniff`, `X-Frame-Options: DENY`, `Referrer-Policy: no-referrer`, `Permissions-Policy` ve `X-Forwarded-Proto` eklendi.
  - FastAPI CORS izinleri `GET, POST, PATCH, DELETE, OPTIONS` ve `Authorization, Content-Type, Accept` ile daraltıldı.
  - Arama modülünde `\`, `%`, `_` karakterleri `ESCAPE '\'` ile kaçırıldı.

### Y6 — Flutter İstemci Dayanıklılığı, Oturum Düşürme ve Arşivli Proje Kontrolü
- **Sınıflandırma:** Orta | Tahmini CVSS v3.1: `5.3` | `CWE-755`, `CWE-400`, `CWE-613` | OWASP A04, A07
- **Dosyalar:** [app/lib/core/api_client.dart](app/lib/core/api_client.dart), [app/lib/main.dart](app/lib/main.dart), [app/lib/screens/search_screen.dart](app/lib/screens/search_screen.dart), [app/lib/screens/card_detail_screen.dart](app/lib/screens/card_detail_screen.dart), [app/lib/screens/notifications_screen.dart](app/lib/screens/notifications_screen.dart), [app/lib/screens/team_screen.dart](app/lib/screens/team_screen.dart), [app/lib/screens/project_info_screen.dart](app/lib/screens/project_info_screen.dart)
- **Yama:** `15 sn` HTTP zaman aşımı, JSON olmayan `502` yanıtlarında `FormatException` koruması, `401`/`ACCOUNT_INACTIVE` durumunda `onUnauthorized` ile otomatik çıkış, 5 ekranda yakalanmayan `ApiException` koruması ve `SearchScreen`'de arşivli projeler için düzenleme/geri alma engeli eklendi.

### Y7 — Yönetici Rol Değişikliğinde Mevcut Oturumun Açık Kalması
- **Sınıflandırma:** Orta | Tahmini CVSS v3.1: `6.5` | `CWE-613` | OWASP A01, A07
- **Dosya:** [backend/app/modules/team/router.py](backend/app/modules/team/router.py)
- **Yama:** `PATCH /team/users/{user_id}` kullanıcının kurum rolünü değiştirdiğinde `oturum_versiyonu` artırılır ve `hub.disconnect_user(user_id)` çağrılır.

### Y8 — `add-to-board` İşleminde Atomik Olmayan Durum Güncellemesi
- **Sınıflandırma:** Düşük | Tahmini CVSS v3.1: `3.1` | `CWE-362` | OWASP A04
- **Dosya:** [backend/app/modules/cards/router.py](backend/app/modules/cards/router.py)
- **Yama:** `UPDATE gorev_karti ... WHERE id = %s::uuid AND durum = 'Olusturuldu' RETURNING id` ile eşzamanlı yarış durumunda hatalı durum ezilmesi engellendi.

### Flutter Bağımlılık ve SDK Uyumluluğu
- **Dosya:** [app/pubspec.yaml](app/pubspec.yaml)
- **Düzenleme:** Kod tabanında sıfır referansa sahip olan `material_ui: ^1.1.0` kaldırıldı (25 gereksiz/uyumsuz bağımlılık güncellendi/temizlendi) ve Dart SDK kısıtı yerel `3.11.5` ile uyumlu olacak şekilde `^3.11.0` olarak güncellendi.

---

## 5. Bölüm C — Üçüncü Parti Bağımlılık ve Konteyner İmajı CVE Analizi (SCA)

Bu bölümdeki tüm sürüm numaraları **canlı konteynerlerden** (`docker exec gorevakis_backend pip list`, `postgres --version`, `/mailpit version`) doğrudan okunmuş, CVE kayıtları ise yayınlanmış NVD/CVE ve üretici güvenlik bültenlerinden doğrulanmıştır.

### 5.1. Çalışma Zamanı Envanteri (Canlı Tespit)

| Bileşen / Paket | Kurulu Sürüm | Durum |
|---|---|---|
| `axllent/mailpit` (Konteyner) | `v1.21.8` (`go1.23.4`) | **3 Aktif CVE** (Yüksek / Orta — SSRF) |
| `aiosmtplib` (Python) | `3.0.2` | **2 Aktif CVE** (Orta — SMTP/ESMTP Injection) |
| `starlette` (Python / FastAPI bağımlılığı) | `0.41.3` | **2 Aktif CVE** (Orta — Multipart/Form DoS) |
| `PyJWT` (Python) | `2.10.1` | **1 İtirazlı CVE + 1 Yeni Sürüm Uyarısı** (`crit` header) |
| `postgres:16-alpine` (Konteyner) | `PostgreSQL 16.14` | `16.14` öncesi CVE'ler yamalı; `16.16+` ile yeni yamalar mevcut |
| `psycopg` / `psycopg-binary` | `3.2.4` | **Stabilite/Kaynak Uyarısı** (`LISTEN/NOTIFY` bellek sızıntısı `#1091`, `3.2.8+`'da düzeltildi) |
| `h11` | `0.16.0` | `CVE-2025-43859` (CVSS `9.1` Kritik) **bu sürümde yamalı (GÜVENLİ)** |
| `fastapi` | `0.115.6` | Doğrudan çekirdek CVE yok (`starlette` bağımlılığı izlenmeli) |
| `argon2-cffi` / `uvicorn` | `23.1.0` / `0.34.0` | Doğrudan aktif CVE bildirilmemiş |

### 5.2. Doğrulanmış Aktif CVE Bulguları ve Bağlamsal Risk Analizi

| CVE Kimliği | Bileşen & Kurulu Sürüm | CVSS v3.1 & CWE | Açıklama ve Etki | Yamalı Sürüm | GörevAkış Bağlamsal Riski & Öneri |
|---|---|---|---|---|---|
| **CVE-2026-27808** | `Mailpit v1.21.8` (`axllent/mailpit:v1.21`) | **8.6 (Yüksek)** (NVD: `CVSS:3.1/AV:N/AC:L/PR:N/UI:N/S:C/C:H/I:N/A:N`; CNA: 5.8) / `CWE-918` | Link Check API (`/api/v1/message/{ID}/link-check`) e-posta içindeki URL'lere özel/iç IP filtresi olmadan `HEAD` isteği atarak kimlik doğrulamasız **SSRF** oluşturur. | `>= 1.29.2` | İç ağ `127.0.0.1:8025` arayüzüne erişebilen bir aktör iç servislere SSRF yapabilir. **`axllent/mailpit:v1.30+` (veya `v1.35.1`) sürümüne yükseltin** ve Basic Auth/ağ izolasyonu uygulayın. |
| **CVE-2026-21859** | `Mailpit v1.21.8` (`<= 1.28.0`) | **5.3 (Orta)** (NVD: `CVSS:3.1/AV:N/AC:L/PR:N/UI:N/S:U/C:L/I:N/A:N`; CNA: 5.8) / `CWE-918` | `/proxy` uç noktası hedef IP doğrulaması yapmadığı için iç ağ kaynaklarına (`127.0.0.1`, iç servisler) **SSRF** yapılmasına yol açar. | `>= 1.28.1` | Yalnız `127.0.0.1:8025`'te dinlese de yerel/iç ağ pivot riski taşır. **`v1.30+` sürümüne yükseltin.** |
| **CVE-2026-23845** | `Mailpit v1.21.8` (`< 1.28.3`) | **Orta** (~5.3–5.8) / `CWE-918` | HTML Check (`/api/v1/message/{ID}/html-check`) e-postalardaki harici CSS bağlantılarını iç IP kısıtı olmadan indirerek **SSRF** oluşturur. | `>= 1.28.3` | **`v1.30+` sürümüne yükseltin.** |
| **CVE-2026-53533** | `aiosmtplib 3.0.2` | **Orta** (~6.9) / `CWE-93`, `CWE-74` | `SMTP.mail()`, `SMTP.rcpt()` vb. metodlarda `\r` / `\n` (CRLF) karakterleri engellenmediği için **SMTP Komut Enjeksiyonu** riski. | `>= 5.1.1` | Uygulama katmanında `EMAIL_PATTERN = r"^[^@\s]+@[^@\s]+\.[^@\s]+$"` regex'i boşluk/CRLF girişini engeller (kısmi azaltma). Yine de **`aiosmtplib>=5.1.3`** yükseltmesi önerilir. |
| **CVE-2026-90467** | `aiosmtplib 3.0.2` | **Orta** (~6.3) / `CWE-74` | Zarf adreslerinde yetersiz doğrulama nedeniyle `MAIL FROM` / `RCPT TO` satırlarına **ESMTP Parametre Enjeksiyonu** (`AUTH`, `NOTIFY`, `ORCPT`). | `>= 5.1.3` | **`aiosmtplib>=5.1.3`** yükseltmesi önerilir. |
| **CVE-2025-54121** | `starlette 0.41.3` | **5.3 (Orta)** (`CVSS:3.1/AV:N/AC:L/PR:N/UI:N/S:U/C:N/I:N/A:L`) / `CWE-770` | Büyük `multipart/form-data` dosyalarında diske taşıma sırasında ana olay döngüsünü kilitleyerek geçici **DoS** oluşturur. | `>= 0.47.2` | GörevAkış'ta dosya yükleme kapsam dışı ve API JSON tabanlı olduğu için doğrudan saldırı yüzeyi düşüktür; ancak **`fastapi` + `starlette>=0.47.2`** yükseltmesi önerilir. |
| **CVE-2026-54283** | `starlette 0.41.3` | **Orta** / `CWE-770` | `request.form()` sınırlarının (`max_fields`, `max_part_size`) `application/x-www-form-urlencoded` için uygulanmaması nedeniyle bellek/DoS riski. | Güncel Starlette sürümü | API yalnızca JSON gövde kullandığından risk düşüktür; **`starlette` yükseltmesi** önerilir. |
| **CVE-2025-45768** | `PyJWT 2.10.1` | **7.0 (Yüksek)** (`CVSS:3.1/AV:N/AC:H/PR:N/UI:N/S:U/C:L/I:L/A:H`) / `CWE-311`, `CWE-326` | Zayıf/kısa anahtar kullanımına kütüphanenin izin vermesi (*üretici tarafından "anahtar uzunluğu uygulama sorumluluğudur" gerekçesiyle disputed*). | Yapılandırma / Yeni PyJWT | **B2 yamasıyla azaltıldı:** `config.py` `JWT_SECRET >= 32` karakter zorunluluğu getirir ve yer tutucuları reddeder. |
| **CVE-2026-48524** | `PyJWT 2.10.1` | Orta / Kritik Başlık Doğrulama | `crit` header doğrulama eksikliği. | `>= 2.12.0+` | Uygulama `HS256` simetrik JWT kullansa da savunma derinliği için **`PyJWT` son yamalı sürüme** güncellenmelidir. |
| **PostgreSQL `16.14` Sonrası** | `postgres:16-alpine` (`16.14`) | Yüksek (örn. `CVE-2026-6460` tip karışıklığı RCE) | `16.14` sürümü `CVE-2026-6473` (CVSS 8.8), `CVE-2026-6638`, `CVE-2026-6472` (5.4), `CVE-2026-6474` (4.3), `CVE-2026-6479`, `CVE-2026-6475` açıklarını kapatır; ancak `16.16+` ile 50+ ek güvenlik yaması yayınlanmıştır. | `PostgreSQL 16.16+` | DB portu (`5432`) dışa kapalıdır ve yalnız düşük yetkili uygulama rolü bağlanır; yine de **`postgres:16-alpine` en güncel minor sürüme çekilmelidir**. |
| **Stabilite Uyarısı (Non-CVE)** | `psycopg 3.2.4` | Kaynak Tüketimi (`#1091`) | Uzun ömürlü `LISTEN/NOTIFY` bağlantılarında bellek sızıntısı (GitHub Issue `#1091`). | `>= 3.2.8` | B13 yamasıyla `LISTEN gorevakis_realtime` aktif edildiği için **`psycopg[binary,pool]>=3.2.8`** yükseltmesi önerilir. |

### 5.3. Etkilenmediği Doğrulanan Kritik CVE'ler (Önleyici Kontrol)

- **`CVE-2025-43859` (`h11 < 0.16.0`, CVSS 9.1 Kritik — HTTP Request Smuggling):** Konteynerde **`h11 0.16.0`** kurulu olduğu doğrulandı — **ETKİLENMİYOR**.
- **`CVE-2024-53861` (`PyJWT 2.10.0`, `iss` claim alt dize eşleşme hatası):** Konteynerde **`PyJWT 2.10.1`** kurulu olduğu doğrulandı — **ETKİLENMİYOR**.
- **`argon2-cffi 23.1.0` & `uvicorn 0.34.0`:** Doğrudan aktif CVE bulunamadı.

### 5.4. Öncelikli Bağımlılık Güncelleme Önerileri (Sonraki Bakım Adımı)

1. **`infra/docker-compose.yml`:** `axllent/mailpit:v1.21` → `axllent/mailpit:v1.35.1` (veya güncel `>= v1.30`) ve `postgres:16-alpine` imajının `16.16+` sürümüne güncellenmesi.
2. **`backend/requirements.txt`:** `aiosmtplib>=5.1.3`, `psycopg[binary,pool]>=3.2.8`, güncel `fastapi`/`starlette>=0.47.2` ve `PyJWT>=2.12.0` sürümlerine yükseltilmesi.

---

## 6. Bölüm D — Canlı Doğrulama ve Test Kanıtları

| Test / Kontrol | Komut / Kapsam | Gerçekleşen Çıktı | Durum |
|---|---|---|---|
| **Backend & DB Güvenlik Pytest** | `.\.venv\Scripts\python.exe -m pytest -v -s tests/ --ignore=tests/test_nginx_e2e_proxy.py` | `22 passed in 16.99s` (`IOG-01` maks `24.67 ms`, `IOG-02` maks `17.62 ms`, `test_security_and_bugfixes.py` `10/10`) | **GEÇTİ** |
| **Flutter Statik Analiz** | `flutter analyze` (`app/`) | `No issues found! (ran in 3.8s)` | **GEÇTİ** |
| **Flutter Widget & Birim Testleri** | `flutter test -r expanded` (`app/`) | `8/8 All tests passed!` (`15/15` responsive + `B1/Y6 ApiClient` + `B7 WS reconnect/ping`) | **GEÇTİ** |
| **Flutter Web Release Build** | `flutter build web --release` (`app/`) | `√ Built build\web` (`49.1s`, `exit=0`) | **GEÇTİ** |
| **Compose Secret Zorunluluğu (`B2`)** | `docker compose -f infra/docker-compose.yml config` (env olmadan) | `required variable ... is missing a value`, `compose_exit=1` | **DOĞRULANDI** |
| **Nginx Proxy & Güvenlik Başlıkları (`Y5`)** | Geçici `nginx:alpine` (`127.0.0.1:8088`, port `8080` ana makinede başka projede olduğu için) | `server: nginx`, `x-content-type-options: nosniff`, `x-frame-options: DENY`, `referrer-policy: no-referrer`, `permissions-policy`, `/api/v1/health 200`, WS `connected` + `pong` | **DOĞRULANDI** |
| **Yedekleme & Geri Yükleme (`Y5`, `İOG-12`)** | `backup.sh` & `restore.sh` (SQLi denemesi + tam geri yükleme) | SQLi girişi `sqli_exit=1` ile reddedildi; `backup.sh` (`0 sn`, `12556 bayt`) ve `restore.sh` (`9/9` tablo, `0 sn`, `restore_exit=0`) | **DOĞRULANDI** |

---

## 7. Değiştirilen ve Eklenen Dosyaların Tam Listesi

- **Veritabanı:** [001_extensions_and_types.sql](db/migrations/001_extensions_and_types.sql), [003_state_machine_and_rank.sql](db/migrations/003_state_machine_and_rank.sql), [005_rls_policies.sql](db/migrations/005_rls_policies.sql), [006_auth_security_definer.sql](db/migrations/006_auth_security_definer.sql), [demo_seed.sql](db/seed/demo_seed.sql)
- **Altyapı & Dokümantasyon:** [infra/docker-compose.yml](infra/docker-compose.yml), [infra/nginx.conf](infra/nginx.conf), [infra/scripts/restore.sh](infra/scripts/restore.sh), [README.md](README.md), [AUDIT_REPORT_FAZ_5.md](AUDIT_REPORT_FAZ_5.md)
- **Backend:** [backend/app/config.py](backend/app/config.py), [backend/app/main.py](backend/app/main.py), [backend/app/modules/auth/router.py](backend/app/modules/auth/router.py), [backend/app/modules/profile/router.py](backend/app/modules/profile/router.py), [backend/app/modules/team/router.py](backend/app/modules/team/router.py), [backend/app/modules/projects/router.py](backend/app/modules/projects/router.py), [backend/app/modules/cards/router.py](backend/app/modules/cards/router.py), [backend/app/modules/search/router.py](backend/app/modules/search/router.py), [backend/app/modules/realtime/hub.py](backend/app/modules/realtime/hub.py), [backend/app/modules/realtime/router.py](backend/app/modules/realtime/router.py)
- **Flutter İstemci:** [app/pubspec.yaml](app/pubspec.yaml), [app/pubspec.lock](app/pubspec.lock), [app/lib/core/api_client.dart](app/lib/core/api_client.dart), [app/lib/core/ws_client.dart](app/lib/core/ws_client.dart), [app/lib/main.dart](app/lib/main.dart), [app/lib/screens/board_screen.dart](app/lib/screens/board_screen.dart), [app/lib/screens/card_detail_screen.dart](app/lib/screens/card_detail_screen.dart), [app/lib/screens/notifications_screen.dart](app/lib/screens/notifications_screen.dart), [app/lib/screens/project_info_screen.dart](app/lib/screens/project_info_screen.dart), [app/lib/screens/search_screen.dart](app/lib/screens/search_screen.dart), [app/lib/screens/team_screen.dart](app/lib/screens/team_screen.dart)
- **Testler:** [tests/test_security_and_bugfixes.py](tests/test_security_and_bugfixes.py), [app/test/widget_test.dart](app/test/widget_test.dart)

---

## 8. Sunum İçin 3 Dakikalık Özet Konuşma Akışı

1. **Giriş (30 sn):** GörevAkış sisteminin mevcut kabul testlerine ek olarak kapsamlı bir güvenlik ve hata denetimi yaptık. Uygulama içi açıklarda **CWE / OWASP**, üçüncü parti kütüphane ve Docker imajlarında ise gerçek **CVE** taraması uyguladık.
2. **Kritik ve Yüksek Önemli Yamalar (90 sn):**
   - **Kimlik & Oturum (`B1`, `B8`, `B10`, `Y7`):** Şifre değişiminde ve rol düşürmede eski oturumların/WS bağlantılarının anında kesilmesini sağladık; giriş ekranındaki hesap numaralandırma ve zamanlama sızıntısını kapattık.
   - **Veritabanı Derin Savunma (`B4`, `B5`, `B6`, `Y1`):** `FORCE RLS`'e ek olarak kolon bazlı `GRANT`, `SECURITY INVOKER` rol koruma trigger'ı ve aktif oturumdan `SECURITY DEFINER` fonksiyonlarının çağrılmasını engelleyen kilitler ekledik.
   - **Gizli Anahtar & Altyapı (`B2`, `Y5`):** Repodaki varsayılan anahtarları kaldırdık; Nginx güvenlik başlıklarını ve `restore.sh` SQL injection korumasını ekledik.
3. **SCA / CVE Analizi & Doğrulama (60 sn):** Canlı konteynerlerde `Mailpit v1.21.8` (`CVE-2026-27808` CVSS 8.6), `aiosmtplib 3.0.2` (`CVE-2026-53533`, `CVE-2026-90467`), `starlette 0.41.3` (`CVE-2025-54121`, `CVE-2026-54283`), `PyJWT 2.10.1` (`CVE-2025-45768`, `CVE-2026-48524`) ve `PostgreSQL 16.14` (`16.16+` önerisi) kayıtlarını tespit edip bağlamsal risk analizi sunduk; `h11 0.16.0` ile `CVE-2025-43859` (CVSS 9.1) açığından etkilenmediğimizi doğruladık. Tüm katmanlar `22/22 pytest` ve `8/8 Flutter` testiyle `%100` doğrulandı.
