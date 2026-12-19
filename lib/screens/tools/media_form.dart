import 'package:flutter/material.dart';

import '../../models/tool_models.dart';
import '../../theme/flush_theme.dart';
import '../../widgets/tool_controls.dart';

class MediaSubmitBar extends StatelessWidget {
  const MediaSubmitBar({
    super.key,
    required this.summary,
    required this.label,
    required this.onPressed,
    this.busy = false,
  });

  final String summary;
  final String label;
  final VoidCallback? onPressed;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final t = BaoTokens.of(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
      decoration: BoxDecoration(
        color: t.canvas,
        border: Border(top: BorderSide(color: t.lineStrong)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: Text(
              summary,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12, color: t.ink2),
            ),
          ),
          const SizedBox(height: 8),
          ToolPrimaryButton(label: label, onPressed: onPressed, busy: busy),
        ],
      ),
    );
  }
}

class MediaFileList extends StatelessWidget {
  const MediaFileList({
    super.key,
    required this.files,
    required this.onRemove,
    this.onReorder,
    this.emptyText = '尚未选择文件',
  });

  final List<ServerFileItem> files;
  final ValueChanged<int> onRemove;
  final void Function(int oldIndex, int newIndex)? onReorder;
  final String emptyText;

  @override
  Widget build(BuildContext context) {
    final t = BaoTokens.of(context);
    if (files.isEmpty) {
      return ToolEmpty(message: emptyText);
    }
    return Column(
      children: [
        for (var i = 0; i < files.length; i++)
          Container(
            key: ValueKey(files[i].path),
            padding: const EdgeInsets.symmetric(vertical: 8),
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: t.line)),
            ),
            child: Row(
              children: [
                if (onReorder != null)
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(
                        width: 36,
                        height: 32,
                        child: IconButton(
                          tooltip: '上移',
                          padding: EdgeInsets.zero,
                          onPressed: i == 0 ? null : () => onReorder!(i, i - 1),
                          icon: const Icon(Icons.arrow_upward, size: 18),
                        ),
                      ),
                      SizedBox(
                        width: 36,
                        height: 32,
                        child: IconButton(
                          tooltip: '下移',
                          padding: EdgeInsets.zero,
                          onPressed: i == files.length - 1
                              ? null
                              : () => onReorder!(i, i + 1),
                          icon: const Icon(Icons.arrow_downward, size: 18),
                        ),
                      ),
                    ],
                  ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${i + 1}. ${files[i].name}',
                        style: TextStyle(fontSize: 14, color: t.ink1),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        files[i].path,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 11, color: t.ink3),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: '移除',
                  onPressed: () => onRemove(i),
                  icon: Icon(Icons.close, size: 19, color: t.ink3),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class PresetDropdown extends StatelessWidget {
  const PresetDropdown({
    super.key,
    required this.label,
    required this.presets,
    required this.value,
    required this.onChanged,
    this.loading = false,
  });

  final String label;
  final List<ToolPreset> presets;
  final String? value;
  final ValueChanged<String?> onChanged;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    return ToolDropdown<String>(
      label: label,
      value: presets.any((e) => e.id == value) ? value : null,
      items: presets.map((e) => e.id).toList(),
      itemLabel: (id) => presets.firstWhere((e) => e.id == id).name,
      onChanged: loading ? null : onChanged,
      helper: loading
          ? '正在读取服务端预设…'
          : presets.isEmpty
          ? '服务端暂无预设，请先在“预设管理”中新增'
          : '使用预设完整配置，未展示的参数也会保留',
    );
  }
}

class SaveLocationControls extends StatelessWidget {
  const SaveLocationControls({
    super.key,
    required this.saveType,
    required this.onSaveTypeChanged,
    required this.pathController,
    required this.onBrowse,
    this.overwrite = false,
    this.onOverrideChanged,
    this.removeOrigin = false,
    this.onRemoveOriginChanged,
  });

  final int saveType;
  final ValueChanged<int> onSaveTypeChanged;
  final TextEditingController pathController;
  final VoidCallback onBrowse;
  final bool overwrite;
  final ValueChanged<bool>? onOverrideChanged;
  final bool removeOrigin;
  final ValueChanged<bool>? onRemoveOriginChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        ToolDropdown<int>(
          label: '保存位置',
          value: saveType,
          items: const [1, 2],
          itemLabel: (value) => value == 1 ? '源文件所在目录' : '指定服务端目录',
          onChanged: (value) {
            if (value != null) onSaveTypeChanged(value);
          },
        ),
        if (saveType == 2)
          ToolPathField(
            label: '输出目录',
            controller: pathController,
            onBrowse: onBrowse,
            hint: '选择处理结果的保存目录',
          ),
        if (onOverrideChanged != null)
          ToolSwitchRow(
            title: '覆盖同名文件',
            value: overwrite,
            onChanged: onOverrideChanged!,
          ),
        if (onRemoveOriginChanged != null)
          ToolSwitchRow(
            title: '完成后删除源文件',
            subtitle: '删除由服务端执行，请确认已备份',
            value: removeOrigin,
            onChanged: onRemoveOriginChanged!,
          ),
      ],
    );
  }
}

String fileBaseName(String name) {
  final normalized = name.replaceAll('\\', '/');
  final filename = normalized.split('/').last;
  final dot = filename.lastIndexOf('.');
  return dot > 0 ? filename.substring(0, dot) : filename;
}

String fileExtension(String name) {
  final dot = name.lastIndexOf('.');
  return dot >= 0 ? name.substring(dot + 1).toLowerCase() : '';
}

void showTaskSubmitted(
  BuildContext context,
  String message,
  VoidCallback onOpenQueue,
) {
  final messenger = ScaffoldMessenger.of(context);
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(message),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 6),
        action: SnackBarAction(label: '查看队列', onPressed: onOpenQueue),
      ),
    );
}
