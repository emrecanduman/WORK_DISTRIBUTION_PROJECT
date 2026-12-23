# GörevAkış • Teslim öncesi kontrol

24 Aralık 2026 • Temel sürüm ee15730303171d5c0cbd78eb2d77d4d8102c07ea

| Madde | Sonuç |
|---|---|
| 1. Sürüm | v1.0.0 silinmedi. Kasım'a bırakıldı. |
| 2. Android | Ana manifestte INTERNET, yalnızca debug için yerel HTTP, Compose içinde 8000:8000. XML ve Compose doğrulandı. Fiziksel cihaz denemesi bekliyor. |
| 3. Gecikme | İlk 24 saat “1 günden az gecikti” gösterilir. 24 saat dolunca bir gün yazılır. Tam teslim anı gecikme sayılmaz. |
| 4. Şifre | US-02 gereğince en az 8 karakter ve bir ondalık rakam. Üst simge ² tek başına rakam şartını sağlamaz. Harf zorunluluğu eklenmedi. |
| 5. README | Web derlemesi, Python kurulumu, servis sırası ve fiziksel cihaz ayarları eklendi. |
| 6. Kurulum | Boş PostgreSQL ve temiz Python ortamında şema ve demo kurulumu çalıştı. Projeyi bilmeyen bir kişinin yalnızca README ile kurulum yapması ve süre ölçümü bekliyor. |
| 7. Test | 55 sunucu, 30 Flutter testi geçti. Flutter analizi temiz. Web release derlemesi başarılı. |
| 8. Kullanıcılar | Beş katılımcının süreleri ve takıldığı yerler henüz kaydedilmedi. |
| 9. Kabul | Mevcut gereksinim onayı korundu. Ürün kabul oturumu ve müşteri imzası bekliyor. |

## Test ortamı ve sınırlar

Flutter 3.50.4, Dart 3.14.4, Python 3.12, PostgreSQL 16.15, Nginx 1.28.0, Mailpit 1.35.1. Linux üzerinde Docker motoru olmadığı için dört servis yerel süreçler olarak çalıştı. Compose v2.39.4 config doğrulaması geçti. Docker imajlarıyla tam kurulum denenmedi. Testlerdeki iki Docker psql çağrısı yerel psql ile çalıştırıldı. Nginx için yerel adres, port ve derleme yolu ayarlandı. Test beklentileri gevşetilmedi. SDK bağımlılıkları yerel önbellekten çözüldü. Üretilen bağımlılık kilidi değişiklikleri yamaya eklenmedi.

Test kapsamına Nginx üzerinden derlenmiş sayfa, sağlık yanıtı ve WebSocket olayı, Mailpit, yetkiler, eşzamanlı işlemler ve arama da dahildir. Genel HTTP 429 sınırı önceki ayrı ölçümde doğrulanamadı. Bu çalışmada yeni kota eklenmedi. 85 test sayısı bu ayrı ölçümü içermez.

Bağımsız kurulum, kullanılabilirlik ve müşteri kabul kayıtları için docs/Teslim_Oturumlari.html dosyasını açıp yazdırın. İmzalı ve kişisel bilgi içeren formları herkese açık depoda paylaşmadan önce izin ve gizlilik koşullarını kontrol edin.

## Ayrı entegrasyon koşusu

Geçici PostgreSQL ve FastAPI ile 6 test geçti. Oturum, kart atama ve WebSocket, tekrar gönderim, eski sürümün reddi, izleyici yetkileri, ardışık ve eşzamanlı giriş kilidi doğrulandı. Beşinci hatada 403 döndü. POST /auth/login için bu davranış hesap kilididir.

Genel HTTP sınırı için /projects ve /auth/me uçlarına gönderilen toplam 120 isteğin hepsi 200 döndü. Retry-After başlığı gelmedi. Bu kontrol SKIPPED olarak raporlandı ve başarılı test sayısına eklenmedi.
