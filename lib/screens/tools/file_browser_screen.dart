import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../models/tool_models.dart';
import '../../services/tools_api.dart';
import '../../theme/flush_theme.dart';
import '../../widgets/tool_controls.dart';

class FileBrowserScreen extends StatefulWidget {
  const FileBrowserScreen({super.key, required this.api, this.initialPath});

  final BaoLiveToolsApi api;
  final String? initialPath;

  @override
  State<FileBrowserScreen> createState() => _FileBrowserScreenState();
}

class _FileBrowserScreenState extends State<FileBrowserScreen> {
  final _filterController = TextEditingController();
  ServerDirectoryListing _listing = const ServerDirectoryListing(items: []);
  String _requestedPath = '';
  String? _error;
  bool _loading = true;
  bool _deleting = false;
  String? _deletingPath;
  String? _downloadingPath;
  String _downloadingName = '';
  int _receivedBytes = 0;
  int _totalBytes = 0;
  int _requestSerial = 0;

  @override
  void initState() {
    super.initState();
    _start();
  }

  /// 打开时的落点：优先用调用方给的路径；没有则落在服务端「录制保存目录」。
  /// 不能直接传 null——`/files/list` 在服务端无法枚举盘符时（缺 wmic）会回落
  /// 到 `C:\`，用户看到的就是一堆系统目录。
  Future<void> _start() async {
    final initial = widget.initialPath?.trim() ?? '';
    if (initial.isNotEmpty) {
      await _load(initial);
      return;
    }

    String? savePath;
    try {
      final config = await widget.api.getConfig();
      final recorder = config['recorder'];
      if (recorder is Map) {
        final raw = (recorder['savePath'] ?? '').toString().trim();
        if (raw.isNotEmpty) savePath = raw;
      }
    } catch (_) {
      savePath = null;
    }
    if (!mounted) return;
    await _load(savePath);
  }

  @override
  void dispose() {
    _requestSerial++;
    _filterController.dispose();
    super.dispose();
  }

  String? get _refreshPath => _requestedPath.isEmpty ? null : _requestedPath;

  String get _displayPath {
    if (_loading || _error != null || _listing.currentPath.isEmpty) {
      return _requestedPath;
    }
    return _listing.currentPath;
  }

  double? get _downloadProgress {
    if (_totalBytes <= 0) return null;
    return (_receivedBytes / _totalBytes).clamp(0.0, 1.0);
  }

  Future<void> _load([String? path]) async {
    final serial = ++_requestSerial;
    setState(() {
      _requestedPath = path ?? '';
      _loading = true;
      _error = null;
    });
    try {
      final listing = await widget.api.browseRecordings(
        path?.isEmpty == true ? null : path,
      );
      if (!mounted || serial != _requestSerial) return;
      setState(() => _listing = listing);
    } catch (error) {
      if (!mounted || serial != _requestSerial) return;
      setState(() => _error = toolErrorMessage(error));
    } finally {
      if (mounted && serial == _requestSerial) {
        setState(() => _loading = false);
      }
    }
  }

  Future<void> _refresh() {
    if (_loading || _deleting) return Future<void>.value();
    return _load(_refreshPath);
  }

  void _openDirectory(String path) {
    if (_loading || _deleting) return;
    _filterController.clear();
    _load(path);
  }

  Future<void> _confirmDelete(ServerFileItem item) async {
    if (!item.canDelete || _deleting || _loading) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        final t = BaoTokens.of(dialogContext);
        return AlertDialog(
          title: const Text('删除文件'),
          content: Text('确定删除文件“${item.name}”吗？\n此操作不可撤销。'),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('取消'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: t.red),
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('删除'),
            ),
          ],
        );
      },
    );
    if (confirmed != true || !mounted) return;

    setState(() {
      _deleting = true;
      _deletingPath = item.path;
    });
    try {
      await widget.api.deleteRecording(item.path);
      if (!mounted) return;
      showToolResult(context, '已删除 ${item.name}');
      await _load(_refreshPath);
    } catch (error) {
      if (mounted) {
        showToolResult(context, '删除失败：${toolErrorMessage(error)}', error: true);
      }
    } finally {
      if (mounted) {
        setState(() {
          _deleting = false;
          _deletingPath = null;
        });
      }
    }
  }

  Future<void> _downloadAndShare(ServerFileItem item) async {
    if (item.isDirectory || _downloadingPath != null) return;
    setState(() {
      _downloadingPath = item.path;
      _downloadingName = item.name;
      _receivedBytes = 0;
      _totalBytes = item.size ?? 0;
    });

    File? destination;
    var downloaded = false;
    try {
      final documents = await getApplicationDocumentsDirectory();
      final directory = Directory(
        '${documents.path}${Platform.pathSeparator}baolive_downloads',
      );
      await directory.create(recursive: true);
      destination = File(
        '${directory.path}${Platform.pathSeparator}${_safeFileName(item.name)}',
      );
      await widget.api.downloadRecording(
        destination,
        item.path,
        onProgress: (received, total) {
          if (!mounted || _downloadingPath != item.path) return;
          setState(() {
            _receivedBytes = received;
            if (total > 0) _totalBytes = total;
          });
        },
      );
      downloaded = true;
    } catch (error) {
      if (mounted) {
        showToolResult(context, '下载失败：${toolErrorMessage(error)}', error: true);
      }
    } finally {
      if (mounted) {
        setState(() {
          _downloadingPath = null;
          _downloadingName = '';
          _receivedBytes = 0;
          _totalBytes = 0;
        });
      }
    }

    if (!downloaded || destination == null) return;
    if (mounted) {
      showToolResult(context, '已保存到 Documents/baolive_downloads，正在打开分享');
    }
    try {
      await Share.shareXFiles([XFile(destination.path)]);
    } catch (error) {
      if (mounted) {
        showToolResult(
          context,
          '文件已下载，但无法打开系统分享：${toolErrorMessage(error)}',
          error: true,
        );
      }
    }
  }

  List<({String label, String path})> _breadcrumbs() {
    final root = _listing.rootPath;
    final current = _listing.currentPath;
    if (root.isEmpty) return const [];

    final result = <({String label, String path})>[(label: '录制目录', path: root)];
    if (current.isEmpty || !current.startsWith(root)) return result;

    final separator = root.contains('\\') ? '\\' : '/';
    final relative = current.substring(root.length);
    final segments = relative
        .split(RegExp(r'[\\/]+'))
        .where((segment) => segment.isNotEmpty);
    var cursor = root;
    for (final segment in segments) {
      cursor = '$cursor${cursor.endsWith(separator) ? '' : separator}$segment';
      result.add((label: segment, path: cursor));
    }
    return result;
  }

  @override
  Widget build(BuildContext context) {
    final t = BaoTokens.of(context);
    final parent = _listing.parentPath;
    final canGoParent =
        !_loading &&
        !_deleting &&
        _error == null &&
        parent != null &&
        parent.isNotEmpty &&
        parent != _listing.currentPath;
    final query = _filterController.text.trim().toLowerCase();
    final visibleItems = _listing.items
        .where(
          (item) => query.isEmpty || item.name.toLowerCase().contains(query),
        )
        .toList();
    final breadcrumbs = _breadcrumbs();

    return ToolPageScaffold(
      title: '文件浏览器',
      subtitle: '浏览、下载或管理服务端录制文件',
      scrollable: false,
      actions: [
        IconButton(
          tooltip: '返回上级',
          onPressed: canGoParent ? () => _openDirectory(parent) : null,
          icon: const Icon(Icons.arrow_upward_rounded),
        ),
        IconButton(
          tooltip: '刷新',
          onPressed: _loading || _deleting ? null : _refresh,
          icon: const Icon(Icons.refresh_rounded),
        ),
        const SizedBox(width: 4),
      ],
      bottom: _downloadingPath == null
          ? null
          : _DownloadProgressBar(
              name: _downloadingName,
              received: _receivedBytes,
              total: _totalBytes,
              progress: _downloadProgress,
            ),
      body: RefreshIndicator(
        color: t.navActive,
        backgroundColor: t.canvas,
        onRefresh: _refresh,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
          children: [
            if (breadcrumbs.isNotEmpty && _error == null) ...[
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (
                      var index = 0;
                      index < breadcrumbs.length;
                      index++
                    ) ...[
                      if (index > 0)
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 5),
                          child: Icon(
                            Icons.chevron_right,
                            size: 16,
                            color: t.ink3,
                          ),
                        ),
                      InkWell(
                        onTap: _loading || _deleting
                            ? null
                            : () => _openDirectory(breadcrumbs[index].path),
                        borderRadius: BorderRadius.circular(4),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 3,
                            vertical: 8,
                          ),
                          child: Text(
                            breadcrumbs[index].label,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: index == breadcrumbs.length - 1
                                  ? FontWeight.w600
                                  : FontWeight.w400,
                              color: index == breadcrumbs.length - 1
                                  ? t.ink1
                                  : t.navActive,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 5),
            ],
            Tooltip(
              message: _displayPath.isEmpty ? '录制目录' : _displayPath,
              child: Text(
                '当前路径：${_displayPath.isEmpty ? '--' : _displayPath}',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, height: 1.5, color: t.ink3),
              ),
            ),
            if (!_loading && _error == null && _listing.items.isNotEmpty) ...[
              const SizedBox(height: 14),
              TextField(
                controller: _filterController,
                onChanged: (_) => setState(() {}),
                textInputAction: TextInputAction.search,
                decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.search, size: 20),
                  suffixIcon: _filterController.text.isEmpty
                      ? null
                      : IconButton(
                          tooltip: '清除筛选',
                          onPressed: () {
                            _filterController.clear();
                            setState(() {});
                          },
                          icon: const Icon(Icons.clear, size: 19),
                        ),
                  hintText: '筛选当前目录（${_listing.items.length} 项）',
                  isDense: true,
                  border: const OutlineInputBorder(),
                ),
              ),
            ],
            if (_loading)
              const SizedBox(
                height: 300,
                child: Center(child: CircularProgressIndicator()),
              )
            else if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 32),
                child: ToolMessage(
                  message: _error!,
                  error: true,
                  onRetry: () => _load(_refreshPath),
                ),
              )
            else if (visibleItems.isEmpty)
              ToolEmpty(
                message: _listing.items.isEmpty
                    ? '此目录没有文件'
                    : '没有匹配“${_filterController.text.trim()}”的内容',
                action: _listing.items.isEmpty
                    ? null
                    : TextButton(
                        onPressed: () {
                          _filterController.clear();
                          setState(() {});
                        },
                        child: const Text('清除筛选'),
                      ),
              )
            else ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(0, 16, 0, 4),
                child: Text(
                  query.isEmpty
                      ? '共 ${visibleItems.length} 项'
                      : '匹配 ${visibleItems.length} / ${_listing.items.length} 项',
                  style: TextStyle(fontSize: 12, color: t.ink3),
                ),
              ),
              for (var index = 0; index < visibleItems.length; index++)
                _ServerFileRow(
                  item: visibleItems[index],
                  hasBorder: index < visibleItems.length - 1,
                  deleting: _deletingPath == visibleItems[index].path,
                  downloading: _downloadingPath == visibleItems[index].path,
                  actionsEnabled:
                      !_loading && !_deleting && _downloadingPath == null,
                  onOpen: _openDirectory,
                  onDelete: _confirmDelete,
                  onDownload: _downloadAndShare,
                ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ServerFileRow extends StatelessWidget {
  const _ServerFileRow({
    required this.item,
    required this.hasBorder,
    required this.deleting,
    required this.downloading,
    required this.actionsEnabled,
    required this.onOpen,
    required this.onDelete,
    required this.onDownload,
  });

  final ServerFileItem item;
  final bool hasBorder;
  final bool deleting;
  final bool downloading;
  final bool actionsEnabled;
  final ValueChanged<String> onOpen;
  final ValueChanged<ServerFileItem> onDelete;
  final ValueChanged<ServerFileItem> onDownload;

  @override
  Widget build(BuildContext context) {
    final t = BaoTokens.of(context);
    final isXml = item.name.toLowerCase().endsWith('.xml');
    final kind = item.isDirectory
        ? '目录'
        : item.fileKind == 'video'
        ? '视频'
        : isXml
        ? '弹幕'
        : '文件';
    final icon = item.isDirectory
        ? Icons.folder_outlined
        : item.fileKind == 'video'
        ? Icons.video_file_outlined
        : isXml
        ? Icons.subtitles_outlined
        : Icons.insert_drive_file_outlined;
    final iconColor = item.isDirectory
        ? t.amber
        : item.fileKind == 'video'
        ? t.emerald
        : isXml
        ? t.violet
        : t.blue;
    final details = <String>[
      kind,
      if (!item.isDirectory) _formatFileSize(item.size),
      _formatFileTime(item.mtimeMs),
    ].join(' · ');

    return Container(
      decoration: BoxDecoration(
        border: Border(
          bottom: hasBorder ? BorderSide(color: t.line) : BorderSide.none,
        ),
      ),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(vertical: 5),
        minLeadingWidth: 32,
        leading: Icon(icon, color: iconColor, size: 25),
        title: Text(
          item.name,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w500,
            color: t.ink1,
          ),
        ),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 5),
          child: Text(
            details,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 11, height: 1.45, color: t.ink3),
          ),
        ),
        trailing: item.isDirectory
            ? const Icon(Icons.chevron_right)
            : Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: '下载并分享',
                    onPressed: actionsEnabled ? () => onDownload(item) : null,
                    icon: downloading
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.download_outlined, size: 21),
                  ),
                  if (item.canDelete)
                    IconButton(
                      tooltip: '删除',
                      color: t.red,
                      onPressed: actionsEnabled ? () => onDelete(item) : null,
                      icon: deleting
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.delete_outline, size: 21),
                    ),
                ],
              ),
        onTap: item.isDirectory && actionsEnabled
            ? () => onOpen(item.path)
            : null,
      ),
    );
  }
}

class _DownloadProgressBar extends StatelessWidget {
  const _DownloadProgressBar({
    required this.name,
    required this.received,
    required this.total,
    required this.progress,
  });

  final String name;
  final int received;
  final int total;
  final double? progress;

  @override
  Widget build(BuildContext context) {
    final t = BaoTokens.of(context);
    final percentage = progress == null
        ? '等待大小信息'
        : '${(progress! * 100).floor()}%';
    final bytes = total > 0
        ? '${_formatFileSize(received)} / ${_formatFileSize(total)}'
        : _formatFileSize(received);
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 14),
      decoration: BoxDecoration(
        color: t.canvas,
        border: Border(top: BorderSide(color: t.line)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '正在下载 $name',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 13, color: t.ink1),
                ),
              ),
              const SizedBox(width: 12),
              Text(
                percentage,
                style: numStyle(
                  TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: t.navActive,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 9),
          LinearProgressIndicator(
            value: progress,
            minHeight: 4,
            color: t.navActive,
            backgroundColor: t.trackBg,
          ),
          const SizedBox(height: 6),
          Text(
            '$bytes · 保存到 Documents/baolive_downloads',
            style: TextStyle(fontSize: 11, color: t.ink3),
          ),
        ],
      ),
    );
  }
}

String _safeFileName(String raw) {
  var name = raw.trim().replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1F]'), '_');
  name = name.replaceAll(RegExp(r'[. ]+$'), '');
  if (name.isEmpty || name == '.' || name == '..') {
    return 'download_${DateTime.now().millisecondsSinceEpoch}';
  }
  return name;
}

String _formatFileSize(int? bytes) {
  if (bytes == null || bytes < 0) return '--';
  if (bytes < 1024) return '$bytes B';
  const units = ['KB', 'MB', 'GB', 'TB'];
  var value = bytes / 1024;
  var unit = 0;
  while (value >= 1024 && unit < units.length - 1) {
    value /= 1024;
    unit++;
  }
  return '${value.toStringAsFixed(value < 10 ? 1 : 0)} ${units[unit]}';
}

String _formatFileTime(int? timestamp) {
  if (timestamp == null || timestamp <= 0) return '--';
  final time = DateTime.fromMillisecondsSinceEpoch(timestamp).toLocal();
  String two(int value) => value.toString().padLeft(2, '0');
  return '${time.year}-${two(time.month)}-${two(time.day)} '
      '${two(time.hour)}:${two(time.minute)}:${two(time.second)}';
}
