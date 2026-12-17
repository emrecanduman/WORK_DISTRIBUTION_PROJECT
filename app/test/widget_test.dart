import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import 'package:gorev_akis/core/api_client.dart';
import 'package:gorev_akis/core/draft_store.dart';
import 'package:gorev_akis/core/theme.dart';
import 'package:gorev_akis/core/ws_client.dart';
import 'package:gorev_akis/models/models.dart';
import 'package:gorev_akis/screens/board_screen.dart';
import 'package:gorev_akis/screens/card_detail_screen.dart';
import 'package:gorev_akis/screens/login_screen.dart';
import 'package:gorev_akis/screens/move_card_sheet.dart';
import 'package:gorev_akis/screens/new_card_screen.dart';
import 'package:gorev_akis/screens/project_info_screen.dart';
import 'package:gorev_akis/screens/projects_screen.dart';

AppUser _demoUser({bool admin = false, String id = 'u-3', String name = 'Yazılımcı 3'}) => AppUser(
      id: id,
      adSoyad: name,
      eposta: 'yazilimci3@ahsatech.local',
      rol: admin ? 'Yonetici' : 'Standart',
      aktifMi: true,
    );

ProjectDetail _demoProject({bool isMember = true}) => ProjectDetail(
      id: 'p-1',
      baslik: 'Destek ve Bakım',
      amacKonu: 'AhsaTech kurum içi destek ve bakım görevleri.',
      sutunSirasi: const ['Yapılacak', 'Devam Ediyor', 'Tamamlandı'],
      arsivlendiMi: false,
      projeRolu: isMember ? 'Üyesin' : 'İzleyicisin',
      uyeMi: isMember,
      uyeler: const [
        ProjectMember(
          id: 'pm-1',
          kullaniciId: 'u-1',
          adSoyad: 'Mehmet Akif Akdöl',
          eposta: 'makif@ahsatech.local',
          rol: 'Yonetici',
          gorevAlani: 'Proje Yönetimi',
        ),
        ProjectMember(
          id: 'pm-2',
          kullaniciId: 'u-3',
          adSoyad: 'Yazılımcı 3',
          eposta: 'yazilimci3@ahsatech.local',
          rol: 'Standart',
          gorevAlani: 'Destek',
        ),
      ],
    );

TaskCard _sampleCard({
  String durum = 'Yapilacak',
  String? sutun = 'Yapilacak',
  String? sorumluId = 'u-3',
  String? sorumluAd = 'Yazılımcı 3',
  int yorumSayisi = 2,
  int altGorevSayisi = 3,
}) =>
    TaskCard(
      id: 'c-1',
      projeId: 'p-1',
      baslik: 'Mobil girişte oturum düşme hatasını incele',
      notMetni: 'Oturum düşme logları incelenecek.',
      durum: durum,
      sutun: sutun,
      sira: 1000.0,
      versiyon: 1,
      arsivlendiMi: false,
      sorumluId: sorumluId,
      sorumluAd: sorumluAd,
      sonTarih: DateTime.now().subtract(const Duration(days: 2)),
      yorumSayisi: yorumSayisi,
      altGorevSayisi: altGorevSayisi,
      tamamlananAltGorevSayisi: 1,
      altGorevler: const [
        SubtaskItem(id: 's-1', kartId: 'c-1', baslik: 'Logları topla', tamamlandiMi: true),
        SubtaskItem(id: 's-2', kartId: 'c-1', baslik: 'Yeniden üret', tamamlandiMi: false),
        SubtaskItem(id: 's-3', kartId: 'c-1', baslik: 'Doğrula', tamamlandiMi: false),
      ],
      yorumlar: [
        CommentItem(
          id: 'y-1',
          kartId: 'c-1',
          yazanId: 'u-1',
          yazanAd: 'Mehmet Akif Akdöl',
          icerik: 'Arka plandan dönüşü test edelim.',
          tarih: DateTime.now(),
        ),
        CommentItem(
          id: 'y-2',
          kartId: 'c-1',
          yazanId: 'u-3',
          yazanAd: 'Yazılımcı 3',
          icerik: 'İlk iki adımı tamamladım.',
          tarih: DateTime.now(),
        ),
      ],
    );

Widget _wrap(Widget child) => MaterialApp(
      theme: buildGorevAkisTheme(),
      home: child,
    );

class _FakeWebSocketSink implements WebSocketSink {
  final List<dynamic> sent = [];
  bool closed = false;
  final Completer<void> _doneCompleter = Completer<void>();

  @override
  void add(dynamic data) => sent.add(data);

  @override
  void addError(Object error, [StackTrace? stackTrace]) {}

  @override
  Future<dynamic> addStream(Stream<dynamic> stream) async {
    await for (final item in stream) {
      sent.add(item);
    }
  }

  @override
  Future<dynamic> close([int? closeCode, String? closeReason]) async {
    closed = true;
    if (!_doneCompleter.isCompleted) {
      _doneCompleter.complete();
    }
  }

  @override
  Future<dynamic> get done => _doneCompleter.future;
}

class _FakeWebSocketChannel implements WebSocketChannel {
  _FakeWebSocketChannel() : _incoming = StreamController<dynamic>.broadcast();

  final StreamController<dynamic> _incoming;
  final _FakeWebSocketSink _sink = _FakeWebSocketSink();

  void emitServerJson(Map<String, dynamic> data) {
    _incoming.add(jsonEncode(data));
  }

  Future<void> simulateDisconnect() async {
    await _incoming.close();
  }

  @override
  Stream<dynamic> get stream => _incoming.stream;

  @override
  WebSocketSink get sink => _sink;

  @override
  int? get closeCode => null;

  @override
  String? get closeReason => null;

  @override
  String? get protocol => null;

  @override
  Future<void> get ready => Future.value();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('Ekran 1 (Giris): Kayit ol dugmesi yok ve KVKK aydinlatma metni acilir',
      (tester) async {
    final mockHttp = MockClient((req) async {
      if (req.url.path.endsWith('/kvkk/aydinlatma')) {
        return http.Response.bytes(
          utf8.encode(jsonEncode({
            'veri_sorumlusu': 'AhsaTech Yazılım ve Teknoloji A.Ş.',
            'isleme_amaci': 'Kurum içi görev takibi',
            'saklama_suresi': '5 yıl',
            'veri_aktarimi': 'Yalnız kurum içi sunucu',
            'haklar_madde_11': ['Bilgi talep etme', 'Düzeltilmesini isteme'],
          })),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }
      return http.Response('{}', 404);
    });
    final api = ApiClient(baseUrl: 'http://test.local/api/v1', httpClient: mockHttp);

    await tester.pumpWidget(_wrap(LoginScreen(api: api, onLoggedIn: (_, _) {})));

    expect(find.textContaining('Kayıt ol'), findsNothing);
    expect(find.textContaining('Sign up'), findsNothing);
    expect(find.text('Veriler AhsaTech sunucusunda kalır'), findsOneWidget);

    await tester.ensureVisible(find.byKey(const Key('kvkk_link_button')));
    await tester.tap(find.byKey(const Key('kvkk_link_button')));
    await tester.pumpAndSettle();

    expect(find.textContaining('AhsaTech Yazılım'), findsOneWidget);
    expect(find.textContaining('KVKK Madde 11'), findsOneWidget);
  });

  testWidgets('Ekran 2 (Projeler - bos): bos durum metni ve Listeyi yenile gorunur',
      (tester) async {
    final api = ApiClient(baseUrl: 'http://test.local/api/v1');
    await tester.pumpWidget(_wrap(
      ProjectsScreen(
        api: api,
        currentUser: _demoUser(),
        onOpenProject: (_) {},
        onOpenSearch: () {},
        onOpenProfile: () {},
        initialProjects: const [],
        initialWaitingCount: 0,
      ),
    ));

    expect(
      find.text('Henüz bir proje yok. Yönetici bir proje oluşturunca burada görünür.'),
      findsOneWidget,
    );
    expect(find.text('Listeyi yenile'), findsOneWidget);
  });

  testWidgets(
      'Ekran 7 (Yeni is): Yalniz Yapilacak sutunu var + baglanti kopmasinda taslak ve ayni client_request_id korunur (IOG-07)',
      (tester) async {
    await DraftStore.clear('p-1');
    final capturedRequestIds = <String>[];
    int callCount = 0;

    final mockHttp = MockClient((req) async {
      callCount++;
      final body = jsonDecode(req.body) as Map<String, dynamic>;
      capturedRequestIds.add(body['client_request_id'] as String);
      if (callCount == 1) {
        throw Exception('Simulated network disconnect');
      }
      return http.Response.bytes(
        utf8.encode(jsonEncode({
          'id': 'c-new',
          'proje_id': 'p-1',
          'baslik': body['baslik'],
          'not_metni': body['not_metni'],
          'durum': 'Yapilacak',
          'sutun': 'Yapilacak',
          'sira': 1000.0,
          'versiyon': 1,
          'olusturma_tarihi': DateTime.now().toIso8601String(),
          'arsivlendi_mi': false,
          'client_request_id': body['client_request_id'],
        })),
        201,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    });

    final api = ApiClient(baseUrl: 'http://test.local/api/v1', httpClient: mockHttp);

    await tester.pumpWidget(_wrap(
      NewCardScreen(api: api, project: _demoProject(), currentUser: _demoUser()),
    ));
    await tester.pumpAndSettle();

    // A6/A7: Yalnizca "✓ Yapılacak" var; Devam Ediyor ve Tamamlandı YOK
    expect(find.text('✓ Yapılacak'), findsOneWidget);
    expect(find.text('Devam Ediyor'), findsNothing);
    expect(find.text('Tamamlandı'), findsNothing);

    await tester.enterText(find.byKey(const Key('new_card_title_field')), 'Taslak koruma testi');
    await tester.enterText(find.byKey(const Key('new_card_note_field')), 'Ag kesintisi notu');

    await tester.ensureVisible(find.byKey(const Key('new_card_submit_button')));
    await tester.tap(find.byKey(const Key('new_card_submit_button')));
    await tester.pumpAndSettle();

    // Baglanti koptu uyarisi ve form metinleri korunuyor
    expect(find.byKey(const Key('offline_draft_banner')), findsOneWidget);
    expect(find.textContaining('Bağlantı koptu'), findsOneWidget);
    expect(find.text('Taslak koruma testi'), findsOneWidget);

    // Yeniden gonderimde ayni client_request_id gider
    await tester.ensureVisible(find.byKey(const Key('new_card_submit_button')));
    await tester.tap(find.byKey(const Key('new_card_submit_button')));
    await tester.pumpAndSettle();

    expect(capturedRequestIds.length, 2);
    expect(capturedRequestIds[0], equals(capturedRequestIds[1]));
  });

  testWidgets(
      'Ekran 5 (Isi tasima & Silme onayi): A8/A9/A10 + IOG-09 ayrimi ve 2 yorum 3 alt gorev metni',
      (tester) async {
    final api = ApiClient(baseUrl: 'http://test.local/api/v1');

    // 1. Tamamlandi kartta YALNIZ Arsivle var, Sil YOK
    await tester.pumpWidget(_wrap(
      Scaffold(
        body: MoveCardSheet(
          api: api,
          card: _sampleCard(durum: 'Tamamlandi', sutun: 'Tamamlandi'),
        ),
      ),
    ));
    expect(find.byKey(const Key('move_sheet_archive_button')), findsOneWidget);
    expect(find.byKey(const Key('move_sheet_delete_button')), findsNothing);

    // 2. Yapilacak kartta YALNIZ Sil var, Arsivle YOK; Tamamlandi tiklaninca Turkce uyari
    await tester.pumpWidget(_wrap(
      Scaffold(
        body: MoveCardSheet(
          api: api,
          card: _sampleCard(durum: 'Yapilacak', sutun: 'Yapilacak', yorumSayisi: 2, altGorevSayisi: 3),
        ),
      ),
    ));
    expect(find.byKey(const Key('move_sheet_delete_button')), findsOneWidget);
    expect(find.byKey(const Key('move_sheet_archive_button')), findsNothing);

    await tester.tap(find.text('Tamamlandı'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Kart önce Devam Ediyor sütununa taşınmalı'), findsOneWidget);

    // 3. Sil -> Silme onayi: "2 yorumu ve 3 alt görevi var", YALNIZ "İşi sil" ve "Vazgeç, silme", Arsivle YOK
    await tester.tap(find.byKey(const Key('move_sheet_delete_button')));
    await tester.pumpAndSettle();

    expect(find.textContaining('2 yorumu ve 3 alt görevi var'), findsOneWidget);
    expect(find.text('İşi sil'), findsOneWidget);
    expect(find.text('Vazgeç, silme'), findsOneWidget);
    expect(find.textContaining('Arşivle'), findsNothing);
    expect(find.textContaining('arşiv'), findsNothing);
  });

  testWidgets('Ekran 4 (Izleyici) & Ekran 8: + Yeni is, Tasi, Ben alirim ve Proje Notlari gizli',
      (tester) async {
    final api = ApiClient(baseUrl: 'http://test.local/api/v1');
    final viewerProject = _demoProject(isMember: false);

    await tester.pumpWidget(_wrap(
      BoardScreen(
        api: api,
        currentUser: _demoUser(),
        projectId: viewerProject.id,
        allProjects: const [],
        onSwitchProject: (_) {},
        onBackToProjects: () {},
        onOpenProjectInfo: () {},
        onOpenCardDetail: (_) {},
        onOpenNewCard: () {},
        onOpenSearch: () {},
        onOpenProfile: () {},
        initialDetail: viewerProject,
        initialCards: [_sampleCard(sorumluId: null, sorumluAd: null)],
        enableRealtime: false,
      ),
    ));

    expect(find.byKey(const Key('viewer_readonly_banner')), findsOneWidget);
    expect(find.byKey(const Key('board_new_card_button')), findsNothing);
    expect(find.text('Taşı'), findsNothing);
    expect(find.text('Ben alırım'), findsNothing);

    // Ekran 8: Izleyicide Proje Notlari duzenleme gizli
    await tester.pumpWidget(_wrap(
      ProjectInfoScreen(
        api: api,
        currentUser: _demoUser(),
        projectId: viewerProject.id,
        initialDetail: viewerProject,
      ),
    ));
    expect(find.byKey(const Key('viewer_notes_hidden_banner')), findsOneWidget);
    expect(find.byKey(const Key('project_notes_add_button')), findsNothing);
  });

  testWidgets(
      'IOG-05 & IOG-10 Responsive 15/15 (5 ekran x 3 cozunurluk): 0 overflow ve >= 44x44 dokunma hedefi',
      (tester) async {
    final api = ApiClient(baseUrl: 'http://test.local/api/v1');
    final user = _demoUser(admin: true, id: 'u-1', name: 'Mehmet Akif Akdöl');
    final proj = _demoProject(isMember: true);
    final card = _sampleCard();

    final viewports = <String, Size>{
      'mobile_360x800': const Size(360, 800),
      'tablet_768x1024': const Size(768, 1024),
      'desktop_1366x768': const Size(1366, 768),
    };

    final screens = <String, Widget Function()>{
      'Projeler': () => ProjectsScreen(
            api: api,
            currentUser: user,
            onOpenProject: (_) {},
            onOpenSearch: () {},
            onOpenProfile: () {},
            initialWaitingCount: 2,
            initialProjects: const [
              ProjectSummary(
                id: 'p-1',
                baslik: 'Destek ve Bakım',
                amacKonu: 'AhsaTech bakım işleri',
                sutunSirasi: ['Yapılacak', 'Devam Ediyor', 'Tamamlandı'],
                arsivlendiMi: false,
                projeRolu: 'Üyesin',
                uyeMi: true,
                yapilacakSayisi: 4,
                devamEdiyorSayisi: 1,
                tamamlandiSayisi: 1,
              ),
            ],
          ),
      'ProjePanosu': () => BoardScreen(
            api: api,
            currentUser: user,
            projectId: proj.id,
            allProjects: const [],
            onSwitchProject: (_) {},
            onBackToProjects: () {},
            onOpenProjectInfo: () {},
            onOpenCardDetail: (_) {},
            onOpenNewCard: () {},
            onOpenSearch: () {},
            onOpenProfile: () {},
            initialDetail: proj,
            initialCards: [card, _sampleCard(sorumluId: null, sorumluAd: null)],
            enableRealtime: false,
          ),
      'YeniIs': () => NewCardScreen(api: api, project: proj, currentUser: user),
      'IsDetayi': () => CardDetailScreen(
            api: api,
            currentUser: user,
            cardId: card.id,
            canEdit: true,
            initialCard: card,
          ),
      'IsiTasima': () => Scaffold(body: MoveCardSheet(api: api, card: card)),
    };

    final errors = <FlutterErrorDetails>[];
    final prevHandler = FlutterError.onError;
    FlutterError.onError = (details) {
      errors.add(details);
    };

    int checked = 0;
    try {
      for (final vp in viewports.entries) {
        await tester.binding.setSurfaceSize(vp.value);
        for (final scr in screens.entries) {
          errors.clear();
          await tester.pumpWidget(_wrap(scr.value()));
          await tester.pump();
          expect(
            errors,
            isEmpty,
            reason: 'Overflow/Render hatasi: ${scr.key} @ ${vp.key} -> $errors',
          );

          // >= 44x44 px dokunma hedefi kontrolu (gorunur ElevatedButton'lar uzerinde)
          for (final element in find.byType(ElevatedButton).evaluate()) {
            final size = element.size!;
            expect(
              size.width >= 44 && size.height >= 44,
              isTrue,
              reason: 'Dokunma hedefi < 44x44: ${scr.key} @ ${vp.key} -> $size',
            );
          }
          checked++;
        }
      }
      expect(checked, 15);
    } finally {
      FlutterError.onError = prevHandler;
      await tester.binding.setSurfaceSize(null);
    }
  });

  test('B1 & Y6: changePassword token gunceller ve non-JSON 502 yanitini temizce yakalar',
      () async {
    bool unauthorizedCalled = false;
    final mockHttp = MockClient((req) async {
      if (req.url.path.endsWith('/profile/change-password')) {
        return http.Response.bytes(
          utf8.encode(jsonEncode({
            'message': 'Şifreniz başarıyla güncellendi.',
            'access_token': 'new_jwt_token_v2',
            'token_type': 'bearer',
          })),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }
      if (req.url.path.endsWith('/projects')) {
        return http.Response('<html><body>502 Bad Gateway</body></html>', 502);
      }
      return http.Response('{}', 401);
    });

    final api = ApiClient(
      baseUrl: 'http://test.local/api/v1',
      httpClient: mockHttp,
      onUnauthorized: () => unauthorizedCalled = true,
    );
    api.token = 'old_jwt_token_v1';

    final msg = await api.changePassword('OldPass1!', 'NewPass2!');
    expect(msg, contains('güncellendi'));
    expect(api.token, equals('new_jwt_token_v2'));

    await expectLater(
      api.listProjects(),
      throwsA(isA<ApiException>().having((e) => e.statusCode, 'statusCode', 502)),
    );
    expect(unauthorizedCalled, isFalse);

    await expectLater(
      api.getMe(),
      throwsA(isA<ApiException>().having((e) => e.statusCode, 'statusCode', 401)),
    );
    expect(unauthorizedCalled, isTrue);
  });

  test('B7: ProjectRealtimeClient ping gonderir ve baglanti kopunca otomatik yeniden baglanir',
      () async {
    int ticketCount = 0;
    final mockHttp = MockClient((req) async {
      if (req.url.path.endsWith('/ws/ticket')) {
        ticketCount++;
        return http.Response.bytes(
          utf8.encode(jsonEncode({'ticket': 't_$ticketCount', 'expires_in': 30})),
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      return http.Response('{}', 404);
    });

    final api = ApiClient(baseUrl: 'http://test.local/api/v1', httpClient: mockHttp);
    api.token = 'valid_token';

    final channels = <_FakeWebSocketChannel>[];
    final ws = ProjectRealtimeClient(
      api: api,
      pingInterval: const Duration(milliseconds: 30),
      initialBackoff: const Duration(milliseconds: 20),
      channelFactory: (_) {
        final ch = _FakeWebSocketChannel();
        channels.add(ch);
        return ch;
      },
    );

    bool reconnectedCalled = false;
    final events = <String>[];
    await ws.connect(
      'p-1',
      (evt) => events.add(evt['type'] as String),
      onReconnected: () => reconnectedCalled = true,
    );

    expect(channels.length, 1);
    channels[0].emitServerJson({'type': 'connected', 'project_id': 'p-1'});
    await Future<void>.delayed(const Duration(milliseconds: 45));
    expect((channels[0].sink as _FakeWebSocketSink).sent, contains('ping'));

    // Kopma simule et -> otomatik yeniden baglanmali
    await channels[0].simulateDisconnect();
    await Future<void>.delayed(const Duration(milliseconds: 80));

    expect(channels.length, greaterThanOrEqualTo(2));
    channels[1].emitServerJson({'type': 'connected', 'project_id': 'p-1'});
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(reconnectedCalled, isTrue);
    expect(events.where((t) => t == 'connected').length, 2);

    await ws.disconnect();
  });
}
