import 'dart:convert';

import 'package:flutter/material.dart';

import '../../models/tool_models.dart';
import '../../services/tools_api.dart';
import '../../theme/flush_theme.dart';
import '../../widgets/tool_controls.dart';

class PresetsScreen extends StatefulWidget {
  const PresetsScreen({super.key, required this.api});

  final BaoLiveToolsApi api;

  @override
  State<PresetsScreen> createState() => _PresetsScreenState();
}

class _PresetsScreenState extends State<PresetsScreen> {
  static const _categories = [
    _PresetCategory('danmu', '弹幕'),
    _PresetCategory('ffmpeg', 'FFmpeg'),
    _PresetCategory('video', 'B站投稿'),
    _PresetCategory('subtitle-style', '字幕样式'),
  ];

  int _categoryIndex = 0;
  int _requestId = 0;
  List<ToolPreset> _presets = const [];
  bool _loading = true;
  bool _busy = false;
  String? _error;

  _PresetCategory get _category => _categories[_categoryIndex];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final request = ++_requestId;
    final kind = _category.kind;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final presets = await widget.api.getPresets(kind);
      if (!mounted || request != _requestId) return;
      setState(() => _presets = presets);
    } catch (e) {
      if (!mounted || request != _requestId) return;
      setState(() {
        _presets = const [];
        _error = toolErrorMessage(e);
      });
    } finally {
      if (mounted && request == _requestId) {
        setState(() => _loading = false);
      }
    }
  }

  void _selectCategory(int index) {
    if (index == _categoryIndex || _busy) return;
    setState(() => _categoryIndex = index);
    _load();
  }

  Future<void> _create() => _openEditor(null);

  Future<void> _copy(ToolPreset preset) => _openEditor(preset, copy: true);

  Future<void> _openEditor(ToolPreset? preset, {bool copy = false}) async {
    final isNew = preset == null || copy;
    final draft = ToolPreset(
      id: isNew ? '' : preset.id,
      name: preset == null
          ? '新建${_category.label}预设'
          : copy
          ? '${preset.name} 副本'
          : preset.name,
      config: preset == null
          ? _defaultPresetConfig(_category.kind)
          : _cloneJsonMap(preset.config),
    );
    final result = await showModalBottomSheet<ToolPreset>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: BaoTokens.of(context).canvas,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (_) => FractionallySizedBox(
        heightFactor: .94,
        child: _PresetEditor(
          title: preset == null
              ? '新增${_category.label}预设'
              : copy
              ? '复制预设'
              : '编辑预设',
          preset: draft,
        ),
      ),
    );
    if (result == null || !mounted) return;

    setState(() => _busy = true);
    try {
      await widget.api.savePreset(_category.kind, result, isNew: isNew);
      if (!mounted) return;
      showToolResult(context, isNew ? '预设已新增' : '预设已保存');
      await _load();
    } catch (e) {
      if (mounted) showToolResult(context, toolErrorMessage(e), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _delete(ToolPreset preset) async {
    if (preset.id == 'default' || preset.id.startsWith('b_')) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('删除预设'),
        content: Text('确定删除“${preset.name}”吗？此操作无法撤销。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: BaoTokens.of(context).red,
            ),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _busy = true);
    try {
      await widget.api.deletePreset(_category.kind, preset.id);
      if (!mounted) return;
      showToolResult(context, '预设已删除');
      await _load();
    } catch (e) {
      if (mounted) showToolResult(context, toolErrorMessage(e), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = BaoTokens.of(context);
    return ToolPageScaffold(
      title: '预设管理',
      subtitle: '编辑完整配置，快捷输入不会丢弃其他字段',
      scrollable: false,
      actions: [
        IconButton(
          tooltip: '新增预设',
          onPressed: _busy ? null : _create,
          icon: const Icon(Icons.add_rounded),
        ),
        const SizedBox(width: 4),
      ],
      body: Column(
        children: [
          SizedBox(
            height: 52,
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 8),
              child: Row(
                children: [
                  for (var i = 0; i < _categories.length; i++) ...[
                    ChoiceChip(
                      label: Text(_categories[i].label),
                      selected: i == _categoryIndex,
                      onSelected: _busy ? null : (_) => _selectCategory(i),
                      selectedColor: t.navActive.withValues(alpha: .12),
                      labelStyle: TextStyle(
                        color: i == _categoryIndex ? t.navActive : t.ink2,
                        fontWeight: i == _categoryIndex
                            ? FontWeight.w600
                            : FontWeight.w400,
                      ),
                      side: BorderSide(
                        color: i == _categoryIndex ? t.navActive : t.lineStrong,
                      ),
                    ),
                    if (i != _categories.length - 1) const SizedBox(width: 8),
                  ],
                ],
              ),
            ),
          ),
          if (_busy) const LinearProgressIndicator(minHeight: 2),
          Expanded(child: _buildContent()),
        ],
      ),
    );
  }

  Widget _buildContent() {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) {
      return RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(20),
          children: [
            const SizedBox(height: 80),
            ToolMessage(message: _error!, error: true, onRetry: _load),
          ],
        ),
      );
    }
    if (_presets.isEmpty) {
      return RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            const SizedBox(height: 72),
            ToolEmpty(
              message: '暂无${_category.label}预设\n可新增一个完整 JSON 配置',
              action: FilledButton.icon(
                onPressed: _busy ? null : _create,
                icon: const Icon(Icons.add),
                label: const Text('新增预设'),
              ),
            ),
          ],
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView.separated(
        physics: const AlwaysScrollableScrollPhysics(),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
        itemCount: _presets.length,
        separatorBuilder: (_, _) => const SizedBox(height: 4),
        itemBuilder: (context, index) => _buildPresetTile(_presets[index]),
      ),
    );
  }

  Widget _buildPresetTile(ToolPreset preset) {
    final t = BaoTokens.of(context);
    final deletable = preset.id != 'default' && !preset.id.startsWith('b_');
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 12),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: t.line)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  preset.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: t.ink1,
                  ),
                ),
              ),
              if (preset.id == 'default' || preset.id.startsWith('b_')) ...[
                const SizedBox(width: 8),
                Text('内置', style: TextStyle(fontSize: 11, color: t.ink3)),
              ],
            ],
          ),
          const SizedBox(height: 4),
          Text(
            '${preset.id.isEmpty ? '未分配 ID' : preset.id} · ${preset.config.length} 项配置',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 12, color: t.ink3),
          ),
          Wrap(
            spacing: 4,
            runSpacing: 0,
            children: [
              TextButton.icon(
                onPressed: _busy ? null : () => _openEditor(preset),
                icon: const Icon(Icons.edit_outlined, size: 18),
                label: const Text('编辑'),
              ),
              TextButton.icon(
                onPressed: _busy ? null : () => _copy(preset),
                icon: const Icon(Icons.copy_outlined, size: 18),
                label: const Text('复制'),
              ),
              TextButton.icon(
                onPressed: _busy || !deletable ? null : () => _delete(preset),
                icon: const Icon(Icons.delete_outline, size: 18),
                label: Text(deletable ? '删除' : '不可删除'),
                style: TextButton.styleFrom(
                  foregroundColor: deletable ? t.red : t.ink3,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _PresetEditor extends StatefulWidget {
  const _PresetEditor({required this.title, required this.preset});

  final String title;
  final ToolPreset preset;

  @override
  State<_PresetEditor> createState() => _PresetEditorState();
}

class _PresetEditorState extends State<_PresetEditor> {
  static const _quickFields = [
    _QuickField('title', '稿件标题'),
    _QuickField('desc', '稿件简介', multiline: true),
    _QuickField('fontname', '弹幕字体'),
    _QuickField('fontsize', '弹幕字号', number: true),
    _QuickField('fontName', '字幕字体'),
    _QuickField('fontSize', '字幕字号', number: true),
    _QuickField('encoder', '视频编码器'),
    _QuickField('preset', '编码速度预设'),
    _QuickField('crf', 'CRF 质量因子', number: true),
  ];

  late final TextEditingController _name;
  late final TextEditingController _json;
  late Map<String, dynamic> _config;
  final _quickControllers = <String, TextEditingController>{};
  final _quickErrors = <String, String>{};
  String? _nameError;
  String? _jsonError;

  @override
  void initState() {
    super.initState();
    _name = TextEditingController(text: widget.preset.name);
    _config = _cloneJsonMap(widget.preset.config);
    _json = TextEditingController(text: _prettyJson(_config));
    _resetQuickControllers();
  }

  @override
  void dispose() {
    _name.dispose();
    _json.dispose();
    _disposeQuickControllers();
    super.dispose();
  }

  void _disposeQuickControllers() {
    for (final controller in _quickControllers.values) {
      controller.dispose();
    }
    _quickControllers.clear();
  }

  void _resetQuickControllers() {
    _disposeQuickControllers();
    for (final field in _quickFields) {
      final value = _config[field.key];
      if (value is String ||
          value is num ||
          value == null && _config.containsKey(field.key)) {
        _quickControllers[field.key] = TextEditingController(
          text: value?.toString() ?? '',
        );
      }
    }
    _quickErrors.clear();
  }

  Map<String, dynamic>? _readJson() {
    try {
      final decoded = jsonDecode(_json.text);
      if (decoded is! Map) {
        throw const FormatException('配置根节点必须是 JSON 对象（{...}）');
      }
      return Map<String, dynamic>.from(decoded);
    } on FormatException catch (e) {
      setState(() => _jsonError = e.message);
      return null;
    }
  }

  void _format() {
    final config = _readJson();
    if (config == null) return;
    setState(() {
      _config = config;
      _json.text = _prettyJson(config);
      _jsonError = null;
      _resetQuickControllers();
    });
  }

  void _updateQuickField(_QuickField field, String text) {
    dynamic value = text;
    if (field.number) {
      final parsed = num.tryParse(text.trim());
      if (parsed == null) {
        setState(() => _quickErrors[field.key] = '请输入有效数字');
        return;
      }
      final old = _config[field.key];
      value = old is int ? parsed.toInt() : parsed;
      if (old is int && parsed != parsed.roundToDouble()) {
        setState(() => _quickErrors[field.key] = '此字段需要整数');
        return;
      }
    }
    setState(() {
      _quickErrors.remove(field.key);
      _config[field.key] = value;
      _json.text = _prettyJson(_config);
      _jsonError = null;
    });
  }

  void _save() {
    final name = _name.text.trim();
    if (name.isEmpty) {
      setState(() => _nameError = '请输入预设名称');
      return;
    }
    if (_quickErrors.isNotEmpty) {
      showToolResult(context, '请先修正快捷输入中的数字格式', error: true);
      return;
    }
    final config = _readJson();
    if (config == null) return;
    Navigator.of(
      context,
    ).pop(ToolPreset(id: widget.preset.id, name: name, config: config));
  }

  @override
  Widget build(BuildContext context) {
    final t = BaoTokens.of(context);
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
        children: [
          const SizedBox(height: 10),
          Container(
            width: 34,
            height: 4,
            decoration: BoxDecoration(
              color: t.lineStrong,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 4, 16, 4),
            child: Row(
              children: [
                IconButton(
                  tooltip: '关闭',
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close),
                ),
                Expanded(
                  child: Text(
                    widget.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: SingleChildScrollView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ToolTextField(
                    label: '预设名称',
                    controller: _name,
                    hint: '请输入名称',
                    onChanged: (_) {
                      if (_nameError != null) {
                        setState(() => _nameError = null);
                      }
                    },
                  ),
                  if (_nameError != null)
                    Text(
                      _nameError!,
                      style: TextStyle(fontSize: 12, color: t.red),
                    ),
                  if (_quickControllers.isNotEmpty)
                    ToolSection(
                      title: '常用字段快捷输入',
                      description: '修改会同步到完整 JSON，其他配置原样保留',
                      children: [
                        for (final field in _quickFields)
                          if (_quickControllers.containsKey(field.key)) ...[
                            ToolTextField(
                              label: '${field.label}（${field.key}）',
                              controller: _quickControllers[field.key]!,
                              keyboardType: field.number
                                  ? const TextInputType.numberWithOptions(
                                      decimal: true,
                                      signed: true,
                                    )
                                  : null,
                              maxLines: field.multiline ? 3 : 1,
                              onChanged: (text) =>
                                  _updateQuickField(field, text),
                            ),
                            if (_quickErrors[field.key] != null)
                              Text(
                                _quickErrors[field.key]!,
                                style: TextStyle(fontSize: 12, color: t.red),
                              ),
                          ],
                      ],
                    ),
                  ToolSection(
                    title: '完整 JSON 配置',
                    description: '根节点必须为对象；保存时提交此处解析后的全部字段',
                    children: [
                      ToolTextField(
                        label: '配置内容',
                        controller: _json,
                        maxLines: 14,
                        hint: '{ }',
                        onChanged: (_) {
                          if (_jsonError != null) {
                            setState(() => _jsonError = null);
                          }
                        },
                      ),
                      if (_jsonError != null)
                        ToolMessage(message: _jsonError!, error: true),
                      Align(
                        alignment: Alignment.centerRight,
                        child: OutlinedButton.icon(
                          onPressed: _format,
                          icon: const Icon(Icons.data_object, size: 18),
                          label: const Text('格式化并校验 JSON'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          Container(
            padding: const EdgeInsets.fromLTRB(20, 10, 20, 12),
            decoration: BoxDecoration(
              color: t.canvas,
              border: Border(top: BorderSide(color: t.lineStrong)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('取消'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton.icon(
                    onPressed: _save,
                    icon: const Icon(Icons.save_outlined, size: 19),
                    label: const Text('保存预设'),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _PresetCategory {
  const _PresetCategory(this.kind, this.label);

  final String kind;
  final String label;
}

class _QuickField {
  const _QuickField(
    this.key,
    this.label, {
    this.number = false,
    this.multiline = false,
  });

  final String key;
  final String label;
  final bool number;
  final bool multiline;
}

Map<String, dynamic> _cloneJsonMap(Map<String, dynamic> source) {
  return Map<String, dynamic>.from(jsonDecode(jsonEncode(source)) as Map);
}

String _prettyJson(Object? value) =>
    const JsonEncoder.withIndent('  ').convert(value);

Map<String, dynamic> _defaultPresetConfig(String kind) {
  switch (kind) {
    case 'danmu':
      return {
        'resolution': [1920, 1080],
        'scrolltime': 12.0,
        'fixtime': 5.0,
        'density': 0,
        'customDensity': 50,
        'fontname': 'Microsoft YaHei',
        'fontsize': 40,
        'opacity100': 100,
        'outline': 1.0,
        'outline-blur': 0,
        'outline-opacity-percentage': 100,
        'shadow': 0.0,
        'displayarea': 1.0,
        'scrollarea': .7,
        'bold': false,
        'showusernames': false,
        'saveblocked': true,
        'showmsgbox': false,
        'msgboxsize': [500, 1080],
        'msgboxpos': [20, 0],
        'msgboxfontsize': 38,
        'msgboxduration': 10.0,
        'giftminprice': 10.0,
        'blockmode': <String>[],
        'statmode': <String>[],
        'resolutionResponsive': false,
        'fontSizeResponsive': false,
        'fontSizeResponsiveParams': [
          [1080, 40],
          [1620, 56],
        ],
        'blacklist': '',
        'filterFunction': '',
        'blacklist-regex': false,
        'line-spacing': 0,
        'top-margin': 0,
        'bottom-margin': 0,
        'timeshift': 0,
      };
    case 'ffmpeg':
      return {
        'encoder': 'libx264',
        'bitrateControl': 'CRF',
        'crf': 23,
        'preset': 'fast',
        'audioCodec': 'copy',
        'resetResolution': false,
        'resolutionWidth': 2880,
        'resolutionHeight': 1620,
        'encoderThreads': -1,
        'addTimestamp': false,
        'extraOptions': '',
        'vf': '',
      };
    case 'video':
      return {
        'title': '',
        'seasonTitleTemplate': '{{mediaTitle}}',
        'desc': '',
        'dolby': 0,
        'hires': 0,
        'copyright': 1,
        'tag': ['biliLive-tools'],
        'tid': 138,
        'source': '',
        'dynamic': '',
        'cover': '',
        'noReprint': 0,
        'watermark': 0,
        'openElec': 0,
        'closeDanmu': 0,
        'closeReply': 0,
        'selectiionReply': 0,
        'recreate': -1,
        'no_disturbance': 0,
        'autoComment': false,
        'commentTop': false,
        'comment': '',
        'topic_name': null,
        'is_only_self': 0,
        'space_hidden': 2,
      };
    case 'subtitle-style':
      return {
        'fontName': null,
        'fontSize': 22,
        'primaryColour': '#FFFFFF',
        'outlineColour': '#000000',
        'backColour': '#000000',
        'bold': 0,
        'italic': 0,
        'underline': 0,
        'outline': 1,
        'shadow': 0,
        'alignment': 2,
        'marginL': 20,
        'marginR': 20,
        'marginV': 0,
      };
    default:
      return <String, dynamic>{};
  }
}
