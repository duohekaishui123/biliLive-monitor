import 'package:flutter/material.dart';

import '../../services/tools_api.dart';
import '../../widgets/server_file_picker.dart';
import '../../widgets/tool_controls.dart';
import 'media_form.dart';

class FlvRepairScreen extends StatefulWidget {
  const FlvRepairScreen({
    super.key,
    required this.api,
    required this.onOpenQueue,
  });

  final BaoLiveToolsApi api;
  final VoidCallback onOpenQueue;

  @override
  State<FlvRepairScreen> createState() => _FlvRepairScreenState();
}

class _FlvRepairScreenState extends State<FlvRepairScreen> {
  final _input = TextEditingController();
  final _output = TextEditingController();
  final _savePath = TextEditingController();
  String _type = 'bililive';
  int _saveType = 1;
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    for (final controller in [_input, _output, _savePath]) {
      controller.addListener(_onFormChanged);
    }
  }

  void _onFormChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _input.dispose();
    _output.dispose();
    _savePath.dispose();
    super.dispose();
  }

  Future<void> _pickInput() async {
    final path = await pickServerFile(
      context,
      widget.api,
      title: '选择需要修复的 FLV',
      extensions: const ['flv'],
      initialPath: _input.text,
    );
    if (path == null) return;
    setState(() {
      _input.text = path;
      _output.text = '${fileBaseName(path)}-修复.flv';
    });
  }

  Future<void> _pickSavePath() async {
    final path = await pickServerDirectory(
      context,
      widget.api,
      title: '选择修复文件输出目录',
      initialPath: _savePath.text,
    );
    if (path != null) _savePath.text = path;
  }

  bool get _canSubmit =>
      !_submitting &&
      _input.text.trim().isNotEmpty &&
      _output.text.trim().isNotEmpty &&
      (_saveType == 1 || _savePath.text.trim().isNotEmpty);

  Future<void> _submit() async {
    if (!_canSubmit) return;
    if (!_input.text.trim().toLowerCase().endsWith('.flv')) {
      showToolResult(context, '仅支持修复 FLV 文件', error: true);
      return;
    }
    setState(() => _submitting = true);
    try {
      final taskId = await widget.api.repairFlv(
        input: _input.text.trim(),
        output: _output.text.trim(),
        type: _type,
        options: {'saveRadio': _saveType, 'savePath': _savePath.text.trim()},
      );
      if (!mounted) return;
      showTaskSubmitted(
        context,
        'FLV 修复任务已提交，任务 ID：$taskId',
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
      title: '视频修复',
      subtitle: '修复录制中断造成的时间戳或容器异常',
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
            title: '1  选择文件',
            description: '修复过程在服务端执行，不会修改原始文件。',
            children: [
              ToolPathField(
                label: 'FLV 文件',
                controller: _input,
                onBrowse: _pickInput,
                hint: '仅支持 .flv 文件',
              ),
            ],
          ),
          ToolSection(
            title: '2  修复引擎',
            children: [
              ToolDropdown<String>(
                label: '修复方式',
                value: _type,
                items: const ['bililive', 'mesio'],
                itemLabel: (value) =>
                    value == 'bililive' ? 'BililiveRecorder（推荐）' : 'Mesio',
                onChanged: (value) {
                  if (value != null) setState(() => _type = value);
                },
                helper: '可用引擎取决于服务端已安装的组件。',
              ),
            ],
          ),
          ToolSection(
            title: '3  输出设置',
            children: [
              ToolTextField(
                label: '输出文件名',
                controller: _output,
                hint: '例如：直播回放-修复.flv',
              ),
              SaveLocationControls(
                saveType: _saveType,
                onSaveTypeChanged: (value) => setState(() => _saveType = value),
                pathController: _savePath,
                onBrowse: _pickSavePath,
              ),
            ],
          ),
        ],
      ),
      bottom: MediaSubmitBar(
        summary: _input.text.isEmpty ? '请选择 FLV 文件' : _input.text,
        label: '开始修复',
        busy: _submitting,
        onPressed: _canSubmit ? _submit : null,
      ),
    );
  }
}
