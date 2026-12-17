-- demo_seed.sql
-- GorevAkis — AhsaTech Demo Verisi (Rapor/Figma/Balsamiq Birebir Hizalanmis)
-- 4 Kullanici, 3 Proje, 9 Proje Uyeligi, 3 Sifreli Proje Notu, 12 Gorev Karti, 3 Alt Gorev, 2 Yorum, 1 Davet, 2 Bildirim
-- Not: Parola ozetleri Python argon2-cffi (argon2id) ile uretilmistir.

BEGIN;

SET LOCAL app.seed_mode = 'on';

-- 1. KULLANICILAR (4 AhsaTech Demo Kullanicisi)
INSERT INTO kullanici (
    id, ad_soyad, eposta, telefon, rol, aktif_mi,
    atama_bildirimi_acik, teslim_bildirimi_acik, parola_ozeti
) VALUES
(
    '10000000-0000-0000-0000-000000000001',
    'Mehmet Akif Akdöl',
    'makif@ahsatech.local',
    '+90 532 100 0001',
    'Yonetici',
    TRUE,
    TRUE,
    TRUE,
    '$argon2id$v=19$m=65536,t=3,p=4$j4zL8eI2yBtG48mqEC5MkQ$Z6U8oJMIrEz3OPtIe038iV567KJf/565HPy5gj1bxlo'
),
(
    '10000000-0000-0000-0000-000000000002',
    'Yazılımcı 1',
    'yazilimci1@ahsatech.local',
    '+90 532 100 0002',
    'Standart',
    TRUE,
    TRUE,
    TRUE,
    '$argon2id$v=19$m=65536,t=3,p=4$PkHJtUZVfiHVxDP3IpQg1Q$3hBo00h8ipLBS7/+eynPHaIttWo4EtYITCIsz9KkcAk'
),
(
    '10000000-0000-0000-0000-000000000003',
    'Yazılımcı 2',
    'yazilimci2@ahsatech.local',
    '+90 532 100 0003',
    'Standart',
    TRUE,
    TRUE,
    TRUE,
    '$argon2id$v=19$m=65536,t=3,p=4$H3ayk+Q9j0KYqLoot2XqUA$VpnknAiYxgdTosMucFf3HrLMi1rVlt/X0mEVX06Fyq4'
),
(
    '10000000-0000-0000-0000-000000000004',
    'Yazılımcı 3',
    'yazilimci3@ahsatech.local',
    '+90 532 100 0004',
    'Standart',
    TRUE,
    TRUE,
    TRUE,
    '$argon2id$v=19$m=65536,t=3,p=4$4yjpOWFq2Mu1CBso6DYf3w$FFP/TmNkb34JaRkchR6KOqe7SY4MtAfTVWgdlGrjD+U'
)
ON CONFLICT (id) DO NOTHING;

-- 2. PROJELER (3 AhsaTech Projesi)
INSERT INTO proje (id, baslik, amac_konu, sutun_sirasi, arsivlendi_mi) VALUES
(
    '20000000-0000-0000-0000-000000000001',
    'Destek ve Bakım',
    'AhsaTech kurum içi sunucu bakımı, yedekleme doğrulaması ve rutin teknik destek iş emirleri.',
    '["Yapılacak", "Devam Ediyor", "Tamamlandı"]'::jsonb,
    FALSE
),
(
    '20000000-0000-0000-0000-000000000002',
    'Müşteri A Web Paneli',
    'Müşteri A kurum içi raporlama ve iş akışı web panelinin bakım ve geliştirme görevleri.',
    '["Yapılacak", "Devam Ediyor", "Tamamlandı"]'::jsonb,
    FALSE
),
(
    '20000000-0000-0000-0000-000000000003',
    'Mobil Uygulama 2.0',
    'AhsaTech saha ekibi için Flutter tabanlı Mobil Uygulama 2.0 sürümü geliştirme görevleri.',
    '["Yapılacak", "Devam Ediyor", "Tamamlandı"]'::jsonb,
    FALSE
)
ON CONFLICT (id) DO NOTHING;

-- 3. PROJE UYELERI (Figma Ekran 2/4 ile birebir hizali)
-- Destek ve Bakim: MA, Y1, Y2, Y3 (4 uye etkin)
-- Musteri A Web Paneli: MA, Y1, Y3 etkin (Y2 Izleyici)
-- Mobil Uygulama 2.0: MA, Y2 etkin (Y1 ve Y3 Izleyici)
INSERT INTO proje_uyesi (id, proje_id, kullanici_id, gorev_alani) VALUES
(
    '21000000-0000-0000-0000-000000000001',
    '20000000-0000-0000-0000-000000000001',
    '10000000-0000-0000-0000-000000000001',
    'Proje Yönetimi ve Altyapı'
),
(
    '21000000-0000-0000-0000-000000000002',
    '20000000-0000-0000-0000-000000000001',
    '10000000-0000-0000-0000-000000000002',
    'Veritabanı ve Yedekleme'
),
(
    '21000000-0000-0000-0000-000000000003',
    '20000000-0000-0000-0000-000000000001',
    '10000000-0000-0000-0000-000000000003',
    'Sunucu ve Ağ Bakımı'
),
(
    '21000000-0000-0000-0000-000000000004',
    '20000000-0000-0000-0000-000000000001',
    '10000000-0000-0000-0000-000000000004',
    'Destek ve İzleme'
),
(
    '21000000-0000-0000-0000-000000000005',
    '20000000-0000-0000-0000-000000000002',
    '10000000-0000-0000-0000-000000000001',
    'Müşteri Koordinasyonu'
),
(
    '21000000-0000-0000-0000-000000000006',
    '20000000-0000-0000-0000-000000000002',
    '10000000-0000-0000-0000-000000000002',
    'Backend API'
),
(
    '21000000-0000-0000-0000-000000000007',
    '20000000-0000-0000-0000-000000000002',
    '10000000-0000-0000-0000-000000000004',
    'Web Arayüz ve QA'
),
(
    '21000000-0000-0000-0000-000000000008',
    '20000000-0000-0000-0000-000000000003',
    '10000000-0000-0000-0000-000000000001',
    'Ürün ve Yayın Yönetimi'
),
(
    '21000000-0000-0000-0000-000000000009',
    '20000000-0000-0000-0000-000000000003',
    '10000000-0000-0000-0000-000000000003',
    'Flutter Mobil Geliştirme'
)
ON CONFLICT (id) DO NOTHING;

-- 4. SIFRELI PROJE NOTLARI (pgcrypto — IOG-04)
INSERT INTO proje_notu (id, proje_id, anahtar, bilgi) VALUES
(
    '22000000-0000-0000-0000-000000000001',
    '20000000-0000-0000-0000-000000000001',
    'Yedekleme Sunucusu SSH',
    fn_proje_notu_sifrele(
        'host=10.10.20.15 port=2222 user=backup_ops path=/srv/backups/gorevakis',
        current_setting('app.enc_key')
    )
),
(
    '22000000-0000-0000-0000-000000000002',
    '20000000-0000-0000-0000-000000000002',
    'Müşteri A Test Ortamı Erişimi',
    fn_proje_notu_sifrele(
        'url=https://test-panel.musteria.local api_key=MUSTERIA-INTERNAL-2026-KEY',
        current_setting('app.enc_key')
    )
),
(
    '22000000-0000-0000-0000-000000000003',
    '20000000-0000-0000-0000-000000000003',
    'Mobil Uygulama İmzalama Anahtarı Notu',
    fn_proje_notu_sifrele(
        'keystore=/secure/ahsatech-mobile2.jks alias=gorevakis_release_2026',
        current_setting('app.enc_key')
    )
)
ON CONFLICT (id) DO NOTHING;

-- 5. GOREV KARTLARI (Figma / Balsamiq / IOG-09 birebir basliklar)
INSERT INTO gorev_karti (
    id, proje_id, sorumlu_id, baslik, not_metni, durum, sutun, sira, son_tarih, arsivlendi_mi
) VALUES
-- Destek ve Bakim — Yapilacak
(
    '30000000-0000-0000-0000-000000000001',
    '20000000-0000-0000-0000-000000000001',
    '10000000-0000-0000-0000-000000000004',
    'Müşteri A için demo ortamı kur',
    'Kurum içi test sunucusunda izole demo ortamı hazırlanıp erişim kontrolü yapılacak.',
    'Yapilacak',
    'Yapilacak',
    1000.0,
    NOW() + INTERVAL '3 days',
    FALSE
),
-- Tam 2 yorum + 3 alt gorevli kart (IOG-09)
(
    '30000000-0000-0000-0000-000000000002',
    '20000000-0000-0000-0000-000000000001',
    '10000000-0000-0000-0000-000000000004',
    'Mobil girişte oturum düşme hatasını incele',
    '30 dakikalık oturum süresi ve yeniden bağlanma akışındaki beklenmedik çıkış logları incelenecek.',
    'Yapilacak',
    'Yapilacak',
    2000.0,
    NOW() + INTERVAL '2 days',
    FALSE
),
-- 2 gun gecikmis kart
(
    '30000000-0000-0000-0000-000000000003',
    '20000000-0000-0000-0000-000000000001',
    '10000000-0000-0000-0000-000000000001',
    'Sunucu yedeklerini kontrol et',
    'backup.sh çıktılarının bütünlük kontrolü ve geri yükleme tatbikatı doğrulaması.',
    'Yapilacak',
    'Yapilacak',
    3000.0,
    NOW() - INTERVAL '2 days',
    FALSE
),
-- Sahipsiz kart ("Ben alirim" — IOG-08)
(
    '30000000-0000-0000-0000-000000000004',
    '20000000-0000-0000-0000-000000000001',
    NULL,
    'Kasım bakım takvimini hazırla',
    'Planlı bakım pencereleri ve ekip nöbet çizelgesi hazırlanacak.',
    'Yapilacak',
    'Yapilacak',
    4000.0,
    NOW() + INTERVAL '5 days',
    FALSE
),
-- Destek ve Bakim — Devam Ediyor, Tamamlandi, Arsivlendi
(
    '30000000-0000-0000-0000-000000000005',
    '20000000-0000-0000-0000-000000000001',
    '10000000-0000-0000-0000-000000000002',
    'İç ağ SSL sertifikasını yenile',
    'Ters vekil sertifikası yenilenip 443 portu doğrulaması yapılıyor.',
    'Devam Ediyor',
    'Devam Ediyor',
    1000.0,
    NOW() + INTERVAL '1 day',
    FALSE
),
(
    '30000000-0000-0000-0000-000000000006',
    '20000000-0000-0000-0000-000000000001',
    '10000000-0000-0000-0000-000000000003',
    'PostgreSQL 16 güvenlik yamalarını uygula',
    'Tüm güvenlik güncellemeleri uygulandı ve kontrol edildi.',
    'Tamamlandi',
    'Tamamlandi',
    1000.0,
    NOW() - INTERVAL '1 day',
    FALSE
),
-- Arsivli kart
(
    '30000000-0000-0000-0000-000000000007',
    '20000000-0000-0000-0000-000000000001',
    '10000000-0000-0000-0000-000000000001',
    'Eylül yedek raporu',
    'Eylül ayı yedekleme ve geri yükleme denetim raporu tamamlanıp arşivlendi.',
    'Arsivlendi',
    NULL,
    1000.0,
    NOW() - INTERVAL '20 days',
    TRUE
),
-- Musteri A Web Paneli kartlari (MA, Y1, Y3 etkin; Y2 Izleyici)
(
    '30000000-0000-0000-0000-000000000008',
    '20000000-0000-0000-0000-000000000002',
    '10000000-0000-0000-0000-000000000002',
    'Müşteri A rapor filtreleme düzeltmesi',
    'Tarih aralığı seçildiğinde boş sonuç dönen sorgu düzeltilecek.',
    'Yapilacak',
    'Yapilacak',
    1000.0,
    NOW() + INTERVAL '18 hours',
    FALSE
),
(
    '30000000-0000-0000-0000-000000000009',
    '20000000-0000-0000-0000-000000000002',
    '10000000-0000-0000-0000-000000000004',
    'Oturum zaman aşımı uyarı penceresi',
    '30 dakika hareketsizlik sonrasında güvenli oturum sonlandırma mesajı eklendi.',
    'Tamamlandi',
    'Tamamlandi',
    1000.0,
    NOW() - INTERVAL '1 day',
    FALSE
),
-- Mobil Uygulama 2.0 kartlari (MA, Y2 etkin; Y1 ve Y3 Izleyici)
(
    '30000000-0000-0000-0000-000000000010',
    '20000000-0000-0000-0000-000000000003',
    '10000000-0000-0000-0000-000000000003',
    'Kanban kart dokunma hedefi iyileştirmesi',
    'Mobil görünümde tüm buton ve kart sürükleme alanları en az 44x44 px olacak.',
    'Yapilacak',
    'Yapilacak',
    1000.0,
    NOW() + INTERVAL '4 days',
    FALSE
),
(
    '30000000-0000-0000-0000-000000000011',
    '20000000-0000-0000-0000-000000000003',
    '10000000-0000-0000-0000-000000000003',
    'Çevrimdışı taslak saklama entegrasyonu',
    'Ağ kesintisinde kart oluşturma formu yerel taslak olarak korunacak.',
    'Devam Ediyor',
    'Devam Ediyor',
    1000.0,
    NOW() + INTERVAL '2 days',
    FALSE
),
(
    '30000000-0000-0000-0000-000000000012',
    '20000000-0000-0000-0000-000000000003',
    NULL,
    'Bildirim rozeti sayacı ön hazırlığı',
    'Panoya eklenmeyi bekleyen taslak görev kartı.',
    'Olusturuldu',
    NULL,
    2000.0,
    NOW() + INTERVAL '7 days',
    FALSE
)
ON CONFLICT (id) DO NOTHING;

-- 6. ALT GOREVLER ("Mobil giriste oturum dusme hatasini incele" kartinda tam 3 alt gorev)
INSERT INTO alt_gorev (id, kart_id, baslik, tamamlandi_mi) VALUES
(
    '40000000-0000-0000-0000-000000000001',
    '30000000-0000-0000-0000-000000000002',
    'Sunucu oturum zaman aşımı loglarını topla',
    TRUE
),
(
    '40000000-0000-0000-0000-000000000002',
    '30000000-0000-0000-0000-000000000002',
    'Mobil istemcide token yenileme hatasını yeniden üret',
    TRUE
),
(
    '40000000-0000-0000-0000-000000000003',
    '30000000-0000-0000-0000-000000000002',
    '30 dakikalık boşta kalma kuralıyla düzeltmeyi doğrula',
    FALSE
)
ON CONFLICT (id) DO NOTHING;

-- 7. YORUMLAR ("Mobil giriste oturum dusme hatasini incele" kartinda tam 2 yorum)
INSERT INTO yorum (id, kart_id, yazan_id, icerik, tarih) VALUES
(
    '50000000-0000-0000-0000-000000000001',
    '30000000-0000-0000-0000-000000000002',
    '10000000-0000-0000-0000-000000000001',
    'Oturum düşme kayıtlarını özellikle arka plandan dönüş senaryosunda kontrol edelim.',
    NOW() - INTERVAL '4 hours'
),
(
    '50000000-0000-0000-0000-000000000002',
    '30000000-0000-0000-0000-000000000002',
    '10000000-0000-0000-0000-000000000004',
    'İlk iki adımı tamamladım, son doğrulamayı bugün ekleyeceğim.',
    NOW() - INTERVAL '2 hours'
)
ON CONFLICT (id) DO NOTHING;

-- 8. DAVET (Ornek bekleyen davet kaydi)
INSERT INTO davet (id, davet_eden_id, eposta, son_gecerlilik, durum, token_ozeti) VALUES
(
    '60000000-0000-0000-0000-000000000001',
    '10000000-0000-0000-0000-000000000001',
    'stajyer@ahsatech.local',
    NOW() + INTERVAL '7 days',
    'Bekliyor',
    'sha256:demo_invite_token_hash_placeholder_2026'
)
ON CONFLICT (id) DO NOTHING;

-- 9. BILDIRIMLER (Ornek hedefli atama ve teslim bildirimleri)
INSERT INTO bildirim (id, kullanici_id, kart_id, tur, mesaj, okundu_mu) VALUES
(
    '70000000-0000-0000-0000-000000000001',
    '10000000-0000-0000-0000-000000000004',
    '30000000-0000-0000-0000-000000000002',
    'atama',
    'Size yeni görev atandı: Mobil girişte oturum düşme hatasını incele',
    FALSE
),
(
    '70000000-0000-0000-0000-000000000002',
    '10000000-0000-0000-0000-000000000002',
    '30000000-0000-0000-0000-000000000008',
    'teslim',
    'Teslim süresine 24 saatten az kaldı: Müşteri A rapor filtreleme düzeltmesi',
    FALSE
)
ON CONFLICT (id) DO NOTHING;

COMMIT;
