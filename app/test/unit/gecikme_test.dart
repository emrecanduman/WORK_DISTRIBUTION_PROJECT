import 'package:flutter_test/flutter_test.dart';

import 'package:gorev_akis/models/models.dart';

TaskCard _kart({
  DateTime? sonTarih,
  String durum = 'Yapilacak',
  bool arsivlendiMi = false,
}) =>
    TaskCard(
      id: 'k-1',
      projeId: 'p-1',
      baslik: 'Sunucu yedeğini kontrol et',
      notMetni: '',
      durum: durum,
      sira: 1000,
      versiyon: 1,
      arsivlendiMi: arsivlendiMi,
      sonTarih: sonTarih,
    );

// overdueDays içeride DateTime.now() kullanıyor; tarihler sınırlardan birkaç saat uzak tutuldu.
final DateTime _simdi = DateTime.now();

void main() {
  group('TaskCard.overdueDays - gecikme hesabı', () {
    test('son tarih yoksa gecikme 0 gündür', () {
      expect(_kart().overdueDays, 0);
    });

    test('son tarih 3 gün sonra ise gecikme 0 gündür', () {
      final kart = _kart(sonTarih: _simdi.add(const Duration(days: 3)));
      expect(kart.overdueDays, 0);
    });

    test('son tarih 3 gün 2 saat önce geçtiyse gecikme 3 gündür', () {
      final kart =
          _kart(sonTarih: _simdi.subtract(const Duration(days: 3, hours: 2)));
      expect(kart.overdueDays, 3);
    });

    test('son tarih 2 saat önce geçtiyse gecikme başlar ama tam gün dolmaz', () {
      final kart = _kart(sonTarih: _simdi.subtract(const Duration(hours: 2)));
      expect(kart.overdueDays, 0);
      expect(kart.isOverdue, isTrue);
    });

    test('tam teslim anı ile 24 saat sınırı ayrılır', () {
      final due = DateTime.utc(2026, 12, 1, 23);
      final kart = _kart(sonTarih: due);
      expect(kart.overdueAt(due), isNull);
      expect(kart.overdueAt(due.add(const Duration(minutes: 1439)))?.inDays, 0);
      expect(kart.overdueAt(due.add(const Duration(hours: 24)))?.inDays, 1);
    });

    test('Tamamlandı durumundaki kart gecikmiş sayılmaz', () {
      final kart = _kart(
        sonTarih: _simdi.subtract(const Duration(days: 5)),
        durum: 'Tamamlandi',
      );
      expect(kart.overdueDays, 0);
    });

    test('arşivlenmiş kart gecikmiş sayılmaz', () {
      final kart = _kart(
        sonTarih: _simdi.subtract(const Duration(days: 5)),
        arsivlendiMi: true,
      );
      expect(kart.overdueDays, 0);
    });

    test('gecikmiş kartta isOverdue true döner', () {
      final kart =
          _kart(sonTarih: _simdi.subtract(const Duration(days: 2, hours: 2)));
      expect(kart.isOverdue, isTrue);
    });

    test('gecikmemiş kartta isOverdue false döner', () {
      final kart = _kart(sonTarih: _simdi.add(const Duration(days: 2)));
      expect(kart.isOverdue, isFalse);
    });
  });
}
