import 'package:flutter/material.dart';

import 'package:gorev_akis/core/api_client.dart';
import 'package:gorev_akis/core/theme.dart';
import 'package:gorev_akis/models/models.dart';
import 'package:gorev_akis/widgets/common_widgets.dart';

class SearchScreen extends StatefulWidget {
  const SearchScreen({
    super.key,
    required this.api,
    required this.memberProjectIds,
    this.archivedProjectIds = const {},
    required this.isAdmin,
    required this.onOpenCard,
    required this.onOpenProject,
  });

  final ApiClient api;
  final Set<String> memberProjectIds;
  final Set<String> archivedProjectIds;
  final bool isAdmin;
  final ValueChanged<TaskCard> onOpenCard;
  final ValueChanged<String> onOpenProject;

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final _ctrl = TextEditingController();
  String _scope = 'all';
  bool _loading = false;
  bool _hasSearched = false;
  String? _error;
  List<TaskCard> _cards = [];
  List<Map<String, dynamic>> _projects = [];

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _runSearch() async {
    final q = _ctrl.text.trim();
    if (q.isEmpty) return;
    setState(() {
      _loading = true;
      _error = null;
      _hasSearched = true;
    });
    try {
      final res = await widget.api.search(q, _scope);
      if (!mounted) return;
      setState(() {
        _cards = res.cards;
        _projects = res.projects;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  bool _canRestoreCard(TaskCard card) =>
      card.arsivlendiMi &&
      !widget.archivedProjectIds.contains(card.projeId) &&
      (widget.isAdmin || widget.memberProjectIds.contains(card.projeId));

  @override
  Widget build(BuildContext context) {
    const scopes = [
      ('all', 'Tümü'),
      ('cards', 'İşler'),
      ('projects', 'Projeler'),
      ('archive', 'Arşiv'),
    ];
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: 'Geri',
          icon: const Icon(Icons.arrow_back),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        title: const Text('Arama'),
      ),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _ctrl,
                    textInputAction: TextInputAction.search,
                    onSubmitted: (_) => _runSearch(),
                    decoration: InputDecoration(
                      labelText: 'Proje, iş veya arşivde ara',
                      prefixIcon: const Icon(Icons.search),
                      suffixIcon: _ctrl.text.isNotEmpty
                          ? IconButton(
                              tooltip: 'Temizle',
                              icon: const Icon(Icons.close),
                              onPressed: () {
                                _ctrl.clear();
                                setState(() {
                                  _cards = [];
                                  _projects = [];
                                  _hasSearched = false;
                                });
                              },
                            )
                          : null,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                ElevatedButton(onPressed: _runSearch, child: const Text('Ara')),
              ],
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: scopes.map((s) {
                return ChoiceChip(
                  label: Text(s.$2),
                  selected: _scope == s.$1,
                  onSelected: (_) {
                    setState(() => _scope = s.$1);
                    if (_ctrl.text.trim().isNotEmpty) _runSearch();
                  },
                );
              }).toList(),
            ),
            const SizedBox(height: 12),
            if (_error != null) InfoBanner(message: _error!, isError: true),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : !_hasSearched
                      ? const Center(
                          child: Text(
                            'Aramak istediğiniz kelimeyi yazıp Ara düğmesine basın.',
                            style: TextStyle(color: GorevColors.textSecondary),
                          ),
                        )
                      : (_cards.isEmpty && _projects.isEmpty)
                          ? const Center(
                              child: Text(
                                'Eşleşen sonuç bulunamadı.',
                                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                              ),
                            )
                          : ListView(
                              children: [
                                if (_projects.isNotEmpty) ...[
                                  Text(
                                    'Projeler (${_projects.length})',
                                    style: const TextStyle(fontWeight: FontWeight.w700),
                                  ),
                                  const SizedBox(height: 8),
                                  ..._projects.map((p) => Card(
                                        margin: const EdgeInsets.only(bottom: 8),
                                        child: ListTile(
                                          title: Text(p['baslik'] as String),
                                          subtitle: Text((p['amac_konu'] ?? '') as String),
                                          onTap: () => widget.onOpenProject(p['id'] as String),
                                        ),
                                      )),
                                  const SizedBox(height: 12),
                                ],
                                if (_cards.isNotEmpty) ...[
                                  Text(
                                    'İşler (${_cards.length})',
                                    style: const TextStyle(fontWeight: FontWeight.w700),
                                  ),
                                  const SizedBox(height: 8),
                                  ..._cards.map((c) => Card(
                                        margin: const EdgeInsets.only(bottom: 8),
                                        child: ListTile(
                                          title: Text(
                                            c.baslik,
                                            style: const TextStyle(fontWeight: FontWeight.w600),
                                          ),
                                          subtitle: Text(
                                            '${c.projeBaslik ?? ''} • ${displayStatusLabel(c.durum)}',
                                          ),
                                          trailing: _canRestoreCard(c)
                                              ? OutlinedButton(
                                                  onPressed: () async {
                                                    try {
                                                      await widget.api.restoreCard(c.id);
                                                      await _runSearch();
                                                    } on ApiException catch (e) {
                                                      if (mounted) setState(() => _error = e.message);
                                                    }
                                                  },
                                                  child: const Text('Geri al'),
                                                )
                                              : null,
                                          onTap: () => widget.onOpenCard(c),
                                        ),
                                      )),
                                ],
                              ],
                            ),
            ),
          ],
        ),
      ),
    );
  }
}
