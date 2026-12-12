import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/feature_access.dart';
import '../services/admin_service.dart';

/// Global rollout switch and per-user overrides; each save has an audit record.
class AdminAccessScreen extends StatefulWidget {
  final String? userId;
  final String? userLabel;
  const AdminAccessScreen({super.key, this.userId, this.userLabel});

  @override
  State<AdminAccessScreen> createState() => _AdminAccessScreenState();
}

class _AdminAccessScreenState extends State<AdminAccessScreen> {
  final _reason = TextEditingController();
  final _features = <ManagedFeature, bool>{};
  String _mode = 'legacy';
  int _revision = 0;
  bool _loading = true;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final service = context.read<AdminService>();
    if (!mounted) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      if (!await service.refreshAdminStatus(forceRefresh: true)) {
        throw StateError('需要管理員權限');
      }
      final config = await service.loadAccessConfig();
      if (config['schemaVersion'] != 1 ||
          !['legacy', 'enforced'].contains(config['mode'])) {
        throw StateError('不支援的授權設定，請由 Firebase Console 檢查');
      }
      final user = widget.userId == null
          ? null
          : await service.loadUserAccess(widget.userId!);
      if (!mounted || !service.isAdmin) return;
      final data = user ?? config;
      final map = data['features'];
      setState(() {
        _mode = config['mode'] as String? ?? 'legacy';
        _revision = data['revision'] as int? ?? 0;
        for (final feature in ManagedFeature.values) {
          _features[feature] = map is Map && map.containsKey(feature.name)
              ? map[feature.name] == true
              : widget.userId == null ||
                    (data['active'] == true && data['revoked'] != true);
        }
        _reason.clear();
      });
    } catch (_) {
      if (mounted) setState(() => _error = '無法讀取授權設定，請確認權限與網路後重試。');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _save({bool rollback = false}) async {
    if (_saving || _loading) return;
    if (_reason.text.trim().isEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('請先填寫修改原因')));
      return;
    }
    final mode = rollback ? 'legacy' : _mode;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(rollback ? '恢復原有功能' : '儲存功能授權'),
        content: Text(
          rollback || (widget.userId == null && mode == 'legacy')
              ? '已登入使用者將恢復原有玩家管理與統計功能，牌局和玩家資料均保留。'
              : widget.userId == null && mode == 'enforced'
              ? '未授權帳號將無法管理玩家與查看歷程統計。請先配置既有帳號的授權，並完成新舊版相容測試；離線裝置重連後才會更新。'
              : '設定會套用至連線中的裝置；未連線的裝置需重連後才會更新。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('確定'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final service = context.read<AdminService>();
    setState(() => _saving = true);
    try {
      if (widget.userId == null) {
        await service.saveAccessConfig(
          mode: mode,
          features: _features,
          reason: _reason.text,
          expectedRevision: _revision,
        );
      } else {
        await service.saveUserAccess(
          userId: widget.userId!,
          features: _features,
          reason: _reason.text,
          expectedRevision: _revision,
        );
      }
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('已儲存，修改紀錄已保留')));
      await _load();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              error is StateError ? error.message.toString() : '儲存失敗，請重新載入後重試。',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final admin = context.watch<AdminService>();
    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.userId == null
              ? '功能授權設定'
              : '${widget.userLabel ?? widget.userId}：功能授權',
        ),
      ),
      body: !admin.isAdmin
          ? const Center(child: Text('需要管理員權限'))
          : _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(24),
              children: [
                if (_error != null) ...[
                  Text(_error!),
                  TextButton(onPressed: _load, child: const Text('重新載入')),
                ] else ...[
                  if (widget.userId == null)
                    DropdownButtonFormField<String>(
                      initialValue: _mode,
                      decoration: const InputDecoration(labelText: '授權模式'),
                      items: const [
                        DropdownMenuItem(
                          value: 'legacy',
                          child: Text('相容模式：維持原有功能'),
                        ),
                        DropdownMenuItem(
                          value: 'enforced',
                          child: Text('授權模式：依帳號設定開關'),
                        ),
                      ],
                      onChanged: _saving
                          ? null
                          : (value) => setState(() => _mode = value!),
                    ),
                  const SizedBox(height: 16),
                  Text(
                    _mode == 'legacy'
                        ? '目前採相容模式，已登入使用者維持原有功能；個人開關會保留，啟用授權模式後才套用。'
                        : '授權模式啟用中；全域關閉會優先於個人設定，停用功能不刪除資料。',
                  ),
                  for (final feature in ManagedFeature.values)
                    SwitchListTile(
                      title: Text(feature.label),
                      subtitle: Text(
                        widget.userId == null ? '全域可用範圍' : '此帳號的功能授權',
                      ),
                      value: _features[feature] ?? false,
                      onChanged: _saving
                          ? null
                          : (value) =>
                                setState(() => _features[feature] = value),
                    ),
                  TextField(
                    controller: _reason,
                    enabled: !_saving,
                    maxLength: 200,
                    decoration: const InputDecoration(labelText: '修改原因（必填）'),
                  ),
                  const SizedBox(height: 12),
                  FilledButton(
                    onPressed: _saving ? null : () => _save(),
                    child: Text(_saving ? '儲存中…' : '儲存'),
                  ),
                  if (widget.userId == null)
                    OutlinedButton.icon(
                      onPressed: _saving ? null : () => _save(rollback: true),
                      icon: const Icon(Icons.restore),
                      label: const Text('恢復原有功能（相容模式）'),
                    ),
                  TextButton(
                    onPressed: _saving ? null : _load,
                    child: const Text('重新載入'),
                  ),
                ],
              ],
            ),
    );
  }
}
