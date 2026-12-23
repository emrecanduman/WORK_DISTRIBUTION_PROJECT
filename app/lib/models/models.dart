class AppUser {
  const AppUser({
    required this.id,
    required this.adSoyad,
    required this.eposta,
    required this.rol,
    required this.aktifMi,
    this.telefon,
    this.atamaBildirimiAcik = true,
    this.teslimBildirimiAcik = true,
  });

  final String id;
  final String adSoyad;
  final String eposta;
  final String? telefon;
  final String rol;
  final bool aktifMi;
  final bool atamaBildirimiAcik;
  final bool teslimBildirimiAcik;

  bool get isAdmin => rol == 'Yonetici';

  factory AppUser.fromJson(Map<String, dynamic> j) => AppUser(
        id: j['id'] as String,
        adSoyad: (j['ad_soyad'] ?? '') as String,
        eposta: (j['eposta'] ?? '') as String,
        telefon: j['telefon'] as String?,
        rol: (j['rol'] ?? 'Standart') as String,
        aktifMi: (j['aktif_mi'] ?? true) as bool,
        atamaBildirimiAcik: (j['atama_bildirimi_acik'] ?? true) as bool,
        teslimBildirimiAcik: (j['teslim_bildirimi_acik'] ?? true) as bool,
      );
}

class ProjectSummary {
  const ProjectSummary({
    required this.id,
    required this.baslik,
    required this.amacKonu,
    required this.sutunSirasi,
    required this.arsivlendiMi,
    required this.projeRolu,
    required this.uyeMi,
    required this.yapilacakSayisi,
    required this.devamEdiyorSayisi,
    required this.tamamlandiSayisi,
  });

  final String id;
  final String baslik;
  final String amacKonu;
  final List<String> sutunSirasi;
  final bool arsivlendiMi;
  final String projeRolu;
  final bool uyeMi;
  final int yapilacakSayisi;
  final int devamEdiyorSayisi;
  final int tamamlandiSayisi;

  factory ProjectSummary.fromJson(Map<String, dynamic> j) {
    final sayac = (j['sayaclar'] as Map<String, dynamic>?) ?? const {};
    return ProjectSummary(
      id: j['id'] as String,
      baslik: (j['baslik'] ?? '') as String,
      amacKonu: (j['amac_konu'] ?? '') as String,
      sutunSirasi: List<String>.from(
        (j['sutun_sirasi'] as List<dynamic>?) ?? const ['Yapılacak', 'Devam Ediyor', 'Tamamlandı'],
      ),
      arsivlendiMi: (j['arsivlendi_mi'] ?? false) as bool,
      projeRolu: (j['proje_rolu'] ?? 'İzleyicisin') as String,
      uyeMi: (j['uye_mi'] ?? false) as bool,
      yapilacakSayisi: (sayac['Yapilacak'] ?? 0) as int,
      devamEdiyorSayisi: (sayac['Devam Ediyor'] ?? 0) as int,
      tamamlandiSayisi: (sayac['Tamamlandi'] ?? 0) as int,
    );
  }
}

class ProjectMember {
  const ProjectMember({
    required this.id,
    required this.kullaniciId,
    required this.adSoyad,
    required this.eposta,
    required this.rol,
    required this.gorevAlani,
  });

  final String id;
  final String kullaniciId;
  final String adSoyad;
  final String eposta;
  final String rol;
  final String gorevAlani;

  factory ProjectMember.fromJson(Map<String, dynamic> j) => ProjectMember(
        id: j['id'] as String,
        kullaniciId: j['kullanici_id'] as String,
        adSoyad: (j['ad_soyad'] ?? '') as String,
        eposta: (j['eposta'] ?? '') as String,
        rol: (j['rol'] ?? 'Standart') as String,
        gorevAlani: (j['gorev_alani'] ?? '') as String,
      );
}

class ProjectDetail {
  const ProjectDetail({
    required this.id,
    required this.baslik,
    required this.amacKonu,
    required this.sutunSirasi,
    required this.arsivlendiMi,
    required this.projeRolu,
    required this.uyeMi,
    required this.uyeler,
  });

  final String id;
  final String baslik;
  final String amacKonu;
  final List<String> sutunSirasi;
  final bool arsivlendiMi;
  final String projeRolu;
  final bool uyeMi;
  final List<ProjectMember> uyeler;

  factory ProjectDetail.fromJson(Map<String, dynamic> j) => ProjectDetail(
        id: j['id'] as String,
        baslik: (j['baslik'] ?? '') as String,
        amacKonu: (j['amac_konu'] ?? '') as String,
        sutunSirasi: List<String>.from(
          (j['sutun_sirasi'] as List<dynamic>?) ?? const ['Yapılacak', 'Devam Ediyor', 'Tamamlandı'],
        ),
        arsivlendiMi: (j['arsivlendi_mi'] ?? false) as bool,
        projeRolu: (j['proje_rolu'] ?? 'İzleyicisin') as String,
        uyeMi: (j['uye_mi'] ?? false) as bool,
        uyeler: ((j['uyeler'] as List<dynamic>?) ?? const [])
            .map((e) => ProjectMember.fromJson(e as Map<String, dynamic>))
            .toList(),
      );
}

class ProjectNote {
  const ProjectNote({
    required this.id,
    required this.projeId,
    required this.anahtar,
    required this.bilgi,
  });

  final String id;
  final String projeId;
  final String anahtar;
  final String bilgi;

  factory ProjectNote.fromJson(Map<String, dynamic> j) => ProjectNote(
        id: j['id'] as String,
        projeId: j['proje_id'] as String,
        anahtar: (j['anahtar'] ?? '') as String,
        bilgi: (j['bilgi'] ?? '') as String,
      );
}

class SubtaskItem {
  const SubtaskItem({
    required this.id,
    required this.kartId,
    required this.baslik,
    required this.tamamlandiMi,
  });

  final String id;
  final String kartId;
  final String baslik;
  final bool tamamlandiMi;

  factory SubtaskItem.fromJson(Map<String, dynamic> j) => SubtaskItem(
        id: j['id'] as String,
        kartId: j['kart_id'] as String,
        baslik: (j['baslik'] ?? '') as String,
        tamamlandiMi: (j['tamamlandi_mi'] ?? false) as bool,
      );
}

class CommentItem {
  const CommentItem({
    required this.id,
    required this.kartId,
    required this.yazanId,
    required this.yazanAd,
    required this.icerik,
    required this.tarih,
  });

  final String id;
  final String kartId;
  final String yazanId;
  final String yazanAd;
  final String icerik;
  final DateTime tarih;

  factory CommentItem.fromJson(Map<String, dynamic> j) => CommentItem(
        id: j['id'] as String,
        kartId: j['kart_id'] as String,
        yazanId: j['yazan_id'] as String,
        yazanAd: (j['yazan_ad'] ?? '') as String,
        icerik: (j['icerik'] ?? '') as String,
        tarih: DateTime.tryParse((j['tarih'] ?? '') as String) ?? DateTime.now(),
      );
}

class TaskCard {
  const TaskCard({
    required this.id,
    required this.projeId,
    required this.baslik,
    required this.notMetni,
    required this.durum,
    required this.sira,
    required this.versiyon,
    required this.arsivlendiMi,
    this.sutun,
    this.sorumluId,
    this.sorumluAd,
    this.sonTarih,
    this.altGorevSayisi = 0,
    this.tamamlananAltGorevSayisi = 0,
    this.yorumSayisi = 0,
    this.altGorevler = const [],
    this.yorumlar = const [],
    this.izinliGecisler = const [],
    this.projeBaslik,
  });

  final String id;
  final String projeId;
  final String? sorumluId;
  final String? sorumluAd;
  final String baslik;
  final String notMetni;
  final String durum;
  final String? sutun;
  final double sira;
  final int versiyon;
  final DateTime? sonTarih;
  final bool arsivlendiMi;
  final int altGorevSayisi;
  final int tamamlananAltGorevSayisi;
  final int yorumSayisi;
  final List<SubtaskItem> altGorevler;
  final List<CommentItem> yorumlar;
  final List<String> izinliGecisler;
  final String? projeBaslik;

  // Gecikme hemen başlar. Yalnızca tamamlanan 24 saatler gün sayılır.
  Duration? overdueAt(DateTime now) {
    final due = sonTarih;
    if (due == null || arsivlendiMi || durum == 'Tamamlandi' ||
        !due.isBefore(now)) {
      return null;
    }
    return now.difference(due);
  }

  int get overdueDays => overdueAt(DateTime.now())?.inDays ?? 0;

  bool get isOverdue => overdueAt(DateTime.now()) != null;

  factory TaskCard.fromJson(Map<String, dynamic> j) {
    final subtasks = ((j['alt_gorevler'] as List<dynamic>?) ?? const [])
        .map((e) => SubtaskItem.fromJson(e as Map<String, dynamic>))
        .toList();
    final comments = ((j['yorumlar'] as List<dynamic>?) ?? const [])
        .map((e) => CommentItem.fromJson(e as Map<String, dynamic>))
        .toList();
    return TaskCard(
      id: j['id'] as String,
      projeId: j['proje_id'] as String,
      sorumluId: j['sorumlu_id'] as String?,
      sorumluAd: j['sorumlu_ad'] as String?,
      baslik: (j['baslik'] ?? '') as String,
      notMetni: (j['not_metni'] ?? '') as String,
      durum: (j['durum'] ?? 'Yapilacak') as String,
      sutun: j['sutun'] as String?,
      sira: ((j['sira'] ?? 1000.0) as num).toDouble(),
      versiyon: (j['versiyon'] ?? 1) as int,
      sonTarih: j['son_tarih'] != null ? DateTime.tryParse(j['son_tarih'] as String) : null,
      arsivlendiMi: (j['arsivlendi_mi'] ?? false) as bool,
      altGorevSayisi: (j['alt_gorev_sayisi'] ?? subtasks.length) as int,
      tamamlananAltGorevSayisi: (j['tamamlanan_alt_gorev_sayisi'] ??
          subtasks.where((s) => s.tamamlandiMi).length) as int,
      yorumSayisi: (j['yorum_sayisi'] ?? comments.length) as int,
      altGorevler: subtasks,
      yorumlar: comments,
      izinliGecisler: List<String>.from((j['izinli_gecisler'] as List<dynamic>?) ?? const []),
      projeBaslik: j['proje_baslik'] as String?,
    );
  }
}

class NotificationItem {
  const NotificationItem({
    required this.id,
    required this.kartId,
    required this.projeId,
    required this.kartBaslik,
    required this.tur,
    required this.mesaj,
    required this.okunduMu,
    required this.olusturmaTarihi,
  });

  final String id;
  final String kartId;
  final String projeId;
  final String kartBaslik;
  final String tur;
  final String mesaj;
  final bool okunduMu;
  final DateTime olusturmaTarihi;

  factory NotificationItem.fromJson(Map<String, dynamic> j) => NotificationItem(
        id: j['id'] as String,
        kartId: j['kart_id'] as String,
        projeId: j['proje_id'] as String,
        kartBaslik: (j['kart_baslik'] ?? '') as String,
        tur: (j['tur'] ?? 'atama') as String,
        mesaj: (j['mesaj'] ?? '') as String,
        okunduMu: (j['okundu_mu'] ?? false) as bool,
        olusturmaTarihi: DateTime.tryParse((j['olusturma_tarihi'] ?? '') as String) ?? DateTime.now(),
      );
}

class InviteItem {
  const InviteItem({
    required this.id,
    required this.eposta,
    required this.durum,
    required this.sonGecerlilik,
  });

  final String id;
  final String eposta;
  final String durum;
  final DateTime sonGecerlilik;

  factory InviteItem.fromJson(Map<String, dynamic> j) => InviteItem(
        id: j['id'] as String,
        eposta: (j['eposta'] ?? '') as String,
        durum: (j['durum'] ?? 'Bekliyor') as String,
        sonGecerlilik: DateTime.tryParse((j['son_gecerlilik'] ?? '') as String) ?? DateTime.now(),
      );
}

class KvkkInfo {
  const KvkkInfo({
    required this.veriSorumlusu,
    required this.islemeAmaci,
    required this.saklamaSuresi,
    required this.veriAktarimi,
    required this.haklar,
  });

  final String veriSorumlusu;
  final String islemeAmaci;
  final String saklamaSuresi;
  final String veriAktarimi;
  final List<String> haklar;

  factory KvkkInfo.fromJson(Map<String, dynamic> j) => KvkkInfo(
        veriSorumlusu: (j['veri_sorumlusu'] ?? '') as String,
        islemeAmaci: (j['isleme_amaci'] ?? '') as String,
        saklamaSuresi: (j['saklama_suresi'] ?? '') as String,
        veriAktarimi: (j['veri_aktarimi'] ?? '') as String,
        haklar: List<String>.from((j['haklar_madde_11'] as List<dynamic>?) ?? const []),
      );
}
