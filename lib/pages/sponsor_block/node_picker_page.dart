import 'package:PiliPlus/common/widgets/scaffold/simple_scaffold.dart';
import 'package:PiliPlus/http/sponsor_block.dart';
import 'package:PiliPlus/utils/accounts/account_manager/account_mgr.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:material_ui/material_ui.dart';

class SponsorBlockNodePickerPage extends StatefulWidget {
  const SponsorBlockNodePickerPage({super.key, required this.listUrl});

  final String listUrl;

  @override
  State<SponsorBlockNodePickerPage> createState() =>
      _SponsorBlockNodePickerPageState();
}

class _SponsorBlockNodePickerPageState
    extends State<SponsorBlockNodePickerPage> {
  List<_NodeEntry> _nodes = [];
  bool _loading = true;
  String? _error;
  String _selected = Pref.blockServer;

  @override
  void initState() {
    super.initState();
    _loadNodes();
  }

  Future<void> _loadNodes() async {
    setState(() {
      _loading = true;
      _error = null;
      _nodes = [];
    });
    try {
      final rawNodes = await SponsorBlock.fetchServers(widget.listUrl);
      if (!mounted) return;
      final nodes = rawNodes.map(_NodeEntry.new).toList();
      setState(() {
        _nodes = nodes;
        _loading = false;
      });
      await Future.wait(nodes.map((node) async {
        final elapsed = await SponsorBlock.probeServer(node.url);
        if (!mounted) return;
        setState(() {
          node.elapsedMs = elapsed;
          node.complete = true;
        });
      }));
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString().replaceFirst('Exception: ', '');
        _loading = false;
      });
    }
  }

  Future<void> _select(String url) async {
    final normalized = url.replaceFirst(RegExp(r'/+$'), '');
    await GStorage.setting.put(SettingBoxKey.blockServer, normalized);
    AccountManager.blockServer = normalized;
    if (!mounted) return;
    SmartDialog.showToast('已切换服务器节点');
    Navigator.of(context).pop(normalized);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fastest = _nodes
        .where((node) => node.elapsedMs != null)
        .fold<_NodeEntry?>(null, (best, node) =>
            best == null || node.elapsedMs! < best.elapsedMs! ? node : best);

    return SimpleScaffold(
      appBar: AppBar(
        title: const Text('选择服务器'),
        actions: [
          IconButton(
            tooltip: '重新测速',
            onPressed: _loading ? null : _loadNodes,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: _loading && _nodes.isEmpty
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('读取节点清单失败\n$_error', textAlign: TextAlign.center),
                    const SizedBox(height: 16),
                    FilledButton.icon(
                      onPressed: _loadNodes,
                      icon: const Icon(Icons.refresh),
                      label: const Text('重试'),
                    ),
                  ],
                ),
              ),
            )
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
              children: [
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('空降助手节点测速',
                            style: theme.textTheme.titleMedium),
                        const SizedBox(height: 6),
                        Text(
                          _nodes.isEmpty
                              ? '没有可用节点'
                              : '已测试 ${_nodes.where((e) => e.complete).length}/${_nodes.length} 个节点 · 超时 4 秒',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.outline,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                if (fastest != null)
                  Card(
                    color: theme.colorScheme.primaryContainer,
                    child: ListTile(
                      title: const Text('当前网络最快可用节点'),
                      subtitle: Text(fastest.url),
                      trailing: Text('${fastest.elapsedMs} ms'),
                      onTap: () => _select(fastest.url),
                    ),
                  ),
                const SizedBox(height: 8),
                for (final node in _nodes)
                  _nodeCard(context, node, fastest == node),
                if (_nodes.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(24),
                    child: Center(child: Text('节点清单中没有服务器节点')),
                  ),
                if (_nodes.isNotEmpty && _nodes.every((e) => e.complete))
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Text(
                      '提示：仅检测 /api/ready 的连通性，节点实际功能可能因网络或节点模式而不同。',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.outline,
                      ),
                    ),
                  ),
              ],
            ),
    );
  }

  Widget _nodeCard(BuildContext context, _NodeEntry node, bool fastest) {
    final theme = Theme.of(context);
    final selected = node.url == _selected;
    final stateColor = !node.complete
        ? theme.colorScheme.tertiary
        : node.elapsedMs == null
        ? theme.colorScheme.error
        : theme.colorScheme.primary;
    return Card(
      shape: RoundedRectangleBorder(
        side: BorderSide(
          color: fastest
              ? theme.colorScheme.primary
              : selected
              ? theme.colorScheme.secondary
              : theme.colorScheme.outlineVariant,
          width: fastest || selected ? 1.5 : 0.7,
        ),
        borderRadius: BorderRadius.circular(12),
      ),
      child: ListTile(
        onTap: () => _select(node.url),
        title: Text(node.url, style: const TextStyle(fontSize: 14)),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 7),
          child: Wrap(
            spacing: 6,
            runSpacing: 5,
            children: [
              if (node.region.isNotEmpty) _badge(context, node.region),
              if (node.role.isNotEmpty)
                _badge(context, node.role, highlighted: node.role == 'primary'),
              if (node.mode.isNotEmpty)
                _badge(context, node.mode, warning: node.mode != 'read-write'),
              if (node.ipStack.isNotEmpty)
                _badge(context, node.ipStack, ipv6: node.ipStack == 'IPv6'),
            ],
          ),
        ),
        trailing: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(
              !node.complete
                  ? '测速中'
                  : node.elapsedMs == null
                  ? '不可用'
                  : '可用',
              style: TextStyle(color: stateColor, fontWeight: FontWeight.w600),
            ),
            Text(
              !node.complete
                  ? '—'
                  : node.elapsedMs == null
                  ? '超时 / 错误'
                  : '${node.elapsedMs} ms',
              style: theme.textTheme.bodySmall?.copyWith(color: stateColor),
            ),
            if (selected) Text('当前', style: theme.textTheme.labelSmall),
          ],
        ),
      ),
    );
  }

  Widget _badge(
    BuildContext context,
    String text, {
    bool highlighted = false,
    bool warning = false,
    bool ipv6 = false,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final color = warning
        ? scheme.tertiary
        : ipv6
        ? scheme.secondary
        : highlighted
        ? scheme.primary
        : scheme.outline;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.09),
        border: Border.all(color: color.withValues(alpha: 0.35)),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        child: Text(text, style: TextStyle(fontSize: 11, color: color)),
      ),
    );
  }
}

class _NodeEntry {
  _NodeEntry(Map<String, dynamic> json)
    : url = (json['url'] as String).replaceFirst(RegExp(r'/+$'), ''),
      region = json['region']?.toString() ?? '',
      role = json['role']?.toString() ?? '',
      mode = json['mode']?.toString() ?? '',
      ipStack = json['ipStack']?.toString() ?? '';

  final String url;
  final String region;
  final String role;
  final String mode;
  final String ipStack;
  int? elapsedMs;
  bool complete = false;
}
