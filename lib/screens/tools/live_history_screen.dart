import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../models/baolive_models.dart';
import '../../services/tools_api.dart';
import '../../theme/flush_theme.dart';
import '../../widgets/tool_controls.dart';

class LiveHistoryScreen extends StatefulWidget {
  const LiveHistoryScreen({
    super.key,
    required this.api,
    required this.room,
    this.liveId,
    this.initialDate,
  });

  final BaoLiveToolsApi api;
  final RecorderItem room;
  final String? liveId;
  final DateTime? initialDate;

  @override
  State<LiveHistoryScreen> createState() => _LiveHistoryScreenState();
}

class _LiveHistoryScreenState extends State<LiveHistoryScreen> {
  List<RecordHistoryEntry> _items = const [];
  DateTime? _startDate;
  DateTime? _endDate;
  bool _loading = true;
  String? _error;
  int _page = 1;
  int _pageSize = 10;
  int _total = 0;
  int _requestId = 0;
  int? _deletingId;
  int? _downloadingId;
  double? _downloadProgress;

  @override
  void initState() {
    super.initState();
    final initialDate = widget.initialDate;
    if (initialDate != null) {
      _startDate = initialDate;
      _endDate = initialDate;
    }
    _load();
  }

  Future<void> _load({int? page}) async {
    final requestId = ++_requestId;
    final nextPage = page ?? _page;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final start = _startDate;
      final end = _endDate;
      final data = await widget.api.getRecordHistoryPage(
        channelId: widget.room.channelId,
        providerId: widget.room.providerId,
        liveId: widget.liveId,
        page: nextPage,
        pageSize: _pageSize,
        startTimeMs: start == null
            ? null
            : DateTime(
                start.year,
                start.month,
                start.day,
              ).millisecondsSinceEpoch,
        endTimeMs: end == null
            ? null
            : DateTime(
                    end.year,
                    end.month,
                    end.day + 1,
                  ).millisecondsSinceEpoch -
                  1,
      );
      if (!mounted || requestId != _requestId) return;
      final rawItems = data['data'];
      final pagination = data['pagination'];
      final pageData = pagination is Map ? pagination : const {};
      setState(() {
        _items = rawItems is List
            ? rawItems
                  .whereType<Map>()
                  .map(
                    (e) => RecordHistoryEntry.fromJson(
                      Map<String, dynamic>.from(e),
                    ),
                  )
                  .toList()
            : const [];
        _total = (pageData['total'] as num?)?.toInt() ?? _items.length;
        _page = (pageData['page'] as num?)?.toInt() ?? nextPage;
        _pageSize = (pageData['pageSize'] as num?)?.toInt() ?? _pageSize;
      });
    } catch (e) {
      if (mounted && requestId == _requestId) {
        setState(() => _error = toolErrorMessage(e));
      }
    } finally {
      if (mounted && requestId == _requestId) {
        setState(() => _loading = false);
      }
    }
  }

  Future<void> _pickDate(bool start) async {
    final current = start ? _startDate : _endDate;
    final now = DateTime.now();
    final selected = await showDatePicker(
      context: context,
      initialDate: current ?? now,
      firstDate: DateTime(2000),
      lastDate: DateTime(now.year + 1),
      helpText: start ? '选择开始日期' : '选择结束日期',
    );
    if (selected == null || !mounted) return;
    setState(() {
      if (start) {
        _startDate = selected;
      } else {
        _endDate = selected;
      }
    });
    await _load(page: 1);
  }

  Future<void> _delete(RecordHistoryEntry item) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('删除直播记录'),
        content: Text('确定删除“${item.formattedDateTitle}”吗？此操作不可撤销。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _deletingId = item.id);
    try {
      await widget.api.deleteRecordHistory(item.id);
      if (!mounted) return;
      showToolResult(context, '直播记录已删除');
      await _load(page: _items.length == 1 && _page > 1 ? _page - 1 : _page);
    } catch (e) {
      if (mounted) showToolResult(context, toolErrorMessage(e), error: true);
    } finally {
      if (mounted) setState(() => _deletingId = null);
    }
  }

  Future<void> _download(RecordHistoryEntry item) async {
    setState(() {
      _downloadingId = item.id;
      _downloadProgress = null;
    });
    try {
      final info = await widget.api.getRecordFileInfo(item.id);
      final path = (info['videoFilePath'] ?? item.videoFilePath ?? '')
          .toString();
      final match = RegExp(r'\.([a-zA-Z0-9]+)$').firstMatch(path);
      final extension = match?.group(1)?.toLowerCase() ?? 'mp4';
      final directory = await getApplicationDocumentsDirectory();
      final file = File(
        '${directory.path}/record_${item.id}_${DateTime.now().millisecondsSinceEpoch}.$extension',
      );
      await widget.api.downloadRecordHistory(
        file,
        item.id,
        onProgress: (received, total) {
          if (!mounted) return;
          setState(() {
            _downloadProgress = total > 0 ? received / total : null;
          });
        },
      );
      if (!mounted) return;
      showToolResult(context, '下载完成：${file.path}');
      await Share.shareXFiles([
        XFile(file.path),
      ], text: item.formattedDateTitle);
    } catch (e) {
      if (mounted) showToolResult(context, toolErrorMessage(e), error: true);
    } finally {
      if (mounted) {
        setState(() {
          _downloadingId = null;
          _downloadProgress = null;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final pageCount = _total == 0 ? 1 : (_total / _pageSize).ceil();
    return ToolPageScaffold(
      title: widget.liveId == null ? '直播记录' : '本场录制片段',
      subtitle:
          '${widget.room.ownerName} · ${widget.room.platformLabel} · ${widget.room.channelId}',
      onRefresh: () => _load(),
      actions: [
        IconButton(
          tooltip: '刷新',
          onPressed: _loading ? null : () => _load(),
          icon: const Icon(Icons.refresh),
        ),
      ],
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ToolSection(
            title: '查询条件',
            description: widget.liveId == null
                ? '日期按手机本地时区筛选；结束日期包含当天全部记录。'
                : '仅显示当前直播场次的片段；日期按手机本地时区筛选。',
            children: [
              LayoutBuilder(
                builder: (context, constraints) {
                  final children = [_dateButton(true), _dateButton(false)];
                  if (constraints.maxWidth < 340) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [children[0], children[1]],
                    );
                  }
                  return Row(
                    children: [
                      Expanded(child: children[0]),
                      const SizedBox(width: 10),
                      Expanded(child: children[1]),
                    ],
                  );
                },
              ),
              if (_startDate != null || _endDate != null)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: _loading
                        ? null
                        : () {
                            setState(() {
                              _startDate = null;
                              _endDate = null;
                            });
                            _load(page: 1);
                          },
                    icon: const Icon(Icons.clear, size: 18),
                    label: const Text('清除日期筛选'),
                  ),
                ),
            ],
          ),
          if (_error != null)
            ToolMessage(message: _error!, error: true, onRetry: () => _load()),
          if (_downloadingId != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _downloadProgress == null
                        ? '正在下载记录 $_downloadingId，请勿断开网络'
                        : '正在下载 ${(_downloadProgress! * 100).toStringAsFixed(0)}%',
                    style: const TextStyle(fontSize: 12),
                  ),
                  const SizedBox(height: 8),
                  LinearProgressIndicator(value: _downloadProgress),
                ],
              ),
            ),
          if (_loading && _items.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 64),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (_items.isEmpty)
            ToolEmpty(
              message: _error == null ? '没有查询到相关直播记录' : '暂时无法显示记录',
              action: OutlinedButton(
                onPressed: () => _load(page: 1),
                child: const Text('重新查询'),
              ),
            )
          else ...[
            for (final item in _items) _recordTile(item),
            if (_loading)
              const Padding(
                padding: EdgeInsets.all(12),
                child: Center(child: CircularProgressIndicator()),
              ),
          ],
          if (_total > 0) ...[
            ToolDropdown<int>(
              label: '每页记录数',
              value: _pageSize,
              items: const [10, 20, 30, 40],
              onChanged: _loading
                  ? null
                  : (value) {
                      if (value == null) return;
                      setState(() => _pageSize = value);
                      _load(page: 1);
                    },
            ),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: !_loading && _page > 1
                        ? () => _load(page: _page - 1)
                        : null,
                    icon: const Icon(Icons.chevron_left),
                    label: const Text('上一页'),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Text(
                    '$_page / $pageCount\n共 $_total 条',
                    textAlign: TextAlign.center,
                  ),
                ),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: !_loading && _page < pageCount
                        ? () => _load(page: _page + 1)
                        : null,
                    icon: const Icon(Icons.chevron_right),
                    label: const Text('下一页'),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _dateButton(bool start) {
    final date = start ? _startDate : _endDate;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: OutlinedButton.icon(
        onPressed: _loading ? null : () => _pickDate(start),
        style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
        icon: const Icon(Icons.date_range_outlined, size: 19),
        label: Text(
          date == null
              ? (start ? '开始日期（全部）' : '结束日期（全部）')
              : '${start ? '开始' : '结束'} ${_dateText(date)}',
          overflow: TextOverflow.ellipsis,
        ),
      ),
    );
  }

  Widget _recordTile(RecordHistoryEntry item) {
    final t = BaoTokens.of(context);
    final busy = _deletingId != null || _downloadingId != null;
    final meta = <String>[
      '录制 ${_timeText(item.startTimeMs)}',
      if (item.recordEndTimeMs != null)
        '结束 ${_timeText(item.recordEndTimeMs!)}',
      if (item.durationSec != null) '视频 ${_durationText(item.durationSec!)}',
      if (item.danmaNum != null) '${item.danmaNum} 条弹幕',
      if (item.interactNum != null) '${item.interactNum} 人互动',
      if (item.danmaDensity != null)
        '${item.danmaDensity!.toStringAsFixed(2)} 条/秒',
    ];
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(14, 14, 8, 8),
      decoration: BoxDecoration(
        border: Border.all(color: t.line),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            item.title.trim().isEmpty ? '未命名直播' : item.title,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: t.ink1,
            ),
          ),
          const SizedBox(height: 7),
          Text(
            meta.join('\n'),
            style: TextStyle(fontSize: 12, height: 1.6, color: t.ink3),
          ),
          Wrap(
            spacing: 2,
            children: [
              TextButton.icon(
                onPressed: busy ? null : () => Navigator.pop(context, item),
                icon: const Icon(Icons.play_circle_outline, size: 20),
                label: const Text('播放'),
              ),
              TextButton.icon(
                onPressed: busy ? null : () => _download(item),
                icon: const Icon(Icons.download_outlined, size: 20),
                label: Text(_downloadingId == item.id ? '下载中' : '下载分享'),
              ),
              TextButton.icon(
                onPressed: busy ? null : () => _delete(item),
                style: TextButton.styleFrom(foregroundColor: t.red),
                icon: const Icon(Icons.delete_outline, size: 20),
                label: Text(_deletingId == item.id ? '删除中' : '删除'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

String _dateText(DateTime date) {
  final month = date.month.toString().padLeft(2, '0');
  final day = date.day.toString().padLeft(2, '0');
  return '${date.year}-$month-$day';
}

String _timeText(int timestamp) {
  final date = DateTime.fromMillisecondsSinceEpoch(timestamp);
  final hour = date.hour.toString().padLeft(2, '0');
  final minute = date.minute.toString().padLeft(2, '0');
  return '${_dateText(date)} $hour:$minute';
}

String _durationText(int seconds) {
  final hour = seconds ~/ 3600;
  final minute = (seconds % 3600) ~/ 60;
  final second = seconds % 60;
  return '$hour:${minute.toString().padLeft(2, '0')}:${second.toString().padLeft(2, '0')}';
}
