import 'package:flutter/material.dart';

import '../../models/tool_models.dart';
import '../../services/tools_api.dart';
import '../../widgets/server_file_picker.dart';
import '../../widgets/tool_controls.dart';
import 'media_form.dart';

class TranscodeScreen extends StatefulWidget {
  const TranscodeScreen({
    super.key,
    required this.api,
    required this.onOpenQueue,
  });

  final BaoLiveToolsApi api;
  final VoidCallback onOpenQueue;

  @override
  State<TranscodeScreen> createState() => _TranscodeScreenState();
}

class _TranscodeScreenState extends State<TranscodeScreen> {
  static const videoExtensions = [
    'mp4',
    'flv',
    'mkv',
    'mov',
    'ts',
    'avi',
    'webm',
    'm4v',
  ];

  final _video = TextEditingController();
  final _subtitle = TextEditingController();
  final _output = TextEditingController();
  final _savePath = TextEditingController();
  List<ToolPreset> _ffmpegPresets = const [];
  List<ToolPreset> _danmuPresets = const [];
  String? _ffmpegId;
  String? _danmuId;
  bool _loadingPresets = true;
  String? _presetError;
  bool _burn = false;
  bool _hotProgress = false;
  int _saveType = 1;
  bool _override = false;
  bool _removeOrigin = false;
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    for (final controller in [_video, _subtitle, _output, _savePath]) {
      controller.addListener(_onFormChanged);
    }
    _loadPresets();
  }

  void _onFormChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _video.dispose();
    _subtitle.dispose();
    _output.dispose();
    _savePath.dispose();
    super.dispose();
  }

  Future<void> _loadPresets() async {
    setState(() {
      _loadingPresets = true;
      _presetError = null;
    });
    try {
      final result = await Future.wait([
        widget.api.getFfmpegOptions(),
        widget.api.getPresets('danmu'),
      ]);
      if (!mounted) return;
      setState(() {
        _ffmpegPresets = result[0];
        _danmuPresets = result[1];
        _ffmpegId = _selectDefault(_ffmpegPresets);
        _danmuId = _selectDefault(_danmuPresets);
      });
    } catch (e) {
      if (mounted) setState(() => _presetError = toolErrorMessage(e));
    } finally {
      if (mounted) setState(() => _loadingPresets = false);
    }
  }

  String? _selectDefault(List<ToolPreset> presets) {
    if (presets.any((e) => e.id == 'default')) return 'default';
    return presets.isEmpty ? null : presets.first.id;
  }

  ToolPreset? _find(List<ToolPreset> presets, String? id) {
    for (final preset in presets) {
      if (preset.id == id) return preset;
    }
    return null;
  }

  Future<void> _pickVideo() async {
    final path = await pickServerFile(
      context,
      widget.api,
      title: '选择待处理视频',
      extensions: videoExtensions,
      initialPath: _video.text,
    );
    if (path == null) return;
    setState(() {
      _video.text = path;
      _output.text = '${fileBaseName(path)}-转码.mp4';
    });
  }

  Future<void> _pickSubtitle() async {
    final path = await pickServerFile(
      context,
      widget.api,
      title: '选择 XML 弹幕或 ASS 字幕',
      extensions: const ['xml', 'ass'],
      initialPath: _subtitle.text,
    );
    if (path != null) _subtitle.text = path;
  }

  Future<void> _pickSavePath() async {
    final path = await pickServerDirectory(
      context,
      widget.api,
      title: '选择视频输出目录',
      initialPath: _savePath.text,
    );
    if (path != null) _savePath.text = path;
  }

  bool get _canSubmit {
    return !_submitting &&
        _video.text.trim().isNotEmpty &&
        _output.text.trim().isNotEmpty &&
        _find(_ffmpegPresets, _ffmpegId) != null &&
        (!_burn ||
            (_subtitle.text.trim().isNotEmpty &&
                _find(_danmuPresets, _danmuId) != null)) &&
        (_saveType == 1 || _savePath.text.trim().isNotEmpty);
  }

  Future<void> _submit() async {
    if (!_canSubmit) return;
    final ffmpeg = _find(_ffmpegPresets, _ffmpegId)!;
    if (_burn && ffmpeg.config['encoder'] == 'copy') {
      showToolResult(context, '弹幕或字幕压制不能使用 copy 编码器，请选择会重新编码的预设', error: true);
      return;
    }
    final outputName = _output.text.trim();
    if (!outputName.contains('.')) {
      showToolResult(context, '输出文件名需要包含扩展名，例如 .mp4', error: true);
      return;
    }
    setState(() => _submitting = true);
    try {
      final options = {
        'override': _override,
        'removeOrigin': _removeOrigin,
        'saveType': _saveType,
        'savePath': _savePath.text.trim(),
      };
      final taskId = _burn
          ? await widget.api.burn(
              videoPath: _video.text.trim(),
              subtitlePath: _subtitle.text.trim(),
              output: outputName,
              danmaOptions: _find(_danmuPresets, _danmuId)!.config,
              ffmpegOptions: ffmpeg.config,
              hotProgress: _hotProgress,
              options: options,
            )
          : await widget.api.transcode(
              input: _video.text.trim(),
              outputName: outputName,
              ffmpegOptions: ffmpeg.config,
              options: options,
            );
      if (!mounted) return;
      showTaskSubmitted(
        context,
        '${_burn ? '压制' : '转码'}任务已提交，任务 ID：$taskId',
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
    final ffmpeg = _find(_ffmpegPresets, _ffmpegId);
    return ToolPageScaffold(
      title: '转码',
      subtitle: 'FFmpeg 转码 · 可选弹幕/字幕烧录',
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
            title: '1  输入文件',
            description: '视频在服务端读取，不会上传到安卓手机后再处理。',
            children: [
              ToolPathField(
                label: '视频文件',
                controller: _video,
                onBrowse: _pickVideo,
                hint: '选择 MP4、FLV、MKV 等服务端视频',
              ),
              ToolSwitchRow(
                title: '烧录弹幕或字幕',
                subtitle: '开启后将调用压制流程，编码器不能为 copy',
                value: _burn,
                onChanged: (value) => setState(() => _burn = value),
              ),
              if (_burn)
                ToolPathField(
                  label: 'XML 弹幕 / ASS 字幕',
                  controller: _subtitle,
                  onBrowse: _pickSubtitle,
                  hint: '选择需要烧录到画面的文件',
                ),
            ],
          ),
          ToolSection(
            title: '2  编码与样式',
            children: [
              if (_presetError != null)
                ToolMessage(
                  message: _presetError!,
                  error: true,
                  onRetry: _loadPresets,
                ),
              PresetDropdown(
                label: 'FFmpeg 预设',
                presets: _ffmpegPresets,
                value: _ffmpegId,
                loading: _loadingPresets,
                onChanged: (value) => setState(() => _ffmpegId = value),
              ),
              if (_burn) ...[
                PresetDropdown(
                  label: '弹幕样式预设',
                  presets: _danmuPresets,
                  value: _danmuId,
                  loading: _loadingPresets,
                  onChanged: (value) => setState(() => _danmuId = value),
                ),
                ToolSwitchRow(
                  title: '生成弹幕高能进度条',
                  subtitle: '会增加处理时间，使用服务端默认高能条样式',
                  value: _hotProgress,
                  onChanged: (value) => setState(() => _hotProgress = value),
                ),
              ],
              if (_burn && ffmpeg?.config['encoder'] == 'copy')
                const ToolMessage(
                  message: '当前 copy 编码器无法烧录画面，请更换 FFmpeg 预设。',
                  error: true,
                ),
            ],
          ),
          ToolSection(
            title: '3  输出设置',
            children: [
              ToolTextField(
                label: '输出文件名',
                controller: _output,
                hint: '例如：直播回放-压制.mp4',
                helper: '文件名需包含扩展名；保存位置由下方选项决定。',
              ),
              SaveLocationControls(
                saveType: _saveType,
                onSaveTypeChanged: (value) => setState(() => _saveType = value),
                pathController: _savePath,
                onBrowse: _pickSavePath,
                overwrite: _override,
                onOverrideChanged: (value) => setState(() => _override = value),
                removeOrigin: _removeOrigin,
                onRemoveOriginChanged: (value) =>
                    setState(() => _removeOrigin = value),
              ),
            ],
          ),
        ],
      ),
      bottom: MediaSubmitBar(
        summary: _video.text.isEmpty
            ? '请选择视频和 FFmpeg 预设'
            : '${_burn ? '弹幕压制' : '视频转码'} · ${ffmpeg?.name ?? '未选择预设'}',
        label: _burn ? '开始压制' : '开始转码',
        busy: _submitting,
        onPressed: _canSubmit ? _submit : null,
      ),
    );
  }
}
