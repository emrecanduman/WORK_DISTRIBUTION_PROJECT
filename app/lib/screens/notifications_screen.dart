import 'package:flutter/material.dart';

import 'package:gorev_akis/core/api_client.dart';
import 'package:gorev_akis/core/theme.dart';
import 'package:gorev_akis/models/models.dart';
import 'package:gorev_akis/widgets/common_widgets.dart';

class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({
    super.key,
    required this.api,
    required this.onUnreadChanged,
  });

  final ApiClient api;
  final ValueChanged<int> onUnreadChanged;

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  List<NotificationItem> _items = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await widget.api.listNotifications();
      if (!mounted) return;
      setState(() => _items = res.items);
      widget.onUnreadChanged(res.unread);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final unread = _items.where((i) => !i.okunduMu).length;
    return Scaffold(
      appBar: AppBar(
        title: Text('Bildirimler ($unread yeni)'),
        actions: [
          if (unread > 0)
            TextButton(
              onPressed: () async {
                try {
                  await widget.api.markAllNotificationsRead();
                  await _load();
                } on ApiException catch (e) {
                  if (mounted) setState(() => _error = e.message);
                }
              },
              child: const Text('Hepsini okudum'),
            ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : _error != null
                ? ListView(
                    padding: const EdgeInsets.all(16),
                    children: [InfoBanner(message: _error!, isError: true)],
                  )
                : _items.isEmpty
                    ? ListView(
                        padding: const EdgeInsets.all(24),
                        children: const [
                          SizedBox(height: 40),
                          Center(
                            child: Text(
                              'Henüz bildiriminiz yok.',
                              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                            ),
                          ),
                        ],
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.all(16),
                        itemCount: _items.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 8),
                        itemBuilder: (_, idx) {
                          final n = _items[idx];
                          return Card(
                            color: n.okunduMu ? GorevColors.surface : GorevColors.limeSoft,
                            child: ListTile(
                              leading: Icon(
                                n.tur == 'teslim'
                                    ? Icons.alarm_outlined
                                    : Icons.assignment_ind_outlined,
                                color: GorevColors.forestDark,
                              ),
                              title: Text(
                                n.mesaj,
                                style: TextStyle(
                                  fontWeight: n.okunduMu ? FontWeight.w500 : FontWeight.w700,
                                ),
                              ),
                              subtitle: Text(formatDateShort(n.olusturmaTarihi)),
                              trailing: n.okunduMu
                                  ? null
                                  : TextButton(
                                      onPressed: () async {
                                        try {
                                          await widget.api.markNotificationRead(n.id);
                                          await _load();
                                        } on ApiException catch (e) {
                                          if (mounted) setState(() => _error = e.message);
                                        }
                                      },
                                      child: const Text('Okundu'),
                                    ),
                            ),
                          );
                        },
                      ),
      ),
    );
  }
}
