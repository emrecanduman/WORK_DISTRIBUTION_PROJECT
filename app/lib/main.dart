import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'package:gorev_akis/core/api_client.dart';
import 'package:gorev_akis/core/theme.dart';
import 'package:gorev_akis/models/models.dart';
import 'package:gorev_akis/screens/board_screen.dart';
import 'package:gorev_akis/screens/card_detail_screen.dart';
import 'package:gorev_akis/screens/login_screen.dart';
import 'package:gorev_akis/screens/new_card_screen.dart';
import 'package:gorev_akis/screens/notifications_screen.dart';
import 'package:gorev_akis/screens/profile_screen.dart';
import 'package:gorev_akis/screens/project_info_screen.dart';
import 'package:gorev_akis/screens/projects_screen.dart';
import 'package:gorev_akis/screens/search_screen.dart';
import 'package:gorev_akis/screens/team_screen.dart';
import 'package:gorev_akis/widgets/common_widgets.dart';

void main() {
  runApp(const GorevAkisApp());
}

class GorevAkisApp extends StatefulWidget {
  const GorevAkisApp({super.key, this.apiClient});

  final ApiClient? apiClient;

  @override
  State<GorevAkisApp> createState() => _GorevAkisAppState();
}

class _GorevAkisAppState extends State<GorevAkisApp> {
  late final ApiClient _api;
  AppUser? _user;
  int _tabIndex = 0; // 0: Projeler, 1: Bildirimler, 2: Ekip
  String? _activeProjectId;
  List<ProjectSummary> _projectsCache = [];
  int _unreadCount = 0;
  final GlobalKey<BoardScreenState> _boardKey = GlobalKey<BoardScreenState>();

  @override
  void initState() {
    super.initState();
    _api = widget.apiClient ?? ApiClient();
    _api.onUnauthorized = () {
      if (mounted && _user != null) {
        _onLogout();
      }
    };
  }

  Future<void> _refreshMeta() async {
    if (_user == null) return;
    try {
      final pRes = await _api.listProjects();
      final nRes = await _api.listNotifications();
      if (!mounted) return;
      setState(() {
        _projectsCache = pRes.items;
        _unreadCount = nRes.unread;
      });
    } catch (_) {}
  }

  void _onLoggedIn(String token, AppUser user) {
    _api.token = token;
    setState(() {
      _user = user;
      _tabIndex = 0;
      _activeProjectId = null;
    });
    _refreshMeta();
  }

  void _onLogout() {
    _api.token = null;
    setState(() {
      _user = null;
      _activeProjectId = null;
      _projectsCache = [];
      _unreadCount = 0;
    });
  }

  Future<void> _openNewCard(BuildContext navCtx, String projectId) async {
    try {
      final detail = await _api.getProject(projectId);
      if (!navCtx.mounted) return;
      final created = await Navigator.of(navCtx).push<bool>(
        MaterialPageRoute(
          builder: (_) => NewCardScreen(
            api: _api,
            project: detail,
            currentUser: _user!,
          ),
        ),
      );
      if (created == true) {
        await _boardKey.currentState?.loadBoard(silent: true);
        await _refreshMeta();
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final uri = Uri.base;
    final inviteToken = uri.queryParameters['invite_token'] ??
        (uri.path.contains('invite') ? uri.queryParameters['token'] : null);
    final resetToken = uri.path.contains('reset') ? uri.queryParameters['token'] : null;

    return MaterialApp(
      title: 'GörevAkış',
      debugShowCheckedModeBanner: false,
      locale: const Locale('tr', 'TR'),
      supportedLocales: const [Locale('tr', 'TR')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      theme: buildGorevAkisTheme(),
      home: _user == null
          ? LoginScreen(
              api: _api,
              onLoggedIn: _onLoggedIn,
              initialInviteToken: inviteToken,
              initialResetToken: resetToken,
            )
          : Builder(
              builder: (navCtx) {
                final user = _user!;
                final activeProj = _projectsCache
                    .where((p) => p.id == _activeProjectId)
                    .firstOrNull;
                final showAddFab = _tabIndex == 0 &&
                    _activeProjectId != null &&
                    (activeProj?.uyeMi ?? user.isAdmin) &&
                    !(activeProj?.arsivlendiMi ?? false);

                Widget body;
                if (_tabIndex == 1) {
                  body = NotificationsScreen(
                    api: _api,
                    onUnreadChanged: (c) => setState(() => _unreadCount = c),
                  );
                } else if (_tabIndex == 2) {
                  body = TeamScreen(api: _api, currentUser: user);
                } else if (_activeProjectId != null) {
                  body = BoardScreen(
                    key: _boardKey,
                    api: _api,
                    currentUser: user,
                    projectId: _activeProjectId!,
                    allProjects: _projectsCache,
                    onSwitchProject: (pid) => setState(() => _activeProjectId = pid),
                    onBackToProjects: () {
                      setState(() => _activeProjectId = null);
                      _refreshMeta();
                    },
                    onOpenProjectInfo: () async {
                      await Navigator.of(navCtx).push(
                        MaterialPageRoute(
                          builder: (_) => ProjectInfoScreen(
                            api: _api,
                            currentUser: user,
                            projectId: _activeProjectId!,
                          ),
                        ),
                      );
                      await _boardKey.currentState?.loadBoard(silent: true);
                    },
                    onOpenCardDetail: (card) async {
                      final canEdit =
                          (activeProj?.uyeMi ?? user.isAdmin) && !(activeProj?.arsivlendiMi ?? false);
                      final changed = await Navigator.of(navCtx).push<bool>(
                        MaterialPageRoute(
                          builder: (_) => CardDetailScreen(
                            api: _api,
                            currentUser: user,
                            cardId: card.id,
                            canEdit: canEdit,
                          ),
                        ),
                      );
                      if (changed == true) {
                        await _boardKey.currentState?.loadBoard(silent: true);
                      }
                    },
                    onOpenNewCard: () => _openNewCard(navCtx, _activeProjectId!),
                    onOpenSearch: () => _openSearch(navCtx, user),
                    onOpenProfile: () => _openProfile(navCtx, user),
                  );
                } else {
                  body = ProjectsScreen(
                    api: _api,
                    currentUser: user,
                    onOpenProject: (p) {
                      setState(() => _activeProjectId = p.id);
                      _refreshMeta();
                    },
                    onOpenSearch: () => _openSearch(navCtx, user),
                    onOpenProfile: () => _openProfile(navCtx, user),
                  );
                }

                return Scaffold(
                  body: body,
                  bottomNavigationBar: FloatingBottomNav(
                    currentIndex: _tabIndex,
                    unreadCount: _unreadCount,
                    showAddButton: showAddFab,
                    onAddPressed:
                        showAddFab ? () => _openNewCard(navCtx, _activeProjectId!) : null,
                    onTabSelected: (i) {
                      setState(() {
                        _tabIndex = i;
                        if (i == 0) _activeProjectId = null;
                      });
                      _refreshMeta();
                    },
                  ),
                );
              },
            ),
    );
  }

  Future<void> _openSearch(BuildContext navCtx, AppUser user) async {
    final memberIds = _projectsCache
        .where((p) => p.uyeMi && !p.arsivlendiMi)
        .map((p) => p.id)
        .toSet();
    final archivedIds = _projectsCache
        .where((p) => p.arsivlendiMi)
        .map((p) => p.id)
        .toSet();
    await Navigator.of(navCtx).push(
      MaterialPageRoute(
        builder: (_) => SearchScreen(
          api: _api,
          memberProjectIds: memberIds,
          archivedProjectIds: archivedIds,
          isAdmin: user.isAdmin,
          onOpenProject: (pid) {
            Navigator.of(navCtx).pop();
            setState(() {
              _tabIndex = 0;
              _activeProjectId = pid;
            });
          },
          onOpenCard: (card) {
            final canEdit = (user.isAdmin || memberIds.contains(card.projeId)) &&
                !archivedIds.contains(card.projeId);
            Navigator.of(navCtx).push(
              MaterialPageRoute(
                builder: (_) => CardDetailScreen(
                  api: _api,
                  currentUser: user,
                  cardId: card.id,
                  canEdit: canEdit,
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Future<void> _openProfile(BuildContext navCtx, AppUser user) async {
    await Navigator.of(navCtx).push(
      MaterialPageRoute(
        builder: (_) => ProfileScreen(
          api: _api,
          user: user,
          onUserUpdated: (updated) => setState(() => _user = updated),
          onLogout: () {
            Navigator.of(navCtx).pop();
            _onLogout();
          },
        ),
      ),
    );
  }
}
