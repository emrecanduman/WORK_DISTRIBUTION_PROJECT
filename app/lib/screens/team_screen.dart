import 'package:flutter/material.dart';

import 'package:gorev_akis/core/api_client.dart';
import 'package:gorev_akis/core/theme.dart';
import 'package:gorev_akis/models/models.dart';
import 'package:gorev_akis/widgets/common_widgets.dart';

class TeamScreen extends StatefulWidget {
  const TeamScreen({
    super.key,
    required this.api,
    required this.currentUser,
  });

  final ApiClient api;
  final AppUser currentUser;

  @override
  State<TeamScreen> createState() => _TeamScreenState();
}

class _TeamScreenState extends State<TeamScreen> {
  final _inviteEmailCtrl = TextEditingController();
  List<AppUser> _users = [];
  List<InviteItem> _invites = [];
  bool _loading = false;
  String? _feedback;
  bool _isError = false;
  String? _reactivateUserId;

  @override
  void initState() {
    super.initState();
    if (widget.currentUser.isAdmin) {
      _loadAdminData();
    }
  }

  @override
  void dispose() {
    _inviteEmailCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadAdminData() async {
    setState(() {
      _loading = true;
      _feedback = null;
      _reactivateUserId = null;
    });
    try {
      final res = await Future.wait([
        widget.api.listTeamUsers(),
        widget.api.listInvites(),
      ]);
      if (!mounted) return;
      setState(() {
        _users = res[0] as List<AppUser>;
        _invites = res[1] as List<InviteItem>;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _feedback = e.message;
        _isError = true;
      });
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _openEditUserDialog(AppUser target) async {
    final mailCtrl = TextEditingController(text: target.eposta);
    String selectedRole = target.rol;
    String? err;

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: Text('${target.adSoyad} — Düzenle'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: mailCtrl,
                  keyboardType: TextInputType.emailAddress,
                  decoration: const InputDecoration(labelText: 'Kurumsal e-posta'),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: selectedRole,
                  decoration: const InputDecoration(labelText: 'Kurum rolü'),
                  items: const [
                    DropdownMenuItem(value: 'Yonetici', child: Text('Yönetici')),
                    DropdownMenuItem(value: 'Standart', child: Text('Standart')),
                  ],
                  onChanged: (v) {
                    if (v != null) setDlg(() => selectedRole = v);
                  },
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
                final email = mailCtrl.text.trim();
                if (email.isEmpty || !email.contains('@')) {
                  setDlg(() => err = 'Geçerli bir e-posta adresi girin.');
                  return;
                }
                try {
                  await widget.api.updateTeamUser(target.id, eposta: email, rol: selectedRole);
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
    if (saved == true) await _loadAdminData();
  }

  Future<void> _sendInvite() async {
    final mail = _inviteEmailCtrl.text.trim();
    if (mail.isEmpty) return;
    setState(() {
      _feedback = null;
      _reactivateUserId = null;
    });
    try {
      final res = await widget.api.createInvite(mail);
      _inviteEmailCtrl.clear();
      await _loadAdminData();
      if (mounted) {
        setState(() {
          _feedback = (res['message'] ?? 'Davet gönderildi.') as String;
          _isError = res['durum'] == 'Gonderilemedi';
        });
      }
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _feedback = e.message;
        _isError = true;
        if (e.code == 'USER_INACTIVE_REACTIVATE') {
          _reactivateUserId = e.extra['user_id'] as String?;
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.currentUser.isAdmin) {
      return Scaffold(
        appBar: AppBar(title: const Text('Ekip')),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: const [
            InfoBanner(
              message:
                  'Ekibe yeni kişi davet etme ve rol yönetimi yalnızca kurum Yöneticisi tarafından yapılır.',
              icon: Icons.shield_outlined,
            ),
            SizedBox(height: 16),
            Card(
              child: Padding(
                padding: EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Kim neyi değiştirebilir?',
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                    ),
                    SizedBox(height: 10),
                    Text('• Yönetici kişi ekler, projeye atar, rol ve e-posta düzenler.'),
                    SizedBox(height: 6),
                    Text('• Proje üyeleri atandıkları projede iş ekler, taşır, yorum ve alt görev yazar.'),
                    SizedBox(height: 6),
                    Text('• Projeye atanmayan kişi o projeyi yalnızca izler (Proje Notlarını göremez).'),
                    SizedBox(height: 6),
                    Text('• Projeyi arşivleme ve sütun sırasını değiştirme yalnızca Yöneticiye aittir.'),
                  ],
                ),
              ),
            ),
          ],
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Ekip (Yönetici görünümü)')),
      body: RefreshIndicator(
        onRefresh: _loadAdminData,
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: GorevColors.forestDark,
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Ekibe birini çağır',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Davet edilen kişi 7 gün geçerli e-posta bağlantısıyla katılır.',
                          style: TextStyle(color: Colors.white.withValues(alpha: 0.85), fontSize: 13),
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: _inviteEmailCtrl,
                                keyboardType: TextInputType.emailAddress,
                                decoration: const InputDecoration(
                                  hintText: 'yeni@ahsatech.local',
                                  fillColor: Colors.white,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            ElevatedButton(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: GorevColors.limeAccent,
                                foregroundColor: GorevColors.forestDark,
                              ),
                              onPressed: _sendInvite,
                              child: const Text('Davet et'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  if (_feedback != null) ...[
                    const SizedBox(height: 12),
                    InfoBanner(message: _feedback!, isError: _isError),
                    if (_reactivateUserId != null) ...[
                      const SizedBox(height: 8),
                      ElevatedButton(
                        onPressed: () async {
                          try {
                            await widget.api.reactivateUser(_reactivateUserId!);
                            await _loadAdminData();
                          } on ApiException catch (e) {
                            if (mounted) {
                              setState(() {
                                _feedback = e.message;
                                _isError = true;
                              });
                            }
                          }
                        },
                        child: const Text('Hesabı yeniden aç'),
                      ),
                    ],
                  ],
                  const SizedBox(height: 20),
                  Text('Kişiler (${_users.length})', style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 8),
                  ..._users.map((u) => Card(
                        margin: const EdgeInsets.only(bottom: 8),
                        child: ListTile(
                          leading: UserAvatar(name: u.adSoyad),
                          title: Text(u.adSoyad, style: const TextStyle(fontWeight: FontWeight.w700)),
                          subtitle: Text('${u.eposta} • ${u.rol} • ${u.aktifMi ? "Aktif" : "Pasif"}'),
                          trailing: Wrap(
                            spacing: 6,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              IconButton(
                                tooltip: 'E-posta ve rolü düzenle',
                                icon: const Icon(Icons.edit_outlined),
                                onPressed: () => _openEditUserDialog(u),
                              ),
                              if (u.id == widget.currentUser.id)
                                const Chip(label: Text('Sen'))
                              else if (u.aktifMi)
                                OutlinedButton(
                                  onPressed: () async {
                                    try {
                                      await widget.api.deactivateUser(u.id);
                                      await _loadAdminData();
                                    } on ApiException catch (e) {
                                      if (mounted) {
                                        setState(() {
                                          _feedback = e.message;
                                          _isError = true;
                                        });
                                      }
                                    }
                                  },
                                  child: const Text('Pasife al'),
                                )
                              else
                                ElevatedButton(
                                  onPressed: () async {
                                    try {
                                      await widget.api.reactivateUser(u.id);
                                      await _loadAdminData();
                                    } on ApiException catch (e) {
                                      if (mounted) {
                                        setState(() {
                                          _feedback = e.message;
                                          _isError = true;
                                        });
                                      }
                                    }
                                  },
                                  child: const Text('Hesabı yeniden aç'),
                                ),
                            ],
                          ),
                        ),
                      )),
                  const SizedBox(height: 20),
                  Text('Davetler (${_invites.length})',
                      style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 8),
                  ..._invites.map((inv) => Card(
                        margin: const EdgeInsets.only(bottom: 8),
                        child: ListTile(
                          title: Text(inv.eposta),
                          subtitle: Text(
                            'Durum: ${inv.durum} • Son: ${formatDateShort(inv.sonGecerlilik)}',
                          ),
                          trailing: (inv.durum == 'Bekliyor' || inv.durum == 'Gonderilemedi')
                              ? OutlinedButton(
                                  onPressed: () async {
                                    try {
                                      final res = await widget.api.resendInvite(inv.id);
                                      await _loadAdminData();
                                      if (mounted) {
                                        setState(() {
                                          _feedback = (res['message'] ?? 'Davet tekrar gönderildi.') as String;
                                          _isError = res['durum'] == 'Gonderilemedi';
                                        });
                                      }
                                    } on ApiException catch (e) {
                                      if (mounted) {
                                        setState(() {
                                          _feedback = e.message;
                                          _isError = true;
                                        });
                                      }
                                    }
                                  },
                                  child: const Text('Tekrar Gönder'),
                                )
                              : null,
                        ),
                      )),
                ],
              ),
      ),
    );
  }
}
