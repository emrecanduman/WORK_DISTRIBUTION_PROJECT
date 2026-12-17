import 'package:flutter/material.dart';

import 'package:gorev_akis/core/api_client.dart';
import 'package:gorev_akis/core/theme.dart';
import 'package:gorev_akis/models/models.dart';
import 'package:gorev_akis/widgets/common_widgets.dart';

class ProjectInfoScreen extends StatefulWidget {
  const ProjectInfoScreen({
    super.key,
    required this.api,
    required this.currentUser,
    required this.projectId,
    this.initialDetail,
    this.initialNotes,
  });

  final ApiClient api;
  final AppUser currentUser;
  final String projectId;
  final ProjectDetail? initialDetail;
  final List<ProjectNote>? initialNotes;

  @override
  State<ProjectInfoScreen> createState() => _ProjectInfoScreenState();
}

class _ProjectInfoScreenState extends State<ProjectInfoScreen> {
  ProjectDetail? _detail;
  List<ProjectNote> _notes = [];
  bool _loading = true;
  String? _error;

  bool get _canManageProject => widget.currentUser.isAdmin && !(_detail?.arsivlendiMi ?? false);
  bool get _canAccessNotes => _detail?.uyeMi ?? false;
  bool get _canEditNotes => _canAccessNotes && !(_detail?.arsivlendiMi ?? false);

  @override
  void initState() {
    super.initState();
    if (widget.initialDetail != null) {
      _detail = widget.initialDetail;
      _notes = widget.initialNotes ?? const [];
      _loading = false;
    } else {
      _load();
    }
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final detail = await widget.api.getProject(widget.projectId);
      List<ProjectNote> notes = [];
      if (detail.uyeMi) {
        notes = await widget.api.listNotes(widget.projectId);
      }
      if (!mounted) return;
      setState(() {
        _detail = detail;
        _notes = notes;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _reorderColumn(int index, int delta) async {
    final detail = _detail;
    if (detail == null) return;
    final newIdx = index + delta;
    if (newIdx < 0 || newIdx >= detail.sutunSirasi.length) return;
    final list = List<String>.from(detail.sutunSirasi);
    final item = list.removeAt(index);
    list.insert(newIdx, item);
    try {
      await widget.api.updateColumnsOrder(widget.projectId, list);
      await _load();
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _openNoteDialog({ProjectNote? existing}) async {
    final keyCtrl = TextEditingController(text: existing?.anahtar ?? '');
    final valCtrl = TextEditingController(text: existing?.bilgi ?? '');
    String? err;

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: Text(existing == null ? 'Proje notu ekle' : 'Proje notunu düzenle'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: keyCtrl,
                  decoration: const InputDecoration(labelText: 'Anahtar *'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: valCtrl,
                  maxLines: 3,
                  decoration: const InputDecoration(labelText: 'Bilgi (şifreli saklanır) *'),
                ),
                if (err != null) ...[
                  const SizedBox(height: 10),
                  InfoBanner(message: err!, isError: true),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Vazgeç')),
            ElevatedButton(
              onPressed: () async {
                try {
                  if (existing == null) {
                    await widget.api.createNote(widget.projectId, keyCtrl.text, valCtrl.text);
                  } else {
                    await widget.api
                        .updateNote(widget.projectId, existing.id, keyCtrl.text, valCtrl.text);
                  }
                  if (ctx.mounted) Navigator.of(ctx).pop(true);
                } on ApiException catch (e) {
                  setDlg(() => err = e.message);
                }
              },
              child: const Text('Kaydet'),
            ),
          ],
        ),
      ),
    );
    if (saved == true) await _load();
  }

  Future<void> _openAddMemberDialog() async {
    List<AppUser> allUsers = [];
    try {
      allUsers = await widget.api.listTeamUsers();
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
      return;
    }
    if (!mounted) return;
    final activeIds = _detail!.uyeler.map((m) => m.kullaniciId).toSet();
    final candidates = allUsers.where((u) => u.aktifMi && !activeIds.contains(u.id)).toList();
    if (candidates.isEmpty) {
      setState(() => _error = 'Projeye eklenebilecek başka aktif kullanıcı bulunmuyor.');
      return;
    }
    String selectedUserId = candidates.first.id;
    final areaCtrl = TextEditingController();
    String? err;

    final added = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: const Text('Projeye üye ekle'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: selectedUserId,
                  decoration: const InputDecoration(labelText: 'Kullanıcı'),
                  items: candidates
                      .map((u) => DropdownMenuItem(value: u.id, child: Text(u.adSoyad)))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setDlg(() => selectedUserId = v);
                  },
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: areaCtrl,
                  decoration: const InputDecoration(labelText: 'Görev alanı'),
                ),
                if (err != null) ...[
                  const SizedBox(height: 10),
                  InfoBanner(message: err!, isError: true),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Vazgeç')),
            ElevatedButton(
              onPressed: () async {
                try {
                  await widget.api.addProjectMember(widget.projectId, selectedUserId, areaCtrl.text);
                  if (ctx.mounted) Navigator.of(ctx).pop(true);
                } on ApiException catch (e) {
                  setDlg(() => err = e.message);
                }
              },
              child: const Text('Üye ekle'),
            ),
          ],
        ),
      ),
    );
    if (added == true) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final detail = _detail;
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: 'Geri',
          icon: const Icon(Icons.arrow_back),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        title: const Text('Proje bilgisi'),
      ),
      body: _loading || detail == null
          ? const Center(child: CircularProgressIndicator())
          : SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (_error != null) ...[
                    InfoBanner(message: _error!, isError: true),
                    const SizedBox(height: 12),
                  ],
                  Row(
                    children: [
                      RoleBadge(isMember: detail.uyeMi),
                      if (detail.arsivlendiMi) ...[
                        const SizedBox(width: 8),
                        const Chip(label: Text('Arşivlenmiş Proje')),
                      ],
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(detail.baslik, style: Theme.of(context).textTheme.headlineMedium),
                  const SizedBox(height: 12),
                  const Text('Amaç ve konu', style: TextStyle(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 4),
                  Text(detail.amacKonu.isEmpty ? 'Açıklama eklenmemiş.' : detail.amacKonu),
                  const SizedBox(height: 20),
                  Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'Sorumlular ve görev alanları',
                          style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
                        ),
                      ),
                      if (_canManageProject)
                        OutlinedButton.icon(
                          onPressed: _openAddMemberDialog,
                          icon: const Icon(Icons.person_add_alt_1, size: 18),
                          label: const Text('Üye ekle'),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  ...detail.uyeler.map((m) => Card(
                        margin: const EdgeInsets.only(bottom: 8),
                        child: ListTile(
                          leading: UserAvatar(name: m.adSoyad),
                          title: Text(m.adSoyad, style: const TextStyle(fontWeight: FontWeight.w600)),
                          subtitle: Text(m.gorevAlani.isEmpty ? m.rol : m.gorevAlani),
                          trailing: _canManageProject && m.kullaniciId != widget.currentUser.id
                              ? IconButton(
                                  tooltip: 'Üyeyi çıkar',
                                  icon: const Icon(Icons.person_remove_outlined),
                                  onPressed: () async {
                                    try {
                                      await widget.api
                                          .removeProjectMember(widget.projectId, m.kullaniciId);
                                      await _load();
                                    } on ApiException catch (e) {
                                      if (mounted) setState(() => _error = e.message);
                                    }
                                  },
                                )
                              : null,
                        ),
                      )),
                  const SizedBox(height: 20),
                  const Text(
                    'Sütunlar (sabit 3 sütun)',
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
                  ),
                  const SizedBox(height: 8),
                  ...List.generate(detail.sutunSirasi.length, (idx) {
                    final col = detail.sutunSirasi[idx];
                    return Card(
                      margin: const EdgeInsets.only(bottom: 8),
                      child: ListTile(
                        title: Text(col, style: const TextStyle(fontWeight: FontWeight.w600)),
                        trailing: _canManageProject
                            ? Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  IconButton(
                                    tooltip: 'Yukarı taşı',
                                    icon: const Icon(Icons.arrow_upward),
                                    onPressed: idx == 0 ? null : () => _reorderColumn(idx, -1),
                                  ),
                                  IconButton(
                                    tooltip: 'Aşağı taşı',
                                    icon: const Icon(Icons.arrow_downward),
                                    onPressed: idx == detail.sutunSirasi.length - 1
                                        ? null
                                        : () => _reorderColumn(idx, 1),
                                  ),
                                ],
                              )
                            : null,
                      ),
                    );
                  }),
                  const SizedBox(height: 20),
                  Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'Proje Notları (Key/Bilgi)',
                          style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
                        ),
                      ),
                      if (_canEditNotes)
                        ElevatedButton.icon(
                          key: const Key('project_notes_add_button'),
                          onPressed: () => _openNoteDialog(),
                          icon: const Icon(Icons.add, size: 18),
                          label: const Text('Not ekle'),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  if (!_canAccessNotes)
                    const InfoBanner(
                      key: Key('viewer_notes_hidden_banner'),
                      message:
                          'Proje notları şifreli olarak saklanır ve yalnızca etkin Proje Üyeleri ile Yöneticiler tarafından görüntülenebilir.',
                    )
                  else if (_notes.isEmpty)
                    const Text(
                      'Bu proje için henüz not eklenmemiş.',
                      style: TextStyle(color: GorevColors.textSecondary),
                    )
                  else
                    ..._notes.map((n) => Card(
                          margin: const EdgeInsets.only(bottom: 8),
                          child: ListTile(
                            title: Text(n.anahtar, style: const TextStyle(fontWeight: FontWeight.w700)),
                            subtitle: SelectableText(n.bilgi),
                            trailing: _canEditNotes
                                ? Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      IconButton(
                                        tooltip: 'Notu düzenle',
                                        icon: const Icon(Icons.edit_outlined),
                                        onPressed: () => _openNoteDialog(existing: n),
                                      ),
                                      IconButton(
                                        tooltip: 'Notu sil',
                                        icon: const Icon(Icons.delete_outline),
                                        onPressed: () async {
                                          try {
                                            await widget.api.deleteNote(widget.projectId, n.id);
                                            await _load();
                                          } on ApiException catch (e) {
                                            if (mounted) setState(() => _error = e.message);
                                          }
                                        },
                                      ),
                                    ],
                                  )
                                : null,
                          ),
                        )),
                  if (_canManageProject) ...[
                    const SizedBox(height: 24),
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: GorevColors.dangerText,
                        side: BorderSide(color: GorevColors.dangerText.withValues(alpha: 0.4)),
                      ),
                      onPressed: () async {
                        try {
                          await widget.api.archiveProject(widget.projectId);
                          await _load();
                        } on ApiException catch (e) {
                          if (mounted) setState(() => _error = e.message);
                        }
                      },
                      icon: const Icon(Icons.archive_outlined),
                      label: const Text('Projeyi salt okunur arşive al'),
                    ),
                  ],
                ],
              ),
            ),
    );
  }
}
