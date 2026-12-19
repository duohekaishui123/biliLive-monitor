import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../services/tools_api.dart';
import '../../theme/flush_theme.dart';
import '../../widgets/server_file_picker.dart';
import '../../widgets/time_wheel_picker.dart';
import '../../widgets/tool_controls.dart';
import '../recorder_options.dart';
import 'config_labels.dart';
import 'config_options.dart';

class ServerSettingsScreen extends StatefulWidget {
  const ServerSettingsScreen({super.key, required this.api});

  final BaoLiveToolsApi api;

  @override
  State<ServerSettingsScreen> createState() => _ServerSettingsScreenState();
}

class _ServerSettingsScreenState extends State<ServerSettingsScreen> {
  /// 与电脑端「设置」的标签页一一对应（顺序也照抄）：
  /// 基本 / Webhook / 文件同步 / B站上传 / 直播录制 / 虚拟录制 / 切片 /
  /// AI配置 / 任务 / 视频订阅 / 通知 / UI界面。
  static const _categories = [
    _ConfigCategory('basic', '基本'),
    _ConfigCategory('webhook', 'Webhook', {'webhook', 'externalWebhook'}),
    _ConfigCategory('sync', '文件同步', {'sync'}),
    _ConfigCategory('upload', 'B站上传', {'biliUpload', 'bilibiliUser'}),
    _ConfigCategory('recorder', '直播录制', {
      'recorder',
      'recorders',
      'danmu',
      'danmaku',
      'danmuConfig',
      'danmakuConfig',
      'douyuUser',
      'tool',
    }),
    _ConfigCategory('virtual', '虚拟录制', {'virtualRecord'}),
    _ConfigCategory('cut', '切片', {'videoCut'}),
    _ConfigCategory('ai', 'AI配置', {'ai'}),
    _ConfigCategory('task', '任务', {'task'}),
    _ConfigCategory('video', '视频订阅', {
      'video',
      'llmPresets',
      'translate',
      'translation',
    }),
    _ConfigCategory('notification', '通知', {'notification'}),
    _ConfigCategory('ui', 'UI界面', {
      'theme',
      'menuBarVisible',
      'requestInfoForRecord',
      'biliUploadFileNameType',
      'cutPageInNewWindow',
      'uid',
    }),
  ];

  final _search = TextEditingController();
  final _primitiveControllers = <String, TextEditingController>{};
  final _jsonControllers = <String, TextEditingController>{};
  final _invalidFields = <String, String>{};
  final _jsonPaths = <String>{};

  /// 本轮改过的配置路径（形如 `recorder.quality`）。
  /// 分类概览与分组卡片的「已修改」标记都由它算，不深比较整份配置。
  final _touched = <String>{};

  Map<String, dynamic> _config = {};
  int _categoryIndex = 0;
  int _requestId = 0;
  bool _loading = true;
  bool _saving = false;
  bool _importing = false;
  bool _exporting = false;
  bool _testing = false;
  bool _dirty = false;
  String? _error;

  /// GET /config 时的原始快照，用来算出"到底改了哪几项"，只提交这几项。
  Map<String, dynamic>? _savedConfig;

  bool get _busy => _saving || _importing || _exporting || _testing;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    _disposeFieldControllers();
    super.dispose();
  }

  void _disposeFieldControllers() {
    for (final controller in _primitiveControllers.values) {
      controller.dispose();
    }
    for (final controller in _jsonControllers.values) {
      controller.dispose();
    }
    _primitiveControllers.clear();
    _jsonControllers.clear();
  }

  Future<void> _load() async {
    final request = ++_requestId;
    if (mounted) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final data = await widget.api.getConfig();
      if (!mounted || request != _requestId) return;
      _disposeFieldControllers();
      _jsonPaths.clear();
      _invalidFields.clear();
      _touched.clear();
      setState(() {
        _config = _cloneJsonMap(data);
        _savedConfig = _cloneJsonMap(data);
        _dirty = false;
      });
    } catch (e) {
      if (!mounted || request != _requestId) return;
      setState(() => _error = toolErrorMessage(e));
    } finally {
      if (mounted && request == _requestId) {
        setState(() => _loading = false);
      }
    }
  }

  Future<void> _save() async {
    if (_invalidFields.isNotEmpty) {
      showToolResult(
        context,
        '请先修正 ${_invalidFields.length} 个输入或 JSON 格式错误',
        error: true,
      );
      return;
    }
    setState(() => _saving = true);
    try {
      final working = _cloneJsonMap(_config);
      final base = _savedConfig;
      final changed = <String>[];
      var needsFullPost = base == null;
      if (base != null) {
        for (final entry in working.entries) {
          final next = entry.value;
          if (_sameJson(base[entry.key], next)) continue;
          changed.add(entry.key);
          // POST /config/set 用 `!value` 判空，'' / 0 / false 一律被拒，
          // 这几种只能整份提交。
          if (next == null ||
              (next is String && next.isEmpty) ||
              (next is num && next == 0) ||
              next == false) {
            needsFullPost = true;
          }
        }
      }

      if (!needsFullPost && changed.isEmpty) {
        setState(() => _dirty = false);
        showToolResult(context, '没有需要保存的修改');
        return;
      }

      if (needsFullPost) {
        await widget.api.saveConfig(working);
        if (!mounted) return;
        setState(() {
          _dirty = false;
          _savedConfig = working;
          _touched.clear();
        });
        showToolResult(context, '完整配置已保存，部分设置需重启服务端后生效');
        return;
      }

      // 只改了几个字段：逐个 POST /config/set，不再回传整份 ~0.9 MB 配置。
      for (final key in changed) {
        await widget.api.setConfigValue(key, working[key] as Object);
      }
      if (!mounted) return;
      setState(() {
        _dirty = false;
        _savedConfig = working;
        _touched.clear();
      });
      showToolResult(
        context,
        changed.length == 1
            ? '已保存「${changed.first}」'
            : '已保存 ${changed.length} 项修改',
      );
    } catch (e) {
      if (mounted) showToolResult(context, toolErrorMessage(e), error: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  static bool _sameJson(Object? a, Object? b) {
    if (identical(a, b)) return true;
    try {
      return jsonEncode(a) == jsonEncode(b);
    } catch (_) {
      return false;
    }
  }

  Future<void> _import() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('导入配置'),
        content: const Text(
          '请选择 ZIP 配置备份。导入会用备份整份替换服务端配置，未保存的修改也会丢失；请尽量保持服务端版本一致。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('选择备份'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _importing = true);
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['zip'],
        allowMultiple: false,
        withData: false,
      );
      if (result == null) return;
      final path = result.files.single.path;
      if (path == null || path.isEmpty) {
        throw Exception('无法读取所选文件，请重新选择');
      }
      await widget.api.importConfig(path);
      if (!mounted) return;
      showToolResult(context, '配置导入成功，部分设置需重启服务端后生效');
      await _load();
    } catch (e) {
      if (mounted) showToolResult(context, toolErrorMessage(e), error: true);
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  Future<void> _export() async {
    setState(() => _exporting = true);
    try {
      final directory = await getApplicationDocumentsDirectory();
      final now = DateTime.now();
      String two(int value) => value.toString().padLeft(2, '0');
      final timestamp =
          '${now.year}${two(now.month)}${two(now.day)}-'
          '${two(now.hour)}${two(now.minute)}${two(now.second)}';
      final filename = 'biliLive-tools-config-$timestamp.zip';
      final destination = File(
        '${directory.path}${Platform.pathSeparator}$filename',
      );
      await widget.api.exportConfig(destination);
      if (!mounted) return;
      await Share.shareXFiles(
        [XFile(destination.path)],
        subject: filename,
        text: 'biliLive-tools 服务端配置备份',
      );
      if (!mounted) return;
      showToolResult(context, '已导出至 Documents/$filename');
    } catch (e) {
      if (mounted) showToolResult(context, toolErrorMessage(e), error: true);
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  Future<void> _testNotification() async {
    setState(() => _testing = true);
    try {
      final type = _valueAtPath(const ['notification', 'setting', 'type']);
      await widget.api.testNotification(
        title: 'biliLive-tools 通知测试',
        body: '我是一条测试信息',
        notifyType: type is String && type.isNotEmpty ? type : null,
      );
      if (!mounted) return;
      showToolResult(context, '已请求发送测试通知，请注意查收');
    } catch (e) {
      if (mounted) showToolResult(context, toolErrorMessage(e), error: true);
    } finally {
      if (mounted) setState(() => _testing = false);
    }
  }

  int _categoryForKey(String key) {
    for (var i = 1; i < _categories.length; i++) {
      if (_categories[i].rootKeys.contains(key)) return i;
    }
    final lower = key.toLowerCase();
    // 未显式登记的键按名字归类（用 id 定位，避免动标签顺序就错位）。
    final String? id;
    if (lower.contains('danmu') || lower.contains('danmaku')) {
      id = 'recorder';
    } else if (lower.contains('record')) {
      id = 'recorder';
    } else if (lower.contains('video') || lower.contains('upload')) {
      id = 'upload';
    } else if (lower.contains('sync')) {
      id = 'sync';
    } else if (lower.contains('notif')) {
      id = 'notification';
    } else if (lower.contains('llm') || lower.contains('translat')) {
      id = 'video';
    } else if (lower.contains('webhook')) {
      id = 'webhook';
    } else if (lower.contains('task')) {
      id = 'task';
    } else if (lower.contains('ai')) {
      id = 'ai';
    } else if (lower.contains('cut')) {
      id = 'cut';
    } else {
      id = null;
    }
    if (id == null) return 0;
    final index = _categories.indexWhere((c) => c.id == id);
    return index < 0 ? 0 : index;
  }

  dynamic _valueAtPath(List<String> path) {
    dynamic current = _config;
    for (final key in path) {
      if (current is! Map) return null;
      current = current[key];
    }
    return current;
  }

  void _setAtPath(List<String> path, dynamic value) {
    Map current = _config;
    for (var i = 0; i < path.length - 1; i++) {
      final next = current[path[i]];
      if (next is! Map) return;
      current = next;
    }
    current[path.last] = value;
    // 记录被改过的字段（用路径前缀分类归属），避免每次重建都去深比较
    // 整份配置——`recorders` 数组有几百条，jsonEncode 一遍就是几十毫秒。
    _touched.add(path.join('.'));
  }

  String _pathKey(List<String> path) => jsonEncode(path);

  bool _subtreeMatches(dynamic value, List<String> path, String query) {
    if (query.isEmpty) return true;
    if (path.join('.').toLowerCase().contains(query)) return true;
    // 支持用中文名称搜索配置项（服务端字段名本身是英文）。
    if (configLabelFor(path.join('.')).toLowerCase().contains(query)) {
      return true;
    }
    if (value is Map && !_jsonPaths.contains(_pathKey(path))) {
      for (final entry in value.entries) {
        if (_subtreeMatches(entry.value, [
          ...path,
          entry.key.toString(),
        ], query)) {
          return true;
        }
      }
    }
    return false;
  }

  TextEditingController _primitiveController(List<String> path, Object? value) {
    final key = _pathKey(path);
    return _primitiveControllers.putIfAbsent(
      key,
      () => TextEditingController(text: value?.toString() ?? ''),
    );
  }

  TextEditingController _jsonController(List<String> path, Object? value) {
    final key = _pathKey(path);
    return _jsonControllers.putIfAbsent(
      key,
      () => TextEditingController(text: _prettyJson(value)),
    );
  }

  void _updatePrimitive(List<String> path, Object? oldValue, String text) {
    final key = _pathKey(path);
    dynamic value = text;
    String? error;
    if (oldValue is int) {
      final parsed = int.tryParse(text.trim());
      if (parsed == null) {
        error = '请输入有效整数';
      } else {
        value = parsed;
      }
    } else if (oldValue is num) {
      final parsed = num.tryParse(text.trim());
      if (parsed == null) {
        error = '请输入有效数字';
      } else {
        value = parsed.toDouble();
      }
    }
    setState(() {
      if (error == null) {
        _invalidFields.remove(key);
        _setAtPath(path, value);
        _dirty = true;
      } else {
        _invalidFields[key] = error;
      }
    });
  }

  void _updateJson(List<String> path, String text) {
    final key = _pathKey(path);
    try {
      final value = jsonDecode(text);
      setState(() {
        _setAtPath(path, value);
        _invalidFields.remove(key);
        _dirty = true;
      });
    } on FormatException catch (e) {
      setState(() => _invalidFields[key] = e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = BaoTokens.of(context);
    return ToolPageScaffold(
      title: '设置',
      subtitle: _dirty ? '有未保存修改 · 保存时只提交改动项' : '完整配置 · 未显示字段也会保留',
      scrollable: false,
      actions: [
        IconButton(
          tooltip: '重新读取',
          onPressed: _busy ? null : _load,
          icon: const Icon(Icons.refresh),
        ),
        const SizedBox(width: 4),
      ],
      bottom: _buildBottomBar(),
      body: Column(
        children: [
          // 搜索 + 分类收进同一块头栏，列表滚动时不被截断，视觉上也更整齐。
          Container(
            decoration: BoxDecoration(
              color: t.canvas,
              border: Border(bottom: BorderSide(color: t.line)),
            ),
            padding: const EdgeInsets.only(bottom: 8),
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
                  child: SizedBox(
                    height: 42,
                    child: TextField(
                      controller: _search,
                      enabled: !_loading,
                      onChanged: (_) => setState(() {}),
                      style: const TextStyle(fontSize: 14),
                      decoration: InputDecoration(
                        prefixIcon: Icon(Icons.search, size: 19, color: t.ink3),
                        prefixIconConstraints: const BoxConstraints(
                          minWidth: 38,
                          minHeight: 38,
                        ),
                        hintText: '搜索配置项（可搜中文名）',
                        hintStyle: TextStyle(fontSize: 13, color: t.ink3),
                        isDense: true,
                        filled: true,
                        fillColor: t.isDark
                            ? Colors.white.withValues(alpha: 0.04)
                            : const Color(0xFFF4F6F8),
                        contentPadding: const EdgeInsets.symmetric(
                          vertical: 11,
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(9),
                          borderSide: BorderSide(color: t.line),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(9),
                          borderSide: BorderSide(color: t.line),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(9),
                          borderSide: BorderSide(
                            color: t.navActive,
                            width: 1.4,
                          ),
                        ),
                        suffixIcon: _search.text.isEmpty
                            ? null
                            : IconButton(
                                tooltip: '清空搜索',
                                onPressed: () {
                                  _search.clear();
                                  setState(() {});
                                },
                                icon: const Icon(Icons.close, size: 17),
                              ),
                      ),
                    ),
                  ),
                ),
                SizedBox(
                  height: 32,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    itemCount: _categories.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 7),
                    itemBuilder: (context, i) {
                      final active =
                          _search.text.isEmpty && i == _categoryIndex;
                      return _CategoryChip(
                        label: _categories[i].label,
                        active: active,
                        onTap: _loading || _busy
                            ? null
                            : () {
                                _search.clear();
                                setState(() => _categoryIndex = i);
                              },
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
          Expanded(child: _buildBody()),
        ],
      ),
    );
  }

  Widget _buildBody() {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) {
      return ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const SizedBox(height: 80),
          ToolMessage(message: _error!, error: true, onRetry: _load),
        ],
      );
    }
    if (_config.isEmpty) {
      return const ToolEmpty(message: '服务端返回了空配置');
    }

    final query = _search.text.trim().toLowerCase();
    if (query.isNotEmpty) {
      final results = <Widget>[];
      for (var i = 0; i < _categories.length; i++) {
        final fields = _buildCategoryFields(i, query);
        if (fields.isNotEmpty) {
          results.add(
            ToolSection(title: _categories[i].label, children: fields),
          );
        }
      }
      return ListView(
        key: const ValueKey('config-search'),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 40),
        children: results.isEmpty
            ? [const SizedBox(height: 64), const ToolEmpty(message: '没有匹配的配置项')]
            : results,
      );
    }

    final fields = _buildCategoryFields(_categoryIndex, '');
    return ListView(
      key: PageStorageKey(_categories[_categoryIndex].id),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      // 底部留出「保存完整配置 + 三个操作」的空间，最后一项贴着它收尾。
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 40),
      children: fields.isEmpty
          ? [
              const SizedBox(height: 44),
              ToolEmpty(message: '${_categories[_categoryIndex].label}分类暂无配置项'),
              const SizedBox(height: 24),
              _buildMaintenance(),
            ]
          : [...fields, _buildMaintenance()],
    );
  }

  // ---------------------------------------------------------------------------
  // 视觉层：分类配色 / 图标 / 分组卡
  // ---------------------------------------------------------------------------

  Color _accentFor(String key, BaoTokens t) {
    final head = key.split('.').first;
    switch (head) {
      case 'basic':
      case 'ui':
        return t.navActive;
      case 'upload':
      case 'biliUpload':
      case 'bilibiliUser':
        return t.pink;
      case 'cut':
      case 'virtual':
      case 'virtualRecord':
      case 'videoCut':
        return t.orange;
      case 'recorder':
      case 'recorders':
        return t.red;
      case 'webhook':
      case 'externalWebhook':
        return t.violet;
      case 'sync':
        return t.emerald;
      case 'ai':
      case 'llmPresets':
        return t.violet;
      case 'task':
        return t.blue;
      case 'video':
      case 'translate':
      case 'translation':
        return t.emerald;
      case 'notification':
        return t.amber;
      case 'theme':
      case 'menuBarVisible':
      case 'requestInfoForRecord':
      case 'biliUploadFileNameType':
      case 'cutPageInNewWindow':
      case 'uid':
        return t.navActive;
      case 'douyuUser':
      case 'danmu':
      case 'danmaku':
      case 'danmuConfig':
      case 'danmakuConfig':
        return t.blue;
      default:
        return t.ink2;
    }
  }

  IconData _sectionIcon(String key) {
    switch (key.split('.').first) {
      case 'basic':
        return Icons.dashboard_customize_rounded;
      case 'ui':
        return Icons.palette_rounded;
      case 'upload':
      case 'biliUpload':
      case 'bilibiliUser':
        return Icons.cloud_upload_rounded;
      case 'cut':
        return Icons.content_cut_rounded;
      case 'virtual':
      case 'virtualRecord':
        return Icons.folder_copy_rounded;
      case 'recorder':
      case 'recorders':
        return Icons.fiber_manual_record_rounded;
      case 'webhook':
      case 'externalWebhook':
        return Icons.bolt_rounded;
      case 'sync':
        return Icons.sync_rounded;
      case 'douyuUser':
        return Icons.account_circle_rounded;
      case 'danmu':
      case 'danmaku':
      case 'danmuConfig':
      case 'danmakuConfig':
        return Icons.subtitles_rounded;
      case 'ai':
        return Icons.auto_awesome_rounded;
      case 'llmPresets':
        return Icons.smart_toy_rounded;
      case 'task':
        return Icons.task_alt_rounded;
      case 'video':
        return Icons.subscriptions_rounded;
      case 'translate':
      case 'translation':
        return Icons.translate_rounded;
      case 'notification':
        return Icons.notifications_active_rounded;
      case 'theme':
        return Icons.palette_rounded;
      case 'menuBarVisible':
        return Icons.menu_rounded;
      default:
        return Icons.tune_rounded;
    }
  }

  /// 该顶层分组下是否有未保存的改动。
  bool _touchedUnder(String rawPath) {
    for (final path in _touched) {
      if (path == rawPath || path.startsWith('$rawPath.')) return true;
    }
    return false;
  }

  /// 电脑端「设置」里那几个不进配置文件的操作：重置二进制、校验服务端 key。
  Widget _buildMaintenance() {
    final t = BaoTokens.of(context);
    const targets = [
      ('ffmpeg', 'ffmpegPath', 'ffmpeg'),
      ('ffprobe', 'ffprobePath', 'ffprobe'),
      ('danmakuFactory', 'danmuFactoryPath', 'DanmakuFactory'),
    ];
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: t.isDark ? Colors.white.withValues(alpha: .03) : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: t.line),
        boxShadow: t.cardShadows,
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 11, 12, 10),
            child: Row(
              children: [
                Container(
                  width: 26,
                  height: 26,
                  decoration: BoxDecoration(
                    color: t.ink3.withValues(alpha: .12),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Icon(Icons.handyman_rounded, size: 15, color: t.ink2),
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: Text(
                    '维护',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: t.ink1,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Divider(height: 1, color: t.line),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  '重置会取服务端内置默认路径并立即写入配置；改完仍需重启服务端才生效。',
                  style: TextStyle(fontSize: 12, height: 1.5, color: t.ink3),
                ),
                const SizedBox(height: 10),
                for (final target in targets) ...[
                  OutlinedButton(
                    onPressed: _saving
                        ? null
                        : () => _resetBinary(target.$1, target.$2, target.$3),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 44),
                    ),
                    child: Text('把 ${target.$3} 重置为内置路径'),
                  ),
                  const SizedBox(height: 8),
                ],
                TextButton.icon(
                  onPressed: _saving ? null : _verifyBiliKey,
                  icon: const Icon(Icons.vpn_key_outlined, size: 18),
                  label: const Text('校验服务端 B 站 key'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _resetBinary(String type, String configKey, String label) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dctx) => AlertDialog(
        title: Text('重置 $label？'),
        content: Text('会把配置项 $configKey 改成服务端内置路径，并立即保存。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dctx).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dctx).pop(true),
            child: const Text('重置'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _saving = true);
    try {
      final path = await widget.api.resetBinary(type);
      if (path == null) {
        if (mounted) showToolResult(context, '服务端没有返回默认路径', error: true);
        return;
      }
      _config[configKey] = path;
      // 只提交这一个路径，避免为了一次重置把整份配置回传。
      await widget.api.setConfigValue(configKey, path);
      if (!mounted) return;
      setState(() => _dirty = false);
      await _load();
      if (mounted) showToolResult(context, '$label 已重置为 $path');
    } catch (e) {
      if (mounted) showToolResult(context, toolErrorMessage(e), error: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _verifyBiliKey() async {
    final input = TextEditingController();
    final submitted = await showDialog<String>(
      context: context,
      builder: (dctx) => AlertDialog(
        title: const Text('校验 B 站 key'),
        content: TextField(
          controller: input,
          autofocus: true,
          decoration: const InputDecoration(
            hintText: '输入服务端 BILILIVE_TOOLS_BILIKEY',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dctx).pop(),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dctx).pop(input.text.trim()),
            child: const Text('校验'),
          ),
        ],
      ),
    );
    input.dispose();
    if (submitted == null || submitted.isEmpty || !mounted) return;
    try {
      final result = await widget.api.verifyBiliKey(submitted);
      if (!mounted) return;
      final configured = result?['configured'] == true;
      final valid = result?['valid'] == true;
      final matched = result?['matched'] == true;
      final reason = result?['reason']?.toString() ?? '';
      final String message;
      if (!configured) {
        message = '服务端没有设置 BILILIVE_TOOLS_BILIKEY，任何 key 都不校验';
      } else if (matched) {
        message = '匹配：这正是服务端当前生效的 key';
      } else if (valid) {
        message = '格式合法，但和服务端当前使用的 key 不一致';
      } else {
        message = '不匹配${reason.isEmpty ? '' : '（$reason）'}';
      }
      showToolResult(context, message);
    } catch (e) {
      if (mounted) showToolResult(context, toolErrorMessage(e), error: true);
    }
  }

  List<Widget> _buildCategoryFields(int categoryIndex, String query) {
    final fields = <Widget>[];
    for (final entry in _config.entries) {
      if (_categoryForKey(entry.key) != categoryIndex) continue;
      final path = [entry.key];
      if (!_subtreeMatches(entry.value, path, query)) continue;
      fields.add(_buildValue(entry.value, path, query, 0));
    }
    return fields;
  }

  Widget _buildValue(
    dynamic value,
    List<String> path,
    String query,
    int depth,
  ) {
    final pathKey = _pathKey(path);
    if (value is Map && value.isNotEmpty && !_jsonPaths.contains(pathKey)) {
      final children = <Widget>[];
      for (final entry in value.entries) {
        final childPath = [...path, entry.key.toString()];
        if (_subtreeMatches(entry.value, childPath, query)) {
          children.add(_buildValue(entry.value, childPath, query, depth + 1));
        }
      }
      return _buildMapGroup(path, children, depth);
    }
    return _buildLeaf(value, path, depth);
  }

  Widget _buildMapGroup(List<String> path, List<Widget> children, int depth) {
    final t = BaoTokens.of(context);
    final rawPath = path.join('.');
    final title = configLabelFor(rawPath);
    // 已有中文名称时不再展示英文路径，保持界面全中文。
    final showRawKey = !configHasLabelFor(rawPath);

    // 顶层分组做成卡片：图标 + 标题 + 项数 + 改动标记，内部用细线分隔，
    // 之前是纯文字标题堆一长列，整页看起来是一张没有层次的清单。
    if (depth == 0) {
      final accent = _accentFor(rawPath, t);
      final dirty = _touchedUnder(rawPath);
      return Container(
        margin: const EdgeInsets.only(bottom: 12),
        decoration: BoxDecoration(
          color: t.isDark ? Colors.white.withValues(alpha: .03) : Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: dirty ? accent.withValues(alpha: .45) : t.line,
          ),
          boxShadow: t.cardShadows,
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 11, 12, 10),
              child: Row(
                children: [
                  Container(
                    width: 26,
                    height: 26,
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: .12),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Icon(_sectionIcon(rawPath), size: 15, color: accent),
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: t.ink1,
                          ),
                        ),
                        if (showRawKey) ...[
                          const SizedBox(height: 1),
                          Text(
                            rawPath,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 10, color: t.ink3),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: 6),
                  if (dirty)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: accent.withValues(alpha: .12),
                        borderRadius: BorderRadius.circular(7),
                      ),
                      child: Text(
                        '已修改',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                          color: accent,
                        ),
                      ),
                    )
                  else
                    Text(
                      '${children.length} 项',
                      style: TextStyle(fontSize: 11, color: t.ink3),
                    ),
                ],
              ),
            ),
            Divider(height: 1, color: t.line),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: children,
              ),
            ),
          ],
        ),
      );
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.only(left: 12),
      decoration: BoxDecoration(
        border: Border(left: BorderSide(color: t.lineStrong, width: 2)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            title,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: t.ink2,
            ),
          ),
          if (showRawKey) ...[
            const SizedBox(height: 2),
            Text(
              rawPath,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11, color: t.ink3),
            ),
          ],
          const SizedBox(height: 6),
          ...children,
        ],
      ),
    );
  }

  Widget _buildLeaf(dynamic value, List<String> path, int depth) {
    final t = BaoTokens.of(context);
    final pathKey = _pathKey(path);
    final rawPath = path.join('.');
    final label = configLabelFor(rawPath);
    // 未知字段才附带英文路径，已知字段只展示中文名称与中文取值说明。
    final rawHint = configHasLabelFor(rawPath) ? null : rawPath;
    final hint = rawHint ?? configHintFor(rawPath);
    if (!_jsonPaths.contains(pathKey)) {
      // 时间段 / 颜色：电脑端是选择器，这里也做成可点选，不再让人手敲 JSON。
      if (value is List &&
          (configIsTimeRange(rawPath) || _looksLikeTimeRange(value))) {
        return _buildTimeRangeLeaf(value, path, label, hint, depth);
      }
      if (value is String &&
          (configIsColor(rawPath) || _looksLikeColor(value))) {
        return _buildColorLeaf(value, path, label, hint, depth);
      }
      if (value is bool) {
        return ToolSwitchRow(
          title: label,
          subtitle: hint,
          value: value,
          onChanged: _busy
              ? (_) {}
              : (newValue) {
                  setState(() {
                    _setAtPath(path, newValue);
                    _dirty = true;
                  });
                },
        );
      }
      if (value is num || value is String) {
        final selectOptions = value is String
            ? configSelectOptions(rawPath)
            : null;
        if (selectOptions != null) {
          // 已经是中文选项了，不再重复展示英文取值说明。
          return _buildSelectLeaf(
            value as String,
            selectOptions,
            path,
            label,
            null,
          );
        }
        final controller = _primitiveController(path, value);
        final error = _invalidFields[pathKey];
        final pathKind = value is String ? configPathKind(rawPath) : null;
        return Padding(
          padding: EdgeInsets.only(left: depth > 1 ? 4 : 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ToolTextField(
                label: label,
                controller: controller,
                helper: hint,
                hint: value is num ? '请输入数字' : '',
                obscureText: value is String && _isSecret(path.last),
                keyboardType: value is num
                    ? const TextInputType.numberWithOptions(
                        decimal: true,
                        signed: true,
                      )
                    : null,
                suffix: pathKind == null
                    ? null
                    : TextButton(
                        onPressed: _busy
                            ? null
                            : () => _browsePath(
                                controller,
                                path,
                                value,
                                pathKind,
                                label,
                              ),
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          minimumSize: const Size(0, 34),
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        child: Text(
                          pathKind == 'dir' ? '选择目录' : '选择文件',
                          style: const TextStyle(fontSize: 13),
                        ),
                      ),
                onChanged: (text) => _updatePrimitive(path, value, text),
              ),
              if (error != null)
                Text(error, style: TextStyle(fontSize: 12, color: t.red)),
            ],
          ),
        );
      }
    }

    // Lists, null and empty objects remain JSON editors even if their parsed
    // value changes type, so typing a valid intermediate value never loses focus.
    _jsonPaths.add(pathKey);
    final controller = _jsonController(path, value);
    final error = _invalidFields[pathKey];
    return Padding(
      padding: EdgeInsets.only(left: depth > 1 ? 4 : 0, bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ToolTextField(
            label: '$label（高级配置）',
            controller: controller,
            helper: rawHint == null
                ? '完整替换此数组或复杂配置'
                : '$rawHint · 完整替换此数组或复杂配置',
            maxLines: 8,
            onChanged: (text) => _updateJson(path, text),
          ),
          if (error != null) ToolMessage(message: error, error: true),
        ],
      ),
    );
  }

  /// 2 元素、都是 `HH:mm(:ss)` 的数组，就按「时间段」渲染。
  bool _looksLikeTimeRange(List<dynamic> value) {
    if (value.length != 2) return false;
    final re = RegExp(r'^\d{1,2}:\d{2}(:\d{2})?$');
    return value.every((v) => v is String && re.hasMatch(v.trim()));
  }

  bool _looksLikeColor(String value) =>
      RegExp(r'^#[0-9a-fA-F]{6}([0-9a-fA-F]{2})?$').hasMatch(value.trim());

  /// 单个时间输入框：外框 + `HH:mm:ss` + 右侧时钟图标。
  /// 与电脑端 `el-time-picker` 的输入框一致：整块可点，点开是三列滚轮。
  Widget _timeFieldBox(String value, VoidCallback onTap) {
    final t = BaoTokens.of(context);
    return InkWell(
      onTap: _busy ? null : onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 11),
        decoration: BoxDecoration(
          color: t.canvas,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: t.line),
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(value, style: TextStyle(fontSize: 14, color: t.ink1)),
            ),
            Icon(Icons.schedule, size: 15, color: t.ink3),
          ],
        ),
      ),
    );
  }

  /// 时间段：照电脑端 `el-time-picker` 的形态做——两个输入框、中间一个
  /// `~`，点开是三列（时 / 分 / 秒）滚轮 + 「此刻 / 确定」，
  /// 写回电脑端认识的 `["HH:mm:ss","HH:mm:ss"]`。
  Widget _buildTimeRangeLeaf(
    List<dynamic> raw,
    List<String> path,
    String label,
    String? hint,
    int depth,
  ) {
    final t = BaoTokens.of(context);
    String at(int i) {
      final v = i < raw.length ? raw[i] : null;
      if (v is String && v.trim().isNotEmpty) return v.trim();
      return i == 0 ? '00:00:00' : '23:59:59';
    }

    final start = at(0);
    final end = at(1);

    Future<void> pick(int index, String current) async {
      final picked = await showClockTimePicker(
        context,
        initial: ClockTime.tryParse(current),
        title: '${index == 0 ? '开始' : '结束'}时间 · $label',
      );
      if (picked == null) return;
      final next = <dynamic>[...raw];
      while (next.length < 2) {
        next.add(next.isEmpty ? '00:00:00' : '23:59:59');
      }
      next[index] = picked.format();
      setState(() {
        _setAtPath(path, next);
        _dirty = true;
      });
    }

    final startClock = ClockTime.tryParse(start);
    final endClock = ClockTime.tryParse(end);

    return Padding(
      padding: EdgeInsets.only(left: depth > 1 ? 4 : 0, bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    color: t.ink1,
                  ),
                ),
              ),
              TextButton(
                onPressed: _busy
                    ? null
                    : () {
                        setState(() {
                          _setAtPath(path, ['00:00:00', '23:59:59']);
                          _dirty = true;
                        });
                      },
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  minimumSize: const Size(0, 30),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                child: const Text('全天', style: TextStyle(fontSize: 12)),
              ),
            ],
          ),
          if (hint != null && hint.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 2, bottom: 6),
              child: Text(hint, style: TextStyle(fontSize: 12, color: t.ink3)),
            ),
          Row(
            children: [
              Expanded(child: _timeFieldBox(start, () => pick(0, start))),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Text('~', style: TextStyle(fontSize: 14, color: t.ink3)),
              ),
              Expanded(child: _timeFieldBox(end, () => pick(1, end))),
            ],
          ),
          if (startClock != null &&
              endClock != null &&
              _clockSeconds(startClock) > _clockSeconds(endClock))
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                '结束时间早于开始时间：电脑端会把这整段视为跨零点区间',
                style: TextStyle(fontSize: 11, color: t.orange),
              ),
            ),
        ],
      ),
    );
  }

  int _clockSeconds(ClockTime c) => c.hour * 3600 + c.minute * 60 + c.second;

  /// 颜色：文本可继续手输，点色块弹出电脑端那套常用色板。
  Widget _buildColorLeaf(
    String value,
    List<String> path,
    String label,
    String? hint,
    int depth,
  ) {
    final t = BaoTokens.of(context);
    final controller = _primitiveController(path, value);
    final key = _pathKey(path);
    final error = _invalidFields[key];
    return Padding(
      padding: EdgeInsets.only(left: depth > 1 ? 4 : 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ToolTextField(
            label: label,
            controller: controller,
            helper: hint,
            onChanged: (text) => _updatePrimitive(path, value, text),
            suffix: InkWell(
              onTap: _busy ? null : () => _pickColor(path, value, label),
              borderRadius: BorderRadius.circular(8),
              child: Container(
                width: 34,
                height: 26,
                margin: const EdgeInsets.only(right: 2),
                decoration: BoxDecoration(
                  color: _hexColor(value) ?? t.trackBg,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: t.line),
                ),
              ),
            ),
          ),
          if (error != null)
            Text(error, style: TextStyle(fontSize: 12, color: t.red)),
        ],
      ),
    );
  }

  static Color? _hexColor(String raw) {
    final v = raw.trim().replaceFirst('#', '');
    if (v.length != 6 && v.length != 8) return null;
    final n = int.tryParse(v, radix: 16);
    if (n == null) return null;
    return Color(v.length == 6 ? 0xFF000000 | n : n);
  }

  static const _colorPresets = <String>[
    '#000000',
    '#333333',
    '#666666',
    '#999999',
    '#FFFFFF',
    '#F9F5F3',
    '#FFF3E6',
    '#FFE9E9',
    '#EAF4FF',
    '#E8F6EF',
    '#F3ECFF',
    '#FFD8A8',
    '#FF8A80',
    '#64B5F6',
    '#4DB6AC',
    '#9575CD',
    '#00A1D6',
    '#FB7299',
    '#FFB800',
    '#2E7D32',
  ];

  void _pickColor(List<String> path, String value, String label) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) {
        final tt = BaoTokens.of(ctx);
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '$label · 选择颜色',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: tt.ink1,
                  ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    for (final hex in _colorPresets)
                      InkWell(
                        onTap: () {
                          Navigator.of(ctx).pop();
                          setState(() {
                            _primitiveControllers
                                    .putIfAbsent(
                                      _pathKey(path),
                                      () => TextEditingController(text: hex),
                                    )
                                    .text =
                                hex;
                            _setAtPath(path, hex);
                            _dirty = true;
                          });
                        },
                        borderRadius: BorderRadius.circular(10),
                        child: Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            color: _hexColor(hex) ?? tt.trackBg,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: tt.line),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                Text(
                  '也可以直接在输入框里填 #RRGGBB',
                  style: TextStyle(fontSize: 12, color: tt.ink3),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  /// 与电脑端下拉一致的枚举字段：点一行弹出选项，不再让用户手敲英文取值。
  Widget _buildSelectLeaf(
    String value,
    List<ConfigOption> options,
    List<String> path,
    String label,
    String? helper,
  ) {
    final t = BaoTokens.of(context);
    String? current;
    for (final option in options) {
      if (sameOptionValue(option.$2, value)) {
        current = option.$1;
        break;
      }
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: TextStyle(fontSize: 13, color: t.ink1)),
          const SizedBox(height: 5),
          // 与电脑端 el-select 一致的方框：整块可点，右侧下拉箭头。
          InkWell(
            onTap: _busy
                ? null
                : () async {
                    final picked = await showConfigOptionPicker(
                      context,
                      title: label,
                      options: options,
                      current: value,
                    );
                    if (picked == null) return;
                    setState(() {
                      _setAtPath(path, picked);
                      _dirty = true;
                    });
                  },
            borderRadius: BorderRadius.circular(8),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 11),
              decoration: BoxDecoration(
                color: t.canvas,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: t.line),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      current ?? value,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 14, color: t.ink1),
                    ),
                  ),
                  Icon(Icons.unfold_more_rounded, size: 17, color: t.ink3),
                ],
              ),
            ),
          ),
          if (helper != null)
            Padding(
              padding: const EdgeInsets.only(top: 5),
              child: Text(
                helper,
                style: TextStyle(fontSize: 11, height: 1.4, color: t.ink3),
              ),
            ),
        ],
      ),
    );
  }

  /// 路径字段：调用服务端文件/目录选择器，选完直接回写。
  Future<void> _browsePath(
    TextEditingController controller,
    List<String> path,
    Object? oldValue,
    String kind,
    String label,
  ) async {
    final current = controller.text.trim();
    final picked = kind == 'dir'
        ? await pickServerDirectory(
            context,
            widget.api,
            title: '选择$label',
            initialPath: current.isEmpty ? null : current,
          )
        : await pickServerFile(
            context,
            widget.api,
            title: '选择$label',
            initialPath: current.isEmpty ? null : current,
          );
    if (picked == null || picked.isEmpty || !mounted) return;
    controller.text = picked;
    _updatePrimitive(path, oldValue, picked);
  }

  bool _isSecret(String key) {
    final lower = key.toLowerCase();
    return lower.contains('pass') ||
        lower.contains('secret') ||
        lower.contains('token') ||
        lower.contains('cookie') ||
        lower == 'key' ||
        lower.endsWith('key');
  }

  Widget _buildBottomBar() {
    final t = BaoTokens.of(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      decoration: BoxDecoration(
        color: t.canvas,
        border: Border(top: BorderSide(color: t.lineStrong)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: double.infinity,
            height: 44,
            child: FilledButton.icon(
              onPressed: _busy || _loading || _error != null ? null : _save,
              style: FilledButton.styleFrom(backgroundColor: t.navActive),
              icon: _saving
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(Icons.save_outlined, size: 19),
              label: Text(_saving ? '正在保存完整配置…' : '保存完整配置'),
            ),
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              Expanded(
                child: _BottomAction(
                  label: _importing ? '导入中…' : '导入',
                  icon: Icons.file_upload_outlined,
                  busy: _importing,
                  onPressed: _busy || _loading ? null : _import,
                ),
              ),
              Expanded(
                child: _BottomAction(
                  label: _exporting ? '导出中…' : '导出分享',
                  icon: Icons.ios_share,
                  busy: _exporting,
                  onPressed: _busy || _loading ? null : _export,
                ),
              ),
              Expanded(
                child: _BottomAction(
                  label: _testing ? '测试中…' : '通知测试',
                  icon: Icons.notifications_active_outlined,
                  busy: _testing,
                  onPressed: _busy || _loading || _error != null
                      ? null
                      : _testNotification,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _CategoryChip extends StatelessWidget {
  const _CategoryChip({
    required this.label,
    required this.active,
    required this.onTap,
  });

  final String label;
  final bool active;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final t = BaoTokens.of(context);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        height: 30,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: active
              ? t.navActive.withValues(alpha: 0.10)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: active ? t.navActive.withValues(alpha: 0.55) : t.line,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 13,
            fontWeight: active ? FontWeight.w600 : FontWeight.w500,
            color: active ? t.navActive : t.ink2,
          ),
        ),
      ),
    );
  }
}

class _BottomAction extends StatelessWidget {
  const _BottomAction({
    required this.label,
    required this.icon,
    required this.busy,
    required this.onPressed,
  });

  final String label;
  final IconData icon;
  final bool busy;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return TextButton(
      onPressed: onPressed,
      style: TextButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
        minimumSize: const Size(0, 38),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (busy)
            const SizedBox(
              width: 15,
              height: 15,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          else
            Icon(icon, size: 18),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }
}

class _ConfigCategory {
  const _ConfigCategory(
    this.id,
    this.label, [
    this.rootKeys = const <String>{},
  ]);

  final String id;
  final String label;
  final Set<String> rootKeys;
}

Map<String, dynamic> _cloneJsonMap(Map<String, dynamic> source) {
  return Map<String, dynamic>.from(jsonDecode(jsonEncode(source)) as Map);
}

String _prettyJson(Object? value) =>
    const JsonEncoder.withIndent('  ').convert(value);
