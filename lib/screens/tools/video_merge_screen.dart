import 'package:flutter/material.dart';

import '../../models/tool_models.dart';
import '../../services/tools_api.dart';
import '../../widgets/server_file_picker.dart';
import '../../widgets/tool_controls.dart';
import 'media_form.dart';

class VideoMergeScreen extends StatefulWidget {
  const VideoMergeScreen({
    super.key,
    required this.api,
    required this.onOpenQueue,
  });

  final BaoLiveToolsApi api;
  final VoidCallback onOpenQueue;

  @override
  State<VideoMergeScreen> createState() => _VideoMergeScreenState();
}

class _VideoMergeScreenState extends State<VideoMergeScreen> {
  final List<ServerFileItem> _videos = [];
  final List<ServerFileItem> _danmus = [];
  final _outputName = TextEditingController(text: '合并视频.mp4');
  final _outputDirectory = TextEditingController();
  bool _saveOriginPath = true;
  bool _keepFirstVideoMeta = true;
  bool _mergeXml = false;
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    _outputName.addListener(_onFormChanged);
    _outputDirectory.addListener(_onFormChanged);
  }

  void _onFormChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _outputName.dispose();
    _outputDirectory.dispose();
    super.dispose();
  }

  Future<void> _addVideos() async {
    final result = await showServerFilePicker(
      context,
      widget.api,
      title: '选择视频（可多选）',
      extensions: const ['mp4', 'flv', 'mkv', 'mov', 'ts', 'avi', 'webm'],
      multiSelect: true,
    );
    if (result == null || !mounted) return;
    setState(() {
      for (final file in result) {
        if (!_videos.any((e) => e.path == file.path)) _videos.add(file);
      }
      if (_videos.isNotEmpty && _outputName.text == '合并视频.mp4') {
        _outputName.text = '${fileBaseName(_videos.first.name)}-合并.mp4';
      }
    });
  }

  Future<void> _addDanmus() async {
    final result = await showServerFilePicker(
      context,
      widget.api,
      title: '按相同顺序选择 XML 弹幕',
      extensions: const ['xml'],
      multiSelect: true,
    );
    if (result == null || !mounted) return;
    setState(() {
      for (final file in result) {
        if (!_danmus.any((e) => e.path == file.path)) _danmus.add(file);
      }
    });
  }

  Future<void> _pickOutputDirectory() async {
    final path = await pickServerDirectory(
      context,
      widget.api,
      title: '选择合并输出目录',
      initialPath: _outputDirectory.text,
    );
    if (path != null) _outputDirectory.text = path;
  }

  void _reorder(List<ServerFileItem> list, int oldIndex, int newIndex) {
    setState(() {
      final item = list.removeAt(oldIndex);
      list.insert(newIndex, item);
    });
  }

  void _sort(bool ascending) {
    setState(() {
      _videos.sort((a, b) => (ascending ? 1 : -1) * a.name.compareTo(b.name));
    });
  }

  bool get _canSubmit {
    return !_submitting &&
        _videos.length >= 2 &&
        (!_mergeXml || _danmus.length == _videos.length) &&
        (_saveOriginPath ||
            (_outputDirectory.text.trim().isNotEmpty &&
                _outputName.text.trim().isNotEmpty));
  }

  Future<bool> _confirmWarnings(List<String> messages) async {
    if (messages.isEmpty) return true;
    return await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('合并前检查发现兼容性提示'),
            content: SingleChildScrollView(
              child: SelectableText(messages.join('\n\n')),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('取消'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('仍要合并'),
              ),
            ],
          ),
        ) ??
        false;
  }

  Future<void> _submit() async {
    if (!_canSubmit) return;
    if (!_saveOriginPath && !_outputName.text.contains('.')) {
      showToolResult(context, '输出文件名需要包含扩展名', error: true);
      return;
    }
    setState(() => _submitting = true);
    var videoSubmitted = false;
    try {
      final inputs = _videos.map((e) => e.path).toList();
      final check = await widget.api.checkMergeVideos(inputs);
      if (!mounted) return;
      final proceed = await _confirmWarnings([
        ...check.errors,
        ...check.warnings,
      ]);
      if (!proceed || !mounted) return;

      String? output;
      String? xmlOutput;
      if (!_saveOriginPath) {
        output = await widget.api.joinServerPath(
          _outputDirectory.text.trim(),
          _outputName.text.trim(),
        );
        if (_mergeXml) {
          xmlOutput = await widget.api.joinServerPath(
            _outputDirectory.text.trim(),
            '${fileBaseName(_outputName.text)}.xml',
          );
        }
      }
      final taskId = await widget.api.mergeVideos(
        inputs: inputs,
        output: output,
        saveOriginPath: _saveOriginPath,
        keepFirstVideoMeta: _keepFirstVideoMeta,
      );
      videoSubmitted = true;
      if (_mergeXml) {
        await widget.api.mergeXml(
          inputFiles: [
            for (var i = 0; i < _videos.length; i++)
              {'videoPath': _videos[i].path, 'danmakuPath': _danmus[i].path},
          ],
          output: xmlOutput,
          saveOriginPath: _saveOriginPath,
        );
      }
      if (!mounted) return;
      showTaskSubmitted(
        context,
        '视频合并任务已提交${_mergeXml ? '，对应弹幕也已合并' : ''}，任务 ID：$taskId',
        widget.onOpenQueue,
      );
    } catch (e) {
      if (mounted) {
        showToolResult(
          context,
          '${videoSubmitted ? '视频任务已提交，但弹幕合并失败：' : ''}${toolErrorMessage(e)}',
          error: true,
        );
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ToolPageScaffold(
      title: '视频合并',
      subtitle: '按列表顺序合并 · 可同步合并 XML 弹幕',
      actions: [
        PopupMenuButton<bool>(
          tooltip: '按文件名排序',
          onSelected: _sort,
          itemBuilder: (_) => const [
            PopupMenuItem(value: true, child: Text('文件名升序')),
            PopupMenuItem(value: false, child: Text('文件名降序')),
          ],
          icon: const Icon(Icons.sort),
        ),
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
            description: '至少两个视频。用上移/下移调整顺序，合并将严格按列表执行。',
            children: [
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _submitting ? null : _addVideos,
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 46),
                      ),
                      icon: const Icon(Icons.add),
                      label: const Text('添加视频'),
                    ),
                  ),
                  if (_videos.isNotEmpty) ...[
                    const SizedBox(width: 8),
                    SizedBox(
                      height: 46,
                      child: TextButton(
                        onPressed: _submitting
                            ? null
                            : () => setState(() => _videos.clear()),
                        child: const Text('清空'),
                      ),
                    ),
                  ],
                ],
              ),
              MediaFileList(
                files: _videos,
                onRemove: (index) => setState(() => _videos.removeAt(index)),
                onReorder: (oldIndex, newIndex) =>
                    _reorder(_videos, oldIndex, newIndex),
                emptyText: '请选择至少两个视频文件',
              ),
              const ToolMessage(message: '流复制并非适用于所有容器。若合并后无法播放，请改用转码工具重新编码。'),
            ],
          ),
          ToolSection(
            title: '2  弹幕与元数据',
            children: [
              ToolSwitchRow(
                title: '同时合并 XML 弹幕',
                subtitle: '弹幕与视频按列表顺序一一对应',
                value: _mergeXml,
                onChanged: (value) => setState(() => _mergeXml = value),
              ),
              if (_mergeXml) ...[
                OutlinedButton.icon(
                  onPressed: _submitting ? null : _addDanmus,
                  icon: const Icon(Icons.add),
                  label: Text('添加弹幕（${_danmus.length}/${_videos.length}）'),
                ),
                MediaFileList(
                  files: _danmus,
                  onRemove: (index) => setState(() => _danmus.removeAt(index)),
                  onReorder: (oldIndex, newIndex) =>
                      _reorder(_danmus, oldIndex, newIndex),
                  emptyText: '请选择与视频数量相同的 XML 文件',
                ),
              ],
              ToolSwitchRow(
                title: '保留首个视频的元数据',
                value: _keepFirstVideoMeta,
                onChanged: (value) =>
                    setState(() => _keepFirstVideoMeta = value),
              ),
            ],
          ),
          ToolSection(
            title: '3  输出设置',
            children: [
              ToolSwitchRow(
                title: '保存到首个视频所在目录',
                subtitle: _saveOriginPath ? '输出文件由服务端自动命名' : '需要指定目录和完整文件名',
                value: _saveOriginPath,
                onChanged: (value) => setState(() => _saveOriginPath = value),
              ),
              if (!_saveOriginPath) ...[
                ToolPathField(
                  label: '输出目录',
                  controller: _outputDirectory,
                  onBrowse: _pickOutputDirectory,
                ),
                ToolTextField(
                  label: '视频输出文件名',
                  controller: _outputName,
                  hint: '例如：直播回放-合并.mp4',
                ),
              ],
            ],
          ),
        ],
      ),
      bottom: MediaSubmitBar(
        summary: _videos.length < 2
            ? '还需选择 ${2 - _videos.length} 个视频'
            : '${_videos.length} 个视频待合并${_mergeXml ? ' · ${_danmus.length} 个弹幕' : ''}',
        label: '开始合并（${_videos.length}）',
        busy: _submitting,
        onPressed: _canSubmit ? _submit : null,
      ),
    );
  }
}
