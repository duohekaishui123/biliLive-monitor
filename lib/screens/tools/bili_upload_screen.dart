import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../../models/baolive_models.dart';
import '../../models/tool_models.dart';
import '../../services/api_client.dart';
import '../../services/tools_api.dart';
import '../../widgets/server_file_picker.dart';
import '../../widgets/tool_controls.dart';
import 'bili_archive_picker.dart';
import 'media_form.dart';

class BiliUploadScreen extends StatefulWidget {
  const BiliUploadScreen({
    super.key,
    required this.api,
    required this.accounts,
    required this.onOpenQueue,
  });

  final BaoLiveToolsApi api;
  final List<PlatformUser> accounts;
  final VoidCallback onOpenQueue;

  @override
  State<BiliUploadScreen> createState() => _BiliUploadScreenState();
}

class _BiliUploadScreenState extends State<BiliUploadScreen> {
  final List<ServerFileItem> _videos = [];
  final Map<String, TextEditingController> _partNames = {};
  final _uid = TextEditingController();
  final _vid = TextEditingController();
  final _title = TextEditingController();
  final _desc = TextEditingController();
  final _tag = TextEditingController();
  final _tid = TextEditingController(text: '27');
  final _source = TextEditingController(text: '网络');
  final _dynamic = TextEditingController();
  final _cover = TextEditingController();
  List<ToolPreset> _presets = const [];
  String? _presetId;
  bool _loadingPresets = true;
  String? _error;
  int _copyright = 1;
  bool _dolby = false;
  bool _hires = false;
  bool _noReprint = false;
  bool _watermark = false;
  bool _openElec = false;
  bool _closeDanmu = false;
  bool _closeReply = false;
  bool _removeOrigin = false;
  bool _submitting = false;
  bool _uploadingCover = false;

  @override
  void initState() {
    super.initState();
    if (widget.accounts.isNotEmpty) {
      _uid.text = widget.accounts.first.uid.toString();
    }
    for (final controller in [
      _uid,
      _vid,
      _title,
      _desc,
      _tag,
      _tid,
      _source,
      _dynamic,
      _cover,
    ]) {
      controller.addListener(_onFormChanged);
    }
    _loadPresets();
  }

  void _onFormChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    for (final controller in [
      _uid,
      _vid,
      _title,
      _desc,
      _tag,
      _tid,
      _source,
      _dynamic,
      _cover,
    ]) {
      controller.dispose();
    }
    for (final controller in _partNames.values) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _loadPresets() async {
    setState(() {
      _loadingPresets = true;
      _error = null;
    });
    try {
      final presets = await widget.api.getPresets('video');
      if (!mounted) return;
      setState(() {
        _presets = presets;
        final id = presets.any((e) => e.id == 'default')
            ? 'default'
            : (presets.isEmpty ? null : presets.first.id);
        _applyPreset(id);
      });
    } catch (e) {
      if (mounted) setState(() => _error = toolErrorMessage(e));
    } finally {
      if (mounted) setState(() => _loadingPresets = false);
    }
  }

  void _applyPreset(String? id) {
    _presetId = id;
    final preset = _selectedPreset;
    if (preset == null) return;
    final config = preset.config;
    _title.text = (config['title'] ?? '').toString();
    _desc.text = (config['desc'] ?? '').toString();
    _tag.text = (config['tag'] ?? '').toString();
    _tid.text = (config['tid'] ?? 27).toString();
    _source.text = (config['source'] ?? '网络').toString();
    _dynamic.text = (config['dynamic'] ?? '').toString();
    _cover.text = (config['cover'] ?? '').toString();
    _copyright = (config['copyright'] as num?)?.toInt() ?? 1;
    _dolby = config['dolby'] == true;
    _hires = config['hires'] == true;
    _noReprint = config['noReprint'] == true;
    _watermark = config['watermark'] == true;
    _openElec = config['openElec'] == true;
    _closeDanmu = config['closeDanmu'] == true;
    _closeReply = config['closeReply'] == true;
  }

  ToolPreset? get _selectedPreset {
    for (final preset in _presets) {
      if (preset.id == _presetId) return preset;
    }
    return null;
  }

  Future<void> _pickVideos() async {
    final result = await showServerFilePicker(
      context,
      widget.api,
      title: '选择投稿视频（按选择顺序作为分P）',
      extensions: const ['mp4', 'flv', 'mkv', 'mov', 'ts', 'avi', 'webm'],
      multiSelect: true,
    );
    if (result == null || !mounted) return;
    setState(() {
      for (final file in result) {
        if (_videos.any((e) => e.path == file.path)) continue;
        _videos.add(file);
        _partNames[file.path] = TextEditingController(
          text: fileBaseName(file.name),
        )..addListener(_onFormChanged);
      }
    });
  }

  Future<void> _pickArchive() async {
    final uid = int.tryParse(_uid.text.trim());
    if (uid == null) {
      showToolResult(context, '请先填写有效的投稿账号 UID', error: true);
      return;
    }
    final aid = await Navigator.of(context).push<int>(
      MaterialPageRoute(
        builder: (_) => BiliArchivePicker(api: widget.api, uid: uid),
      ),
    );
    if (aid == null || !mounted) return;
    _vid.text = '$aid';
    showToolResult(context, '已选择 AV$aid，提交后将为该稿件追加分P');
  }

  Future<void> _pickCover() async {
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.image,
        withData: false,
      );
      final path = result?.files.single.path;
      if (path == null || !mounted) return;
      setState(() => _uploadingCover = true);
      final uploaded = await widget.api.uploadCover(path);
      if (!mounted) return;
      _cover.text = uploaded.path;
      showToolResult(context, '封面已上传到服务端：${uploaded.name}');
    } catch (e) {
      if (mounted) showToolResult(context, toolErrorMessage(e), error: true);
    } finally {
      if (mounted) setState(() => _uploadingCover = false);
    }
  }

  bool get _canSubmit =>
      !_submitting &&
      !_uploadingCover &&
      _videos.isNotEmpty &&
      _selectedPreset != null &&
      int.tryParse(_uid.text.trim()) != null &&
      _title.text.trim().isNotEmpty &&
      int.tryParse(_tid.text.trim()) != null &&
      _partNames.values.every((e) => e.text.trim().isNotEmpty);

  Map<String, dynamic> _buildConfig() {
    final source = _selectedPreset!.config;
    final config = Map<String, dynamic>.from(
      jsonDecode(jsonEncode(source)) as Map,
    );
    config.addAll({
      'title': _title.text.trim(),
      'desc': _desc.text,
      'tag': _tag.text.trim(),
      'tid': int.parse(_tid.text.trim()),
      'source': _source.text.trim(),
      'dynamic': _dynamic.text,
      'cover': _cover.text.trim(),
      'copyright': _copyright,
      'dolby': _dolby,
      'hires': _hires,
      'noReprint': _noReprint,
      'watermark': _watermark,
      'openElec': _openElec,
      'closeDanmu': _closeDanmu,
      'closeReply': _closeReply,
    });
    return config;
  }

  /// 把当前输入框内容当作电脑端模板，交给服务端渲染一次
  /// （`POST /bili/formatTitle|formatDesc`，桌面端标题/简介模板同一套占位符）。
  Future<void> _applyTemplate(String kind, TextEditingController field) async {
    final template = field.text;
    if (template.trim().isEmpty) {
      showToolResult(context, '先输入模板，例如「${_templateHint(kind)}」', error: true);
      return;
    }
    final firstVideo = _videos.isEmpty ? null : _videos.first;
    try {
      final rendered = await widget.api.formatUploadField(
        kind: kind,
        payload: {
          'template': template,
          'options': {
            'title': _title.text.trim(),
            // 服务端把 options.username 映射为模板变量 user（主播名），
            // 之前这里错填成标题，{{user}} 会渲染出两遍标题。
            'username': _guessOwnerName(),
            'time': DateTime.now().toIso8601String(),
            'filename': firstVideo == null ? '' : fileBaseName(firstVideo.name),
            'roomId': 0,
          },
        },
      );
      if (!mounted) return;
      if (rendered == null || rendered.trim().isEmpty) {
        showToolResult(context, '服务端没有返回渲染结果', error: true);
        return;
      }
      field.text = rendered;
      field.selection = TextSelection.collapsed(offset: rendered.length);
      showToolResult(context, '已按模板渲染（可继续手动修改）');
    } catch (e) {
      if (mounted) showToolResult(context, toolErrorMessage(e), error: true);
    }
  }

  /// 模板变量 `user`（主播名）：录制目录一般是 `<保存目录>/<主播名或房间号>/…`，
  /// 父目录不是纯数字就当主播名，是纯数字（房间号）或没有文件时留空。
  String _guessOwnerName() {
    if (_videos.isEmpty) return '';
    final segments = _videos.first.path.replaceAll('\\', '/').split('/');
    if (segments.length < 2) return '';
    final parent = segments[segments.length - 2].trim();
    if (parent.isEmpty || RegExp(r'^\d+$').hasMatch(parent)) return '';
    return parent;
  }

  /// 服务端用 EJS 渲染（变量：title / user / time / roomId / filename），
  /// 之后再 replaceAll 一遍 `{{title}}` `{{user}}` `{{now}}` 等写法，两种都可用。
  String _templateHint(String kind) =>
      kind == 'desc' ? '{{now}} 录制，主播：{{user}}' : '{{filename}} {{now}}';

  Future<void> _submit() async {
    if (!_canSubmit) return;
    if (_copyright == 2 && _source.text.trim().isEmpty) {
      showToolResult(context, '转载稿件必须填写来源', error: true);
      return;
    }
    if (_title.text.trim().length > 80) {
      showToolResult(context, '标题不能超过 80 个字符', error: true);
      return;
    }
    final partNames = _partNames.values.map((e) => e.text.trim()).toList();
    if (partNames.toSet().length != partNames.length) {
      showToolResult(context, '分P标题不能重复', error: true);
      return;
    }
    // 提交前把这套配置原样交给电脑端做一次官方校验
    // （桌面端投稿前走的就是 POST /bili/validUploadParams），
    // 避免任务建好后才在队列里报"标题/分区/封面不合规"。
    try {
      final verdict = await widget.api.validateUploadParams(_buildConfig());
      final text = verdict?.trim() ?? '';
      if (text.isNotEmpty && text != 'success') {
        if (mounted) showToolResult(context, '校验未通过：$text', error: true);
        return;
      }
    } catch (e) {
      // 只有服务端明确拒绝（400/422，响应体就是不合规原因）才拦下提交。
      // 老版本没有这个路由（404）、或网络抖动时，不应让"投稿"永远点不动。
      final code = e is ApiEndpointException ? e.statusCode : null;
      if (code == 400 || code == 422) {
        if (mounted) {
          showToolResult(context, '校验未通过：$e', error: true);
        }
        return;
      }
    }
    setState(() => _submitting = true);
    try {
      final taskId = await widget.api.uploadBili(
        uid: int.parse(_uid.text.trim()),
        vid: int.tryParse(_vid.text.trim()),
        videos: [
          for (final video in _videos)
            {'path': video.path, 'title': _partNames[video.path]!.text.trim()},
        ],
        config: _buildConfig(),
        removeOriginAfterUploadCheck: _removeOrigin,
      );
      if (!mounted) return;
      showTaskSubmitted(
        context,
        'B站投稿任务已提交，任务 ID：$taskId。是否过审请在稿件管理中确认。',
        widget.onOpenQueue,
      );
    } catch (e) {
      if (mounted) showToolResult(context, toolErrorMessage(e), error: true);
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ToolPageScaffold(
      title: 'B站上传',
      subtitle: '多分P投稿 · 投稿预设 · 服务端上传',
      actions: [
        IconButton(
          tooltip: '任务队列',
          onPressed: widget.onOpenQueue,
          icon: const Icon(Icons.playlist_play),
        ),
      ],
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ToolSection(
            title: '1  视频与分P',
            description: '列表顺序即分P顺序，点击名称可修改分P标题。',
            children: [
              OutlinedButton.icon(
                onPressed: _submitting ? null : _pickVideos,
                style: OutlinedButton.styleFrom(minimumSize: const Size(0, 46)),
                icon: const Icon(Icons.add),
                label: const Text('添加服务端视频'),
              ),
              if (_videos.isEmpty)
                const ToolEmpty(message: '请选择至少一个投稿视频')
              else
                for (var i = 0; i < _videos.length; i++)
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(top: 22),
                        child: Text('P${i + 1}'),
                      ),
                      Expanded(
                        child: ToolTextField(
                          label: _videos[i].name,
                          controller: _partNames[_videos[i].path]!,
                          hint: '分P标题',
                        ),
                      ),
                      IconButton(
                        tooltip: '移除',
                        onPressed: () => setState(() {
                          final file = _videos.removeAt(i);
                          _partNames.remove(file.path)?.dispose();
                        }),
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
            ],
          ),
          ToolSection(
            title: '2  账号与投稿预设',
            children: [
              if (_error != null)
                ToolMessage(
                  message: _error!,
                  error: true,
                  onRetry: _loadPresets,
                ),
              PresetDropdown(
                label: 'B站投稿预设',
                presets: _presets,
                value: _presetId,
                loading: _loadingPresets,
                onChanged: (value) => setState(() => _applyPreset(value)),
              ),
              if (widget.accounts.isNotEmpty)
                ToolDropdown<int>(
                  label: '投稿账号',
                  value:
                      widget.accounts.any((e) => e.uid.toString() == _uid.text)
                      ? int.tryParse(_uid.text)
                      : null,
                  items: widget.accounts.map((e) => e.uid).toList(),
                  itemLabel: (uid) =>
                      widget.accounts.firstWhere((e) => e.uid == uid).name,
                  onChanged: (value) {
                    if (value != null) setState(() => _uid.text = '$value');
                  },
                ),
              ToolTextField(
                label: 'B站 UID',
                controller: _uid,
                keyboardType: TextInputType.number,
                hint: '选择账号或手动输入 UID',
              ),
              ToolTextField(
                label: '稿件 AV 号（可选）',
                controller: _vid,
                keyboardType: TextInputType.number,
                hint: '仅在编辑/追加已有稿件时填写',
                helper: '留空创建新稿件；续传只会增加分P，不会修改原稿件信息。',
                suffix: TextButton(
                  onPressed: _submitting ? null : _pickArchive,
                  child: const Text('选稿件'),
                ),
              ),
            ],
          ),
          ToolSection(
            title: '3  稿件信息',
            children: [
              ToolTextField(
                label: '标题',
                controller: _title,
                hint: '必填，最多 80 字',
                maxLines: 2,
                suffix: TextButton(
                  onPressed: _submitting
                      ? null
                      : () => _applyTemplate('title', _title),
                  child: const Text('套模板'),
                ),
              ),
              ToolTextField(
                label: '简介',
                controller: _desc,
                maxLines: 5,
                hint: '支持换行',
                suffix: TextButton(
                  onPressed: _submitting
                      ? null
                      : () => _applyTemplate('desc', _desc),
                  child: const Text('套模板'),
                ),
              ),
              ToolTextField(label: '标签', controller: _tag, hint: '多个标签用英文逗号分隔'),
              ToolTextField(
                label: '分区 ID',
                controller: _tid,
                keyboardType: TextInputType.number,
                hint: '例如 27',
              ),
              ToolDropdown<int>(
                label: '稿件类型',
                value: _copyright,
                items: const [1, 2],
                itemLabel: (value) => value == 1 ? '自制' : '转载',
                onChanged: (value) {
                  if (value != null) setState(() => _copyright = value);
                },
              ),
              if (_copyright == 2)
                ToolTextField(
                  label: '转载来源',
                  controller: _source,
                  hint: '转载稿件必填',
                ),
              ToolTextField(label: '粉丝动态', controller: _dynamic, maxLines: 3),
            ],
          ),
          ToolSection(
            title: '4  封面与高级选项',
            children: [
              ToolTextField(
                label: '服务端封面路径',
                controller: _cover,
                hint: '可从手机选择图片并上传到服务端',
                suffix: TextButton(
                  onPressed: _uploadingCover ? null : _pickCover,
                  child: Text(_uploadingCover ? '上传中' : '选图片'),
                ),
              ),
              if (_uploadingCover) const LinearProgressIndicator(),
              ToolSwitchRow(
                title: '杜比音效',
                value: _dolby,
                onChanged: (value) => setState(() => _dolby = value),
              ),
              ToolSwitchRow(
                title: 'Hi-Res 无损音质',
                value: _hires,
                onChanged: (value) => setState(() => _hires = value),
              ),
              if (_copyright == 1)
                ToolSwitchRow(
                  title: '禁止转载',
                  value: _noReprint,
                  onChanged: (value) => setState(() => _noReprint = value),
                ),
              ToolSwitchRow(
                title: '添加水印',
                value: _watermark,
                onChanged: (value) => setState(() => _watermark = value),
              ),
              ToolSwitchRow(
                title: '开启充电',
                value: _openElec,
                onChanged: (value) => setState(() => _openElec = value),
              ),
              ToolSwitchRow(
                title: '关闭弹幕',
                value: _closeDanmu,
                onChanged: (value) => setState(() => _closeDanmu = value),
              ),
              ToolSwitchRow(
                title: '关闭评论',
                value: _closeReply,
                onChanged: (value) => setState(() => _closeReply = value),
              ),
              ToolSwitchRow(
                title: '上传并确认通过后删除源文件',
                subtitle: '高风险操作，仅在确认服务端备份策略后开启',
                value: _removeOrigin,
                onChanged: (value) => setState(() => _removeOrigin = value),
              ),
            ],
          ),
        ],
      ),
      bottom: MediaSubmitBar(
        summary: _videos.isEmpty
            ? '请选择视频、账号和投稿预设'
            : '${_videos.length} 个分P · UID ${_uid.text} · ${_selectedPreset?.name ?? ''}',
        label: _vid.text.trim().isEmpty ? '开始投稿' : '续传并追加分P',
        busy: _submitting,
        onPressed: _canSubmit ? _submit : null,
      ),
    );
  }
}
