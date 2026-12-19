import 'package:flutter/material.dart';

import '../../models/tool_models.dart';
import '../../services/tools_api.dart';
import '../../widgets/server_file_picker.dart';
import '../../widgets/tool_controls.dart';
import 'media_form.dart';

class DanmuConvertScreen extends StatefulWidget {
  const DanmuConvertScreen({
    super.key,
    required this.api,
    required this.onOpenQueue,
  });

  final BaoLiveToolsApi api;
  final VoidCallback onOpenQueue;

  @override
  State<DanmuConvertScreen> createState() => _DanmuConvertScreenState();
}

class _DanmuConvertScreenState extends State<DanmuConvertScreen> {
  final List<ServerFileItem> _files = [];
  final Map<String, TextEditingController> _outputNames = {};
  final _savePath = TextEditingController();
  List<ToolPreset> _presets = const [];
  String? _presetId;
  bool _loadingPresets = true;
  String? _presetError;
  int _saveType = 1;
  bool _override = false;
  bool _removeOrigin = false;
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    _savePath.addListener(_onFormChanged);
    _loadPresets();
  }

  void _onFormChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _savePath.dispose();
    for (final controller in _outputNames.values) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _loadPresets() async {
    setState(() {
      _loadingPresets = true;
      _presetError = null;
    });
    try {
      final presets = await widget.api.getPresets('danmu');
      if (!mounted) return;
      setState(() {
        _presets = presets;
        _presetId = presets.any((e) => e.id == 'default')
            ? 'default'
            : (presets.isEmpty ? null : presets.first.id);
      });
    } catch (e) {
      if (mounted) setState(() => _presetError = toolErrorMessage(e));
    } finally {
      if (mounted) setState(() => _loadingPresets = false);
    }
  }

  Future<void> _pickFiles() async {
    final files = await showServerFilePicker(
      context,
      widget.api,
      title: '选择 XML 弹幕（可多选）',
      extensions: const ['xml'],
      multiSelect: true,
    );
    if (files == null || !mounted) return;
    setState(() {
      for (final file in files) {
        if (_files.any((e) => e.path == file.path)) continue;
        _files.add(file);
        _outputNames[file.path] = TextEditingController(
          text: fileBaseName(file.name),
        )..addListener(_onFormChanged);
      }
    });
  }

  Future<void> _pickSavePath() async {
    final path = await pickServerDirectory(
      context,
      widget.api,
      title: '选择 ASS 输出目录',
      initialPath: _savePath.text,
    );
    if (path != null) _savePath.text = path;
  }

  ToolPreset? get _preset {
    for (final item in _presets) {
      if (item.id == _presetId) return item;
    }
    return null;
  }

  bool get _canSubmit {
    return !_submitting &&
        _files.isNotEmpty &&
        _preset != null &&
        _outputNames.values.every((e) => e.text.trim().isNotEmpty) &&
        (_saveType == 1 || _savePath.text.trim().isNotEmpty);
  }

  Future<void> _submit() async {
    if (!_canSubmit) return;
    final names = _files.map((e) => _outputNames[e.path]!.text.trim()).toList();
    if (names.toSet().length != names.length && _saveType == 1) {
      showToolResult(context, '输出名称不能重复，请修改同名文件', error: true);
      return;
    }
    setState(() => _submitting = true);
    var submitted = 0;
    String? lastTaskId;
    try {
      for (final file in _files) {
        lastTaskId = await widget.api.convertXml2Ass(
          input: file.path,
          output: _outputNames[file.path]!.text.trim(),
          preset: _preset!.config,
          options: {
            'saveRadio': _saveType,
            'savePath': _savePath.text.trim(),
            'removeOrigin': _removeOrigin,
            'override': _override,
          },
        );
        submitted++;
      }
      if (!mounted) return;
      showTaskSubmitted(
        context,
        '已提交 $submitted 个弹幕转换任务${lastTaskId == null ? '' : '，最后任务 ID：$lastTaskId'}',
        widget.onOpenQueue,
      );
    } catch (e) {
      if (!mounted) return;
      showToolResult(
        context,
        '${submitted > 0 ? '已成功提交 $submitted 个，' : ''}后续任务提交失败：${toolErrorMessage(e)}',
        error: true,
      );
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ToolPageScaffold(
      title: '弹幕转换',
      subtitle: 'XML 转 ASS · 服务端执行',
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
            title: '1  选择弹幕文件',
            description: '支持一次选择多个 XML 文件，输出名称可分别修改。',
            children: [
              OutlinedButton.icon(
                onPressed: _submitting ? null : _pickFiles,
                style: OutlinedButton.styleFrom(minimumSize: const Size(0, 46)),
                icon: const Icon(Icons.add),
                label: const Text('添加 XML 文件'),
              ),
              if (_files.isNotEmpty)
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    onPressed: _submitting
                        ? null
                        : () => setState(() {
                            for (final file in _files) {
                              _outputNames.remove(file.path)?.dispose();
                            }
                            _files.clear();
                          }),
                    child: const Text('清空列表'),
                  ),
                ),
              if (_files.isEmpty)
                const ToolEmpty(message: '请选择至少一个 XML 弹幕文件')
              else
                for (var i = 0; i < _files.length; i++)
                  Column(
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              _files[i].name,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          IconButton(
                            tooltip: '移除',
                            onPressed: _submitting
                                ? null
                                : () => setState(() {
                                    final file = _files.removeAt(i);
                                    _outputNames.remove(file.path)?.dispose();
                                  }),
                            icon: const Icon(Icons.close, size: 20),
                          ),
                        ],
                      ),
                      ToolTextField(
                        label: '输出名称（自动追加 .ass）',
                        controller: _outputNames[_files[i].path]!,
                        hint: '不包含扩展名',
                      ),
                    ],
                  ),
            ],
          ),
          ToolSection(
            title: '2  弹幕样式',
            description: '字号、分辨率、滚动速度、字体、透明度等均使用服务端预设。',
            children: [
              if (_presetError != null)
                ToolMessage(
                  message: _presetError!,
                  error: true,
                  onRetry: _loadPresets,
                ),
              PresetDropdown(
                label: '弹幕预设',
                presets: _presets,
                value: _presetId,
                loading: _loadingPresets,
                onChanged: (value) => setState(() => _presetId = value),
              ),
            ],
          ),
          ToolSection(
            title: '3  输出设置',
            children: [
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
        summary: _files.isEmpty
            ? '请选择弹幕文件和预设'
            : '${_files.length} 个文件 · ${_preset?.name ?? '未选择预设'}',
        label: '开始转换',
        busy: _submitting,
        onPressed: _canSubmit ? _submit : null,
      ),
    );
  }
}
