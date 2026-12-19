import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../services/app_log.dart';
import '../../services/tools_api.dart';
import '../../theme/flush_theme.dart';
import '../../widgets/flush_primitives.dart';
import '../../widgets/server_file_picker.dart';
import '../../widgets/tool_controls.dart';

class DiagnosticsScreen extends StatefulWidget {
  const DiagnosticsScreen({super.key, required this.api});

  final BaoLiveToolsApi api;

  @override
  State<DiagnosticsScreen> createState() => _DiagnosticsScreenState();
}

class _DiagnosticsScreenState extends State<DiagnosticsScreen> {
  final _danmaPath = TextEditingController();
  final _mediaPath = TextEditingController();
  final _search = TextEditingController();
  bool _loadingStats = true;
  bool _loadingDanma = false;
  bool _loadingMeta = false;
  bool _loadingLog = false;
  bool _exportingLog = false;
  String? _statsError;
  String? _danmaError;
  String? _metaError;
  String? _logError;
  Map<String, dynamic> _stats = const {};
  List<Map<String, dynamic>> _danmas = const [];
  Map<String, dynamic> _metadata = const {};
  String _log = '';

  /// 服务端日志一次性可能有上万行，整段塞进一个 Text 会让布局卡死几秒；
  /// 这里只留末尾若干行，用 ListView 逐行懒加载。
  static const int _logTailLines = 1500;
  List<String> _logLines = const [];
  int _logTotalLines = 0;
  DateTime? _serverStartAt;
  bool _exportingClientLog = false;
  bool _clearingClientLog = false;

  /// 客户端日志 400ms 合并重建，避免轮询期间每写一条就 setState 一次。
  Timer? _clientLogTimer;

  @override
  void initState() {
    super.initState();
    _loadStats();
    AppLog.instance.revision.addListener(_onClientLogRevision);
  }

  @override
  void dispose() {
    AppLog.instance.revision.removeListener(_onClientLogRevision);
    _clientLogTimer?.cancel();
    _danmaPath.dispose();
    _mediaPath.dispose();
    _search.dispose();
    super.dispose();
  }

  void _onClientLogRevision() {
    if (_clientLogTimer != null) return;
    _clientLogTimer = Timer(const Duration(milliseconds: 400), () {
      _clientLogTimer = null;
      if (mounted) setState(() {});
    });
  }

  Future<void> _loadStats() async {
    setState(() {
      _loadingStats = true;
      _statsError = null;
    });
    try {
      final data = await widget.api.getStatistics();
      if (mounted) setState(() => _stats = data);
    } catch (e) {
      if (mounted) setState(() => _statsError = toolErrorMessage(e));
    } finally {
      if (mounted) setState(() => _loadingStats = false);
    }
    unawaited(_loadServerStartTime());
  }

  /// 服务端进程启动时间，用来回答「改完配置要不要重启」。
  Future<void> _loadServerStartTime() async {
    try {
      final at = await widget.api.client.getServerStartTime();
      if (mounted) setState(() => _serverStartAt = at);
    } catch (_) {
      if (mounted) setState(() => _serverStartAt = null);
    }
  }

  Future<void> _pickDanma() async {
    final path = await pickServerFile(
      context,
      widget.api,
      title: '选择 XML 弹幕',
      extensions: const ['xml'],
      initialPath: _danmaPath.text,
    );
    if (path == null) return;
    _danmaPath.text = path;
    await _loadDanma();
  }

  Future<void> _loadDanma() async {
    if (_danmaPath.text.trim().isEmpty) return;
    setState(() {
      _loadingDanma = true;
      _danmaError = null;
    });
    try {
      final data = await widget.api.parseDanmaPreview(_danmaPath.text.trim());
      if (mounted) setState(() => _danmas = data);
    } catch (e) {
      if (mounted) setState(() => _danmaError = toolErrorMessage(e));
    } finally {
      if (mounted) setState(() => _loadingDanma = false);
    }
  }

  Future<void> _pickMedia() async {
    final path = await pickServerFile(
      context,
      widget.api,
      title: '选择视频或 XML 弹幕',
      extensions: const ['mp4', 'flv', 'mkv', 'mov', 'ts', 'xml'],
      initialPath: _mediaPath.text,
    );
    if (path == null) return;
    _mediaPath.text = path;
    await _loadMetadata();
  }

  Future<void> _loadMetadata() async {
    if (_mediaPath.text.trim().isEmpty) return;
    final isXml = _mediaPath.text.toLowerCase().endsWith('.xml');
    setState(() {
      _loadingMeta = true;
      _metaError = null;
    });
    try {
      final data = await widget.api.parseMediaMetadata(
        videoPath: isXml ? null : _mediaPath.text.trim(),
        danmaPath: isXml ? _mediaPath.text.trim() : null,
      );
      if (mounted) setState(() => _metadata = data);
    } catch (e) {
      if (mounted) setState(() => _metaError = toolErrorMessage(e));
    } finally {
      if (mounted) setState(() => _loadingMeta = false);
    }
  }

  Future<void> _loadLog() async {
    setState(() {
      _loadingLog = true;
      _logError = null;
    });
    try {
      final data = await widget.api.getServerLog();
      final text = data.replaceAll('\r\n', '\n');
      final all = text.split('\n');
      final start = all.length > _logTailLines ? all.length - _logTailLines : 0;
      if (!mounted) return;
      setState(() {
        _log = text;
        _logTotalLines = all.length;
        _logLines = start == 0 ? all : all.sublist(start);
      });
    } catch (e) {
      if (mounted) setState(() => _logError = toolErrorMessage(e));
    } finally {
      if (mounted) setState(() => _loadingLog = false);
    }
  }

  Future<void> _copyServerLog() async {
    await Clipboard.setData(ClipboardData(text: _log));
    if (mounted) {
      showFlushToast(context, '服务端日志已复制');
    }
  }

  Future<void> _exportLog() async {
    setState(() => _exportingLog = true);
    try {
      final directory = await getApplicationDocumentsDirectory();
      final file = File(
        '${directory.path}/baolive_logs_${DateTime.now().millisecondsSinceEpoch}.zip',
      );
      await widget.api.exportServerLog(file);
      if (!mounted) return;
      await Share.shareXFiles([XFile(file.path)], text: 'biliLive-tools 服务端日志');
    } catch (e) {
      if (mounted) showToolResult(context, toolErrorMessage(e), error: true);
    } finally {
      if (mounted) setState(() => _exportingLog = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 5,
      child: ToolPageScaffold(
        title: '数据看板与诊断',
        subtitle: '看板 · 弹幕预览 · 元数据 · 服务端日志 · 客户端日志',
        scrollable: false,
        body: Column(
          children: [
            const TabBar(
              isScrollable: true,
              tabAlignment: TabAlignment.start,
              tabs: [
                Tab(text: '数据看板'),
                Tab(text: '弹幕预览'),
                Tab(text: '媒体信息'),
                Tab(text: '服务端日志'),
                Tab(text: '客户端日志'),
              ],
            ),
            Expanded(
              child: TabBarView(
                children: [
                  _statsView(),
                  _danmaView(),
                  _metadataView(),
                  _logView(),
                  _clientLogView(),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _statsView() {
    if (_loadingStats) return const Center(child: CircularProgressIndicator());
    if (_statsError != null) {
      return ListView(
        padding: const EdgeInsets.all(20),
        children: [
          ToolMessage(message: _statsError!, error: true, onRetry: _loadStats),
        ],
      );
    }
    if (_stats.isEmpty) return const ToolEmpty(message: '服务端暂无统计数据');
    final entries = _stats.entries.toList();
    return RefreshIndicator(
      onRefresh: _loadStats,
      child: ListView.separated(
        padding: const EdgeInsets.all(20),
        itemCount: entries.length,
        separatorBuilder: (_, _) => const Divider(height: 1),
        itemBuilder: (context, index) {
          final entry = entries[index];
          final value = entry.value;
          final display = value is Map || value is List
              ? const JsonEncoder.withIndent('  ').convert(value)
              : value.toString();
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  entry.key,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 5),
                SelectableText(
                  display,
                  style: const TextStyle(fontSize: 12, height: 1.5),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _danmaView() {
    final t = BaoTokens.of(context);
    final query = _search.text.trim().toLowerCase();
    final items = _danmas
        .where(
          (e) =>
              query.isEmpty ||
              (e['text'] ?? '').toString().toLowerCase().contains(query),
        )
        .toList();
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
          child: ToolPathField(
            label: 'XML 弹幕文件',
            controller: _danmaPath,
            onBrowse: _pickDanma,
          ),
        ),
        if (_danmas.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
            child: TextField(
              controller: _search,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: '搜索弹幕内容',
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
          ),
        Expanded(
          child: _loadingDanma
              ? const Center(child: CircularProgressIndicator())
              : _danmaError != null
              ? ListView(
                  padding: const EdgeInsets.all(20),
                  children: [
                    ToolMessage(
                      message: _danmaError!,
                      error: true,
                      onRetry: _loadDanma,
                    ),
                  ],
                )
              : _danmas.isEmpty
              ? const ToolEmpty(message: '选择 XML 后在这里查看真实弹幕内容')
              : items.isEmpty
              ? const ToolEmpty(message: '没有匹配的弹幕')
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
                  itemCount: items.length,
                  separatorBuilder: (_, _) => const Divider(height: 1),
                  itemBuilder: (context, index) {
                    final item = items[index];
                    final time = (item['time'] as num?)?.toDouble() ?? 0;
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SizedBox(
                            width: 54,
                            child: Text(
                              _shortTime(time),
                              style: TextStyle(fontSize: 11, color: t.ink3),
                            ),
                          ),
                          Expanded(
                            child: SelectableText(
                              (item['text'] ?? '').toString(),
                              style: TextStyle(
                                fontSize: 14,
                                color: _danmaColor(item['color'], t.ink1),
                              ),
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _metadataView() {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ToolPathField(
            label: '视频或 XML 弹幕',
            controller: _mediaPath,
            onBrowse: _pickMedia,
          ),
          if (_loadingMeta) const LinearProgressIndicator(),
          if (_metaError != null)
            ToolMessage(
              message: _metaError!,
              error: true,
              onRetry: _loadMetadata,
            ),
          if (_metadata.isEmpty && !_loadingMeta && _metaError == null)
            const ToolEmpty(message: '选择文件后读取视频参数或弹幕元数据')
          else if (_metadata.isNotEmpty)
            SelectableText(
              const JsonEncoder.withIndent('  ').convert(_metadata),
              style: const TextStyle(fontSize: 12, height: 1.5),
            ),
        ],
      ),
    );
  }

  Widget _logView() {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
          child: Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _loadingLog ? null : _loadLog,
                  icon: const Icon(Icons.refresh),
                  label: Text(_log.isEmpty ? '读取日志' : '刷新日志'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton.icon(
                  onPressed: _exportingLog ? null : _exportLog,
                  icon: const Icon(Icons.ios_share),
                  label: Text(_exportingLog ? '导出中' : '导出并分享'),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: _loadingLog
              ? const Center(child: CircularProgressIndicator())
              : _logError != null
              ? ListView(
                  padding: const EdgeInsets.all(20),
                  children: [
                    ToolMessage(
                      message: _logError!,
                      error: true,
                      onRetry: _loadLog,
                    ),
                  ],
                )
              : _log.isEmpty
              ? const ToolEmpty(message: '点击“读取日志”加载服务端运行日志')
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 0, 12, 6),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              _logTotalLines > _logLines.length
                                  ? '显示末尾 ${_logLines.length} 行 · 共 $_logTotalLines 行'
                                  : '共 $_logTotalLines 行',
                              style: TextStyle(
                                fontSize: 12,
                                color: BaoTokens.of(context).ink3,
                              ),
                            ),
                          ),
                          TextButton.icon(
                            onPressed: _copyServerLog,
                            icon: const Icon(Icons.copy_all, size: 16),
                            label: const Text('复制全部'),
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: SelectionArea(
                        child: ListView.builder(
                          padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
                          itemCount: _logLines.length,
                          itemBuilder: (context, index) => Text(
                            _logLines[index],
                            style: const TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 12,
                              height: 1.5,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
        ),
      ],
    );
  }

  /// 客户端自身的请求与错误流水（此前完全没有，只能从电脑端日志反推）。
  ///
  /// 日志每条都会 bump `revision`，这里按 400ms 合并重建：轮询期间一次刷新
  /// 可能写十几条，逐条重建会让这个 tab 一直闪。
  Widget _clientLogView() {
    final t = BaoTokens.of(context);
    final entries = AppLog.instance.tail(500).reversed.toList();
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
          child: Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: entries.isEmpty ? null : _copyClientLog,
                  icon: const Icon(Icons.copy_all),
                  label: const Text('复制全部'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton.icon(
                  onPressed: _exportingClientLog ? null : _exportClientLog,
                  icon: const Icon(Icons.ios_share),
                  label: Text(_exportingClientLog ? '导出中' : '导出并分享'),
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 12, 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.dns_outlined, size: 14, color: t.ink3),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      _serverStartLabel(),
                      style: TextStyle(fontSize: 12, color: t.ink3),
                    ),
                  ),
                ],
              ),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '本地保留最近 ${AppLog.retentionDays} 天 · 当前 ${entries.length} 条',
                      style: TextStyle(fontSize: 12, color: t.ink3),
                    ),
                  ),
                  TextButton(
                    onPressed: _openLogHistory,
                    style: TextButton.styleFrom(
                      minimumSize: const Size(0, 30),
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    child: const Text('历史文件', style: TextStyle(fontSize: 12)),
                  ),
                  TextButton(
                    onPressed: _clearingClientLog
                        ? null
                        : _confirmClearClientLog,
                    style: TextButton.styleFrom(
                      minimumSize: const Size(0, 30),
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    child: Text(
                      _clearingClientLog ? '清理中' : '清空',
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        Expanded(
          child: entries.isEmpty
              ? const ToolEmpty(message: '暂无客户端日志')
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
                  itemCount: entries.length,
                  separatorBuilder: (_, _) => Divider(height: 1, color: t.line),
                  itemBuilder: (context, index) {
                    final e = entries[index];
                    final color = switch (e.level) {
                      AppLogLevel.error => BaoSemantic.danger,
                      AppLogLevel.warn => BaoSemantic.warning,
                      AppLogLevel.info => t.ink1,
                      AppLogLevel.debug => t.ink3,
                    };
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: SelectableText(
                        e.format(),
                        style: TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 11,
                          height: 1.45,
                          color: color,
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  String _serverStartLabel() {
    final at = _serverStartAt;
    if (at == null) return '服务端启动时间：未取到';
    final diff = DateTime.now().difference(at);
    final days = diff.inDays;
    final hours = diff.inHours % 24;
    final mins = diff.inMinutes % 60;
    final ago = days > 0
        ? '$days 天 $hours 小时'
        : hours > 0
        ? '$hours 小时 $mins 分'
        : '$mins 分';
    final hh = at.hour.toString().padLeft(2, '0');
    final mm = at.minute.toString().padLeft(2, '0');
    return '服务端启动：${at.month}-${at.day} $hh:$mm（已运行 $ago）';
  }

  /// 内存只留 1200 条、启动时只回填最近两天，所以「保留 7 天」需要一个按天
  /// 的入口：以前更早的日志只能去文件管理器翻 `baolive_logs/`。
  Future<void> _openLogHistory() async {
    final t = BaoTokens.of(context);
    final files = await AppLog.instance.listFiles();
    if (!mounted) return;
    if (files.isEmpty) {
      showToolResult(context, '还没有落过盘的日志文件');
      return;
    }
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: t.canvas,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '历史日志文件',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: t.ink1,
                      ),
                    ),
                  ),
                  Text(
                    '${files.length} 个',
                    style: TextStyle(fontSize: 12, color: t.ink3),
                  ),
                ],
              ),
            ),
            Flexible(
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: files.length,
                itemBuilder: (_, index) {
                  final f = files[index];
                  return ListTile(
                    dense: true,
                    leading: Icon(
                      Icons.description_outlined,
                      size: 18,
                      color: t.ink3,
                    ),
                    title: Text(
                      f.day,
                      style: TextStyle(fontSize: 14, color: t.ink1),
                    ),
                    subtitle: Text(
                      _fileSize(f.bytes),
                      style: TextStyle(fontSize: 11, color: t.ink3),
                    ),
                    trailing: Icon(
                      Icons.chevron_right,
                      size: 18,
                      color: t.ink3,
                    ),
                    onTap: () {
                      Navigator.of(ctx).pop();
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => _LogDayScreen(day: f.day),
                        ),
                      );
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _fileSize(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  Future<void> _copyClientLog() async {
    await Clipboard.setData(ClipboardData(text: AppLog.instance.dump()));
    if (mounted) {
      showFlushToast(context, '客户端日志已复制');
    }
  }

  /// 清空是"内存 + 磁盘一周记录"一起删，所以先确认一次。
  Future<void> _confirmClearClientLog() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('清空客户端日志'),
        content: Text('会删除本机最近 ${AppLog.retentionDays} 天的全部客户端日志，无法恢复。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('清空'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => _clearingClientLog = true);
    try {
      await AppLog.instance.clearAll();
      if (mounted) {
        showToolResult(context, '客户端日志已清空');
      }
    } catch (e) {
      if (mounted) showToolResult(context, '清空失败：$e', error: true);
    } finally {
      if (mounted) setState(() => _clearingClientLog = false);
    }
  }

  Future<void> _exportClientLog() async {
    setState(() => _exportingClientLog = true);
    try {
      final dir = await getTemporaryDirectory();
      final stamp = DateTime.now()
          .toIso8601String()
          .replaceAll(':', '')
          .replaceAll('.', '')
          .substring(0, 15);
      final file = File('${dir.path}/baolive-client-$stamp.log');
      final ok = await AppLog.instance.exportTo(file);
      if (ok == null) {
        if (mounted) setState(() => _exportingClientLog = false);
        return;
      }
      await Share.shareXFiles([XFile(file.path)], text: 'baolive 客户端日志');
    } catch (e) {
      if (mounted) {
        showFlushToast(context, '导出失败：$e', error: true);
      }
    } finally {
      if (mounted) setState(() => _exportingClientLog = false);
    }
  }

  Color _danmaColor(dynamic raw, Color fallback) {
    final hex = raw?.toString().replaceAll('#', '');
    if (hex == null || hex.length != 6) return fallback;
    final value = int.tryParse(hex, radix: 16);
    return value == null ? fallback : Color(0xFF000000 | value);
  }

  String _shortTime(double seconds) {
    final total = seconds.floor();
    return '${(total ~/ 60).toString().padLeft(2, '0')}:${(total % 60).toString().padLeft(2, '0')}';
  }
}

/// 单日日志文件的只读查看页（诊断页「历史文件」的详情）。
class _LogDayScreen extends StatefulWidget {
  const _LogDayScreen({required this.day});

  final String day;

  @override
  State<_LogDayScreen> createState() => _LogDayScreenState();
}

class _LogDayScreenState extends State<_LogDayScreen> {
  static const int _maxLines = 3000;

  String? _text;
  bool _loading = true;
  bool _truncated = false;
  int _totalLines = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final raw = await AppLog.instance.readDay(widget.day);
    if (!mounted) return;
    final lines = raw.split('\n');
    setState(() {
      _totalLines = lines.length;
      _truncated = lines.length > _maxLines;
      _text = _truncated
          ? lines.sublist(lines.length - _maxLines).join('\n')
          : raw;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = BaoTokens.of(context);
    return Scaffold(
      backgroundColor: t.pageBg,
      appBar: AppBar(
        backgroundColor: t.pageBg,
        surfaceTintColor: Colors.transparent,
        title: Text(widget.day, style: TextStyle(fontSize: 16, color: t.ink1)),
        actions: [
          IconButton(
            tooltip: '复制全部',
            onPressed: _text == null || _text!.isEmpty
                ? null
                : () async {
                    await Clipboard.setData(ClipboardData(text: _text!));
                    if (context.mounted) {
                      showToolResult(context, '已复制 ${widget.day} 的日志');
                    }
                  },
            icon: const Icon(Icons.copy_all, size: 20),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator(strokeWidth: 2))
          : (_text == null || _text!.isEmpty)
          ? const ToolEmpty(message: '这一天没有日志内容')
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 6),
                  child: Text(
                    _truncated
                        ? '显示末尾 $_maxLines 行 · 共 $_totalLines 行'
                        : '共 $_totalLines 行',
                    style: TextStyle(fontSize: 12, color: t.ink3),
                  ),
                ),
                Expanded(
                  child: SelectionArea(
                    child: ListView.builder(
                      padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
                      itemCount: _lineCount,
                      itemBuilder: (context, index) => Text(
                        _lineAt(index),
                        style: const TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 11,
                          height: 1.45,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
    );
  }

  List<String>? _linesCache;

  List<String> get _lines {
    final cache = _linesCache;
    if (cache != null) return cache;
    final list = (_text ?? '').split('\n');
    _linesCache = list;
    return list;
  }

  int get _lineCount => _lines.isEmpty ? 0 : _lines.length;

  String _lineAt(int index) => _lines[index];
}
