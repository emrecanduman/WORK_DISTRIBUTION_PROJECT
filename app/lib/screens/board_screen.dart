import 'package:flutter/material.dart';

import 'package:gorev_akis/core/api_client.dart';
import 'package:gorev_akis/core/theme.dart';
import 'package:gorev_akis/core/ws_client.dart';
import 'package:gorev_akis/models/models.dart';
import 'package:gorev_akis/screens/move_card_sheet.dart';
import 'package:gorev_akis/widgets/common_widgets.dart';

class BoardScreen extends StatefulWidget {
  const BoardScreen({
    super.key,
    required this.api,
    required this.currentUser,
    required this.projectId,
    required this.allProjects,
    required this.onSwitchProject,
    required this.onBackToProjects,
    required this.onOpenProjectInfo,
    required this.onOpenCardDetail,
    required this.onOpenNewCard,
    required this.onOpenSearch,
    required this.onOpenProfile,
    this.initialDetail,
    this.initialCards,
    this.enableRealtime = true,
  });

  final ApiClient api;
  final AppUser currentUser;
  final String projectId;
  final List<ProjectSummary> allProjects;
  final ValueChanged<String> onSwitchProject;
  final VoidCallback onBackToProjects;
  final VoidCallback onOpenProjectInfo;
  final ValueChanged<TaskCard> onOpenCardDetail;
  final VoidCallback onOpenNewCard;
  final VoidCallback onOpenSearch;
  final VoidCallback onOpenProfile;
  final ProjectDetail? initialDetail;
  final List<TaskCard>? initialCards;
  final bool enableRealtime;

  @override
  State<BoardScreen> createState() => BoardScreenState();
}

class BoardScreenState extends State<BoardScreen> {
  ProjectDetail? _detail;
  List<TaskCard> _cards = [];
  String? _filterAssigneeId; // null = Herkes
  int _selectedMobileCol = 0;
  bool _loading = true;
  String? _bannerMsg;
  bool _bannerIsError = false;
  late final ProjectRealtimeClient _ws;

  bool get canEdit =>
      (_detail?.uyeMi ?? false) && !(_detail?.arsivlendiMi ?? false);

  @override
  void initState() {
    super.initState();
    _ws = ProjectRealtimeClient(api: widget.api);
    if (widget.initialDetail != null && widget.initialCards != null) {
      _detail = widget.initialDetail;
      _cards = widget.initialCards!;
      _loading = false;
    } else {
      loadBoard();
    }
    if (widget.enableRealtime) {
      _connectWs();
    }
  }

  @override
  void didUpdateWidget(covariant BoardScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.projectId != widget.projectId) {
      _filterAssigneeId = null;
      _selectedMobileCol = 0;
      loadBoard();
      if (widget.enableRealtime) {
        _connectWs();
      }
    }
  }

  @override
  void dispose() {
    _ws.disconnect();
    super.dispose();
  }

  Future<void> _connectWs() async {
    await _ws.connect(
      widget.projectId,
      (evt) {
        if (!mounted) return;
        final type = evt['type'] as String?;
        if (type == 'card_created' ||
            type == 'card_moved' ||
            type == 'card_claimed' ||
            type == 'card_updated' ||
            type == 'card_archived' ||
            type == 'card_restored' ||
            type == 'card_deleted' ||
            type == 'columns_reordered' ||
            type == 'project_archived' ||
            type == 'project_updated') {
          loadBoard(silent: true);
        }
      },
      onReconnected: () {
        if (mounted) {
          loadBoard(silent: true);
        }
      },
    );
  }

  Future<void> loadBoard({bool silent = false}) async {
    if (!silent) {
      setState(() {
        _loading = true;
        _bannerMsg = null;
      });
    }
    try {
      final results = await Future.wait([
        widget.api.getProject(widget.projectId),
        widget.api.listProjectCards(widget.projectId),
      ]);
      if (!mounted) return;
      setState(() {
        _detail = results[0] as ProjectDetail;
        _cards = results[1] as List<TaskCard>;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _bannerMsg = e.message;
        _bannerIsError = true;
      });
    } finally {
      if (mounted && !silent) setState(() => _loading = false);
    }
  }

  Future<void> _claimCard(TaskCard card) async {
    try {
      await widget.api.claimCard(card.id);
      await loadBoard(silent: true);
    } on ApiException catch (e) {
      if (!mounted) return;
      final owner = e.extra['sorumlu_ad'] as String?;
      setState(() {
        _bannerMsg = owner != null ? '${e.message} ($owner)' : e.message;
        _bannerIsError = true;
      });
      await loadBoard(silent: true);
    }
  }

  Future<void> _moveCardDirect(TaskCard card, String targetApiStatus) async {
    try {
      await widget.api.moveCard(
        card.id,
        hedefDurum: targetApiStatus,
        expectedVersion: card.versiyon,
      );
      await loadBoard(silent: true);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _bannerMsg = e.message;
        _bannerIsError = true;
      });
      await loadBoard(silent: true);
    }
  }

  Future<void> _openMoveSheet(TaskCard card) async {
    final changed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => MoveCardSheet(
        api: widget.api,
        card: card,
      ),
    );
    if (changed == true) {
      await loadBoard(silent: true);
    }
  }

  List<TaskCard> _cardsForColumn(String displayCol) {
    final key = apiStatusKey(displayCol);
    return _cards.where((c) {
      if (c.arsivlendiMi || c.sutun != key) return false;
      if (_filterAssigneeId != null && c.sorumluId != _filterAssigneeId) return false;
      return true;
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final detail = _detail;
    final columns = detail?.sutunSirasi ?? const ['Yapılacak', 'Devam Ediyor', 'Tamamlandı'];

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: 'Projeler',
          icon: const Icon(Icons.arrow_back),
          onPressed: widget.onBackToProjects,
        ),
        title: widget.allProjects.length > 1 && detail != null
            ? DropdownButtonHideUnderline(
                child: DropdownButton<String>(
                  value: widget.allProjects.any((p) => p.id == widget.projectId)
                      ? widget.projectId
                      : null,
                  isDense: true,
                  style: Theme.of(context).textTheme.titleLarge,
                  items: widget.allProjects
                      .map((p) => DropdownMenuItem(
                            value: p.id,
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 200),
                              child: Text(p.baslik, overflow: TextOverflow.ellipsis),
                            ),
                          ))
                      .toList(),
                  onChanged: (val) {
                    if (val != null) widget.onSwitchProject(val);
                  },
                ),
              )
            : Text(detail?.baslik ?? 'Proje Panosu', overflow: TextOverflow.ellipsis),
        actions: [
          IconButton(
            tooltip: 'Ara',
            icon: const Icon(Icons.search),
            onPressed: widget.onOpenSearch,
          ),
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: InkWell(
              borderRadius: BorderRadius.circular(24),
              onTap: widget.onOpenProfile,
              child: Padding(
                padding: const EdgeInsets.all(6),
                child: UserAvatar(name: widget.currentUser.adSoyad, size: 32),
              ),
            ),
          ),
        ],
      ),
      body: _loading || detail == null
          ? const Center(child: CircularProgressIndicator())
          : LayoutBuilder(
              builder: (context, constraints) {
                final isDesktop = constraints.maxWidth >= 900;
                return Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: 10,
                            runSpacing: 6,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                '${detail.uyeler.length} kişi • ${_cards.where((c) => !c.arsivlendiMi).length} iş',
                                style: const TextStyle(color: GorevColors.textSecondary, fontSize: 13),
                              ),
                              TextButton(
                                onPressed: widget.onOpenProjectInfo,
                                child: const Text('Proje bilgisi'),
                              ),
                              if (canEdit)
                                ElevatedButton.icon(
                                  key: const Key('board_new_card_button'),
                                  onPressed: widget.onOpenNewCard,
                                  icon: const Icon(Icons.add, size: 18),
                                  label: const Text('Yeni iş'),
                                ),
                            ],
                          ),
                          if (!detail.uyeMi) ...[
                            const SizedBox(height: 8),
                            const InfoBanner(
                              key: Key('viewer_readonly_banner'),
                              message:
                                  'İzleyicisin. Bu projede değişiklik yapamazsın; katılmak için yöneticine yaz.',
                            ),
                          ] else if (detail.arsivlendiMi) ...[
                            const SizedBox(height: 8),
                            const InfoBanner(
                              message: 'Bu proje arşivlenmiştir. Tüm kartlar salt okunur görüntülenir.',
                              icon: Icons.archive_outlined,
                            ),
                          ],
                          if (_bannerMsg != null) ...[
                            const SizedBox(height: 8),
                            InfoBanner(message: _bannerMsg!, isError: _bannerIsError),
                          ],
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              const Text(
                                'Kimin işleri?',
                                style: TextStyle(fontSize: 13, color: GorevColors.textSecondary),
                              ),
                              ChoiceChip(
                                label: const Text('Herkes'),
                                selected: _filterAssigneeId == null,
                                onSelected: (_) => setState(() => _filterAssigneeId = null),
                              ),
                              ChoiceChip(
                                label: const Text('Ben'),
                                selected: _filterAssigneeId == widget.currentUser.id,
                                onSelected: (_) =>
                                    setState(() => _filterAssigneeId = widget.currentUser.id),
                              ),
                              ...detail.uyeler.map((m) => ChoiceChip(
                                    label: Text(initialsFor(m.adSoyad)),
                                    selected: _filterAssigneeId == m.kullaniciId,
                                    onSelected: (_) => setState(() => _filterAssigneeId = m.kullaniciId),
                                  )),
                            ],
                          ),
                        ],
                      ),
                    ),
                    if (!isDesktop) ...[
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                        child: Row(
                          children: List.generate(columns.length, (idx) {
                            final col = columns[idx];
                            final count = _cardsForColumn(col).length;
                            final selected = _selectedMobileCol == idx;
                            return Expanded(
                              child: Padding(
                                padding: EdgeInsets.only(right: idx < columns.length - 1 ? 6 : 0),
                                child: InkWell(
                                  borderRadius: BorderRadius.circular(12),
                                  onTap: () => setState(() => _selectedMobileCol = idx),
                                  child: Container(
                                    constraints: const BoxConstraints(minHeight: 44),
                                    alignment: Alignment.center,
                                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
                                    decoration: BoxDecoration(
                                      color: selected ? GorevColors.forestDark : GorevColors.columnBg,
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                    child: Text(
                                      '$col ($count)',
                                      textAlign: TextAlign.center,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: selected ? Colors.white : GorevColors.textPrimary,
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            );
                          }),
                        ),
                      ),
                      Expanded(
                        child: _buildColumnBody(columns[_selectedMobileCol], isDesktop: false),
                      ),
                    ] else
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: columns
                                .map((col) => Expanded(
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(horizontal: 6),
                                        child: _buildColumnBody(col, isDesktop: true),
                                      ),
                                    ))
                                .toList(),
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
    );
  }

  Widget _buildColumnBody(String displayCol, {required bool isDesktop}) {
    final colCards = _cardsForColumn(displayCol);
    final colApiKey = apiStatusKey(displayCol);

    final content = Container(
      decoration: BoxDecoration(
        color: GorevColors.columnBg,
        borderRadius: BorderRadius.circular(20),
      ),
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  displayCol,
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              Text(
                '${colCards.length}',
                style: const TextStyle(
                  color: GorevColors.textSecondary,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Expanded(
            child: colCards.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text(
                        'Bu sütunda henüz iş yok.',
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: GorevColors.textSecondary, fontSize: 13),
                      ),
                    ),
                  )
                : ListView.separated(
                    itemCount: colCards.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 10),
                    itemBuilder: (_, idx) {
                      final card = colCards[idx];
                      final tile = _BoardTaskCard(
                        card: card,
                        canEdit: canEdit,
                        onTap: () => widget.onOpenCardDetail(card),
                        onMove: () => _openMoveSheet(card),
                        onClaim: () => _claimCard(card),
                      );
                      if (!canEdit || !isDesktop) return tile;
                      return Draggable<TaskCard>(
                        data: card,
                        feedback: Material(
                          color: Colors.transparent,
                          child: SizedBox(width: 280, child: tile),
                        ),
                        childWhenDragging: Opacity(opacity: 0.4, child: tile),
                        child: tile,
                      );
                    },
                  ),
          ),
        ],
      ),
    );

    if (!canEdit || !isDesktop) {
      return Padding(
        padding: isDesktop ? EdgeInsets.zero : const EdgeInsets.fromLTRB(16, 4, 16, 16),
        child: content,
      );
    }

    return DragTarget<TaskCard>(
      onAcceptWithDetails: (details) {
        if (details.data.sutun != colApiKey) {
          _moveCardDirect(details.data, colApiKey);
        }
      },
      builder: (context, candidateData, rejectedData) => Container(
        decoration: candidateData.isNotEmpty
            ? BoxDecoration(
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: GorevColors.forestDark, width: 2),
              )
            : null,
        child: content,
      ),
    );
  }
}

class _BoardTaskCard extends StatelessWidget {
  const _BoardTaskCard({
    required this.card,
    required this.canEdit,
    required this.onTap,
    required this.onMove,
    required this.onClaim,
  });

  final TaskCard card;
  final bool canEdit;
  final VoidCallback onTap;
  final VoidCallback onMove;
  final VoidCallback onClaim;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: onTap,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: GorevColors.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: GorevColors.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              card.baslik,
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (card.isOverdue)
                  OverdueBadge(days: card.overdueDays)
                else if (card.sonTarih != null)
                  Text(
                    formatDateShort(card.sonTarih),
                    style: const TextStyle(color: GorevColors.textSecondary, fontSize: 12),
                  ),
                if (card.altGorevSayisi > 0)
                  Text(
                    '☑ ${card.tamamlananAltGorevSayisi}/${card.altGorevSayisi}',
                    style: const TextStyle(color: GorevColors.textSecondary, fontSize: 12),
                  ),
                if (card.yorumSayisi > 0)
                  Text(
                    '💬 ${card.yorumSayisi} yorum',
                    style: const TextStyle(color: GorevColors.textSecondary, fontSize: 12),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                if (card.sorumluAd != null) ...[
                  UserAvatar(name: card.sorumluAd!, size: 28),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      card.sorumluAd!,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                    ),
                  ),
                ] else ...[
                  const Expanded(
                    child: Text(
                      'Sahibi yok',
                      style: TextStyle(
                        color: GorevColors.textSecondary,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  if (canEdit)
                    OutlinedButton(
                      onPressed: onClaim,
                      child: const Text('Ben alırım'),
                    ),
                ],
                if (canEdit) ...[
                  const SizedBox(width: 6),
                  TextButton(
                    onPressed: onMove,
                    child: const Text('Taşı'),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}
