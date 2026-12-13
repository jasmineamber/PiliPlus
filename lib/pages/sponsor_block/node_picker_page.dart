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
  bool _loadingCatalog = true;
  bool _testing = false;
  String? _error;
  String _selected = Pref.blockServer;

  @override
  void initState() {
    super.initState();
    _loadNodes();
  }

  Future<void> _loadNodes() async {
    setState(() {
      _loadingCatalog = true;
      _error = null;
      _nodes = [];
    });
    try {
      final rawNodes = await SponsorBlock.fetchServers(widget.listUrl);
      if (!mounted) return;
      final nodes = rawNodes.map(_NodeEntry.new).toList();
      setState(() {
        _nodes = nodes;
        _loadingCatalog = false;
      });
      await _testNodes();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString().replaceFirst('Exception: ', '');
        _loadingCatalog = false;
      });
    }
  }

  Future<void> _testNodes() async {
    if (_nodes.isEmpty ||
        _testing ||
        _nodes.any((node) => node.testing)) {
      return;
    }
    setState(() {
      _testing = true;
      for (final node in _nodes) {
        node
          ..result = null
          ..complete = false;
      }
    });
    await Future.wait(
      _nodes.map((node) => _testNode(node, fromBulkTest: true)),
    );
    if (mounted) setState(() => _testing = false);
  }

  Future<void> _testNode(
    _NodeEntry node, {
    bool fromBulkTest = false,
  }) async {
    if (node.testing || (_testing && !fromBulkTest)) return;
    setState(() {
      node
        ..testing = true
        ..complete = false;
    });
    final result = await SponsorBlock.probeServer(
      node.url,
      timeout: Duration(seconds: Pref.blockServerProbeTimeout),
    );
    if (!mounted) return;
    setState(() {
      node
        ..result = result
        ..testing = false
        ..complete = true;
    });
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

    return SimpleScaffold(
      appBar: AppBar(
        title: const Text('选择服务器'),
        actions: [
          IconButton(
            tooltip: '重新测速',
            onPressed: _loadingCatalog ||
                    _testing ||
                    _nodes.any((node) => node.testing)
                ? null
                : _testNodes,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: _loadingCatalog && _nodes.isEmpty
          ? const Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircularProgressIndicator(),
                  SizedBox(height: 16),
                  Text('正在读取节点清单'),
                ],
              ),
            )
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
                        Text(
                          '空降助手节点测速',
                          style: theme.textTheme.titleMedium,
                        ),
                        const SizedBox(height: 6),
                        Text(
                          _nodes.isEmpty
                              ? '没有可用节点'
                              : _testing
                              ? '正在并发测试两个接口 · 超时 ${Pref.blockServerProbeTimeout} 秒'
                              : '已测试 ${_nodes.where((e) => e.complete).length}/${_nodes.length} 个节点 · 超时 ${Pref.blockServerProbeTimeout} 秒',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.outline,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                for (final node in _nodes)
                  _nodeCard(context, node),
                if (_nodes.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(24),
                    child: Center(child: Text('节点清单中没有服务器节点')),
                  ),
                if (_nodes.isNotEmpty && _nodes.every((e) => e.complete))
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Text(
                      '测速会检查 /api/ready 和 /api/skipSegments/0000；显示的延迟以片段接口为准。',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.outline,
                      ),
                    ),
                  ),
              ],
            ),
    );
  }

  Widget _nodeCard(BuildContext context, _NodeEntry node) {
    final theme = Theme.of(context);
    final selected = node.url == _selected;
    final result = node.result;
    final stateColor = !node.complete
        ? theme.colorScheme.tertiary
        : result?.isAvailable != true
        ? theme.colorScheme.error
        : theme.colorScheme.primary;
    return Card(
      shape: RoundedRectangleBorder(
        side: BorderSide(
          color: selected
              ? theme.colorScheme.secondary
              : theme.colorScheme.outlineVariant,
          width: selected ? 1.5 : 0.7,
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
              if (node.role.isNotEmpty)
                _badge(
                  context,
                  switch (node.role) {
                    'primary' => '主站',
                    'mirror' => '镜像',
                    _ => node.role,
                  },
                  highlighted: node.role == 'primary',
                ),
              if (node.ipStack.isNotEmpty)
                _badge(
                  context,
                  switch (node.ipStack) {
                    'IPv4' => '仅 IPv4',
                    'IPv6' => '仅 IPv6',
                    'All' => '双栈 IPv4 + IPv6',
                    _ => node.ipStack,
                  },
                  ipv6: node.ipStack == 'IPv6',
                ),
              if (node.region.isNotEmpty) _badge(context, node.region),
              if (node.mode.isNotEmpty)
                _badge(
                  context,
                  switch (node.mode) {
                    'read-write' => '可读写',
                    'upstream-first' => '上游优先',
                    'read-only' => '仅读',
                    _ => node.mode,
                  },
                  warning: node.mode == 'read-only',
                ),
              if (node.provider.isNotEmpty) _badge(context, node.provider),
            ],
          ),
        ),
        trailing: InkWell(
          onTap: node.testing ? null : () => _testNode(node),
          borderRadius: BorderRadius.circular(8),
          child: Padding(
            padding: const EdgeInsets.all(6),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  node.testing
                      ? '测速中'
                      : !node.complete
                      ? '未测速'
                      : result?.isAvailable == true
                      ? '可用'
                      : result?.segmentsError != null
                      ? result!.segmentsError!
                      : '健康检查${result?.readyError ?? '异常'}',
                  style: TextStyle(
                    color: stateColor,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  node.testing
                      ? '—'
                      : result?.segmentsLatencyMs != null
                      ? '${result!.segmentsLatencyMs} ms · 片段接口'
                      : '片段接口：${result?.segmentsError ?? '不可用'}',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: stateColor,
                  ),
                ),
                if (!node.testing && result?.readyError != null)
                  Text(
                    '健康检查：${result!.readyError}',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.error,
                    ),
                  ),
              ],
            ),
          ),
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
      ipStack = json['ipStack']?.toString() ?? '',
      provider = json['provider'] is Map
          ? (json['provider'] as Map)['name']?.toString() ?? ''
          : '';

  final String url;
  final String region;
  final String role;
  final String mode;
  final String ipStack;
  final String provider;
  SponsorBlockProbeResult? result;
  bool complete = false;
  bool testing = false;
}
