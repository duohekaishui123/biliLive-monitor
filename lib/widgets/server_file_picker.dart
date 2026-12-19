import 'package:flutter/material.dart';

import '../models/tool_models.dart';
import '../services/last_dir_store.dart';
import '../services/tools_api.dart';
import '../theme/flush_theme.dart';
import 'tool_controls.dart';

Future<String?> pickServerFile(
  BuildContext context,
  BaoLiveToolsApi api, {
  String title = '选择服务端文件',
  List<String> extensions = const [],
  String? initialPath,
  String scope = 'default',
}) async {
  final start = await _resolveStart(initialPath, scope);
  if (!context.mounted) return null;
  final result = await showServerFilePicker(
    context,
    api,
    title: title,
    extensions: extensions,
    initialPath: _parentIfFile(start),
    scope: scope,
  );
  return result?.isEmpty == false ? result!.first.path : null;
}

/// 上次目录优先：没有显式传入路径时，用同一场景上次选过的目录。
Future<String?> _resolveStart(String? initialPath, String scope) async {
  if (initialPath != null && initialPath.trim().isNotEmpty) return initialPath;
  return LastDirStore.read(scope);
}

String? _parentIfFile(String? path) {
  if (path == null || path.isEmpty) return path;
  final separator = path.lastIndexOf(RegExp(r'[\\/]'));
  if (separator < 0) return path;
  final name = path.substring(separator + 1);
  if (!name.contains('.')) return path;
  if (separator <= 2 && path.contains(':')) {
    return path.substring(0, separator + 1);
  }
  return path.substring(0, separator);
}

Future<List<ServerFileItem>?> showServerFilePicker(
  BuildContext context,
  BaoLiveToolsApi api, {
  String title = '选择服务端文件',
  List<String> extensions = const [],
  bool directoriesOnly = false,
  bool multiSelect = false,
  String? initialPath,
  String scope = 'default',
}) async {
  final start = await _resolveStart(initialPath, scope);
  if (!context.mounted) return null;
  final result = await showModalBottomSheet<List<ServerFileItem>>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: BaoTokens.of(context).canvas,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
    ),
    builder: (_) => _ServerFilePicker(
      api: api,
      title: title,
      extensions: extensions,
      directoriesOnly: directoriesOnly,
      multiSelect: multiSelect,
      initialPath: start,
    ),
  );
  if (result != null && result.isNotEmpty) {
    await LastDirStore.remember(
      scope,
      result.first.path,
      isDir: directoriesOnly,
    );
  }
  return result;
}

Future<String?> pickServerDirectory(
  BuildContext context,
  BaoLiveToolsApi api, {
  String title = '选择服务端目录',
  String? initialPath,
  String scope = 'default',
}) async {
  final start = await _resolveStart(initialPath, scope);
  if (!context.mounted) return null;
  final result = await showServerFilePicker(
    context,
    api,
    title: title,
    directoriesOnly: true,
    initialPath: start,
    scope: scope,
  );
  return result?.isEmpty == false ? result!.first.path : null;
}

class _ServerFilePicker extends StatefulWidget {
  const _ServerFilePicker({
    required this.api,
    required this.title,
    required this.extensions,
    required this.directoriesOnly,
    required this.multiSelect,
    required this.initialPath,
  });

  final BaoLiveToolsApi api;
  final String title;
  final List<String> extensions;
  final bool directoriesOnly;
  final bool multiSelect;
  final String? initialPath;

  @override
  State<_ServerFilePicker> createState() => _ServerFilePickerState();
}

class _ServerFilePickerState extends State<_ServerFilePicker> {
  final _search = TextEditingController();
  ServerDirectoryListing _listing = const ServerDirectoryListing(items: []);
  final Map<String, ServerFileItem> _selected = {};
  String _requestedPath = '/';
  bool _loading = true;
  String? _error;
  String? _notice;
  bool _triedDriveFallback = false;

  @override
  void initState() {
    super.initState();
    _start();
  }

  /// 打开时的落点：显式路径 > 上次同场景目录 > 服务端录制目录 > 根目录。
  /// 不能直接从 `/` 起步——Windows 服务端枚举盘符失败时会掉到 `C:\`。
  Future<void> _start() async {
    final initial = widget.initialPath?.trim() ?? '';
    if (initial.isNotEmpty) {
      await _load(initial);
      return;
    }

    String? recorderPath;
    try {
      final config = await widget.api.getConfig();
      final recorder = config['recorder'];
      if (recorder is Map) {
        final raw = (recorder['savePath'] ?? '').toString().trim();
        if (raw.isNotEmpty) recorderPath = raw;
      }
    } catch (_) {
      recorderPath = null;
    }
    if (!mounted) return;
    await _load(recorderPath ?? '/');
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  /// Windows 服务端通过 `wmic logicaldisk` 枚举盘符，缺少该组件时会直接报错，
  /// 此时退回 C 盘根目录，保证仍能继续浏览和手动输入路径。
  String? _friendlyError(Object error) {
    final message = toolErrorMessage(error);
    final lower = message.toLowerCase();
    if (lower.contains('wmic') || message.contains('�')) {
      return '服务端无法读取磁盘列表：Windows 服务端缺少 wmic 组件。\n'
          '可点击上方路径手动输入目录（例如 C:\\ 或 D:\\录播），也可直接进入 C 盘。';
    }
    return message;
  }

  /// 构造根目录不可用时的候选目录：先试服务端真实目录（录制目录、缓存、
  /// 各工具输出目录），最后才试常见盘符——盘符枚举在缺 wmic 的机器上不可用。
  Future<List<String>> _rootCandidates() async {
    final candidates = <String>[];
    try {
      final config = await widget.api.getConfig();
      void add(Object? value) {
        final text = value?.toString().trim() ?? '';
        if (text.isNotEmpty && !candidates.contains(text)) candidates.add(text);
      }

      final recorder = config['recorder'];
      if (recorder is Map) add(recorder['savePath']);
      add(config['cacheFolder']);
      final tool = config['tool'];
      if (tool is Map) {
        for (final key in ['download', 'video2mp4', 'videoCut', 'danmu']) {
          final section = tool[key];
          if (section is Map) add(section['savePath']);
        }
      }
      final webhook = config['webhook'];
      if (webhook is Map) add(webhook['recoderFolder']);
    } catch (_) {
      // 读取配置失败时仅保留盘符候选。
    }
    for (final drive in [r'C:\', r'D:\', r'E:\', r'F:\']) {
      if (!candidates.contains(drive)) candidates.add(drive);
    }
    return candidates;
  }

  Future<void> _load(String path) async {
    setState(() {
      _requestedPath = path;
      _loading = true;
      _error = null;
      _notice = null;
      _search.clear();
    });
    try {
      final listing = await widget.api.browseServer(
        path,
        extensions: widget.extensions,
        directoriesOnly: widget.directoriesOnly,
      );
      if (!mounted) return;
      setState(() => _listing = listing);
    } catch (e) {
      if (!mounted) return;
      // 调用方可能传空字符串表示根目录，这里统一按根目录处理。
      final isRoot = path.isEmpty || path == '/';
      if (isRoot && !_triedDriveFallback) {
        _triedDriveFallback = true;
        final candidates = await _rootCandidates();
        for (final candidate in candidates) {
          try {
            final listing = await widget.api.browseServer(
              candidate,
              extensions: widget.extensions,
              directoriesOnly: widget.directoriesOnly,
            );
            if (!mounted) return;
            setState(() {
              _listing = listing;
              _requestedPath = candidate;
              _notice =
                  '服务端无法枚举磁盘盘符（Windows 缺少 wmic 组件），已打开 $candidate。'
                  '可点击上方路径手动进入其它目录。';
            });
            return;
          } catch (_) {
            // 继续尝试下一个候选目录。
          }
        }
      }
      setState(() => _error = _friendlyError(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _editPath(String current) async {
    final controller = TextEditingController(text: current);
    final value = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('输入服务端目录'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(
            hintText: r'例如 C:\录播 或 /home/user/videos',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(controller.text.trim()),
            child: const Text('打开'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (value == null || value.isEmpty || !mounted) return;
    _triedDriveFallback = false;
    await _load(value);
  }

  void _open(ServerFileItem item) {
    if (item.isDirectory) {
      _load(item.path);
      return;
    }
    if (widget.directoriesOnly) return;
    if (!widget.multiSelect) {
      Navigator.of(context).pop([item]);
      return;
    }
    setState(() {
      if (_selected.containsKey(item.path)) {
        _selected.remove(item.path);
      } else {
        _selected[item.path] = item;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = BaoTokens.of(context);
    final query = _search.text.trim().toLowerCase();
    final items = _listing.items
        .where((e) => query.isEmpty || e.name.toLowerCase().contains(query))
        .toList();
    final current = _listing.currentPath.isNotEmpty
        ? _listing.currentPath
        : _requestedPath;
    final parent = _listing.parentPath;
    final canSelectCurrent =
        widget.directoriesOnly && current.isNotEmpty && current != '/';

    return SizedBox(
      height: MediaQuery.of(context).size.height * .86,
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
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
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
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                if (widget.multiSelect)
                  TextButton(
                    onPressed: _selected.isEmpty
                        ? null
                        : () => Navigator.of(
                            context,
                          ).pop(_selected.values.toList()),
                    child: Text('完成(${_selected.length})'),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                IconButton(
                  tooltip: '上一级',
                  onPressed:
                      !_loading &&
                          parent != null &&
                          parent.isNotEmpty &&
                          parent != current
                      ? () => _load(parent)
                      : null,
                  icon: const Icon(Icons.arrow_upward_rounded),
                ),
                Expanded(
                  child: InkWell(
                    onTap: _loading ? null : () => _editPath(current),
                    borderRadius: BorderRadius.circular(6),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      child: Row(
                        children: [
                          Expanded(
                            child: Tooltip(
                              message: '$current（点击手动输入路径）',
                              child: Text(
                                current,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 12, color: t.ink2),
                              ),
                            ),
                          ),
                          Icon(Icons.edit_outlined, size: 14, color: t.ink3),
                        ],
                      ),
                    ),
                  ),
                ),
                if (canSelectCurrent)
                  TextButton(
                    onPressed: () => Navigator.of(context).pop([
                      ServerFileItem(
                        name: current.split(RegExp(r'[\\/]')).last,
                        path: current,
                        type: 'directory',
                      ),
                    ]),
                    child: const Text('选择此目录'),
                  ),
              ],
            ),
          ),
          if (!_loading && _listing.items.length > 8)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: TextField(
                controller: _search,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.search, size: 20),
                  hintText: '在当前目录筛选',
                  isDense: true,
                  border: OutlineInputBorder(),
                ),
              ),
            ),
          if (!_loading && _notice != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.info_outline, size: 15, color: t.amber),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      _notice!,
                      style: TextStyle(
                        fontSize: 12,
                        height: 1.35,
                        color: t.ink2,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          const Divider(height: 1),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _error != null
                ? SingleChildScrollView(
                    child: Column(
                      children: [
                        ToolMessage(
                          message: _error!,
                          error: true,
                          onRetry: () => _load(current),
                        ),
                        TextButton.icon(
                          onPressed: () => _editPath(current),
                          icon: const Icon(Icons.edit_outlined, size: 18),
                          label: const Text('手动输入路径'),
                        ),
                      ],
                    ),
                  )
                : items.isEmpty
                ? ToolEmpty(message: query.isEmpty ? '此目录没有可选择的内容' : '没有匹配项')
                : ListView.separated(
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    itemCount: items.length,
                    separatorBuilder: (_, _) => const Divider(height: 1),
                    itemBuilder: (context, index) {
                      final item = items[index];
                      final selected = _selected.containsKey(item.path);
                      return ListTile(
                        dense: true,
                        minLeadingWidth: 28,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 3,
                        ),
                        leading: Icon(
                          item.isDirectory
                              ? Icons.folder_outlined
                              : Icons.insert_drive_file_outlined,
                          color: item.isDirectory ? t.amber : t.blue,
                        ),
                        title: Text(
                          item.name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: item.size != null
                            ? Text(_formatSize(item.size!))
                            : null,
                        trailing: item.isDirectory
                            ? const Icon(Icons.chevron_right)
                            : widget.multiSelect
                            ? Checkbox(
                                value: selected,
                                onChanged: (_) => _open(item),
                              )
                            : null,
                        selected: selected,
                        onTap: () => _open(item),
                      );
                    },
                  ),
          ),
          if (widget.extensions.isNotEmpty && !widget.directoriesOnly)
            Padding(
              padding: const EdgeInsets.all(12),
              child: Text(
                '仅显示 ${widget.extensions.join(' / ')} 文件；处理在服务端完成',
                style: TextStyle(fontSize: 11, color: t.ink3),
              ),
            ),
        ],
      ),
    );
  }

  String _formatSize(int bytes) {
    if (bytes >= 1024 * 1024 * 1024) {
      return '${(bytes / 1024 / 1024 / 1024).toStringAsFixed(2)} GB';
    }
    if (bytes >= 1024 * 1024) {
      return '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB';
    }
    return '${(bytes / 1024).toStringAsFixed(1)} KB';
  }
}
