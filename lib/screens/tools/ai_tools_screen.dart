import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../services/tools_api.dart';
import '../../widgets/server_file_picker.dart';
import '../../widgets/tool_controls.dart';
import 'media_form.dart';

enum AiToolMode { song, subtitle, translate }

class AiToolsScreen extends StatefulWidget {
  const AiToolsScreen({super.key, required this.api});

  final BaoLiveToolsApi api;

  @override
  State<AiToolsScreen> createState() => _AiToolsScreenState();
}

class _AiToolsScreenState extends State<AiToolsScreen> {
  final _input = TextEditingController();
  final _model = TextEditingController();
  final _start = TextEditingController(text: '0');
  final _end = TextEditingController();
  final _offset = TextEditingController();
  final _baseUrl = TextEditingController(text: 'http://127.0.0.1:11434');
  final _outputName = TextEditingController(text: '翻译字幕.srt');
  final _outputDirectory = TextEditingController();
  AiToolMode _mode = AiToolMode.song;
  bool _lyrics = false;
  bool _song = false;
  bool _running = false;
  bool _loadingModels = false;
  String _result = '';
  List<String> _models = const [];
  String? _error;

  @override
  void initState() {
    super.initState();
    for (final controller in [
      _input,
      _model,
      _start,
      _end,
      _offset,
      _baseUrl,
      _outputName,
      _outputDirectory,
    ]) {
      controller.addListener(_onFormChanged);
    }
  }

  void _onFormChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    for (final controller in [
      _input,
      _model,
      _start,
      _end,
      _offset,
      _baseUrl,
      _outputName,
      _outputDirectory,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _pickInput() async {
    final isTranslate = _mode == AiToolMode.translate;
    final path = await pickServerFile(
      context,
      widget.api,
      title: isTranslate ? '选择待翻译 SRT' : '选择音频或视频',
      extensions: isTranslate
          ? const ['srt']
          : const [
              'mp4',
              'flv',
              'mkv',
              'mov',
              'ts',
              'mp3',
              'wav',
              'aac',
              'm4a',
              'flac',
            ],
      initialPath: _input.text,
    );
    if (path == null) return;
    setState(() {
      _input.text = path;
      if (isTranslate && _outputName.text == '翻译字幕.srt') {
        _outputName.text = '${fileBaseName(path)}-翻译.srt';
      }
    });
  }

  Future<void> _pickOutputDirectory() async {
    final path = await pickServerDirectory(
      context,
      widget.api,
      title: '选择翻译输出目录',
      initialPath: _outputDirectory.text,
    );
    if (path != null) _outputDirectory.text = path;
  }

  Future<void> _loadModels() async {
    if (_baseUrl.text.trim().isEmpty) return;
    setState(() {
      _loadingModels = true;
      _error = null;
    });
    try {
      final models = await widget.api.getOllamaModels(_baseUrl.text.trim());
      if (!mounted) return;
      setState(() {
        _models = models;
        if (models.isNotEmpty && _model.text.isEmpty) {
          _model.text = models.first;
        }
      });
    } catch (e) {
      if (mounted) setState(() => _error = toolErrorMessage(e));
    } finally {
      if (mounted) setState(() => _loadingModels = false);
    }
  }

  bool get _canRun {
    if (_running || _input.text.trim().isEmpty) return false;
    if (_mode == AiToolMode.translate) {
      return _outputDirectory.text.trim().isNotEmpty &&
          _outputName.text.trim().isNotEmpty;
    }
    final start = double.tryParse(_start.text.trim());
    final end = _end.text.trim().isEmpty
        ? null
        : double.tryParse(_end.text.trim());
    if (start == null || start < 0 || (_end.text.isNotEmpty && end == null)) {
      return false;
    }
    return end == null || end > start;
  }

  Future<void> _run() async {
    if (!_canRun) return;
    setState(() {
      _running = true;
      _result = '';
      _error = null;
    });
    try {
      switch (_mode) {
        case AiToolMode.song:
          final result = await widget.api.recognizeSong(
            file: _input.text.trim(),
            startTime: double.parse(_start.text.trim()),
            endTime: _end.text.trim().isEmpty
                ? double.parse(_start.text.trim()) + 30
                : double.parse(_end.text.trim()),
            lyrics: _lyrics,
          );
          _result = const JsonEncoder.withIndent('  ').convert(result);
        case AiToolMode.subtitle:
          _result = await widget.api.recognizeSubtitle(
            file: _input.text.trim(),
            modelId: _model.text.trim(),
            startTime: double.tryParse(_start.text.trim()),
            endTime: double.tryParse(_end.text.trim()),
            offset: double.tryParse(_offset.text.trim()),
            song: _song,
          );
          if (_result.isEmpty) _result = '服务端未识别到字幕内容。';
        case AiToolMode.translate:
          final output = await widget.api.joinServerPath(
            _outputDirectory.text.trim(),
            _outputName.text.trim(),
          );
          _result = await widget.api.translateSubtitle(
            _input.text.trim(),
            output,
          );
          if (_result.isEmpty) _result = '翻译完成，输出文件：$output';
      }
      if (mounted) setState(() {});
    } catch (e) {
      if (mounted) setState(() => _error = toolErrorMessage(e));
    } finally {
      if (mounted) setState(() => _running = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ToolPageScaffold(
      title: 'AI 与字幕',
      subtitle: '听歌识别 · AI 字幕 · Ollama SRT 翻译',
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ToolDropdown<AiToolMode>(
            label: '工具',
            value: _mode,
            items: AiToolMode.values,
            itemLabel: (mode) => switch (mode) {
              AiToolMode.song => '听歌识别',
              AiToolMode.subtitle => 'AI 生成字幕',
              AiToolMode.translate => 'SRT 字幕翻译',
            },
            onChanged: _running
                ? null
                : (value) {
                    if (value != null) {
                      setState(() {
                        _mode = value;
                        _result = '';
                        _error = null;
                      });
                    }
                  },
          ),
          ToolSection(
            title: '输入',
            description: '识别和翻译均在服务端执行；大文件可能需要较长时间。',
            children: [
              ToolPathField(
                label: _mode == AiToolMode.translate ? 'SRT 文件' : '媒体文件',
                controller: _input,
                onBrowse: _pickInput,
              ),
              if (_mode != AiToolMode.translate) ...[
                ToolTextField(
                  label: '开始时间（秒）',
                  controller: _start,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                ),
                ToolTextField(
                  label: _mode == AiToolMode.song
                      ? '结束时间（留空取后 30 秒）'
                      : '结束时间（可选，秒）',
                  controller: _end,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                ),
              ],
              if (_mode == AiToolMode.song)
                ToolSwitchRow(
                  title: '返回歌词识别结果',
                  subtitle: '关闭时识别歌曲名称与艺人',
                  value: _lyrics,
                  onChanged: (value) => setState(() => _lyrics = value),
                ),
              if (_mode == AiToolMode.subtitle) ...[
                ToolTextField(
                  label: '服务端语音识别模型 ID（可选）',
                  controller: _model,
                  hint: '留空使用服务端 AI 配置',
                ),
                ToolTextField(
                  label: '字幕时间偏移（可选，秒）',
                  controller: _offset,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                ),
                ToolSwitchRow(
                  title: '按歌曲模式识别',
                  value: _song,
                  onChanged: (value) => setState(() => _song = value),
                ),
              ],
            ],
          ),
          if (_mode == AiToolMode.translate)
            ToolSection(
              title: 'Ollama 与输出',
              description: '当前服务端翻译接口使用服务端配置的 Ollama 和 qwen:14b 模型。',
              children: [
                ToolTextField(
                  label: 'Ollama 地址（用于查询模型）',
                  controller: _baseUrl,
                  hint: '例如 http://192.168.1.10:11434',
                  suffix: TextButton(
                    onPressed: _loadingModels ? null : _loadModels,
                    child: Text(_loadingModels ? '查询中' : '查模型'),
                  ),
                ),
                if (_models.isNotEmpty)
                  ToolDropdown<String>(
                    label: '已安装模型（查询结果）',
                    value: _models.contains(_model.text) ? _model.text : null,
                    items: _models,
                    onChanged: (value) {
                      if (value != null) _model.text = value;
                    },
                    helper: '此选择不会改变服务端翻译接口固定使用的模型。',
                  ),
                ToolPathField(
                  label: '翻译输出目录',
                  controller: _outputDirectory,
                  onBrowse: _pickOutputDirectory,
                ),
                ToolTextField(
                  label: '输出文件名',
                  controller: _outputName,
                  hint: '例如：字幕-中文.srt',
                ),
              ],
            ),
          if (_error != null)
            ToolMessage(message: _error!, error: true, onRetry: _run),
          if (_running)
            const ToolMessage(message: '请求处理中。翻译会逐条调用模型，请不要断开手机与服务端的网络。'),
          if (_result.isNotEmpty)
            ToolSection(
              title: '返回结果',
              children: [
                Container(
                  constraints: const BoxConstraints(maxHeight: 380),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    border: Border.all(color: Colors.black12),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: SingleChildScrollView(
                    child: SelectableText(
                      _result,
                      style: const TextStyle(fontSize: 12, height: 1.55),
                    ),
                  ),
                ),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton.icon(
                    onPressed: () async {
                      await Clipboard.setData(ClipboardData(text: _result));
                      if (context.mounted) showToolResult(context, '结果已复制');
                    },
                    icon: const Icon(Icons.copy, size: 18),
                    label: const Text('复制结果'),
                  ),
                ),
              ],
            ),
        ],
      ),
      bottom: Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
        child: ToolPrimaryButton(
          label: switch (_mode) {
            AiToolMode.song => '开始识别',
            AiToolMode.subtitle => '生成字幕',
            AiToolMode.translate => '开始翻译',
          },
          busy: _running,
          onPressed: _canRun ? _run : null,
        ),
      ),
    );
  }
}
