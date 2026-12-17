import 'package:flutter/material.dart';

import 'package:gorev_akis/core/api_client.dart';
import 'package:gorev_akis/core/theme.dart';
import 'package:gorev_akis/models/models.dart';
import 'package:gorev_akis/screens/move_card_sheet.dart';
import 'package:gorev_akis/widgets/common_widgets.dart';

class CardDetailScreen extends StatefulWidget {
  const CardDetailScreen({
    super.key,
    required this.api,
    required this.currentUser,
    required this.cardId,
    required this.canEdit,
    this.initialCard,
  });

  final ApiClient api;
  final AppUser currentUser;
  final String cardId;
  final bool canEdit;
  final TaskCard? initialCard;

  @override
  State<CardDetailScreen> createState() => _CardDetailScreenState();
}

class _CardDetailScreenState extends State<CardDetailScreen> {
  TaskCard? _card;
  bool _loading = true;
  String? _error;
  final _subtaskCtrl = TextEditingController();
  final _commentCtrl = TextEditingController();

  bool get _editable => widget.canEdit && !(_card?.arsivlendiMi ?? false);

  @override
  void initState() {
    super.initState();
    if (widget.initialCard != null) {
      _card = widget.initialCard;
      _loading = false;
    } else {
      _load();
    }
  }

  @override
  void dispose() {
    _subtaskCtrl.dispose();
    _commentCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final card = await widget.api.getCard(widget.cardId);
      if (!mounted) return;
      setState(() => _card = card);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _openEditDialog() async {
    final c = _card;
    if (c == null) return;
    final titleCtrl = TextEditingController(text: c.baslik);
    final noteCtrl = TextEditingController(text: c.notMetni);
    String? err;

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: const Text('İşi düzenle'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: titleCtrl,
                  maxLength: 100,
                  decoration: const InputDecoration(labelText: 'Görev başlığı'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: noteCtrl,
                  maxLines: 4,
                  decoration: const InputDecoration(labelText: 'Not'),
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
                  await widget.api.updateCard(
                    c.id,
                    baslik: titleCtrl.text.trim(),
                    notMetni: noteCtrl.text.trim(),
                    expectedVersion: c.versiyon,
                  );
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

  Future<void> _addSubtask() async {
    final text = _subtaskCtrl.text.trim();
    if (text.isEmpty || _card == null) return;
    try {
      await widget.api.createSubtask(_card!.id, text);
      _subtaskCtrl.clear();
      await _load();
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _openEditCommentDialog(CommentItem comment) async {
    final editCtrl = TextEditingController(text: comment.icerik);
    String? err;

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: const Text('Yorumu düzenle'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: editCtrl,
                  maxLength: 500,
                  maxLines: 4,
                  decoration: const InputDecoration(labelText: 'Yorum (en fazla 500 karakter)'),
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
                final text = editCtrl.text.trim();
                if (text.isEmpty || text.length > 500) {
                  setDlg(() => err = 'Yorum metni 1 ile 500 karakter arasında olmalıdır.');
                  return;
                }
                try {
                  await widget.api.updateComment(comment.id, text);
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

  Future<void> _addComment() async {
    final text = _commentCtrl.text.trim();
    if (text.isEmpty || _card == null) return;
    if (text.length > 500) {
      setState(() => _error = 'Yorum en fazla 500 karakter olabilir.');
      return;
    }
    try {
      await widget.api.createComment(_card!.id, text);
      _commentCtrl.clear();
      await _load();
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final card = _card;
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: 'Geri',
          icon: const Icon(Icons.arrow_back),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        title: Text(card != null ? displayStatusLabel(card.durum) : 'İş Detayı'),
        actions: [
          if (_editable && card != null) ...[
            TextButton(onPressed: _openEditDialog, child: const Text('Düzenle')),
            TextButton(
              onPressed: () async {
                final changed = await showModalBottomSheet<bool>(
                  context: context,
                  isScrollControlled: true,
                  backgroundColor: Colors.transparent,
                  builder: (_) => MoveCardSheet(api: widget.api, card: card),
                );
                if (changed == true && context.mounted) {
                  Navigator.of(context).pop(true);
                }
              },
              child: const Text('Taşı'),
            ),
          ],
        ],
      ),
      body: _loading || card == null
          ? Center(
              child: _error != null
                  ? Padding(
                      padding: const EdgeInsets.all(20),
                      child: InfoBanner(message: _error!, isError: true),
                    )
                  : const CircularProgressIndicator(),
            )
          : SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (_error != null) ...[
                    InfoBanner(message: _error!, isError: true),
                    const SizedBox(height: 12),
                  ],
                  Text(card.baslik, style: Theme.of(context).textTheme.headlineMedium),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (card.sorumluAd != null) ...[
                        UserAvatar(name: card.sorumluAd!, size: 28),
                        Text(card.sorumluAd!, style: const TextStyle(fontWeight: FontWeight.w600)),
                      ] else
                        const Text('Sahibi yok', style: TextStyle(color: GorevColors.textSecondary)),
                      if (card.isOverdue)
                        OverdueBadge(days: card.overdueDays)
                      else if (card.sonTarih != null)
                        Chip(label: Text(formatDateShort(card.sonTarih))),
                    ],
                  ),
                  const SizedBox(height: 16),
                  const Text('Not', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                  const SizedBox(height: 6),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: GorevColors.surface,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: GorevColors.border),
                    ),
                    child: Text(
                      card.notMetni.isEmpty ? 'Not eklenmemiş.' : card.notMetni,
                    ),
                  ),
                  const SizedBox(height: 20),
                  Text(
                    'Alt Görevler (${card.altGorevler.where((s) => s.tamamlandiMi).length}/${card.altGorevler.length} bitti)',
                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
                  ),
                  const SizedBox(height: 8),
                  ...card.altGorevler.map((s) => Card(
                        margin: const EdgeInsets.only(bottom: 8),
                        child: ListTile(
                          leading: Checkbox(
                            value: s.tamamlandiMi,
                                onChanged: _editable
                                    ? (val) async {
                                        if (val == null) return;
                                        try {
                                          await widget.api.toggleSubtask(s.id, val);
                                          await _load();
                                        } on ApiException catch (e) {
                                          if (mounted) setState(() => _error = e.message);
                                        }
                                      }
                                    : null,
                          ),
                          title: Text(
                            s.baslik,
                            style: TextStyle(
                              decoration: s.tamamlandiMi ? TextDecoration.lineThrough : null,
                            ),
                          ),
                              trailing: _editable
                                  ? IconButton(
                                      tooltip: 'Alt görevi sil',
                                      icon: const Icon(Icons.delete_outline),
                                      onPressed: () async {
                                        try {
                                          await widget.api.deleteSubtask(s.id);
                                          await _load();
                                        } on ApiException catch (e) {
                                          if (mounted) setState(() => _error = e.message);
                                        }
                                      },
                                    )
                                  : null,
                        ),
                      )),
                  if (_editable) ...[
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _subtaskCtrl,
                            decoration: const InputDecoration(labelText: '+ Alt görev ekle'),
                            onSubmitted: (_) => _addSubtask(),
                          ),
                        ),
                        const SizedBox(width: 8),
                        ElevatedButton(onPressed: _addSubtask, child: const Text('Ekle')),
                      ],
                    ),
                  ],
                  const SizedBox(height: 20),
                  Text(
                    'Konuşma (${card.yorumlar.length})',
                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
                  ),
                  const SizedBox(height: 8),
                  ...card.yorumlar.map((y) {
                    final isMine = y.yazanId == widget.currentUser.id;
                    return Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: isMine ? GorevColors.limeSoft : GorevColors.surface,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: GorevColors.border),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              UserAvatar(name: y.yazanAd, size: 24),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  '${y.yazanAd} • ${formatDateShort(y.tarih)}',
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: GorevColors.textSecondary,
                                    fontWeight: FontWeight.w600,
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              if (isMine && _editable) ...[
                                IconButton(
                                  tooltip: 'Yorumu düzenle',
                                  icon: const Icon(Icons.edit_outlined, size: 18),
                                  onPressed: () => _openEditCommentDialog(y),
                                ),
                                IconButton(
                                  tooltip: 'Yorumu sil',
                                  icon: const Icon(Icons.delete_outline, size: 18),
                                  onPressed: () async {
                                    try {
                                      await widget.api.deleteComment(y.id);
                                      await _load();
                                    } on ApiException catch (e) {
                                      if (mounted) setState(() => _error = e.message);
                                    }
                                  },
                                ),
                              ],
                            ],
                          ),
                          const SizedBox(height: 6),
                          Text(y.icerik),
                        ],
                      ),
                    );
                  }),
                  if (_editable) ...[
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _commentCtrl,
                            maxLength: 500,
                            decoration: const InputDecoration(
                              labelText: 'Bir şey yaz...',
                              counterText: '',
                            ),
                            onSubmitted: (_) => _addComment(),
                          ),
                        ),
                        const SizedBox(width: 8),
                        ElevatedButton(onPressed: _addComment, child: const Text('Gönder')),
                      ],
                    ),
                  ],
                ],
              ),
            ),
    );
  }
}
