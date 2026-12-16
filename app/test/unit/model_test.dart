import 'package:flutter_test/flutter_test.dart';

import 'package:gorev_akis/models/models.dart';

void main() {
  group('TaskCard.fromJson - sunucudan gelen veriyi okuma', () {
    test('yalnızca id ve proje_id gelirse varsayılan değerler kullanılır', () {
      final kart = TaskCard.fromJson(<String, dynamic>{
        'id': 'k-1',
        'proje_id': 'p-1',
      });
      expect(kart.baslik, '');
      expect(kart.durum, 'Yapilacak');
      expect(kart.sira, 1000.0);
      expect(kart.versiyon, 1);
      expect(kart.sonTarih, isNull);
      expect(kart.altGorevSayisi, 0);
    });

    test('alt görev sayıları gelen listeden hesaplanır', () {
      final kart = TaskCard.fromJson(<String, dynamic>{
        'id': 'k-1',
        'proje_id': 'p-1',
        'alt_gorevler': <Map<String, dynamic>>[
          <String, dynamic>{'id': 'a-1', 'kart_id': 'k-1', 'baslik': 'Yedek al', 'tamamlandi_mi': true},
          <String, dynamic>{'id': 'a-2', 'kart_id': 'k-1', 'baslik': 'Logları kontrol et', 'tamamlandi_mi': false},
          <String, dynamic>{'id': 'a-3', 'kart_id': 'k-1', 'baslik': 'Raporla', 'tamamlandi_mi': true},
        ],
      });
      expect(kart.altGorevSayisi, 3);
      expect(kart.tamamlananAltGorevSayisi, 2);
    });

    test('bozuk son tarih metni uygulamayı çökertmez, boş (null) okunur', () {
      final kart = TaskCard.fromJson(<String, dynamic>{
        'id': 'k-1',
        'proje_id': 'p-1',
        'son_tarih': 'bozuk-tarih',
      });
      expect(kart.sonTarih, isNull);
    });

    test('sıra değeri tam sayı gelse de ondalıklı sayıya çevrilir', () {
      final kart = TaskCard.fromJson(<String, dynamic>{
        'id': 'k-1',
        'proje_id': 'p-1',
        'sira': 1500,
      });
      expect(kart.sira, 1500.0);
    });
  });

  group('AppUser.isAdmin - yönetici rolü', () {
    test('rolü Yonetici olan kullanıcı yöneticidir', () {
      final kullanici = AppUser.fromJson(<String, dynamic>{'id': 'u-1', 'rol': 'Yonetici'});
      expect(kullanici.isAdmin, isTrue);
    });

    test('rolü Standart olan kullanıcı yönetici değildir', () {
      final kullanici = AppUser.fromJson(<String, dynamic>{'id': 'u-2', 'rol': 'Standart'});
      expect(kullanici.isAdmin, isFalse);
    });

    test('küçük harfle yazılmış "yonetici" yönetici sayılmaz (sınır)', () {
      final kullanici = AppUser.fromJson(<String, dynamic>{'id': 'u-3', 'rol': 'yonetici'});
      expect(kullanici.isAdmin, isFalse);
    });

    test('rol bilgisi gelmezse kullanıcı Standart kabul edilir', () {
      final kullanici = AppUser.fromJson(<String, dynamic>{'id': 'u-4'});
      expect(kullanici.rol, 'Standart');
      expect(kullanici.isAdmin, isFalse);
    });
  });
}
