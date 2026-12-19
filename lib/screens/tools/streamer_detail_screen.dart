import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../models/baolive_models.dart';
import '../../services/baolive_controller.dart';
import '../../services/tools_api.dart';
import '../../theme/flush_theme.dart';
import '../../widgets/tool_controls.dart';
import '../room_settings_sheet.dart';
import 'file_browser_screen.dart';
import 'live_history_screen.dart';

class StreamerDetailScreen extends StatefulWidget {
  const StreamerDetailScreen({
    super.key,
    required this.controller,
    required this.room,
  });

  final BaoLiveController controller;
  final RecorderItem room;

  @override
  State<StreamerDetailScreen> createState() => _StreamerDetailScreenState();
}

class _StreamerDetailScreenState extends State<StreamerDetailScreen> {
  late final BaoLiveToolsApi _api;
  Map<String, dynamic> _detail = const {};
  List<Map<String, dynamic>> _recentClips = const [];
  bool _loading = true;
  bool _recentLoading = true;
  bool _cutBusy = false;
  String? _error;
  String? _recentError;
  int _requestId = 0;
  int _page = 1;
  int _pageSize = 10;
  int _total = 0;
  int _activeTab = 0;
  String? _expandedSession;
  late DateTime _calendarMonth;
  Map<String, int> _calendarCounts = const {};
  bool _calendarLoading = false;
  bool _calendarRequested = false;
  String? _calendarError;
  int _calendarRequestId = 0;

  RecorderItem get _room {
    return widget.controller.recorders.firstWhere(
      (item) => item.id == widget.room.id,
      orElse: () => widget.room,
    );
  }

  Map<String, dynamic> get _recorderInfo => _map(_detail['recorderInfo']);

  bool get _isRecording {
    final state = _recorderInfo['state']?.toString();
    return state == null ? _room.isRecording : state == 'recording';
  }

  @override
  void initState() {
    super.initState();
    _api = BaoLiveToolsApi(widget.controller.api);
    final now = DateTime.now();
    _calendarMonth = DateTime(now.year, now.month);
    _load();
    _loadRecentClips();
  }

  @override
  void dispose() {
    _requestId++;
    _calendarRequestId++;
    super.dispose();
  }

  Future<void> _load({int? page}) async {
    final requestId = ++_requestId;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await _api.getStreamerDetail(
        _room.id,
        page: page ?? _page,
        pageSize: _pageSize,
      );
      if (!mounted || requestId != _requestId) return;
      final pagination = _map(data['pagination']);
      setState(() {
        _detail = data;
        _page = _int(pagination['page'], page ?? _page);
        _pageSize = _int(pagination['pageSize'], _pageSize);
        _total = _int(pagination['total']);
      });
    } catch (error) {
      if (mounted && requestId == _requestId) {
        setState(() => _error = toolErrorMessage(error));
      }
    } finally {
      if (mounted && requestId == _requestId) {
        setState(() => _loading = false);
      }
    }
  }

  Future<void> _loadRecentClips() async {
    setState(() {
      _recentLoading = true;
      _recentError = null;
    });
    try {
      final items = await _api.getRecentRecordClips(
        channelId: _room.channelId,
        providerId: _room.providerId,
      );
      if (mounted) setState(() => _recentClips = items);
    } catch (error) {
      if (mounted) setState(() => _recentError = toolErrorMessage(error));
    } finally {
      if (mounted) setState(() => _recentLoading = false);
    }
  }

  Future<void> _refreshAll() async {
    await Future.wait([
      _load(),
      _loadRecentClips(),
      if (_calendarRequested) _loadCalendar(),
    ]);
  }

  Future<void> _cutRecording() async {
    if (_cutBusy) return;
    setState(() => _cutBusy = true);
    try {
      await _api.cutRecorder(_room.id);
      if (!mounted) return;
      showToolResult(context, '已切割当前录制');
      await _refreshAll();
    } catch (error) {
      if (mounted) {
        showToolResult(context, toolErrorMessage(error), error: true);
      }
    } finally {
      if (mounted) setState(() => _cutBusy = false);
    }
  }

  Future<void> _openSettings() async {
    await openRoomSettingsSheet(
      context: context,
      controller: widget.controller,
      room: _room,
    );
    if (mounted) await _refreshAll();
  }

  Future<void> _openHistory({DateTime? date, String? liveId}) async {
    final item = await Navigator.of(context).push<RecordHistoryEntry>(
      MaterialPageRoute(
        builder: (_) => LiveHistoryScreen(
          api: _api,
          room: _room,
          initialDate: date,
          liveId: liveId,
        ),
      ),
    );
    if (item != null && mounted) Navigator.of(context).pop(item);
  }

  void _playClip(Map<String, dynamic> clip) {
    final id = _int(clip['id']);
    if (id <= 0) {
      showToolResult(context, '该片段缺少记录 ID，无法播放', error: true);
      return;
    }
    final start = _optionalMs(
      clip['recordStartTime'] ?? clip['record_start_time'],
    );
    Navigator.of(context).pop(
      RecordHistoryEntry(
        id: id,
        title: (clip['title'] ?? '录制片段').toString(),
        startTimeMs: start ?? 0,
        durationSec: _nullableInt(
          clip['videoDuration'] ?? clip['video_duration'],
        ),
        videoFilePath: (clip['videoFilePath'] ?? clip['video_file'])
            ?.toString(),
        liveStartTimeMs: _optionalMs(
          clip['liveStartTime'] ?? clip['live_start_time'],
        ),
        recordEndTimeMs: _optionalMs(
          clip['recordEndTime'] ?? clip['record_end_time'],
        ),
      ),
    );
  }

  void _openRecordingFolder() {
    final handle = _map(_recorderInfo['recordHandle']);
    final path = (handle['savePath'] ?? '').toString();
    if (path.isEmpty) {
      showToolResult(context, '服务端尚未返回当前录制目录', error: true);
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => FileBrowserScreen(api: _api, initialPath: path),
      ),
    );
  }

  Future<void> _copyRoomId() async {
    await Clipboard.setData(ClipboardData(text: _room.channelId));
    if (mounted) showToolResult(context, '已复制房间号 ${_room.channelId}');
  }

  void _selectTab(int index) {
    setState(() => _activeTab = index);
    if (index == 1 && !_calendarRequested) _loadCalendar();
  }

  Future<void> _setCalendarMonth(DateTime month) async {
    setState(() => _calendarMonth = DateTime(month.year, month.month));
    await _loadCalendar();
  }

  Future<void> _pickCalendarMonth() async {
    final now = DateTime.now();
    final selected = await showDatePicker(
      context: context,
      initialDate: _calendarMonth,
      firstDate: DateTime(2000),
      lastDate: DateTime(now.year + 1, 12),
      initialDatePickerMode: DatePickerMode.year,
      helpText: '选择录制日历月份',
    );
    if (selected != null && mounted) await _setCalendarMonth(selected);
  }

  Future<void> _loadCalendar() async {
    final requestId = ++_calendarRequestId;
    setState(() {
      _calendarRequested = true;
      _calendarLoading = true;
      _calendarError = null;
    });
    try {
      final start = DateTime(_calendarMonth.year, _calendarMonth.month);
      final end = DateTime(_calendarMonth.year, _calendarMonth.month + 1);
      final timestamps = await _api.getRecordCalendar(
        recorderId: _room.id,
        startTimeMs: start.millisecondsSinceEpoch,
        endTimeMs: end.millisecondsSinceEpoch,
      );
      if (!mounted || requestId != _calendarRequestId) return;
      final counts = <String, int>{};
      for (final timestamp in timestamps) {
        final key = _dateKey(DateTime.fromMillisecondsSinceEpoch(timestamp));
        counts[key] = (counts[key] ?? 0) + 1;
      }
      setState(() => _calendarCounts = counts);
    } catch (error) {
      if (mounted && requestId == _calendarRequestId) {
        setState(() => _calendarError = toolErrorMessage(error));
      }
    } finally {
      if (mounted && requestId == _calendarRequestId) {
        setState(() => _calendarLoading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return ToolPageScaffold(
      title: '主播详情',
      subtitle: '${_room.platformLabel} · 房间号 ${_room.channelId}',
      onRefresh: _refreshAll,
      actions: [
        IconButton(
          tooltip: '刷新',
          onPressed: _loading ? null : _refreshAll,
          icon: const Icon(Icons.refresh),
        ),
      ],
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_error != null)
            ToolMessage(message: _error!, error: true, onRetry: _load),
          _buildHero(context),
          if (_isRecording) _buildCurrentRecording(context),
          if (_loading && _detail.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 64),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (_detail.isNotEmpty) ...[
            _buildSummary(context),
            DefaultTabController(
              length: 4,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TabBar(
                    isScrollable: true,
                    onTap: _selectTab,
                    tabs: const [
                      Tab(text: '时间线'),
                      Tab(text: '录制日历'),
                      Tab(text: '最近片段'),
                      Tab(text: '最近场次'),
                    ],
                  ),
                  const SizedBox(height: 16),
                  _buildActiveTab(context),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildHero(BuildContext context) {
    final t = BaoTokens.of(context);
    final liveInfo = _map(_recorderInfo['liveInfo']);
    final extra = _map(_recorderInfo['extra']);
    final avatar =
        (liveInfo['avatar'] ?? extra['avatar'] ?? _room.avatarUrl ?? '')
            .toString();
    final streamer = _map(_detail['streamer']);
    final name = (streamer['name'] ?? _room.ownerName).toString();
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        border: Border.all(color: t.line),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 32,
                backgroundColor: t.rowHover,
                foregroundImage: avatar.startsWith('http')
                    ? NetworkImage(avatar)
                    : null,
                child: avatar.startsWith('http')
                    ? null
                    : Icon(Icons.person_outline, color: t.ink3, size: 30),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                        color: t.ink1,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      '${_room.platformLabel} · ${_isRecording ? '录制中' : (_room.disableAutoCheck ? '自动监控已暂停' : '自动监控中')}',
                      style: TextStyle(fontSize: 12, color: t.ink3),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: '复制房间号',
                onPressed: _copyRoomId,
                icon: const Icon(Icons.copy_outlined, size: 20),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              // 开始 / 停止录制入口已移除：录制由电脑端负责。
              OutlinedButton.icon(
                onPressed: () => _openHistory(),
                icon: const Icon(Icons.history, size: 19),
                label: const Text('录制历史'),
              ),
              OutlinedButton.icon(
                onPressed: _openSettings,
                icon: const Icon(Icons.settings_outlined, size: 19),
                label: const Text('直播间设置'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildCurrentRecording(BuildContext context) {
    final t = BaoTokens.of(context);
    final handle = _map(_recorderInfo['recordHandle']);
    final progress = _map(handle['progress']);
    final liveInfo = _map(_recorderInfo['liveInfo']);
    final recorderType = (handle['recorderType'] ?? '').toString();
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: t.red.withValues(alpha: .035),
        border: Border.all(color: t.red.withValues(alpha: .22)),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.fiber_manual_record, size: 15, color: t.red),
              const SizedBox(width: 6),
              const Expanded(
                child: Text(
                  '当前录制',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                ),
              ),
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('观看直播'),
              ),
            ],
          ),
          _factGrid([
            ('录制时间', (progress['time'] ?? '--').toString()),
            ('直播开始', _formatAnyTime(liveInfo['liveStartTime'])),
            ('录制开始', _formatAnyTime(liveInfo['recordStartTime'])),
            ('线路', (_recorderInfo['usedSource'] ?? '--').toString()),
            ('画质', (_recorderInfo['usedStream'] ?? '--').toString()),
          ]),
          Wrap(
            spacing: 6,
            children: [
              if (recorderType == 'bililive' || recorderType == 'mesio')
                TextButton.icon(
                  onPressed: _cutBusy ? null : _cutRecording,
                  icon: const Icon(Icons.content_cut, size: 18),
                  label: Text(_cutBusy ? '切割中' : '切割录制'),
                ),
              TextButton.icon(
                onPressed: _openRecordingFolder,
                icon: const Icon(Icons.folder_open_outlined, size: 18),
                label: const Text('录制目录'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSummary(BuildContext context) {
    final summary = _map(_detail['summary']);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: _factGrid([
        ('总场次', '${_int(summary['sessionCount'])}'),
        ('总录制时长', _formatDuration(summary['totalDuration'])),
        ('总录制片段', '${_int(summary['clipCount'])}'),
        ('总弹幕数', '${_int(summary['totalDanmaNum'])}'),
        ('互动人数', '${_int(summary['totalInteractNum'])}'),
        ('上次录制', _formatAnyTime(summary['lastRecordTime'])),
      ]),
    );
  }

  Widget _factGrid(List<(String, String)> facts) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = (constraints.maxWidth - 10) / 2;
        return Wrap(
          spacing: 10,
          runSpacing: 8,
          children: [
            for (final fact in facts)
              SizedBox(
                width: width,
                child: _FactTile(label: fact.$1, value: fact.$2),
              ),
          ],
        );
      },
    );
  }

  Widget _buildActiveTab(BuildContext context) {
    switch (_activeTab) {
      case 0:
        return _buildTimeline();
      case 1:
        return _buildCalendar(context);
      case 2:
        return _buildRecentClips(context);
      default:
        return _buildSessions(context);
    }
  }

  Widget _buildTimeline() {
    final timeline = _mapList(_recorderInfo['timeline']).reversed.toList();
    if (timeline.isEmpty) return const ToolEmpty(message: '暂无录制时间线');
    final t = BaoTokens.of(context);
    return Column(
      children: [
        for (var index = 0; index < timeline.length; index++)
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  width: 24,
                  child: Column(
                    children: [
                      Container(
                        width: 9,
                        height: 9,
                        margin: const EdgeInsets.only(top: 6),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: t.navActive,
                        ),
                      ),
                      if (index != timeline.length - 1)
                        Expanded(
                          child: Container(width: 1, color: t.lineStrong),
                        ),
                    ],
                  ),
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _formatRange(
                            timeline[index]['startTime'],
                            timeline[index]['endTime'],
                          ),
                          style: TextStyle(fontSize: 12, color: t.ink3),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          (timeline[index]['text'] ?? '状态变更').toString(),
                          style: TextStyle(fontSize: 14, color: t.ink1),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildCalendar(BuildContext context) {
    final t = BaoTokens.of(context);
    final year = _calendarMonth.year;
    final month = _calendarMonth.month;
    final first = DateTime(year, month);
    final days = DateTime(year, month + 1, 0).day;
    final leading = first.weekday - 1;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            IconButton(
              tooltip: '上个月',
              onPressed: _calendarLoading
                  ? null
                  : () => _setCalendarMonth(DateTime(year, month - 1)),
              icon: const Icon(Icons.chevron_left),
            ),
            Expanded(
              child: TextButton(
                onPressed: _calendarLoading ? null : _pickCalendarMonth,
                child: Text(
                  '$year 年 ${month.toString().padLeft(2, '0')} 月',
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
            IconButton(
              tooltip: '下个月',
              onPressed: _calendarLoading
                  ? null
                  : () => _setCalendarMonth(DateTime(year, month + 1)),
              icon: const Icon(Icons.chevron_right),
            ),
          ],
        ),
        const Row(
          children: [
            _WeekdayLabel('一'),
            _WeekdayLabel('二'),
            _WeekdayLabel('三'),
            _WeekdayLabel('四'),
            _WeekdayLabel('五'),
            _WeekdayLabel('六'),
            _WeekdayLabel('日'),
          ],
        ),
        if (_calendarLoading) const LinearProgressIndicator(),
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 7,
            childAspectRatio: .86,
          ),
          itemCount: leading + days,
          itemBuilder: (context, index) {
            if (index < leading) return const SizedBox.shrink();
            final day = index - leading + 1;
            final date = DateTime(year, month, day);
            final count = _calendarCounts[_dateKey(date)] ?? 0;
            return Padding(
              padding: const EdgeInsets.all(2),
              child: InkWell(
                onTap: count == 0 ? null : () => _openHistory(date: date),
                borderRadius: BorderRadius.circular(7),
                child: Container(
                  decoration: BoxDecoration(
                    color: count > 0
                        ? t.navActive.withValues(alpha: .08)
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(7),
                    border: Border.all(
                      color: count > 0
                          ? t.navActive.withValues(alpha: .3)
                          : t.line,
                    ),
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        '$day',
                        style: TextStyle(fontSize: 12, color: t.ink1),
                      ),
                      if (count > 0)
                        Text(
                          '$count 条',
                          style: TextStyle(fontSize: 9, color: t.navActive),
                        ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
        if (_calendarError != null)
          ToolMessage(
            message: _calendarError!,
            error: true,
            onRetry: _loadCalendar,
          )
        else if (!_calendarLoading && _calendarCounts.isEmpty)
          const Padding(
            padding: EdgeInsets.all(16),
            child: Text('本月暂无录制记录', textAlign: TextAlign.center),
          )
        else if (!_calendarLoading)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text(
              '点击有记录的日期查看当天录像',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: t.ink3),
            ),
          ),
      ],
    );
  }

  Widget _buildRecentClips(BuildContext context) {
    if (_recentLoading && _recentClips.isEmpty) {
      return const Padding(
        padding: EdgeInsets.all(48),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (_recentError != null) {
      return ToolMessage(
        message: _recentError!,
        error: true,
        onRetry: _loadRecentClips,
      );
    }
    if (_recentClips.isEmpty) {
      return const ToolEmpty(message: '暂无可播放的录制片段');
    }
    return Column(
      children: [
        if (_recentLoading) const LinearProgressIndicator(),
        for (final clip in _recentClips) _clipCard(context, clip),
      ],
    );
  }

  Widget _clipCard(BuildContext context, Map<String, dynamic> clip) {
    final t = BaoTokens.of(context);
    final size = _int(clip['videoFileSize']);
    final duration = _int(clip['videoDuration'] ?? clip['video_duration']);
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: t.line),
      ),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        leading: CircleAvatar(
          backgroundColor: t.navActive.withValues(alpha: .08),
          foregroundColor: t.navActive,
          child: const Icon(Icons.video_file_outlined),
        ),
        title: Text(
          (clip['title'] ?? '未命名片段').toString(),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        subtitle: Text(
          [
            _formatAnyTime(
              clip['recordStartTime'] ?? clip['record_start_time'],
            ),
            if (duration > 0) formatHms(duration),
            if (size > 0) formatBytes(size),
          ].join('\n'),
        ),
        trailing: IconButton.filledTonal(
          tooltip: '播放片段',
          onPressed: () => _playClip(clip),
          icon: const Icon(Icons.play_arrow),
        ),
        onTap: () => _playClip(clip),
      ),
    );
  }

  Widget _buildSessions(BuildContext context) {
    final sessions = _mapList(_detail['data']);
    if (sessions.isEmpty) return const ToolEmpty(message: '暂无场次数据');
    final pageCount = _total == 0 ? 1 : (_total / _pageSize).ceil();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var index = 0; index < sessions.length; index++)
          _sessionCard(context, sessions[index], index),
        ToolDropdown<int>(
          label: '每页场次数',
          value: _pageSize,
          items: const [5, 10, 20, 30],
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
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Text(
                '$_page / $pageCount\n共 $_total 场',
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
    );
  }

  Widget _sessionCard(
    BuildContext context,
    Map<String, dynamic> session,
    int index,
  ) {
    final t = BaoTokens.of(context);
    final key = (session['sessionKey'] ?? '$index').toString();
    final expanded = _expandedSession == key;
    final active = _isRecording && _page == 1 && index == 0;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        border: Border.all(color: t.line),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 8, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        (session['title'] ?? '未命名场次').toString(),
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    Text(
                      active ? '录制中' : '已完成',
                      style: TextStyle(
                        fontSize: 12,
                        color: active ? t.red : t.emerald,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  [
                    '直播 ${_formatAnyTime(session['liveStartTime'])}',
                    '录制 ${_formatAnyTime(session['recordStartTime'])} 至 ${_formatAnyTime(session['lastRecordTime'])}',
                    '${_formatDuration(session['totalDuration'])} · ${_int(session['clipCount'])} 个片段 · ${_int(session['totalDanmaNum'])} 条弹幕',
                  ].join('\n'),
                  style: TextStyle(fontSize: 12, height: 1.55, color: t.ink3),
                ),
                Wrap(
                  spacing: 4,
                  children: [
                    TextButton.icon(
                      onPressed: () => setState(
                        () => _expandedSession = expanded ? null : key,
                      ),
                      icon: Icon(
                        expanded ? Icons.expand_less : Icons.expand_more,
                        size: 19,
                      ),
                      label: Text(expanded ? '收起统计' : '弹幕统计'),
                    ),
                    TextButton.icon(
                      onPressed: () {
                        final rawLiveId = session['liveId']?.toString();
                        final start = _optionalMs(session['recordStartTime']);
                        _openHistory(
                          liveId: rawLiveId?.isNotEmpty == true
                              ? rawLiveId
                              : null,
                          date: rawLiveId?.isNotEmpty == true || start == null
                              ? null
                              : DateTime.fromMillisecondsSinceEpoch(start),
                        );
                      },
                      icon: const Icon(Icons.video_library_outlined, size: 19),
                      label: const Text('查看片段'),
                    ),
                  ],
                ),
              ],
            ),
          ),
          if (expanded) _buildSessionStats(context, session),
        ],
      ),
    );
  }

  Widget _buildSessionStats(
    BuildContext context,
    Map<String, dynamic> session,
  ) {
    final duration = _double(session['totalDuration']);
    final danma = _int(session['totalDanmaNum']);
    final average = duration <= 0 ? 0.0 : danma / duration * 60;
    return Container(
      margin: const EdgeInsets.fromLTRB(10, 0, 10, 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: BaoTokens.of(context).rowHover,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _factGrid([
            ('总弹幕', '$danma'),
            ('片段数', '${_int(session['clipCount'])}'),
            ('平均弹幕', '${average.toStringAsFixed(1)} 条/分钟'),
            ('互动人数', '${_int(session['totalInteractNum'])}'),
          ]),
          const SizedBox(height: 14),
          const Text(
            '弹幕时间分布',
            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 4),
          Text(
            '峰值：${_peakLabel(session)}',
            style: TextStyle(fontSize: 12, color: BaoTokens.of(context).ink3),
          ),
          const SizedBox(height: 8),
          _DanmaTimelineChart(session: session),
        ],
      ),
    );
  }
}

class _FactTile extends StatelessWidget {
  const _FactTile({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final t = BaoTokens.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: t.rowHover,
        borderRadius: BorderRadius.circular(9),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: TextStyle(fontSize: 11, color: t.ink3)),
          const SizedBox(height: 4),
          Text(
            value,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: t.ink1,
            ),
          ),
        ],
      ),
    );
  }
}

class _WeekdayLabel extends StatelessWidget {
  const _WeekdayLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Text(
          text,
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 11, color: BaoTokens.of(context).ink3),
        ),
      ),
    );
  }
}

class _DanmaTimelineChart extends StatelessWidget {
  const _DanmaTimelineChart({required this.session});

  final Map<String, dynamic> session;

  @override
  Widget build(BuildContext context) {
    final clips = _mapList(session['clips'])
      ..sort(
        (a, b) => (_optionalMs(a['record_start_time']) ?? 0).compareTo(
          _optionalMs(b['record_start_time']) ?? 0,
        ),
      );
    if (!_hasTimeline(clips)) {
      return const ToolEmpty(message: '该场次暂无弹幕时间分布数据');
    }
    final start = _chartRange(clips).$1;
    final end = _chartRange(clips).$2;
    final colors = [
      Colors.green,
      Colors.blue,
      Colors.orange,
      Colors.red,
      Colors.purple,
      Colors.teal,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LayoutBuilder(
          builder: (context, constraints) => SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: CustomPaint(
              size: Size(math.max(constraints.maxWidth, 520), 132),
              painter: _DanmaChartPainter(clips: clips),
            ),
          ),
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(_clock(start), style: const TextStyle(fontSize: 10)),
            Text(_clock(end), style: const TextStyle(fontSize: 10)),
          ],
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 12,
          runSpacing: 4,
          children: [
            for (var index = 0; index < clips.length; index++)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: colors[index % colors.length],
                    ),
                  ),
                  const SizedBox(width: 4),
                  Text('片段 ${index + 1}', style: const TextStyle(fontSize: 11)),
                ],
              ),
          ],
        ),
      ],
    );
  }
}

class _DanmaChartPainter extends CustomPainter {
  const _DanmaChartPainter({required this.clips});

  final List<Map<String, dynamic>> clips;

  @override
  void paint(Canvas canvas, Size size) {
    const colors = [
      Colors.green,
      Colors.blue,
      Colors.orange,
      Colors.red,
      Colors.purple,
      Colors.teal,
    ];
    final range = _chartRange(clips);
    final span = math.max(range.$2 - range.$1, 1);
    final baseline = size.height - 16;
    final grid = Paint()
      ..color = const Color(0xFFE5E7EB)
      ..strokeWidth = 1;
    for (var index = 0; index <= 4; index++) {
      final y = baseline - (baseline - 8) * index / 4;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
    }
    var maxCount = 1;
    for (final clip in clips) {
      final timeline = _map(clip['danmaTimeline']);
      for (final value in _list(timeline['data'])) {
        maxCount = math.max(maxCount, _int(value));
      }
    }
    for (var clipIndex = 0; clipIndex < clips.length; clipIndex++) {
      final clip = clips[clipIndex];
      final timeline = _map(clip['danmaTimeline']);
      final interval = _double(timeline['interval']);
      if (interval <= 0) continue;
      final start = _optionalMs(clip['record_start_time']);
      if (start == null) continue;
      final data = _list(timeline['data']);
      final paint = Paint()..color = colors[clipIndex % colors.length];
      for (var index = 0; index < data.length; index++) {
        final count = _int(data[index]);
        if (count <= 0) continue;
        final timestamp = start + index * interval * 1000;
        final x = (timestamp - range.$1) / span * (size.width - 2);
        final width = math.max(1.0, interval * 1000 / span * size.width - 1);
        final height = math.max(1.0, count / maxCount * (baseline - 8));
        canvas.drawRect(
          Rect.fromLTWH(x, baseline - height, width, height.toDouble()),
          paint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DanmaChartPainter oldDelegate) =>
      oldDelegate.clips != clips;
}

Map<String, dynamic> _map(dynamic value) =>
    value is Map ? Map<String, dynamic>.from(value) : <String, dynamic>{};

List<dynamic> _list(dynamic value) => value is List ? value : const [];

List<Map<String, dynamic>> _mapList(dynamic value) => _list(
  value,
).whereType<Map>().map((item) => Map<String, dynamic>.from(item)).toList();

int _int(dynamic value, [int fallback = 0]) {
  if (value is num) return value.toInt();
  return int.tryParse(value?.toString() ?? '') ?? fallback;
}

int? _nullableInt(dynamic value) {
  if (value == null) return null;
  if (value is num) return value.toInt();
  return int.tryParse(value.toString());
}

double _double(dynamic value) {
  if (value is num) return value.toDouble();
  return double.tryParse(value?.toString() ?? '') ?? 0;
}

int? _optionalMs(dynamic value) {
  if (value == null) return null;
  if (value is String &&
      value.trim().isNotEmpty &&
      int.tryParse(value) == null) {
    return DateTime.tryParse(value)?.millisecondsSinceEpoch;
  }
  final raw = _double(value);
  if (raw <= 0) return null;
  return (raw > 100000000000 ? raw : raw * 1000).round();
}

String _formatAnyTime(dynamic value) {
  final timestamp = _optionalMs(value);
  if (timestamp == null) return '--';
  final date = DateTime.fromMillisecondsSinceEpoch(timestamp);
  return '${date.year}-${_two(date.month)}-${_two(date.day)} ${_two(date.hour)}:${_two(date.minute)}';
}

String _formatRange(dynamic start, dynamic end) {
  final startMs = _optionalMs(start);
  final endMs = _optionalMs(end);
  if (startMs == null) return '--';
  if (endMs == null || endMs <= startMs) return _formatAnyTime(startMs);
  return '${_formatAnyTime(startMs)} 至 ${_formatAnyTime(endMs)}';
}

String _formatDuration(dynamic value) => formatHms(_double(value).round());

String _dateKey(DateTime date) =>
    '${date.year}-${_two(date.month)}-${_two(date.day)}';

String _clock(int timestamp) {
  final date = DateTime.fromMillisecondsSinceEpoch(timestamp);
  return '${_two(date.hour)}:${_two(date.minute)}:${_two(date.second)}';
}

String _two(int value) => value.toString().padLeft(2, '0');

bool _hasTimeline(List<Map<String, dynamic>> clips) =>
    clips.any((clip) => _map(clip['danmaTimeline'])['data'] is List);

(int, int) _chartRange(List<Map<String, dynamic>> clips) {
  var start = 0;
  var end = 0;
  for (final clip in clips) {
    final clipStart = _optionalMs(clip['record_start_time']);
    if (clipStart == null) continue;
    final timeline = _map(clip['danmaTimeline']);
    final interval = _double(timeline['interval']);
    final timelineDuration = _list(timeline['data']).length * interval;
    final duration = math.max(
      _double(clip['video_duration']),
      math.max(timelineDuration, 1),
    );
    final clipEnd = math.max(
      _optionalMs(clip['record_end_time']) ?? 0,
      clipStart + duration.round() * 1000,
    );
    if (start == 0 || clipStart < start) start = clipStart;
    if (clipEnd > end) end = clipEnd.toInt();
  }
  return (start, math.max(end, start + 1000));
}

String _peakLabel(Map<String, dynamic> session) {
  var peak = 0;
  var peakTime = 0;
  var peakInterval = 0.0;
  for (final clip in _mapList(session['clips'])) {
    final timeline = _map(clip['danmaTimeline']);
    final interval = _double(timeline['interval']);
    final start = _optionalMs(clip['record_start_time']);
    if (start == null || interval <= 0) continue;
    final data = _list(timeline['data']);
    for (var index = 0; index < data.length; index++) {
      final count = _int(data[index]);
      if (count > peak) {
        peak = count;
        peakInterval = interval;
        peakTime = start + (index * interval * 1000).round();
      }
    }
  }
  if (peak == 0) return '--';
  return '$peak 条/${peakInterval.toStringAsFixed(0)} 秒 · ${_clock(peakTime)}';
}
