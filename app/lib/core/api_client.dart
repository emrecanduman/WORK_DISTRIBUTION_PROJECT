import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'package:gorev_akis/models/models.dart';

class ApiException implements Exception {
  ApiException({
    required this.statusCode,
    required this.message,
    this.reason = '',
    this.action = '',
    this.code = 'API_ERROR',
    this.extra = const {},
    this.isNetworkError = false,
  });

  final int statusCode;
  final String message;
  final String reason;
  final String action;
  final String code;
  final Map<String, dynamic> extra;
  final bool isNetworkError;

  @override
  String toString() => message;
}

class ApiClient {
  ApiClient({String? baseUrl, http.Client? httpClient, this.onUnauthorized})
      : baseUrl = baseUrl ?? _defaultBaseUrl(),
        _http = httpClient ?? http.Client();

  final String baseUrl;
  final http.Client _http;
  String? token;
  VoidCallback? onUnauthorized;

  static String _defaultBaseUrl() {
    const defined = String.fromEnvironment('API_BASE_URL');
    if (defined.isNotEmpty) return defined;
    if (kIsWeb) {
      return '/api/v1';
    }
    return 'http://127.0.0.1:8000/api/v1';
  }

  Map<String, String> _headers({bool auth = true}) {
    final h = <String, String>{
      'Content-Type': 'application/json; charset=utf-8',
      'Accept': 'application/json',
    };
    if (auth && token != null && token!.isNotEmpty) {
      h['Authorization'] = 'Bearer $token';
    }
    return h;
  }

  Uri _uri(String path, [Map<String, String>? query]) {
    final full = '$baseUrl$path';
    final parsed = Uri.parse(full);
    if (query == null || query.isEmpty) return parsed;
    return parsed.replace(queryParameters: query);
  }

  Future<Map<String, dynamic>> _send(
    String method,
    String path, {
    Map<String, dynamic>? body,
    Map<String, String>? query,
    bool auth = true,
  }) async {
    http.Response resp;
    try {
      final uri = _uri(path, query);
      final headers = _headers(auth: auth);
      final encoded = body != null ? jsonEncode(body) : null;
      switch (method) {
        case 'GET':
          resp = await _http.get(uri, headers: headers).timeout(const Duration(seconds: 15));
          break;
        case 'POST':
          resp = await _http.post(uri, headers: headers, body: encoded).timeout(const Duration(seconds: 15));
          break;
        case 'PATCH':
          resp = await _http.patch(uri, headers: headers, body: encoded).timeout(const Duration(seconds: 15));
          break;
        case 'DELETE':
          resp = await _http.delete(uri, headers: headers, body: encoded).timeout(const Duration(seconds: 15));
          break;
        default:
          throw UnsupportedError('Unsupported method $method');
      }
    } catch (_) {
      throw ApiException(
        statusCode: 0,
        message: 'Bağlantı koptu.',
        reason: 'Sunucuya ulaşılamadı.',
        action: 'Ağ bağlantınızı kontrol edip tekrar deneyin.',
        code: 'NETWORK_ERROR',
        isNetworkError: true,
      );
    }

    Map<String, dynamic> decoded = {};
    if (resp.bodyBytes.isNotEmpty) {
      final text = utf8.decode(resp.bodyBytes, allowMalformed: true);
      try {
        final parsed = jsonDecode(text);
        if (parsed is Map<String, dynamic>) {
          decoded = parsed;
        }
      } catch (_) {}
    }

    if (resp.statusCode >= 200 && resp.statusCode < 300) {
      return decoded;
    }

    if (auth && (resp.statusCode == 401 || decoded['code'] == 'ACCOUNT_INACTIVE')) {
      onUnauthorized?.call();
    }

    throw ApiException(
      statusCode: resp.statusCode,
      message: (decoded['message'] ?? decoded['detail'] ?? 'İşlem tamamlanamadı.') as String,
      reason: (decoded['reason'] ?? '') as String,
      action: (decoded['action'] ?? '') as String,
      code: (decoded['code'] ?? 'HTTP_${resp.statusCode}') as String,
      extra: decoded,
    );
  }

  // --- Auth & KVKK ---
  Future<KvkkInfo> getKvkk() async {
    final data = await _send('GET', '/kvkk/aydinlatma', auth: false);
    return KvkkInfo.fromJson(data);
  }

  Future<({String token, AppUser user})> login(String eposta, String parola) async {
    final data = await _send(
      'POST',
      '/auth/login',
      auth: false,
      body: {'eposta': eposta.trim(), 'parola': parola},
    );
    final tok = data['access_token'] as String;
    token = tok;
    return (token: tok, user: AppUser.fromJson(data['user'] as Map<String, dynamic>));
  }

  Future<void> logout() async {
    try {
      await _send('POST', '/auth/logout');
    } finally {
      token = null;
    }
  }

  Future<AppUser> getMe() async {
    final data = await _send('GET', '/auth/me');
    return AppUser.fromJson(data);
  }

  Future<({String token, AppUser user})> acceptInvite({
    required String inviteToken,
    required String adSoyad,
    required String parola,
    String? telefon,
  }) async {
    final data = await _send(
      'POST',
      '/auth/invite/accept',
      auth: false,
      body: {
        'token': inviteToken.trim(),
        'ad_soyad': adSoyad.trim(),
        'parola': parola,
        if (telefon != null && telefon.trim().isNotEmpty) 'telefon': telefon.trim(),
      },
    );
    final tok = data['access_token'] as String;
    token = tok;
    return (token: tok, user: AppUser.fromJson(data['user'] as Map<String, dynamic>));
  }

  Future<String> requestPasswordReset(String eposta) async {
    final data = await _send(
      'POST',
      '/auth/password-reset/request',
      auth: false,
      body: {'eposta': eposta.trim()},
    );
    return (data['message'] ?? 'Sıfırlama bağlantısı gönderildi.') as String;
  }

  Future<String> confirmPasswordReset(String resetToken, String yeniParola) async {
    final data = await _send(
      'POST',
      '/auth/password-reset/confirm',
      auth: false,
      body: {'token': resetToken.trim(), 'yeni_parola': yeniParola},
    );
    return (data['message'] ?? 'Şifreniz güncellendi.') as String;
  }

  // --- Profile ---
  Future<AppUser> updateProfile({
    String? adSoyad,
    String? telefon,
    bool? atamaBildirimiAcik,
    bool? teslimBildirimiAcik,
  }) async {
    final data = await _send(
      'PATCH',
      '/profile',
      body: {
        if (adSoyad != null) 'ad_soyad': adSoyad,
        if (telefon != null) 'telefon': telefon,
        if (atamaBildirimiAcik != null) 'atama_bildirimi_acik': atamaBildirimiAcik,
        if (teslimBildirimiAcik != null) 'teslim_bildirimi_acik': teslimBildirimiAcik,
      },
    );
    return AppUser.fromJson(data);
  }

  Future<String> changePassword(String mevcutParola, String yeniParola) async {
    final data = await _send(
      'POST',
      '/profile/change-password',
      body: {'mevcut_parola': mevcutParola, 'yeni_parola': yeniParola},
    );
    final newToken = data['access_token'];
    if (newToken is String && newToken.isNotEmpty) {
      token = newToken;
    }
    return (data['message'] ?? 'Şifreniz güncellendi.') as String;
  }

  // --- Team & Invites ---
  Future<List<AppUser>> listTeamUsers() async {
    final data = await _send('GET', '/team/users');
    return ((data['items'] as List<dynamic>?) ?? const [])
        .map((e) => AppUser.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<AppUser> updateTeamUser(String userId, {String? eposta, String? rol}) async {
    final data = await _send(
      'PATCH',
      '/team/users/$userId',
      body: {
        if (eposta != null) 'eposta': eposta,
        if (rol != null) 'rol': rol,
      },
    );
    return AppUser.fromJson(data);
  }

  Future<void> deactivateUser(String userId) async {
    await _send('POST', '/team/users/$userId/deactivate');
  }

  Future<void> reactivateUser(String userId) async {
    await _send('POST', '/team/users/$userId/reactivate');
  }

  Future<List<InviteItem>> listInvites() async {
    final data = await _send('GET', '/team/invites');
    return ((data['items'] as List<dynamic>?) ?? const [])
        .map((e) => InviteItem.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<Map<String, dynamic>> createInvite(String eposta) async {
    return _send('POST', '/team/invites', body: {'eposta': eposta.trim()});
  }

  Future<Map<String, dynamic>> resendInvite(String inviteId) async {
    return _send('POST', '/team/invites/$inviteId/resend');
  }

  // --- Projects & Notes ---
  Future<({int bekleyenSayisi, String ozet, List<ProjectSummary> items})> listProjects() async {
    final data = await _send('GET', '/projects');
    return (
      bekleyenSayisi: (data['bekleyen_is_sayisi'] ?? 0) as int,
      ozet: (data['bekleyen_ozet'] ?? '0 iş seni bekliyor') as String,
      items: ((data['items'] as List<dynamic>?) ?? const [])
          .map((e) => ProjectSummary.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
  }

  Future<Map<String, dynamic>> createProject(String baslik, String amacKonu) async {
    return _send('POST', '/projects', body: {'baslik': baslik, 'amac_konu': amacKonu});
  }

  Future<ProjectDetail> getProject(String projectId) async {
    final data = await _send('GET', '/projects/$projectId');
    return ProjectDetail.fromJson(data);
  }

  Future<void> updateColumnsOrder(String projectId, List<String> sutunSirasi) async {
    await _send('PATCH', '/projects/$projectId/columns-order', body: {'sutun_sirasi': sutunSirasi});
  }

  Future<void> archiveProject(String projectId) async {
    await _send('POST', '/projects/$projectId/archive');
  }

  Future<void> addProjectMember(String projectId, String kullaniciId, String gorevAlani) async {
    await _send(
      'POST',
      '/projects/$projectId/members',
      body: {'kullanici_id': kullaniciId, 'gorev_alani': gorevAlani},
    );
  }

  Future<void> removeProjectMember(String projectId, String kullaniciId) async {
    await _send('DELETE', '/projects/$projectId/members/$kullaniciId');
  }

  Future<List<ProjectNote>> listNotes(String projectId) async {
    final data = await _send('GET', '/projects/$projectId/notes');
    return ((data['items'] as List<dynamic>?) ?? const [])
        .map((e) => ProjectNote.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<ProjectNote> createNote(String projectId, String anahtar, String bilgi) async {
    final data = await _send(
      'POST',
      '/projects/$projectId/notes',
      body: {'anahtar': anahtar, 'bilgi': bilgi},
    );
    return ProjectNote.fromJson(data);
  }

  Future<ProjectNote> updateNote(String projectId, String noteId, String anahtar, String bilgi) async {
    final data = await _send(
      'PATCH',
      '/projects/$projectId/notes/$noteId',
      body: {'anahtar': anahtar, 'bilgi': bilgi},
    );
    return ProjectNote.fromJson(data);
  }

  Future<void> deleteNote(String projectId, String noteId) async {
    await _send('DELETE', '/projects/$projectId/notes/$noteId');
  }

  // --- Cards, Subtasks, Comments ---
  Future<List<TaskCard>> listProjectCards(String projectId, {String? assigneeId}) async {
    final query = <String, String>{};
    if (assigneeId != null && assigneeId.isNotEmpty) {
      query['assignee_id'] = assigneeId;
    }
    final data = await _send('GET', '/projects/$projectId/cards', query: query);
    return ((data['items'] as List<dynamic>?) ?? const [])
        .map((e) => TaskCard.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<TaskCard> createCard({
    required String projectId,
    required String baslik,
    String notMetni = '',
    String? sorumluId,
    DateTime? sonTarih,
    required String clientRequestId,
  }) async {
    final data = await _send(
      'POST',
      '/projects/$projectId/cards',
      body: {
        'baslik': baslik,
        'not_metni': notMetni,
        if (sorumluId != null) 'sorumlu_id': sorumluId,
        if (sonTarih != null) 'son_tarih': sonTarih.toUtc().toIso8601String(),
        'add_to_board': true,
        'client_request_id': clientRequestId,
      },
    );
    return TaskCard.fromJson(data);
  }

  Future<TaskCard> getCard(String cardId) async {
    final data = await _send('GET', '/cards/$cardId');
    return TaskCard.fromJson(data);
  }

  Future<TaskCard> updateCard(
    String cardId, {
    String? baslik,
    String? notMetni,
    String? sorumluId,
    bool clearSorumlu = false,
    DateTime? sonTarih,
    bool clearSonTarih = false,
    int? expectedVersion,
  }) async {
    final data = await _send(
      'PATCH',
      '/cards/$cardId',
      body: {
        if (baslik != null) 'baslik': baslik,
        if (notMetni != null) 'not_metni': notMetni,
        if (sorumluId != null) 'sorumlu_id': sorumluId,
        if (clearSorumlu) 'clear_sorumlu': true,
        if (sonTarih != null) 'son_tarih': sonTarih.toUtc().toIso8601String(),
        if (clearSonTarih) 'clear_son_tarih': true,
        if (expectedVersion != null) 'expected_version': expectedVersion,
      },
    );
    return TaskCard.fromJson(data);
  }

  Future<TaskCard> moveCard(
    String cardId, {
    required String hedefDurum,
    int? expectedVersion,
  }) async {
    final data = await _send(
      'POST',
      '/cards/$cardId/move',
      body: {
        'hedef_durum': hedefDurum,
        if (expectedVersion != null) 'expected_version': expectedVersion,
      },
    );
    return TaskCard.fromJson(data);
  }

  Future<TaskCard> claimCard(String cardId) async {
    final data = await _send('POST', '/cards/$cardId/claim');
    return TaskCard.fromJson(data);
  }

  Future<TaskCard> archiveCard(String cardId) async {
    final data = await _send('POST', '/cards/$cardId/archive');
    return TaskCard.fromJson(data);
  }

  Future<TaskCard> restoreCard(String cardId) async {
    final data = await _send('POST', '/cards/$cardId/restore');
    return TaskCard.fromJson(data);
  }

  Future<void> deleteCard(String cardId) async {
    await _send('DELETE', '/cards/$cardId');
  }

  Future<SubtaskItem> createSubtask(String cardId, String baslik) async {
    final data = await _send('POST', '/cards/$cardId/subtasks', body: {'baslik': baslik});
    return SubtaskItem.fromJson(data);
  }

  Future<SubtaskItem> toggleSubtask(String subtaskId, bool done) async {
    final data = await _send('PATCH', '/subtasks/$subtaskId', body: {'tamamlandi_mi': done});
    return SubtaskItem.fromJson(data);
  }

  Future<void> deleteSubtask(String subtaskId) async {
    await _send('DELETE', '/subtasks/$subtaskId');
  }

  Future<CommentItem> createComment(String cardId, String icerik) async {
    final data = await _send('POST', '/cards/$cardId/comments', body: {'icerik': icerik});
    return CommentItem.fromJson(data);
  }

  Future<CommentItem> updateComment(String commentId, String icerik) async {
    final data = await _send('PATCH', '/comments/$commentId', body: {'icerik': icerik});
    return CommentItem.fromJson(data);
  }

  Future<void> deleteComment(String commentId) async {
    await _send('DELETE', '/comments/$commentId');
  }

  // --- Notifications & Search & WS Ticket ---
  Future<({int unread, List<NotificationItem> items})> listNotifications() async {
    final data = await _send('GET', '/notifications');
    return (
      unread: (data['okunmamis_sayisi'] ?? 0) as int,
      items: ((data['items'] as List<dynamic>?) ?? const [])
          .map((e) => NotificationItem.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
  }

  Future<void> markNotificationRead(String id) async {
    await _send('PATCH', '/notifications/$id/read');
  }

  Future<void> markAllNotificationsRead() async {
    await _send('POST', '/notifications/read-all');
  }

  Future<({List<TaskCard> cards, List<Map<String, dynamic>> projects})> search(
    String q,
    String scope,
  ) async {
    final data = await _send('GET', '/search', query: {'q': q, 'scope': scope});
    return (
      cards: ((data['cards'] as List<dynamic>?) ?? const [])
          .map((e) => TaskCard.fromJson(e as Map<String, dynamic>))
          .toList(),
      projects: ((data['projects'] as List<dynamic>?) ?? const [])
          .cast<Map<String, dynamic>>(),
    );
  }

  Future<String> createWsTicket() async {
    final data = await _send('POST', '/ws/ticket');
    return data['ticket'] as String;
  }
}
