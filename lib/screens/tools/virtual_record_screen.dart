import 'dart:convert';

import 'package:flutter/material.dart';

import '../../services/tools_api.dart';
import '../../theme/flush_theme.dart';
import '../../widgets/server_file_picker.dart';
import '../../widgets/tool_controls.dart';

class VirtualRecordScreen extends StatefulWidget {
  const VirtualRecordScreen({super.key, required this.api});

  final BaoLiveToolsApi api;

  @override
  State<VirtualRecordScreen> createState() => _VirtualRecordScreenState();
}

class _VirtualRecordScreenState extends State<VirtualRecordScreen> {
  Map<String, dynamic> _config = {};
  bool _loading = true;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Map<String, dynamic> get _virtualRecord {
    final value = _config['virtualRecord'];
    if (value is Map) return Map<String, dynamic>.from(value);
    return {
      'config': <dynamic>[],
      'startTime': DateTime.now().millisecondsSinceEpoch,
    };
  }

  List<Map<String, dynamic>> get _items {
    final value = _virtualRecord['config'];
    if (value is! List) return const [];
    return value
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
  }

  int get _startTime {
    final value = _virtualRecord['startTime'];
    if (value is num) return value.toInt();
    return int.tryParse(value?.toString() ?? '') ??
        DateTime.now().millisecondsSinceEpoch;
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final config = await widget.api.getConfig();
      if (!mounted) return;
      setState(() => _config = _cloneJsonMap(config));
    } catch (e) {
      if (mounted) setState(() => _error = toolErrorMessage(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _saveVirtualRecord(
    Map<String, dynamic> virtualRecord, {
    required String successMessage,
  }) async {
    if (_saving) return;
    final payload = _cloneJsonMap(_config);
    payload['virtualRecord'] = virtualRecord;
    setState(() => _saving = true);
    try {
      await widget.api.saveConfig(payload);
      if (!mounted) return;
      setState(() => _config = payload);
      showToolResult(context, successMessage);
    } catch (e) {
      if (mounted) showToolResult(context, toolErrorMessage(e), error: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _edit([int? index]) async {
    final items = _items;
    final original = index == null
        ? <String, dynamic>{
            'mode': 'normal',
            'id': 'vr-${DateTime.now().microsecondsSinceEpoch}',
            'switch': true,
            'roomId': '',
            'titleRegex': '',
            'roomIdRegex': '',
            'username': '',
            'usernameRegex': '',
            'watchFolder': <String>[],
            'fileMatchRegex': r'\.(mp4|ts|flv|mkv|m4s)$',
            'ignoreFileRegex': '-(弹幕版|后处理)',
            'startTimeAutoMatch': true,
          }
        : _cloneJsonMap(items[index]);
    final existingRoomIds = <String>{
      for (var i = 0; i < items.length; i++)
        if (i != index && items[i]['mode'] != 'advance')
          items[i]['roomId']?.toString() ?? '',
    };
    final result = await Navigator.of(context).push<Map<String, dynamic>>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => _VirtualRecordEditorScreen(
          api: widget.api,
          initial: original,
          existingRoomIds: existingRoomIds,
          startTime: _startTime,
          isNew: index == null,
        ),
      ),
    );
    if (result == null || !mounted) return;

    final virtualRecord = _virtualRecord;
    final nextItems = _items;
    if (index == null) {
      nextItems.add(result);
    } else {
      nextItems[index] = result;
    }
    virtualRecord['config'] = nextItems;
    virtualRecord['startTime'] = _startTime;
    await _saveVirtualRecord(
      virtualRecord,
      successMessage: index == null ? '虚拟录制配置已添加' : '虚拟录制配置已保存',
    );
  }

  Future<void> _delete(int index) async {
    final item = _items[index];
    final name = item['mode'] == 'advance'
        ? item['roomIdRegex']?.toString()
        : item['roomId']?.toString();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('删除虚拟录制配置'),
        content: Text('确定删除“${name?.isNotEmpty == true ? name : '未命名配置'}”吗？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final virtualRecord = _virtualRecord;
    final items = _items..removeAt(index);
    virtualRecord['config'] = items;
    virtualRecord['startTime'] = _startTime;
    await _saveVirtualRecord(virtualRecord, successMessage: '配置已删除');
  }

  Future<void> _setStartTime() async {
    final now = DateTime.now();
    final stored = DateTime.fromMillisecondsSinceEpoch(_startTime);
    final initial = stored.isAfter(now) ? now : stored;
    final date = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2000),
      lastDate: now,
      helpText: '设置监听起始日期',
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(initial),
      helpText: '设置监听起始时间',
    );
    if (time == null || !mounted) return;
    final selected = DateTime(
      date.year,
      date.month,
      date.day,
      time.hour,
      time.minute,
    );
    if (selected.isAfter(DateTime.now())) {
      showToolResult(context, '起始时间不能晚于当前时间', error: true);
      return;
    }
    final virtualRecord = _virtualRecord;
    virtualRecord['config'] = _items;
    virtualRecord['startTime'] = selected.millisecondsSinceEpoch;
    await _saveVirtualRecord(virtualRecord, successMessage: '监听起始时间已更新');
  }

  @override
  Widget build(BuildContext context) {
    final items = _items;
    return ToolPageScaffold(
      title: '虚拟录制',
      subtitle: '监听服务端文件夹并触发 Webhook 处理',
      actions: [
        IconButton(
          tooltip: '添加配置',
          onPressed: _loading || _saving ? null : () => _edit(),
          icon: const Icon(Icons.add),
        ),
      ],
      onRefresh: _saving ? null : _load,
      body: _loading
          ? const Padding(
              padding: EdgeInsets.symmetric(vertical: 100),
              child: Center(child: CircularProgressIndicator()),
            )
          : _error != null
          ? ToolMessage(message: _error!, error: true, onRetry: _load)
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ToolMessage(
                  message:
                      '适用于不支持 Webhook 的录制软件。监听和文件处理均在 biliLive-tools 服务端执行。',
                ),
                Card(
                  margin: const EdgeInsets.symmetric(vertical: 8),
                  child: ListTile(
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 6,
                    ),
                    leading: const Icon(Icons.schedule_outlined),
                    title: const Text('监听起始时间'),
                    subtitle: Text(
                      '${_formatTime(_startTime)}\n此时间之前创建的文件不会被处理',
                    ),
                    isThreeLine: true,
                    trailing: TextButton(
                      onPressed: _saving ? null : _setStartTime,
                      child: const Text('修改'),
                    ),
                  ),
                ),
                if (_saving) const LinearProgressIndicator(minHeight: 2),
                const SizedBox(height: 12),
                if (items.isEmpty)
                  ToolEmpty(
                    message: '尚未添加虚拟录制配置',
                    action: FilledButton.icon(
                      onPressed: _saving ? null : () => _edit(),
                      icon: const Icon(Icons.add),
                      label: const Text('添加配置'),
                    ),
                  )
                else
                  for (var i = 0; i < items.length; i++)
                    _configCard(items[i], i),
                const SizedBox(height: 8),
                if (items.isNotEmpty)
                  OutlinedButton.icon(
                    onPressed: _saving ? null : () => _edit(),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 48),
                    ),
                    icon: const Icon(Icons.add),
                    label: const Text('添加虚拟录制配置'),
                  ),
              ],
            ),
    );
  }

  Widget _configCard(Map<String, dynamic> item, int index) {
    final t = BaoTokens.of(context);
    final advance = item['mode'] == 'advance';
    final enabled = item['switch'] == true;
    final title = advance
        ? '高级模式 · 动态匹配'
        : '普通模式 · ${item['roomId']?.toString().isNotEmpty == true ? item['roomId'] : '未设置房间号'}';
    final folders = item['watchFolder'] is List
        ? (item['watchFolder'] as List).map((e) => e.toString()).toList()
        : <String>[];
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: t.ink1,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  enabled ? '监听中' : '已禁用',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: enabled ? t.emerald : t.orange,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (advance)
              _detail('房间号正则', item['roomIdRegex'])
            else ...[
              _detail('虚拟房间号', item['roomId']),
              _detail('主播名称', item['username']),
            ],
            if (advance) _detail('主播名称正则', item['usernameRegex']),
            _detail('标题正则', item['titleRegex']),
            _detail('文件匹配', item['fileMatchRegex'], empty: '默认'),
            _detail('文件忽略', item['ignoreFileRegex'], empty: '默认'),
            const SizedBox(height: 6),
            Text('监听文件夹', style: TextStyle(fontSize: 12, color: t.ink3)),
            const SizedBox(height: 5),
            if (folders.isEmpty)
              Text('未设置监听文件夹', style: TextStyle(fontSize: 13, color: t.orange))
            else
              for (final folder in folders)
                Padding(
                  padding: const EdgeInsets.only(bottom: 5),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(Icons.folder_outlined, size: 17, color: t.blue),
                      const SizedBox(width: 7),
                      Expanded(
                        child: SelectableText(
                          folder,
                          style: TextStyle(
                            fontSize: 13,
                            height: 1.4,
                            color: t.ink2,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            const Divider(height: 20),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton.icon(
                  onPressed: _saving ? null : () => _delete(index),
                  icon: const Icon(Icons.delete_outline, size: 19),
                  label: const Text('删除'),
                ),
                const SizedBox(width: 8),
                FilledButton.tonalIcon(
                  onPressed: _saving ? null : () => _edit(index),
                  icon: const Icon(Icons.edit_outlined, size: 18),
                  label: const Text('编辑'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _detail(String label, Object? value, {String empty = '未设置'}) {
    final t = BaoTokens.of(context);
    final text = value?.toString() ?? '';
    return Padding(
      padding: const EdgeInsets.only(bottom: 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 86,
            child: Text(label, style: TextStyle(fontSize: 12, color: t.ink3)),
          ),
          Expanded(
            child: SelectableText(
              text.isEmpty ? empty : text,
              style: TextStyle(fontSize: 13, height: 1.4, color: t.ink2),
            ),
          ),
        ],
      ),
    );
  }
}

class _VirtualRecordEditorScreen extends StatefulWidget {
  const _VirtualRecordEditorScreen({
    required this.api,
    required this.initial,
    required this.existingRoomIds,
    required this.startTime,
    required this.isNew,
  });

  final BaoLiveToolsApi api;
  final Map<String, dynamic> initial;
  final Set<String> existingRoomIds;
  final int startTime;
  final bool isNew;

  @override
  State<_VirtualRecordEditorScreen> createState() =>
      _VirtualRecordEditorScreenState();
}

class _VirtualRecordEditorScreenState
    extends State<_VirtualRecordEditorScreen> {
  late final TextEditingController _roomId;
  late final TextEditingController _roomIdRegex;
  late final TextEditingController _username;
  late final TextEditingController _usernameRegex;
  late final TextEditingController _titleRegex;
  late final TextEditingController _fileMatchRegex;
  late final TextEditingController _ignoreFileRegex;
  final _folderPath = TextEditingController();
  late String _mode;
  late bool _enabled;
  late bool _autoMatch;
  late List<String> _folders;
  bool _testing = false;
  String? _formError;

  @override
  void initState() {
    super.initState();
    final initial = widget.initial;
    _mode = initial['mode'] == 'advance' ? 'advance' : 'normal';
    _enabled = initial['switch'] != false;
    _autoMatch = initial['startTimeAutoMatch'] == true;
    _folders = initial['watchFolder'] is List
        ? (initial['watchFolder'] as List).map((e) => e.toString()).toList()
        : <String>[];
    _roomId = TextEditingController(text: _text(initial['roomId']));
    _roomIdRegex = TextEditingController(text: _text(initial['roomIdRegex']));
    _username = TextEditingController(text: _text(initial['username']));
    _usernameRegex = TextEditingController(
      text: _text(initial['usernameRegex']),
    );
    _titleRegex = TextEditingController(text: _text(initial['titleRegex']));
    _fileMatchRegex = TextEditingController(
      text: _text(initial['fileMatchRegex']),
    );
    _ignoreFileRegex = TextEditingController(
      text: _text(initial['ignoreFileRegex']),
    );
  }

  @override
  void dispose() {
    _roomId.dispose();
    _roomIdRegex.dispose();
    _username.dispose();
    _usernameRegex.dispose();
    _titleRegex.dispose();
    _fileMatchRegex.dispose();
    _ignoreFileRegex.dispose();
    _folderPath.dispose();
    super.dispose();
  }

  bool get _canTest {
    final identity = _mode == 'normal' ? _roomId.text : _roomIdRegex.text;
    return identity.trim().isNotEmpty && _folders.isNotEmpty && !_testing;
  }

  void _changeMode(String mode) {
    if (mode == 'normal' && _folders.length > 1) {
      setState(() => _formError = '普通模式仅支持一个监听文件夹，请先移除多余目录');
      return;
    }
    setState(() {
      _mode = mode;
      _formError = null;
    });
  }

  Future<void> _pickFolder() async {
    final path = await pickServerDirectory(
      context,
      widget.api,
      title: '选择监听文件夹',
      initialPath: _folderPath.text.trim().isEmpty
          ? (_folders.isEmpty ? null : _folders.first)
          : _folderPath.text.trim(),
    );
    if (path != null && mounted) {
      setState(() => _folderPath.text = path);
    }
  }

  void _addFolder() {
    final path = _folderPath.text.trim();
    if (path.isEmpty) return;
    if (_folders.contains(path)) {
      setState(() => _formError = '该监听文件夹已存在');
      return;
    }
    if (_mode == 'normal' && _folders.isNotEmpty) {
      setState(() => _formError = '普通模式下只能添加一个监听文件夹');
      return;
    }
    setState(() {
      _folders.add(path);
      _folderPath.clear();
      _formError = null;
    });
  }

  Map<String, dynamic> _buildConfig({bool forceEnabled = false}) {
    final result = _cloneJsonMap(widget.initial);
    result.addAll({
      'mode': _mode,
      'id': widget.initial['id']?.toString().isNotEmpty == true
          ? widget.initial['id']
          : 'vr-${DateTime.now().microsecondsSinceEpoch}',
      'switch': forceEnabled ? true : _enabled,
      'roomId': _roomId.text.trim(),
      'titleRegex': _titleRegex.text,
      'roomIdRegex': _roomIdRegex.text,
      'username': _username.text,
      'usernameRegex': _usernameRegex.text,
      'watchFolder': List<String>.from(_folders),
      'fileMatchRegex': _fileMatchRegex.text,
      'ignoreFileRegex': _ignoreFileRegex.text,
      'startTimeAutoMatch': _autoMatch,
    });
    return result;
  }

  bool _validate({required bool checkDuplicate}) {
    String? error;
    if (_mode == 'normal' && _roomId.text.trim().isEmpty) {
      error = '请输入虚拟房间号';
    } else if (_mode == 'advance' && _roomIdRegex.text.trim().isEmpty) {
      error = '请输入房间号正则表达式';
    } else if (_folders.isEmpty) {
      error = '请至少添加一个监听文件夹';
    } else if (_mode == 'normal' && _folders.length > 1) {
      error = '普通模式下只能添加一个监听文件夹';
    } else if (checkDuplicate &&
        _mode == 'normal' &&
        widget.existingRoomIds.contains(_roomId.text.trim())) {
      error = '虚拟房间号已存在，请使用不同的房间号';
    }
    setState(() => _formError = error);
    return error == null;
  }

  Future<void> _test() async {
    if (!_validate(checkDuplicate: false)) return;
    setState(() => _testing = true);
    try {
      final result = await widget.api.testVirtualRecord(
        _buildConfig(forceEnabled: true),
        _folders.first,
        startTime: widget.startTime,
      );
      if (!mounted) return;
      final files = result['files'];
      final count = files is List ? files.length : 0;
      showToolResult(context, count == 0 ? '未找到符合条件的文件' : '找到 $count 个符合条件的文件');
      await showDialog<void>(
        context: context,
        builder: (_) => _VirtualRecordTestResultDialog(result: result),
      );
    } catch (e) {
      if (mounted) {
        showToolResult(context, '验证失败：${toolErrorMessage(e)}', error: true);
      }
    } finally {
      if (mounted) setState(() => _testing = false);
    }
  }

  void _save() {
    if (!_validate(checkDuplicate: true)) return;
    Navigator.of(context).pop(_buildConfig());
  }

  @override
  Widget build(BuildContext context) {
    final t = BaoTokens.of(context);
    return Scaffold(
      backgroundColor: t.pageBg,
      appBar: AppBar(title: Text('${widget.isNew ? '添加' : '编辑'}虚拟录制配置')),
      body: SafeArea(
        top: false,
        child: SingleChildScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ToolSwitchRow(
                title: '启用监听',
                subtitle: '关闭后保留配置，但不处理新文件',
                value: _enabled,
                onChanged: _testing
                    ? (_) {}
                    : (value) => setState(() => _enabled = value),
              ),
              const SizedBox(height: 8),
              Text('匹配模式', style: TextStyle(fontSize: 12, color: t.ink2)),
              const SizedBox(height: 8),
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(
                    value: 'normal',
                    icon: Icon(Icons.push_pin_outlined),
                    label: Text('普通模式'),
                  ),
                  ButtonSegment(
                    value: 'advance',
                    icon: Icon(Icons.manage_search_outlined),
                    label: Text('高级模式'),
                  ),
                ],
                selected: {_mode},
                onSelectionChanged: _testing
                    ? null
                    : (value) => _changeMode(value.first),
              ),
              Padding(
                padding: const EdgeInsets.only(top: 8, bottom: 8),
                child: Text(
                  _mode == 'normal'
                      ? '固定虚拟房间号，仅监听一个文件夹。'
                      : '使用正则从文件名提取房间号和主播，可监听多个文件夹；房间号匹配失败的文件会被跳过。',
                  style: TextStyle(fontSize: 12, height: 1.5, color: t.ink3),
                ),
              ),
              if (_mode == 'normal') ...[
                ToolTextField(
                  label: '虚拟房间号 *',
                  controller: _roomId,
                  hint: '用于区分不同录制配置',
                  helper: '相当于直播房间号，普通模式下不可与其他配置重复',
                  enabled: !_testing,
                  onChanged: (_) => setState(() => _formError = null),
                ),
                ToolTextField(
                  label: '主播名称',
                  controller: _username,
                  hint: '可选，设置固定主播名称',
                  enabled: !_testing,
                ),
              ] else ...[
                ToolTextField(
                  label: '房间号正则 *',
                  controller: _roomIdRegex,
                  hint: '从文件名中提取房间号',
                  helper: '匹配失败的文件将被跳过',
                  enabled: !_testing,
                  onChanged: (_) => setState(() => _formError = null),
                ),
                ToolTextField(
                  label: '主播名称正则',
                  controller: _usernameRegex,
                  hint: '可选，从文件名中提取主播名称',
                  enabled: !_testing,
                ),
              ],
              ToolTextField(
                label: '标题正则',
                controller: _titleRegex,
                hint: '可选，从文件名中提取标题',
                helper: '作为 Webhook 中的标题预设占位',
                enabled: !_testing,
              ),
              ToolTextField(
                label: '文件匹配规则',
                controller: _fileMatchRegex,
                hint: r'\.(mp4|ts|flv|mkv|m4s)$',
                helper: '仅处理匹配的文件。Webhook 转 MP4 可能导致文件重复处理，请同时配置忽略规则。',
                enabled: !_testing,
              ),
              ToolTextField(
                label: '文件忽略规则',
                controller: _ignoreFileRegex,
                hint: '-(弹幕版|后处理)',
                helper: '匹配的文件不会被处理',
                enabled: !_testing,
              ),
              ToolSwitchRow(
                title: '自动匹配开始时间',
                subtitle: '开启后从文件名提取；关闭后使用文件创建时间',
                value: _autoMatch,
                onChanged: _testing
                    ? (_) {}
                    : (value) => setState(() => _autoMatch = value),
              ),
              const Divider(height: 26),
              Text(
                '监听文件夹 *',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: t.ink1,
                ),
              ),
              const SizedBox(height: 5),
              Text(
                _mode == 'normal'
                    ? '普通模式最多添加一个服务端目录'
                    : '高级模式可添加多个服务端目录，验证时只检查第一个目录',
                style: TextStyle(fontSize: 12, color: t.ink3),
              ),
              const SizedBox(height: 8),
              for (var i = 0; i < _folders.length; i++)
                Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  decoration: BoxDecoration(
                    color: t.rowHover,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: t.line),
                  ),
                  child: Row(
                    children: [
                      const SizedBox(width: 12),
                      Icon(Icons.folder_outlined, size: 20, color: t.blue),
                      const SizedBox(width: 8),
                      Expanded(
                        child: SelectableText(
                          _folders[i],
                          style: TextStyle(
                            fontSize: 13,
                            height: 1.4,
                            color: t.ink2,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: '移除文件夹',
                        onPressed: _testing
                            ? null
                            : () => setState(() {
                                _folders.removeAt(i);
                                _formError = null;
                              }),
                        icon: const Icon(Icons.close, size: 20),
                      ),
                    ],
                  ),
                ),
              ToolPathField(
                label: '文件夹路径',
                controller: _folderPath,
                hint: '选择或输入服务端绝对路径',
                browseLabel: '浏览',
                enabled: !_testing,
                onBrowse: _pickFolder,
              ),
              Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton.icon(
                  onPressed: _testing ? null : _addFolder,
                  icon: const Icon(Icons.add),
                  label: const Text('添加文件夹'),
                ),
              ),
              if (_formError != null)
                ToolMessage(message: _formError!, error: true),
              ToolMessage(message: '验证不会修改配置或执行文件处理，仅列出第一个监听目录中符合规则的现有文件。'),
            ],
          ),
        ),
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: Container(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
          decoration: BoxDecoration(
            color: t.canvas,
            border: Border(top: BorderSide(color: t.line)),
          ),
          child: Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _canTest ? _test : null,
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 48),
                  ),
                  icon: _testing
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.fact_check_outlined),
                  label: Text(_testing ? '验证中' : '验证'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: FilledButton.icon(
                  onPressed: _testing ? null : _save,
                  style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
                  icon: const Icon(Icons.save_outlined),
                  label: const Text('保存配置'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _VirtualRecordTestResultDialog extends StatelessWidget {
  const _VirtualRecordTestResultDialog({required this.result});

  final Map<String, dynamic> result;

  @override
  Widget build(BuildContext context) {
    final rawFiles = result['files'];
    final files = rawFiles is List
        ? rawFiles
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList()
        : <Map<String, dynamic>>[];
    final height = MediaQuery.sizeOf(context).height * .55;
    return AlertDialog(
      title: Text('验证结果${files.isEmpty ? '' : '（${files.length} 个文件）'}'),
      content: SizedBox(
        width: double.maxFinite,
        height: height,
        child: files.isEmpty
            ? const ToolEmpty(message: '未找到符合条件的文件\n请检查目录、起始时间和匹配规则')
            : ListView.separated(
                itemCount: files.length,
                separatorBuilder: (_, _) => const Divider(height: 18),
                itemBuilder: (context, index) {
                  final file = files[index];
                  final startTime = file['startTimeMs'] is num
                      ? (file['startTimeMs'] as num).toInt()
                      : int.tryParse(file['startTimeMs']?.toString() ?? '') ??
                            0;
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SelectableText(
                        _text(file['filename']).isEmpty
                            ? '未命名文件'
                            : _text(file['filename']),
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (_text(file['path']).isNotEmpty) ...[
                        const SizedBox(height: 4),
                        SelectableText(
                          _text(file['path']),
                          style: TextStyle(
                            fontSize: 12,
                            color: BaoTokens.of(context).ink3,
                          ),
                        ),
                      ],
                      const SizedBox(height: 8),
                      _resultLine('房间号', _text(file['roomId']), '未知'),
                      _resultLine('主播', _text(file['username']), '未知主播'),
                      _resultLine('标题', _text(file['title']), '未知标题'),
                      _resultLine(
                        '开始时间',
                        startTime > 0 ? _formatTime(startTime) : '',
                        '未知',
                      ),
                    ],
                  );
                },
              ),
      ),
      actions: [
        FilledButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('关闭'),
        ),
      ],
    );
  }

  Widget _resultLine(String label, String value, String empty) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 3),
      child: Text(
        '$label：${value.isEmpty ? empty : value}',
        style: const TextStyle(fontSize: 13, height: 1.4),
      ),
    );
  }
}

Map<String, dynamic> _cloneJsonMap(Map<String, dynamic> value) {
  return Map<String, dynamic>.from(jsonDecode(jsonEncode(value)) as Map);
}

String _text(Object? value) => value?.toString() ?? '';

String _formatTime(int timestamp) {
  if (timestamp <= 0) return '未设置';
  final value = DateTime.fromMillisecondsSinceEpoch(timestamp);
  String two(int part) => part.toString().padLeft(2, '0');
  return '${value.year}-${two(value.month)}-${two(value.day)} '
      '${two(value.hour)}:${two(value.minute)}';
}
