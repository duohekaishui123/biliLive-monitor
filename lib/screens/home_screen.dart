import 'package:flutter/material.dart';

import '../models/baolive_models.dart';
import '../services/baolive_controller.dart';
import '../services/tools_api.dart';
import '../theme/flush_theme.dart';
import '../widgets/bare_icons.dart';
import '../widgets/coach_tour.dart';
import '../widgets/flush_primitives.dart';
import '../widgets/room_media.dart';
import 'quick_add_sheet.dart';
import 'tools/file_browser_screen.dart';

/// 1:1 Pure-White Flush Home Screen (`① 首页`).
/// Cool Sky Mist top header curving 24px into unbroken `#FFFFFF` mother canvas,
/// 4 bare duotone line quick actions, flush sentinel row, and flush streamer list.
class HomeScreen extends StatelessWidget {
  const HomeScreen({
    super.key,
    required this.controller,
    required this.onOpenRoom,
  });

  final BaoLiveController controller;
  final ValueChanged<RecorderItem> onOpenRoom;

  @override
  Widget build(BuildContext context) {
    final t = BaoTokens.of(context);
    final now = DateTime.now();
    final recCount = controller.recordingCount;
    final disk = controller.diskSpace;
    final freeText = disk != null ? '${disk.freeGb.toStringAsFixed(1)}G' : '--';

    // Strict priority: recording -> living/skipped -> monitoring -> paused.
    // 与电脑端一致：展示权重（weight）降序，权重相同保留服务端返回顺序。
    // 排序结果由 controller 按 `_roomsRevision` 缓存，之前这里每次 build
    // 都复制 900 项 + 建 id→序号表 + 排序（轮询每秒触发时白烧 CPU）。
    final sorted = controller.sortedRooms;

    // 首页监控墙按「列数 × 3 行」取前 N 个（竖屏 6 格，宽屏自动变多），
    // 其余走「全部 N 路 ›」进房间页；列数在下面的 LayoutBuilder 里按宽度算。
    final sentinel = controller.sentinel;
    final livingRooms = sorted.where((r) => r.living).take(24).toList();

    return ColoredBox(
      color: Colors.transparent,
      child: Column(
        children: [
          // Top Cool Mist Header
          SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 10, 20, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      GestureDetector(
                        key: TourTargets.serverPill,
                        onTap: () {
                          controller.refreshAll();
                          // 版本没拿到就直说「版本未知」：以前回落成写死的
                          // '4.2'，服务端明明 5.x 也会显示 4.2 在线。
                          final v = controller.serverVersion.trim();
                          showFlushToast(
                            context,
                            v.isEmpty ? '服务端在线（版本未知）' : '服务端 v$v 在线',
                          );
                        },
                        child: Container(
                          height: 27,
                          padding: const EdgeInsets.symmetric(horizontal: 11),
                          decoration: BoxDecoration(
                            color: t.headPill,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              StatusDot(color: t.emerald),
                              const SizedBox(width: 6),
                              Text(
                                '在线 · ',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w500,
                                  color: t.headFg,
                                ),
                              ),
                              Text(
                                '${controller.latencyMs > 0 ? controller.latencyMs : 18}ms',
                                style: numStyle(
                                  TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: t.headFg,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      Row(
                        children: [
                          GestureDetector(
                            onTap: () {
                              controller.cycleBackdrop();
                              showFlushToast(
                                context,
                                '背景：${controller.backdrop.label}',
                              );
                            },
                            child: Container(
                              height: 27,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 9,
                              ),
                              decoration: BoxDecoration(
                                color: t.headPill,
                                borderRadius: BorderRadius.circular(999),
                              ),
                              alignment: Alignment.center,
                              child: const BareDuotoneIcon(
                                BareIconKind.layoutView,
                                size: 15,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          GestureDetector(
                            onTap: () {
                              controller.cyclePalette();
                              showFlushToast(
                                context,
                                '已切换至${controller.palette.label}',
                              );
                            },
                            child: Container(
                              height: 27,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 9,
                              ),
                              decoration: BoxDecoration(
                                color: t.headPill,
                                borderRadius: BorderRadius.circular(999),
                              ),
                              alignment: Alignment.center,
                              child: const BareDuotoneIcon(
                                BareIconKind.palette,
                                size: 15,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '正在录制',
                            style: TextStyle(fontSize: 12, color: t.headMuted),
                          ),
                          const SizedBox(height: 6),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.baseline,
                            textBaseline: TextBaseline.alphabetic,
                            children: [
                              Text(
                                '$recCount',
                                style: numStyle(
                                  TextStyle(
                                    fontSize: 30,
                                    height: 1,
                                    fontWeight: FontWeight.w700,
                                    color: recCount > 0 ? t.red : t.ink1,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 4),
                              Text(
                                '/ ${sorted.length} 路',
                                style: numStyle(
                                  TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w500,
                                    color: t.headMuted,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                      Row(
                        children: [
                          _HeroMetricPair(
                            value: '${controller.activeQueueCount}',
                            label: '队列',
                            valueColor: t.blue,
                            labelColor: t.headMuted,
                          ),
                          const SizedBox(width: 18),
                          _HeroMetricPair(
                            value: freeText,
                            label: '可用',
                            valueColor: t.emerald,
                            labelColor: t.headMuted,
                          ),
                        ],
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),

          // 页面底色画布（pageBg）圆角 24px 压在头部上；卡片用纯白浮一档。
          Expanded(
            child: Container(
              width: double.infinity,
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                color: t.pageBg,
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(24),
                ),
              ),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  // Adapt the 2×3 monitor wall tile height to the available
                  // white-canvas viewport so tall phones fill cleanly with no
                  // awkward bottom void, while staying balanced on short screens.
                  final canvasW = constraints.maxWidth.isFinite
                      ? constraints.maxWidth
                      : MediaQuery.sizeOf(context).width;
                  final canvasH = constraints.maxHeight.isFinite
                      ? constraints.maxHeight
                      : 580.0;
                  // 竖屏 2 列 × 3 行；宽屏（横屏 / 平板）自动加列，避免格子被拉扁。
                  final columns = canvasW >= 900 ? 4 : (canvasW >= 600 ? 3 : 2);
                  final gaps = 12.0 * (columns - 1);
                  final tileW = ((canvasW - 40 - gaps) / columns).clamp(
                    110.0,
                    300.0,
                  );
                  final overhead = sentinel.isNormal ? 144.0 : 189.0;
                  final availGridH = canvasH - overhead - 16.0;
                  const rowGap = 18.0;
                  const labelH = 29.0;
                  // Bento：首行是占满宽度的大卡（最该看的那一间），下面两行小卡。
                  // 小卡高度按剩余空间反推，仍以铺满首屏为目标。
                  const heroAspect = 1.78;
                  final heroW = (canvasW - 40).clamp(260.0, 760.0);
                  final heroH = heroW / heroAspect;
                  final smallAvailH = availGridH - heroH - rowGap;
                  final smallVisualH = (smallAvailH - labelH * 2) / 2;
                  final tileAspectRatio = smallVisualH > 52
                      ? (tileW / smallVisualH).clamp(0.95, 1.56)
                      : 1.56;
                  // 「正在直播」横条的高度随系统字号走：封面 108 + 间距 6 +
                  // 两行文字约 44（1.0×）。之前写死 158，字号一放大就溢底。
                  final stripTextH =
                      44.0 * MediaQuery.textScalerOf(context).scale(1.0);
                  final stripH = 108.0 + 6.0 + stripTextH;
                  // 大卡占掉一间的位置，总可见数维持「一屏内」。
                  final visibleRooms = sorted
                      .take((columns * 3 - 1).clamp(1, 24))
                      .toList();

                  return RefreshIndicator(
                    color: t.navActive,
                    backgroundColor: t.canvas,
                    onRefresh: () => controller.refreshAll(),
                    child: ListView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
                      children: [
                        // 4 Bare Duotone Line Icons directly on #FFFFFF
                        Padding(
                          padding: const EdgeInsets.only(bottom: 16),
                          child: Row(
                            children: [
                              _QuickBareAction(
                                key: TourTargets.addAction,
                                icon: BareIconKind.add,
                                label: '添加',
                                onTap: () async {
                                  await controller.checkClipboardForLiveUrl(
                                    forceOpenSheet: true,
                                  );
                                  if (!context.mounted) return;
                                  final clipUrl = controller
                                      .consumePendingQuickAddUrl();
                                  await openQuickAddSheet(
                                    context: context,
                                    controller: controller,
                                    initialUrl: clipUrl,
                                  );
                                },
                              ),
                              _QuickBareAction(
                                icon: BareIconKind.retry,
                                label: '重试',
                                onTap: () async {
                                  final msg = await controller.retryAllFailed();
                                  if (context.mounted) {
                                    showFlushToast(context, msg);
                                  }
                                },
                              ),
                              _QuickBareAction(
                                icon: BareIconKind.check,
                                label: '自检',
                                onTap: () async {
                                  final msg = await controller.runSelfCheck();
                                  if (context.mounted) {
                                    showFlushToast(context, msg);
                                  }
                                },
                              ),
                              _QuickBareAction(
                                icon: BareIconKind.clean,
                                label: '清理',
                                onTap: () async {
                                  final msg = await controller
                                      .cleanCompletedOutputs();
                                  if (context.mounted) {
                                    showFlushToast(context, msg);
                                  }
                                },
                              ),
                            ],
                          ),
                        ),

                        // Sentinel: hidden while everything is healthy, only
                        // surfaces (orange) when a task fails, a cookie is about
                        // to expire, or disk space runs low.
                        if (sentinel.isNormal)
                          const FlushHairline()
                        else
                          InkWell(
                            onTap: () async {
                              if (sentinel.failedTask != null &&
                                  sentinel.failedTask!.canRestart) {
                                await controller.api.restartTask(
                                  sentinel.failedTask!.taskId,
                                );
                                await controller.refreshTasksOnly();
                                if (context.mounted) {
                                  showFlushToast(context, '已触发断点续传');
                                }
                              } else if (sentinel.targetTab != null) {
                                controller.setTab(sentinel.targetTab!);
                              }
                            },
                            child: Container(
                              padding: const EdgeInsets.symmetric(vertical: 13),
                              decoration: BoxDecoration(
                                border: Border(
                                  top: BorderSide(color: t.line, width: 1),
                                  bottom: BorderSide(color: t.line, width: 1),
                                ),
                              ),
                              child: Row(
                                children: [
                                  StatusDot(
                                    color: sentinel.isNormal
                                        ? t.emerald
                                        : t.orange,
                                  ),
                                  const SizedBox(width: 9),
                                  Text(
                                    '哨兵',
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                      color: t.ink1,
                                    ),
                                  ),
                                  Container(
                                    width: 1,
                                    height: 11,
                                    margin: const EdgeInsets.symmetric(
                                      horizontal: 9,
                                    ),
                                    color: t.lineStrong,
                                  ),
                                  Expanded(
                                    child: Text(
                                      sentinel.message,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 13,
                                        color: t.ink2,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    sentinel.actionLabel,
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                      color: sentinel.isNormal
                                          ? t.emerald
                                          : t.orange,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),

                        // 剪贴板里刚复制的直播链接：一眼可加，不必先去「添加」。
                        if ((controller.pendingQuickAddUrl ?? '').isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 14),
                            child: _HomeClipBanner(
                              url: controller.pendingQuickAddUrl!,
                              onTap: () async {
                                final clipUrl = controller
                                    .consumePendingQuickAddUrl();
                                await openQuickAddSheet(
                                  context: context,
                                  controller: controller,
                                  initialUrl: clipUrl,
                                );
                              },
                            ),
                          ),

                        // 正在直播：横向滑动，不进全量列表也能盯住热门场。
                        if (livingRooms.isNotEmpty) ...[
                          const SizedBox(height: 20),
                          _HomeSectionHeader(
                            title: '正在直播',
                            trailing: '${livingRooms.length} 路',
                            trailingColor: t.red,
                          ),
                          const SizedBox(height: 10),
                          // 高度 = 封面(172*10/16≈108) + 间距 6 + 两行文字（随字号放大）。
                          SizedBox(
                            height: stripH,
                            child: ListView.separated(
                              scrollDirection: Axis.horizontal,
                              padding: EdgeInsets.zero,
                              itemCount: livingRooms.length,
                              separatorBuilder: (_, _) =>
                                  const SizedBox(width: 10),
                              itemBuilder: (context, i) {
                                final r = livingRooms[i];
                                return SizedBox(
                                  width: 172,
                                  child: RepaintBoundary(
                                    child: RoomMonitorTile(
                                      room: r,
                                      now: now,
                                      clock: controller.clockTick,
                                      aspectRatio: 16 / 10,
                                      borderRadius: 10,
                                      decodeWidth: 900,
                                      onTap: () => onOpenRoom(r),
                                    ),
                                  ),
                                );
                              },
                            ),
                          ),
                        ],

                        // Flush Section Header
                        Padding(
                          padding: const EdgeInsets.only(top: 16, bottom: 12),
                          child: _HomeSectionHeader(
                            title: '直播间',
                            trailing: sorted.isNotEmpty
                                ? '全部 ${sorted.length} 路 ›'
                                : '全部 ›',
                            onTap: () => controller.setTab(1),
                          ),
                        ),

                        if (visibleRooms.isEmpty)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 38),
                            child: Center(
                              child: GestureDetector(
                                onTap: () => controller.refreshAll(),
                                behavior: HitTestBehavior.opaque,
                                child: Text(
                                  controller.isRefreshing
                                      ? '加载中…'
                                      : (controller.roomsError != null
                                            ? '直播间列表读取失败\n${controller.roomsError}\n点这里重试'
                                            : '还没有直播间'),
                                  textAlign: TextAlign.center,
                                  style: TextStyle(fontSize: 13, color: t.ink3),
                                ),
                              ),
                            ),
                          )
                        else ...[
                          // Bento 混排：一间大卡（录制中 > 直播中 > 监听）+ 两列小卡，
                          // 横屏/平板按 columns 自动加列。
                          RepaintBoundary(
                            child: RoomMonitorTile(
                              key: TourTargets.firstRoom,
                              room: visibleRooms.first,
                              now: now,
                              clock: controller.clockTick,
                              aspectRatio: heroAspect,
                              borderRadius: 14,
                              decodeWidth: 1280,
                              onTap: () => onOpenRoom(visibleRooms.first),
                            ),
                          ),
                          if (visibleRooms.length > 1)
                            for (
                              var row = 1;
                              row < visibleRooms.length;
                              row += columns
                            )
                              Padding(
                                padding: const EdgeInsets.only(top: rowGap),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    for (var col = 0; col < columns; col++) ...[
                                      if (col > 0) const SizedBox(width: 12),
                                      Expanded(
                                        child: row + col < visibleRooms.length
                                            ? RepaintBoundary(
                                                child: RoomMonitorTile(
                                                  room: visibleRooms[row + col],
                                                  now: now,
                                                  clock: controller.clockTick,
                                                  aspectRatio: tileAspectRatio,
                                                  borderRadius: 12,
                                                  decodeWidth: 900,
                                                  onTap: () => onOpenRoom(
                                                    visibleRooms[row + col],
                                                  ),
                                                ),
                                              )
                                            : const SizedBox.shrink(),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                        ],

                        const SizedBox(height: 24),
                        _HomeStatusSection(controller: controller),
                        _HomePlatformSection(room: controller.recorders),
                        _HomeRecentSection(
                          controller: controller,
                          now: now,
                          onOpenRoom: onOpenRoom,
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 首页「存储与状态」：磁盘用量 + 房间/队列状态速览。
class _HomeStatusSection extends StatelessWidget {
  const _HomeStatusSection({required this.controller});

  final BaoLiveController controller;

  /// 磁盘那一块 → 直接进「文件浏览器」（录制目录就在那，能筛、能下载、能删）。
  void _openRecorderFiles(BuildContext context) {
    final api = BaoLiveToolsApi(controller.api);
    Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (_) => FileBrowserScreen(api: api)));
  }

  /// 统计块 → 带着筛选条件跳到「录制」页，而不是只切 tab。
  void _jumpToRooms({String status = '', String monitor = ''}) {
    controller.setRoomSearch('');
    controller.setRoomPlatform('');
    controller.setRoomStatus(status);
    controller.setRoomMonitor(monitor);
    controller.setTab(1);
  }

  @override
  Widget build(BuildContext context) {
    final t = BaoTokens.of(context);
    final rooms = controller.recorders;
    final disk = controller.diskSpace;
    final living = rooms.where((r) => r.living).length;
    final auto = rooms.where((r) => !r.disableAutoCheck).length;
    final manual = rooms.length - auto;
    final errors = rooms
        .where((r) => r.state == 'check-error' || r.state == 'title-blocked')
        .length;
    final queueActive = controller.activeQueueCount;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              '存储与状态',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.2,
                color: t.ink1,
              ),
            ),
            TextButton(
              onPressed: () => _openRecorderFiles(context),
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                minimumSize: const Size(0, 28),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: const Text('文件 ›', style: TextStyle(fontSize: 12)),
            ),
          ],
        ),
        const SizedBox(height: 4),
        if (disk != null) ...[
          InkWell(
            onTap: () => _openRecorderFiles(context),
            borderRadius: BorderRadius.circular(8),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        '录制磁盘',
                        style: TextStyle(fontSize: 12, color: t.ink2),
                      ),
                      Text(
                        '剩余 ${disk.freeGb.toStringAsFixed(1)}G / 共 ${disk.totalGb.toStringAsFixed(0)}G',
                        style: numStyle(TextStyle(fontSize: 12, color: t.ink2)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(3),
                    child: LinearProgressIndicator(
                      value: disk.usedFraction,
                      minHeight: 6,
                      backgroundColor: t.line,
                      valueColor: AlwaysStoppedAnimation(
                        disk.usedFraction > 0.9 ? t.red : t.emerald,
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      '已用 ${disk.usedGb.toStringAsFixed(1)}G · 剩余空间约可录制 ${disk.estimatedRecordHours} 小时',
                      style: numStyle(TextStyle(fontSize: 11, color: t.ink3)),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ] else
          Text('磁盘信息不可用', style: TextStyle(fontSize: 12, color: t.ink3)),
        const SizedBox(height: 14),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            _HomeStatChip(
              label: '直播中',
              value: living,
              color: t.red,
              onTap: () => _jumpToRooms(),
            ),
            _HomeStatChip(
              label: '自动监听',
              value: auto,
              color: t.blue,
              onTap: () => _jumpToRooms(monitor: '1'),
            ),
            _HomeStatChip(
              label: '手动监听',
              value: manual,
              color: t.ink3,
              onTap: () => _jumpToRooms(monitor: '2'),
            ),
            if (queueActive > 0)
              _HomeStatChip(
                label: '队列任务',
                value: queueActive,
                color: t.violet,
                onTap: () => controller.setTab(2),
              ),
            if (errors > 0)
              _HomeStatChip(
                label: '状态异常',
                value: errors,
                color: t.amber,
                onTap: () => _jumpToRooms(status: 'check-error'),
              ),
          ],
        ),
      ],
    );
  }
}

/// 首页统一的区块标题行（左标题 + 右侧弱化数字/颜色）。
class _HomeSectionHeader extends StatelessWidget {
  const _HomeSectionHeader({
    required this.title,
    this.trailing,
    this.trailingColor,
    this.onTap,
  });

  final String title;
  final String? trailing;
  final Color? trailingColor;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final t = BaoTokens.of(context);
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          title,
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.2,
            color: t.ink1,
          ),
        ),
        if (trailing != null)
          GestureDetector(
            onTap: onTap,
            behavior: HitTestBehavior.opaque,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
              child: Text(
                trailing!,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: trailingColor ?? t.blue,
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// 剪贴板检测到直播链接时的提示条。
class _HomeClipBanner extends StatelessWidget {
  const _HomeClipBanner({required this.url, required this.onTap});

  final String url;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = BaoTokens.of(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: t.blue.withValues(alpha: t.isDark ? 0.16 : 0.07),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: t.blue.withValues(alpha: 0.28)),
        ),
        child: Row(
          children: [
            Icon(Icons.content_paste_go, size: 15, color: t.blue),
            const SizedBox(width: 9),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '剪贴板里有直播链接',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: t.ink1,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    url,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11, color: t.ink3),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Text(
              '添加 ›',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: t.blue,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 平台分布：各平台房间数 + 直播中数量，横向进度条。
class _HomePlatformSection extends StatelessWidget {
  const _HomePlatformSection({required this.room});

  final List<RecorderItem> room;

  static const _order = ['B站', '斗鱼', '虎牙', '抖音', '小红书', 'TikTok'];

  @override
  Widget build(BuildContext context) {
    final t = BaoTokens.of(context);
    if (room.isEmpty) return const SizedBox.shrink();

    final counts = <String, int>{};
    final living = <String, int>{};
    for (final r in room) {
      final label = r.platformLabel;
      counts[label] = (counts[label] ?? 0) + 1;
      if (r.living) living[label] = (living[label] ?? 0) + 1;
    }
    final keys = [
      ..._order.where(counts.containsKey),
      ...counts.keys.where((k) => !_order.contains(k)),
    ];
    final maxCount = counts.values.reduce((a, b) => a > b ? a : b);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 24),
        _HomeSectionHeader(title: '平台分布', trailing: '共 ${room.length} 路'),
        const SizedBox(height: 10),
        for (final key in keys)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: Row(
              children: [
                SizedBox(
                  width: 52,
                  child: Text(
                    key,
                    style: TextStyle(fontSize: 12, color: t.ink2),
                  ),
                ),
                Expanded(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(3),
                    child: Stack(
                      children: [
                        Container(height: 6, color: t.line),
                        FractionallySizedBox(
                          widthFactor: (counts[key]! / maxCount).clamp(
                            0.04,
                            1.0,
                          ),
                          child: Container(
                            height: 6,
                            decoration: BoxDecoration(
                              color: (living[key] ?? 0) > 0
                                  ? t.red.withValues(alpha: 0.85)
                                  : t.blue.withValues(alpha: 0.55),
                              borderRadius: BorderRadius.circular(3),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Text(
                  '${counts[key]}',
                  style: numStyle(
                    TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: t.ink1,
                    ),
                  ),
                ),
                if ((living[key] ?? 0) > 0) ...[
                  const SizedBox(width: 6),
                  Text(
                    '· ${living[key]} 直播',
                    style: TextStyle(fontSize: 11, color: t.red),
                  ),
                ],
              ],
            ),
          ),
      ],
    );
  }
}

class _HomeStatChip extends StatelessWidget {
  const _HomeStatChip({
    required this.label,
    required this.value,
    required this.color,
    this.onTap,
  });

  final String label;
  final int value;
  final Color color;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final t = BaoTokens.of(context);
    final chip = Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: t.line),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          StatusDot(color: color),
          const SizedBox(width: 6),
          Text(label, style: TextStyle(fontSize: 12, color: t.ink2)),
          const SizedBox(width: 6),
          Text(
            '$value',
            style: numStyle(
              TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: t.ink1,
              ),
            ),
          ),
          if (onTap != null) ...[
            const SizedBox(width: 2),
            Icon(Icons.chevron_right, size: 13, color: t.ink3),
          ],
        ],
      ),
    );
    if (onTap == null) return chip;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: chip,
    );
  }
}

/// 首页「最近录制」：按上次录制时间取最近 3 路，点击直达房间详情。
class _HomeRecentSection extends StatelessWidget {
  const _HomeRecentSection({
    required this.controller,
    required this.now,
    required this.onOpenRoom,
  });

  final BaoLiveController controller;
  final DateTime now;
  final ValueChanged<RecorderItem> onOpenRoom;

  @override
  Widget build(BuildContext context) {
    final t = BaoTokens.of(context);
    final recent =
        controller.recorders.where((r) => r.lastRecordTimeMs != null).toList()
          ..sort(
            (a, b) =>
                (b.lastRecordTimeMs ?? 0).compareTo(a.lastRecordTimeMs ?? 0),
          );
    if (recent.isEmpty) return const SizedBox.shrink();
    final items = recent.take(3).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 24),
        Text(
          '最近录制',
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.2,
            color: t.ink1,
          ),
        ),
        const SizedBox(height: 2),
        for (final r in items)
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => onOpenRoom(r),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 11),
              child: Row(
                children: [
                  StatusDot(color: r.isRecording ? t.red : t.ink3),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      r.ownerName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 13, color: t.ink1),
                    ),
                  ),
                  const SizedBox(width: 8),
                  if (r.recordedSizeLabel != null) ...[
                    Text(
                      r.recordedSizeLabel!,
                      style: numStyle(TextStyle(fontSize: 12, color: t.ink2)),
                    ),
                    const SizedBox(width: 10),
                  ],
                  Text(
                    _relativeRecordTime(r.lastRecordTimeMs!, now),
                    style: numStyle(TextStyle(fontSize: 12, color: t.ink3)),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

String _relativeRecordTime(int ms, DateTime now) {
  final dt = DateTime.fromMillisecondsSinceEpoch(ms);
  final diff = now.difference(dt);
  if (diff.isNegative || diff.inMinutes < 1) return '刚刚';
  if (diff.inHours < 1) return '${diff.inMinutes} 分钟前';
  if (diff.inDays < 1) return '${diff.inHours} 小时前';
  if (diff.inDays < 30) return '${diff.inDays} 天前';
  return '${dt.month}月${dt.day}日';
}

class _HeroMetricPair extends StatelessWidget {
  const _HeroMetricPair({
    required this.value,
    required this.label,
    required this.valueColor,
    required this.labelColor,
  });

  final String value;
  final String label;
  final Color valueColor;
  final Color labelColor;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Text(
          value,
          style: numStyle(
            TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w700,
              color: valueColor,
            ),
          ),
        ),
        const SizedBox(height: 3),
        Text(label, style: TextStyle(fontSize: 11, color: labelColor)),
      ],
    );
  }
}

class _QuickBareAction extends StatelessWidget {
  const _QuickBareAction({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final BareIconKind icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = BaoTokens.of(context);
    return Expanded(
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              BareDuotoneIcon(icon, size: 23),
              const SizedBox(height: 8),
              Text(
                label,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: t.ink1,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
