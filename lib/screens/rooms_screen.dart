import 'dart:async';

import 'package:flutter/material.dart';

import '../models/baolive_models.dart';
import '../services/baolive_controller.dart';
import '../theme/flush_theme.dart';
import '../widgets/room_media.dart';
import 'quick_add_sheet.dart';
import 'batch_add_sheet.dart';
import 'recorder_options.dart';
import 'room_card_menu.dart';
import 'tools/streamer_detail_screen.dart';

/// 录制页：默认展示 biliLive-tools 风格的房间卡片（封面 + 标题 + 录制信息条 +
/// 主播信息与状态标签），右上角可一键切换到「渐隐长条」紧凑列表。
class RoomsScreen extends StatefulWidget {
  const RoomsScreen({
    super.key,
    required this.controller,
    required this.onOpenRoom,
  });

  final BaoLiveController controller;
  final ValueChanged<RecorderItem> onOpenRoom;

  @override
  State<RoomsScreen> createState() => _RoomsScreenState();
}

class _RoomsScreenState extends State<RoomsScreen> {
  /// 驱动右侧滚动进度条；卡片 / 列表两种视图共用同一控制器。
  late final ScrollController _scrollController = ScrollController();

  static const _platformOptions = <(String, String)>[
    ('', '平台'),
    ('DouYu', '斗鱼'),
    ('Bilibili', 'B站'),
    ('HuYa', '虎牙'),
    ('DouYin', '抖音'),
    ('XHS', '小红书'),
    ('TikTok', 'TikTok'),
  ];

  static const _statusOptions = <(String, String)>[
    ('', '录制状态'),
    ('recording', '录制中'),
    ('idle', '空闲中'),
    ('check-error', '检查错误'),
    ('title-blocked', '标题被屏蔽'),
  ];

  static const _monitorOptions = <(String, String)>[
    ('', '监听状态'),
    ('1', '自动'),
    ('2', '手动'),
  ];

  static const _sortOptions = <(String, String)>[
    ('', '默认状态'),
    ('weight', '展示权重'),
    ('living', '直播状态'),
    ('state', '录制状态'),
    ('monitorStatus', '监听状态'),
    ('recordTime', '录制时间'),
  ];

  /// 卡片封面上的「开始 / 停止录制」。用 SnackBar 报结果而不是弹窗：
  /// 用户通常正在滑列表，弹窗会打断滚动，消息条更轻。
  Future<void> _toggleRecording(RecorderItem room) async {
    final ctrl = widget.controller;
    final starting = !room.isRecording;
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      await ctrl.setRoomRecording(room, start: starting);
      messenger?.showSnackBar(
        SnackBar(
          content: Text(starting ? '已发送开始录制' : '已发送停止录制'),
          duration: const Duration(seconds: 2),
        ),
      );
    } catch (e) {
      messenger?.showSnackBar(
        SnackBar(
          content: Text('${starting ? '开始' : '停止'}录制失败：$e'),
          duration: const Duration(seconds: 4),
        ),
      );
    }
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = BaoTokens.of(context);
    final now = DateTime.now();
    final ctrl = widget.controller;
    final openRoom = widget.onOpenRoom;
    final cardMode = ctrl.roomsCardMode;

    // 搜索 + 平台 / 录制状态 / 监听状态筛选（对齐桌面端 Recorder 工具条）。
    // 桌面端服务端按 remarks（备注）+ channelId（房间号）模糊匹配；
    // 这里额外包含主播名与房间标题，保证桌面能搜到的移动端一定能搜到。
    // 过滤与排序统一由 controller 按「数据版本 + 筛选条件」缓存，
    // 页面每次 build 不再重复建 900 项 where/sort（打字时每键一次）。
    final filtered = ctrl.filteredRooms;

    final total = ctrl.recorders.length;
    final recCount = ctrl.recordingCount;

    return ColoredBox(
      color: Colors.transparent,
      child: SafeArea(
        bottom: false,
        child: Column(
          children: [
            // 头部三块（标题 / 统计 / 操作）统一 30dp 高度并居中对齐，
            // 之前统计文字靠 top:4 硬补偏移，视觉上会整行发斜。
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 4),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Text(
                          '录制',
                          style: TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.3,
                            color: t.ink1,
                          ),
                        ),
                        if (total > 0) ...[
                          const SizedBox(width: 9),
                          Flexible(
                            child: Text(
                              '共 $total · 录制中 $recCount',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: numStyle(
                                TextStyle(fontSize: 12, color: t.ink3),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  _HeaderPill(
                    leading: _ViewModeGlyph(showGrid: !cardMode, color: t.ink2),
                    onTap: () => ctrl.setRoomsCardMode(!cardMode),
                  ),
                  const SizedBox(width: 6),
                  _HeaderPill(
                    label: '批量添加',
                    onTap: () =>
                        openBatchAddSheet(context: context, controller: ctrl),
                  ),
                  const SizedBox(width: 6),
                  _HeaderPill(
                    icon: Icons.add_rounded,
                    label: '添加',
                    color: t.blue,
                    onTap: () async {
                      await ctrl.checkClipboardForLiveUrl(forceOpenSheet: true);
                      if (!context.mounted) return;
                      final url = ctrl.consumePendingQuickAddUrl();
                      await openQuickAddSheet(
                        context: context,
                        controller: ctrl,
                        initialUrl: url,
                      );
                    },
                  ),
                ],
              ),
            ),

            // 搜索（备注或房间号）+ 平台 / 录制状态 / 监听状态 / 排序。
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 0),
              child: Row(
                children: [
                  Expanded(
                    child: _RoomSearchField(
                      initialValue: ctrl.roomSearch,
                      onChanged: ctrl.setRoomSearch,
                    ),
                  ),
                  if (ctrl.roomPlatform.isNotEmpty ||
                      ctrl.roomStatus.isNotEmpty ||
                      ctrl.roomMonitor.isNotEmpty)
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () {
                        ctrl.setRoomPlatform('');
                        ctrl.setRoomStatus('');
                        ctrl.setRoomMonitor('');
                      },
                      child: Padding(
                        padding: const EdgeInsets.only(left: 10),
                        child: Text(
                          '清空',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: t.ink3,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),

            // 筛选 + 排序合成一行横向滑动，顶部少占一行高度，列表更长。
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 0, 4),
              child: SizedBox(
                height: 34,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.only(right: 20),
                  children: [
                    _FilterChip(
                      label: _optionLabel(_platformOptions, ctrl.roomPlatform),
                      active: ctrl.roomPlatform.isNotEmpty,
                      onTap: () => _pickOption(
                        context,
                        '平台',
                        _platformOptions,
                        ctrl.roomPlatform,
                        ctrl.setRoomPlatform,
                      ),
                    ),
                    const SizedBox(width: 8),
                    _FilterChip(
                      label: _optionLabel(_statusOptions, ctrl.roomStatus),
                      active: ctrl.roomStatus.isNotEmpty,
                      onTap: () => _pickOption(
                        context,
                        '录制状态',
                        _statusOptions,
                        ctrl.roomStatus,
                        ctrl.setRoomStatus,
                      ),
                    ),
                    const SizedBox(width: 8),
                    _FilterChip(
                      label: _optionLabel(_monitorOptions, ctrl.roomMonitor),
                      active: ctrl.roomMonitor.isNotEmpty,
                      onTap: () => _pickOption(
                        context,
                        '监听状态',
                        _monitorOptions,
                        ctrl.roomMonitor,
                        ctrl.setRoomMonitor,
                      ),
                    ),
                    const SizedBox(width: 8),
                    _FilterChip(
                      label: _optionLabel(_sortOptions, ctrl.roomSortField),
                      active: ctrl.roomSortField.isNotEmpty,
                      onTap: () => _pickOption(
                        context,
                        '排序',
                        _sortOptions,
                        ctrl.roomSortField,
                        ctrl.setRoomSortField,
                      ),
                    ),
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: ctrl.toggleRoomSortDirection,
                      child: Semantics(
                        button: true,
                        label: ctrl.roomSortDesc
                            ? '当前降序，点击改为升序'
                            : '当前升序，点击改为降序',
                        child: Container(
                          constraints: const BoxConstraints(
                            minWidth: 44,
                            minHeight: 34,
                          ),
                          alignment: Alignment.center,
                          child: Icon(
                            ctrl.roomSortDesc
                                ? Icons.arrow_downward_rounded
                                : Icons.arrow_upward_rounded,
                            size: 17,
                            color: t.ink2,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),

            Expanded(
              child: RefreshIndicator(
                color: t.navActive,
                backgroundColor: t.canvas,
                // 下拉刷新 = 用户明确要求“现在给我最新的”，
                // 只有这一次会对缺头像/标题的房间向平台补查（最多几个）。
                onRefresh: () => ctrl.refreshAll(enrich: true),
                child: _RoomsScrollProgress(
                  controller: _scrollController,
                  child:
                      (!ctrl.hasLoadedOnce &&
                          total == 0 &&
                          (ctrl.isBooting || ctrl.isRefreshing))
                      ? RoomListSkeleton(cardMode: cardMode)
                      : filtered.isEmpty
                      ? ListView(
                          controller: _scrollController,
                          physics: const AlwaysScrollableScrollPhysics(),
                          children: [
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 56),
                              child: Center(
                                child: Text(
                                  total > 0
                                      ? '没有符合筛选条件的房间'
                                      : (ctrl.roomsError != null
                                            ? '读取直播间失败：${ctrl.roomsError}\n下拉重试'
                                            : (!ctrl.hasLoadedOnce
                                                  ? '还没拿到房间列表，下拉重试或检查服务器地址'
                                                  : '暂无直播间，点击右上角添加')),
                                  textAlign: TextAlign.center,
                                  style: TextStyle(fontSize: 13, color: t.ink3),
                                ),
                              ),
                            ),
                          ],
                        )
                      : cardMode
                      ? LayoutBuilder(
                          builder: (layoutContext, box) {
                            // 横屏 / 平板：卡片两列，避免单列把画面拉成一条。
                            final cols = box.maxWidth >= 640 ? 2 : 1;
                            final rows = (filtered.length + cols - 1) ~/ cols;
                            Widget cardFor(RecorderItem r) => RoomCard(
                              room: r,
                              now: now,
                              clock: ctrl.clockTick,
                              onTap: () => openRoom(r),
                              // 「详情」直接落到主播详情与统计，不用先进播放页再翻菜单。
                              onDetail: () => Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder: (_) => StreamerDetailScreen(
                                    controller: ctrl,
                                    room: r,
                                  ),
                                ),
                              ),
                              // 菜单需要比单个卡片更长命的 context：
                              // 卡片可能随列表刷新被销毁，而菜单 / 确认弹窗仍在。
                              onMenu: () => openRoomCardMenu(
                                context: context,
                                controller: ctrl,
                                room: r,
                                onOpenDetail: () => openRoom(r),
                              ),
                              // 封面底部条上的开始/停止，行为和电脑端卡片一致。
                              onToggleRecord: () => _toggleRecording(r),
                            );
                            return ListView.builder(
                              controller: _scrollController,
                              physics: const AlwaysScrollableScrollPhysics(),
                              // 左右 20 与标题、搜索框、筛选条同一条竖线，
                              // 之前用 16 会整体左移 4dp，看起来像页面发斜。
                              padding: const EdgeInsets.fromLTRB(
                                20,
                                12,
                                20,
                                22,
                              ),
                              itemCount: rows,
                              itemBuilder: (itemContext, row) {
                                if (cols == 1) {
                                  return Padding(
                                    padding: const EdgeInsets.only(bottom: 12),
                                    child: cardFor(filtered[row]),
                                  );
                                }
                                final left = filtered[row * 2];
                                final right = (row * 2 + 1) < filtered.length
                                    ? filtered[row * 2 + 1]
                                    : null;
                                return Padding(
                                  padding: const EdgeInsets.only(bottom: 12),
                                  // IntrinsicHeight + stretch：同一排两张卡取较高者的高度，
                                  // 底边对齐。之前用 start 对齐，标签行数量不同的两张卡
                                  // 一高一低，整页看起来就是用户说的"有点斜"。
                                  child: IntrinsicHeight(
                                    child: Row(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      children: [
                                        Expanded(child: cardFor(left)),
                                        const SizedBox(width: 12),
                                        Expanded(
                                          child: right == null
                                              ? const SizedBox.shrink()
                                              : cardFor(right),
                                        ),
                                      ],
                                    ),
                                  ),
                                );
                              },
                            );
                          },
                        )
                      : ListView.builder(
                          controller: _scrollController,
                          physics: const AlwaysScrollableScrollPhysics(),
                          padding: const EdgeInsets.only(top: 10, bottom: 20),
                          itemCount: filtered.length,
                          itemBuilder: (context, index) {
                            final r = filtered[index];
                            return RoomFadeStripRow(
                              room: r,
                              now: now,
                              clock: ctrl.clockTick,
                              hasBottomBorder: index < filtered.length - 1,
                              onTap: () => openRoom(r),
                            );
                          },
                        ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 录制页头部的胶囊按钮：固定 30dp 高、文字与图标都垂直居中，
/// 保证「列表/卡片」「批量添加」「添加」三个按钮顶边成一条直线。
class _HeaderPill extends StatelessWidget {
  const _HeaderPill({
    this.icon,
    this.leading,
    this.label,
    required this.onTap,
    this.color,
  });

  final IconData? icon;

  /// 自定义图形（如切卡片/列表的细线字形），优先于 [icon]。
  final Widget? leading;
  final String? label;
  final VoidCallback onTap;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final t = BaoTokens.of(context);
    final ink = color ?? t.ink2;
    final leadingWidget =
        leading ?? (icon == null ? null : Icon(icon, size: 17, color: ink));
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        height: 30,
        padding: EdgeInsets.symmetric(horizontal: label == null ? 7 : 10),
        decoration: BoxDecoration(
          color: ink.withValues(alpha: .07),
          borderRadius: BorderRadius.circular(9),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (leadingWidget != null) leadingWidget,
            if (leadingWidget != null && label != null)
              const SizedBox(width: 4),
            if (label != null)
              Text(
                label!,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: ink,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Bare thin-line glyph for switching between card list and fade-strip list.
class _ViewModeGlyph extends StatelessWidget {
  const _ViewModeGlyph({required this.showGrid, required this.color});

  final bool showGrid;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: const Size(15, 15),
      painter: _ViewModePainter(showGrid: showGrid, color: color),
    );
  }
}

class _ViewModePainter extends CustomPainter {
  const _ViewModePainter({required this.showGrid, required this.color});

  final bool showGrid;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.45
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    if (showGrid) {
      const r = Radius.circular(1.4);
      canvas.drawRRect(
        RRect.fromRectAndRadius(const Rect.fromLTWH(1.5, 1.5, 5, 5), r),
        p,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(const Rect.fromLTWH(8.5, 1.5, 5, 5), r),
        p,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(const Rect.fromLTWH(1.5, 8.5, 5, 5), r),
        p,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(const Rect.fromLTWH(8.5, 8.5, 5, 5), r),
        p,
      );
    } else {
      canvas.drawLine(const Offset(1.5, 3.5), const Offset(13.5, 3.5), p);
      canvas.drawLine(const Offset(1.5, 7.5), const Offset(13.5, 7.5), p);
      canvas.drawLine(const Offset(1.5, 11.5), const Offset(13.5, 11.5), p);
    }
  }

  @override
  bool shouldRepaint(covariant _ViewModePainter old) =>
      old.showGrid != showGrid || old.color != color;
}

String _optionLabel(List<(String, String)> options, String value) {
  for (final option in options) {
    if (option.$1 == value) return option.$2;
  }
  return options.first.$2;
}

Future<void> _pickOption(
  BuildContext context,
  String title,
  List<(String, String)> options,
  String current,
  ValueChanged<String> onSelected,
) async {
  final picked = await showConfigOptionPicker(
    context,
    title: title,
    // 本页选项是 (value, label)，选择器需要 (label, value)：
    // 显示中文文案，回写平台 / 状态的真实值。
    options: [for (final option in options) (option.$2, option.$1)],
    current: current,
  );
  if (picked is String) onSelected(picked);
}

class _FilterChip extends StatelessWidget {
  const _FilterChip({
    required this.label,
    required this.active,
    required this.onTap,
  });

  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = BaoTokens.of(context);
    final color = active ? t.navActive : t.ink2;
    return Semantics(
      button: true,
      selected: active,
      label: '$label 筛选',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          // 最小 48dp 宽 / 36dp 高的手指友好目标
          constraints: const BoxConstraints(minWidth: 56, minHeight: 34),
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: active ? t.navActive : t.lineStrong),
            color: active ? t.navActive.withValues(alpha: .07) : null,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(label, style: TextStyle(fontSize: 12, color: color)),
              const SizedBox(width: 2),
              Icon(
                Icons.keyboard_arrow_down_rounded,
                size: 14,
                color: active ? t.navActive : t.ink3,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 搜索框单独持有 controller，避免每次输入触发页面重建时丢焦点。
class _RoomSearchField extends StatefulWidget {
  const _RoomSearchField({required this.initialValue, required this.onChanged});

  final String initialValue;
  final ValueChanged<String> onChanged;

  @override
  State<_RoomSearchField> createState() => _RoomSearchFieldState();
}

class _RoomSearchFieldState extends State<_RoomSearchField> {
  late final TextEditingController _ctrl = TextEditingController(
    text: widget.initialValue,
  );

  /// 输入防抖：每敲一个字都重建整页列表在几百个房间时会明显掉帧，
  /// 停手 180ms 再回写筛选条件。
  Timer? _debounce;

  @override
  void dispose() {
    _debounce?.cancel();
    _ctrl.dispose();
    super.dispose();
  }

  void _emit(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 180), () {
      if (!mounted) return;
      widget.onChanged(value);
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = BaoTokens.of(context);
    return Container(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: t.line, width: 1)),
      ),
      child: Row(
        children: [
          Icon(Icons.search_rounded, size: 18, color: t.ink3),
          const SizedBox(width: 8),
          Expanded(
            child: TextField(
              controller: _ctrl,
              onChanged: (value) {
                setState(() {});
                _emit(value);
              },
              style: TextStyle(fontSize: 14, color: t.ink1),
              decoration: InputDecoration(
                hintText: '备注或房间号',
                hintStyle: TextStyle(fontSize: 13, color: t.ink3),
                border: InputBorder.none,
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(vertical: 10),
              ),
            ),
          ),
          if (_ctrl.text.isNotEmpty)
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () {
                _ctrl.clear();
                _debounce?.cancel();
                widget.onChanged('');
                setState(() {});
              },
              child: Padding(
                padding: const EdgeInsets.all(4),
                child: Icon(Icons.close_rounded, size: 16, color: t.ink3),
              ),
            ),
        ],
      ),
    );
  }
}

/// 录制页列表右侧的滚动进度条：滑动时淡入显示当前位置，停止 900ms 后淡出，
/// 支持点击 / 拖拽轨道跳转，对齐桌面端长列表的滚动指示体验。
class _RoomsScrollProgress extends StatefulWidget {
  const _RoomsScrollProgress({required this.controller, required this.child});

  final ScrollController controller;
  final Widget child;

  @override
  State<_RoomsScrollProgress> createState() => _RoomsScrollProgressState();
}

class _RoomsScrollProgressState extends State<_RoomsScrollProgress> {
  static const double _trackWidth = 22; // 命中区域，便于手指拖动
  static const double _thumbWidth = 3;
  static const double _minThumbHeight = 36;

  /// 视口顶部在整体内容中的位置 (0..1)。
  double _scrollFraction = 0;

  /// 可视区域占整体内容的比例 (0..1)，决定滑块高度。
  double _viewFraction = 1;

  bool _visible = false;
  bool _dragging = false;
  Timer? _hideTimer;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onScroll);
    WidgetsBinding.instance.addPostFrameCallback((_) => _onScroll());
  }

  @override
  void didUpdateWidget(covariant _RoomsScrollProgress oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onScroll);
      widget.controller.addListener(_onScroll);
      _onScroll();
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onScroll);
    _hideTimer?.cancel();
    super.dispose();
  }

  void _onScroll() {
    if (!widget.controller.hasClients) {
      if (mounted) setState(() => _visible = false);
      return;
    }
    final position = widget.controller.position;
    final max = position.maxScrollExtent;
    final viewport = position.viewportDimension;
    final total = max + viewport;
    if (total <= 0 || max <= 0) {
      // 内容不足一屏：不显示进度条。
      _hideTimer?.cancel();
      if (mounted && _visible) setState(() => _visible = false);
      return;
    }
    final viewFrac = (viewport / total).clamp(0.0, 1.0);
    final frac = (position.pixels / total).clamp(0.0, 1.0);
    _hideTimer?.cancel();
    if (mounted) {
      setState(() {
        _scrollFraction = frac;
        _viewFraction = viewFrac;
        _visible = true;
      });
    }
    if (!_dragging) {
      _hideTimer = Timer(const Duration(milliseconds: 900), () {
        if (mounted) setState(() => _visible = false);
      });
    }
  }

  /// 点击 / 拖拽轨道时，让视口中心对齐到目标比例。
  void _jumpToFraction(double trackFraction) {
    if (!widget.controller.hasClients) return;
    final position = widget.controller.position;
    final max = position.maxScrollExtent;
    final viewport = position.viewportDimension;
    final total = max + viewport;
    if (total <= 0) return;
    final target = (trackFraction * total) - viewport / 2;
    widget.controller.jumpTo(target.clamp(0.0, max));
  }

  double _fractionFromGlobal(Offset global) {
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return 0;
    final local = box.globalToLocal(global);
    return (local.dy / box.size.height).clamp(0.0, 1.0);
  }

  void _scheduleHide() {
    _hideTimer?.cancel();
    _hideTimer = Timer(const Duration(milliseconds: 900), () {
      if (mounted) setState(() => _visible = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = BaoTokens.of(context);
    return Stack(
      children: [
        widget.child,
        Positioned(
          right: 0,
          top: 0,
          bottom: 0,
          width: _trackWidth,
          child: IgnorePointer(
            ignoring: !_visible && !_dragging,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapDown: (details) =>
                  _jumpToFraction(_fractionFromGlobal(details.globalPosition)),
              onVerticalDragStart: (_) => setState(() => _dragging = true),
              onVerticalDragUpdate: (details) =>
                  _jumpToFraction(_fractionFromGlobal(details.globalPosition)),
              onVerticalDragEnd: (_) {
                setState(() => _dragging = false);
                _scheduleHide();
              },
              child: AnimatedOpacity(
                opacity: (_visible || _dragging) ? 1 : 0,
                duration: const Duration(milliseconds: 180),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final trackHeight = constraints.maxHeight;
                    final thumbHeight = (trackHeight * _viewFraction).clamp(
                      _minThumbHeight,
                      trackHeight,
                    );
                    final maxTop = (trackHeight - thumbHeight).clamp(
                      0.0,
                      trackHeight,
                    );
                    final top = (_scrollFraction * trackHeight).clamp(
                      0.0,
                      maxTop,
                    );
                    return Container(
                      margin: const EdgeInsets.symmetric(vertical: 6),
                      child: Stack(
                        children: [
                          Positioned.fill(
                            child: Align(
                              alignment: Alignment.centerRight,
                              child: Container(
                                width: _thumbWidth,
                                decoration: BoxDecoration(
                                  // 只在拖拽时露出轨道，避免常驻一条竖带。
                                  color: t.ink3.withValues(
                                    alpha: _dragging ? .16 : 0,
                                  ),
                                  borderRadius: BorderRadius.circular(
                                    _thumbWidth,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          Positioned(
                            right: 4,
                            top: top,
                            child: Container(
                              width: _thumbWidth,
                              height: thumbHeight,
                              decoration: BoxDecoration(
                                color: t.navActive.withValues(alpha: .7),
                                borderRadius: BorderRadius.circular(
                                  _thumbWidth,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
