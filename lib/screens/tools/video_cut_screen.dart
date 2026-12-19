import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import '../../models/tool_models.dart';
import '../../services/tools_api.dart';
import '../../theme/flush_theme.dart';
import '../../widgets/server_file_picker.dart';
import '../../widgets/tool_controls.dart';
import 'media_form.dart';

class VideoCutScreen extends StatefulWidget {
  const VideoCutScreen({
    super.key,
    required this.api,
    required this.onOpenQueue,
  });

  final BaoLiveToolsApi api;
  final VoidCallback onOpenQueue;

  @override
  State<VideoCutScreen> createState() => _VideoCutScreenState();
}

class _CutSegment {
  _CutSegment({required this.id, required this.start, required this.end})
    : name = TextEditingController(text: '片段 $id');

  final int id;
  final TextEditingController name;
  double start;
  double end;
  bool selected = true;

  void dispose() => name.dispose();
}

class _VideoCutScreenState extends State<VideoCutScreen> {
  final _video = TextEditingController();
  final _danmu = TextEditingController();
  final _srt = TextEditingController();
  final _outputTemplate = TextEditingController(text: '{{filename}}-{{label}}');
  final _savePath = TextEditingController();
  final List<_CutSegment> _segments = [];
  List<ToolPreset> _ffmpegPresets = const [];
  String? _ffmpegId;
  VideoPlayerController? _player;
  bool _loadingPlayer = false;
  bool _loadingPresets = true;
  String? _playerError;
  String? _presetError;
  int _nextSegmentId = 1;
  int _saveType = 1;
  bool _override = false;
  bool _ignoreDanmu = false;
  bool _ignoreSubtitle = false;
  bool _exportSubtitle = false;
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    for (final controller in [
      _video,
      _danmu,
      _srt,
      _outputTemplate,
      _savePath,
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
    _video.dispose();
    _danmu.dispose();
    _srt.dispose();
    _outputTemplate.dispose();
    _savePath.dispose();
    _player?.dispose();
    for (final segment in _segments) {
      segment.dispose();
    }
    super.dispose();
  }

  Future<void> _loadPresets() async {
    setState(() {
      _loadingPresets = true;
      _presetError = null;
    });
    try {
      final presets = await widget.api.getFfmpegOptions();
      if (!mounted) return;
      setState(() {
        _ffmpegPresets = presets;
        _ffmpegId = presets.any((e) => e.id == 'default')
            ? 'default'
            : (presets.isEmpty ? null : presets.first.id);
      });
    } catch (e) {
      if (mounted) setState(() => _presetError = toolErrorMessage(e));
    } finally {
      if (mounted) setState(() => _loadingPresets = false);
    }
  }

  ToolPreset? get _ffmpegPreset {
    for (final preset in _ffmpegPresets) {
      if (preset.id == _ffmpegId) return preset;
    }
    return null;
  }

  Future<void> _pickVideo() async {
    final path = await pickServerFile(
      context,
      widget.api,
      title: '选择切片源视频',
      extensions: const ['mp4', 'flv', 'mkv', 'mov', 'ts', 'avi', 'webm'],
      initialPath: _video.text,
    );
    if (path == null || !mounted) return;
    _video.text = path;
    await _mountVideo(path);
  }

  Future<void> _mountVideo(String path) async {
    final old = _player;
    setState(() {
      _player = null;
      _loadingPlayer = true;
      _playerError = null;
    });
    await old?.dispose();
    VideoPlayerController? controller;
    try {
      final url = await widget.api.resolveVideoPlaybackUrl(path);
      controller = VideoPlayerController.networkUrl(
        Uri.parse(url),
        httpHeaders: widget.api.authHeaders,
      );
      await controller.initialize();
      if (!mounted) {
        await controller.dispose();
        return;
      }
      setState(() => _player = controller);
    } catch (e) {
      await controller?.dispose();
      if (mounted) setState(() => _playerError = toolErrorMessage(e));
    } finally {
      if (mounted) setState(() => _loadingPlayer = false);
    }
  }

  Future<void> _pickDanmu() async {
    final path = await pickServerFile(
      context,
      widget.api,
      title: '选择 ASS 弹幕文件',
      extensions: const ['ass'],
      initialPath: _danmu.text,
    );
    if (path != null) _danmu.text = path;
  }

  Future<void> _importSrt() async {
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['srt', 'txt'],
        withData: false,
      );
      final path = result?.files.single.path;
      if (path == null) return;
      final content = await File(path).readAsString();
      if (!mounted) return;
      setState(() {
        _srt.text = content;
        _ignoreSubtitle = false;
      });
    } catch (e) {
      if (mounted) showToolResult(context, toolErrorMessage(e), error: true);
    }
  }

  Future<void> _pickSavePath() async {
    final path = await pickServerDirectory(
      context,
      widget.api,
      title: '选择切片输出目录',
      initialPath: _savePath.text,
    );
    if (path != null) _savePath.text = path;
  }

  double get _position =>
      _player?.value.position.inMilliseconds.toDouble() ?? 0;

  double get _duration =>
      _player?.value.duration.inMilliseconds.toDouble() ?? 0;

  void _addSegment() {
    if (_video.text.trim().isEmpty) {
      showToolResult(context, '请先选择视频', error: true);
      return;
    }
    final start = _position / 1000;
    final duration = _duration / 1000;
    setState(() {
      _segments.add(
        _CutSegment(
          id: _nextSegmentId++,
          start: start,
          end: duration > start
              ? (start + 30).clamp(start, duration).toDouble()
              : start + 30,
        ),
      );
    });
  }

  Future<void> _editSegment(_CutSegment segment) async {
    final startController = TextEditingController(
      text: _formatTime(segment.start),
    );
    final endController = TextEditingController(text: _formatTime(segment.end));
    String? error;
    final result = await showModalBottomSheet<({double start, double end})>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheetContext) {
        return StatefulBuilder(
          builder: (context, setSheetState) {
            void usePosition(TextEditingController target) {
              target.text = _formatTime(_position / 1000);
            }

            return Padding(
              padding: EdgeInsets.fromLTRB(
                20,
                20,
                20,
                20 + MediaQuery.of(context).viewInsets.bottom,
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      '编辑 ${segment.name.text}',
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    ToolTextField(
                      label: '开始时间',
                      controller: startController,
                      hint: '00:00:00 或秒数',
                      suffix: TextButton(
                        onPressed: () => usePosition(startController),
                        child: const Text('当前位置'),
                      ),
                    ),
                    ToolTextField(
                      label: '结束时间',
                      controller: endController,
                      hint: '00:00:30 或秒数',
                      suffix: TextButton(
                        onPressed: () => usePosition(endController),
                        child: const Text('当前位置'),
                      ),
                    ),
                    if (error != null)
                      ToolMessage(message: error!, error: true),
                    const SizedBox(height: 12),
                    FilledButton(
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(0, 48),
                      ),
                      onPressed: () {
                        final start = _parseTime(startController.text);
                        final end = _parseTime(endController.text);
                        if (start == null || end == null || start < 0) {
                          setSheetState(() => error = '请输入有效时间，例如 00:01:30');
                          return;
                        }
                        if (end <= start) {
                          setSheetState(() => error = '结束时间必须晚于开始时间');
                          return;
                        }
                        if (_duration > 0 && end * 1000 > _duration + 100) {
                          setSheetState(() => error = '结束时间超出视频时长');
                          return;
                        }
                        Navigator.pop(sheetContext, (start: start, end: end));
                      },
                      child: const Text('保存时间'),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
    startController.dispose();
    endController.dispose();
    if (result != null && mounted) {
      setState(() {
        segment.start = result.start;
        segment.end = result.end;
      });
    }
  }

  bool get _canSubmit {
    return !_submitting &&
        _video.text.trim().isNotEmpty &&
        _segments.any((e) => e.selected) &&
        _ffmpegPreset != null &&
        _outputTemplate.text.trim().isNotEmpty &&
        (_saveType == 1 || _savePath.text.trim().isNotEmpty);
  }

  String _outputName(_CutSegment segment, int index) {
    final source = fileBaseName(_video.text);
    var name = _outputTemplate.text
        .replaceAll('{{filename}}', source)
        .replaceAll('{{label}}', segment.name.text.trim())
        .replaceAll('{{num}}', '$index')
        .replaceAll('{{from}}', _formatTime(segment.start).replaceAll(':', '.'))
        .replaceAll('{{to}}', _formatTime(segment.end).replaceAll(':', '.'))
        .trim();
    name = name.replaceAll(RegExp(r'[<>:"/\\|?*]'), '');
    return '$name.mp4';
  }

  Future<void> _submit() async {
    if (!_canSubmit) return;
    final selected = _segments.where((e) => e.selected).toList();
    if (selected.any((e) => e.name.text.trim().isEmpty)) {
      showToolResult(context, '片段标题不能为空', error: true);
      return;
    }
    final names = [
      for (var i = 0; i < selected.length; i++) _outputName(selected[i], i + 1),
    ];
    if (names.toSet().length != names.length) {
      showToolResult(context, '导出文件名重复，请修改标题或命名模板', error: true);
      return;
    }
    final ffmpeg = _ffmpegPreset!;
    if (ffmpeg.config['encoder'] == 'copy' &&
        ((_danmu.text.isNotEmpty && !_ignoreDanmu) ||
            (_srt.text.isNotEmpty && !_ignoreSubtitle))) {
      showToolResult(context, '包含弹幕或字幕时不能使用 copy 编码器', error: true);
      return;
    }
    setState(() => _submitting = true);
    var submitted = 0;
    final subtitleSegments = <Map<String, dynamic>>[];
    try {
      for (var i = 0; i < selected.length; i++) {
        final segment = selected[i];
        final output = names[i];
        await widget.api.cutVideo(
          videoPath: _video.text.trim(),
          subtitlePath: _ignoreDanmu ? null : _danmu.text.trim(),
          srtContent: _ignoreSubtitle ? null : _srt.text,
          output: output,
          ffmpegOptions: {
            ...ffmpeg.config,
            'ss': segment.start,
            'to': segment.end,
          },
          options: {
            'override': _override,
            'saveType': _saveType,
            'savePath': _savePath.text.trim(),
          },
        );
        submitted++;
        subtitleSegments.add({
          'start': segment.start,
          'end': segment.end,
          'name': fileBaseName(output),
        });
      }
      if (_exportSubtitle && _srt.text.trim().isNotEmpty) {
        await widget.api.cutSubtitle({
          'srtContent': _srt.text,
          'segments': subtitleSegments,
          'videoPath': _video.text.trim(),
          'saveType': _saveType,
          'savePath': _savePath.text.trim(),
        });
      }
      if (!mounted) return;
      showTaskSubmitted(
        context,
        '已提交 $submitted 个切片任务${_exportSubtitle ? '，字幕切割也已提交' : ''}',
        widget.onOpenQueue,
      );
    } catch (e) {
      if (mounted) {
        showToolResult(
          context,
          '${submitted > 0 ? '已提交 $submitted 个任务，' : ''}${toolErrorMessage(e)}',
          error: true,
        );
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = BaoTokens.of(context);
    final selectedCount = _segments.where((e) => e.selected).length;
    return ToolPageScaffold(
      title: '视频切片',
      subtitle: '预览定位 · 批量片段 · 弹幕与字幕导出',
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
            title: '1  视频与预览',
            children: [
              ToolPathField(
                label: '源视频',
                controller: _video,
                onBrowse: _pickVideo,
              ),
              if (_loadingPlayer)
                const Padding(
                  padding: EdgeInsets.all(32),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (_player != null)
                _buildPlayer()
              else if (_video.text.isNotEmpty)
                ToolMessage(
                  message: _playerError ?? '视频预览不可用，仍可手动输入时间切片',
                  error: _playerError != null,
                  onRetry: () => _mountVideo(_video.text),
                ),
            ],
          ),
          ToolSection(
            title: '2  切片列表',
            description: '添加片段时以当前播放位置为起点；点击片段可精确编辑时间。',
            children: [
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _addSegment,
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 46),
                      ),
                      icon: const Icon(Icons.add),
                      label: const Text('从当前位置添加'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  TextButton(
                    onPressed: _segments.isEmpty
                        ? null
                        : () => setState(() {
                            for (final segment in _segments) {
                              segment.selected = true;
                            }
                          }),
                    child: const Text('全选'),
                  ),
                ],
              ),
              if (_segments.isEmpty)
                const ToolEmpty(message: '还没有片段，请先播放定位或手动添加')
              else
                for (final segment in _segments)
                  Container(
                    decoration: BoxDecoration(
                      border: Border(bottom: BorderSide(color: t.line)),
                    ),
                    child: Row(
                      children: [
                        Checkbox(
                          value: segment.selected,
                          onChanged: (value) =>
                              setState(() => segment.selected = value ?? false),
                        ),
                        Expanded(
                          child: InkWell(
                            onTap: () => _editSegment(segment),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 10),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  TextField(
                                    controller: segment.name,
                                    decoration: const InputDecoration(
                                      border: InputBorder.none,
                                      isDense: true,
                                    ),
                                    style: const TextStyle(fontSize: 14),
                                  ),
                                  Text(
                                    '${_formatTime(segment.start)} → ${_formatTime(segment.end)}',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: t.ink3,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: '删除片段',
                          onPressed: () => setState(() {
                            _segments.remove(segment);
                            segment.dispose();
                          }),
                          icon: const Icon(Icons.delete_outline, size: 20),
                        ),
                      ],
                    ),
                  ),
            ],
          ),
          ToolSection(
            title: '3  弹幕与字幕',
            children: [
              ToolPathField(
                label: 'ASS 弹幕（可选）',
                controller: _danmu,
                onBrowse: _pickDanmu,
                hint: '切片时一并烧录 ASS 弹幕',
              ),
              if (_danmu.text.isNotEmpty)
                ToolSwitchRow(
                  title: '忽略 ASS 弹幕',
                  value: _ignoreDanmu,
                  onChanged: (value) => setState(() => _ignoreDanmu = value),
                ),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _importSrt,
                      icon: const Icon(Icons.upload_file),
                      label: const Text('导入手机 SRT'),
                    ),
                  ),
                  if (_srt.text.isNotEmpty)
                    TextButton(
                      onPressed: () => setState(() => _srt.clear()),
                      child: const Text('清除'),
                    ),
                ],
              ),
              ToolTextField(
                label: 'SRT 字幕内容（可选）',
                controller: _srt,
                hint: '可粘贴字幕，服务端只导出与各片段时间匹配的字幕',
                maxLines: 5,
              ),
              if (_srt.text.isNotEmpty) ...[
                ToolSwitchRow(
                  title: '忽略字幕烧录',
                  value: _ignoreSubtitle,
                  onChanged: (value) => setState(() => _ignoreSubtitle = value),
                ),
                ToolSwitchRow(
                  title: '同时导出分段 SRT',
                  value: _exportSubtitle,
                  onChanged: (value) => setState(() => _exportSubtitle = value),
                ),
              ],
            ],
          ),
          ToolSection(
            title: '4  导出设置',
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
              ToolTextField(
                label: '输出命名模板',
                controller: _outputTemplate,
                helper:
                    '支持 {{filename}}、{{label}}、{{num}}、{{from}}、{{to}}；自动追加 .mp4',
              ),
              SaveLocationControls(
                saveType: _saveType,
                onSaveTypeChanged: (value) => setState(() => _saveType = value),
                pathController: _savePath,
                onBrowse: _pickSavePath,
                overwrite: _override,
                onOverrideChanged: (value) => setState(() => _override = value),
              ),
            ],
          ),
        ],
      ),
      bottom: MediaSubmitBar(
        summary: '$selectedCount/${_segments.length} 个片段已选择',
        label: '导出所选片段（$selectedCount）',
        busy: _submitting,
        onPressed: _canSubmit ? _submit : null,
      ),
    );
  }

  Widget _buildPlayer() {
    final t = BaoTokens.of(context);
    final player = _player!;
    return Container(
      margin: const EdgeInsets.only(top: 12),
      color: t.playerBg,
      child: Column(
        children: [
          AspectRatio(
            aspectRatio: player.value.aspectRatio > 0
                ? player.value.aspectRatio
                : 16 / 9,
            child: VideoPlayer(player),
          ),
          ListenableBuilder(
            listenable: player,
            builder: (context, _) {
              final position = player.value.position;
              final duration = player.value.duration;
              final seconds = duration.inSeconds;
              return Row(
                children: [
                  IconButton(
                    color: Colors.white,
                    onPressed: () {
                      if (player.value.isPlaying) {
                        player.pause();
                      } else {
                        player.play();
                      }
                    },
                    icon: Icon(
                      player.value.isPlaying ? Icons.pause : Icons.play_arrow,
                    ),
                  ),
                  Text(
                    _formatTime(position.inMilliseconds / 1000),
                    style: const TextStyle(color: Colors.white, fontSize: 11),
                  ),
                  Expanded(
                    child: Slider(
                      value: seconds == 0
                          ? 0
                          : position.inSeconds.clamp(0, seconds).toDouble(),
                      max: seconds == 0 ? 1 : seconds.toDouble(),
                      onChanged: seconds == 0
                          ? null
                          : (value) =>
                                player.seekTo(Duration(seconds: value.toInt())),
                    ),
                  ),
                  Text(
                    _formatTime(duration.inMilliseconds / 1000),
                    style: const TextStyle(color: Colors.white, fontSize: 11),
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  static double? _parseTime(String input) {
    final text = input.trim();
    if (text.isEmpty) return null;
    if (!text.contains(':')) return double.tryParse(text);
    final parts = text.split(':');
    if (parts.length > 3) return null;
    var seconds = 0.0;
    for (final part in parts) {
      final value = double.tryParse(part);
      if (value == null || value < 0) return null;
      seconds = seconds * 60 + value;
    }
    return seconds;
  }

  static String _formatTime(double seconds) {
    final total = (seconds < 0 ? 0.0 : seconds).floor();
    final hours = total ~/ 3600;
    final minutes = (total % 3600) ~/ 60;
    final secs = total % 60;
    return '${hours.toString().padLeft(2, '0')}:${minutes.toString().padLeft(2, '0')}:${secs.toString().padLeft(2, '0')}';
  }
}
