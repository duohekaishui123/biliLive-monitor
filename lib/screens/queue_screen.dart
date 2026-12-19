import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/baolive_models.dart';
import '../services/baolive_controller.dart';
import '../services/tools_api.dart';
import '../theme/flush_theme.dart';
import '../widgets/flush_primitives.dart';
import '../widgets/server_file_picker.dart';

/// 任务队列，布局与交互对齐 biliLive-tools「任务队列」模块：
/// - 顶部：任务类型筛选（全部 / FFmpeg处理 / B站上传 / …）
/// - 状态多选：等待中 / 运行中 / 已暂停 / 已完成 / 错误 / 已取消
/// - 批量操作：暂停全部 / 取消全部 / 清除记录
/// - 每条任务：名称 + 状态文案 + 操作图标 + 进度条 + 开始时间 / 持续时间 /
///   预计还需 / 文件大小，父子任务按 `pid` 缩进展示
/// - 打开队列页时每 2 秒刷新一次任务（对齐原模块的轮询节奏）
class QueueScreen extends StatefulWidget {
  const QueueScreen({super.key, required this.controller});

  final BaoLiveController controller;

  @override
  State<QueueScreen> createState() => _QueueScreenState();
}

class _QueueScreenState extends State<QueueScreen> {
  static const _typeOptions = <(String, String)>[
    ('', '全部'),
    ('ffmpeg', 'FFmpeg处理'),
    ('bili', 'B站上传'),
    ('biliUpload', 'B站分P上传'),
    ('danmu', '弹幕转换'),
    ('biliDownload', 'B站视频下载'),
    ('douyuDownload', '斗鱼视频下载'),
    ('sync', '同步'),
  ];

  static const _statusOptions = <(String, String)>[
    ('pending', '未开始'),
    ('running', '运行中'),
    ('paused', '已暂停'),
    ('completed', '已完成'),
    ('error', '错误'),
    ('canceled', '已取消'),
  ];

  Timer? _queueTicker;

  BaoLiveController get controller => widget.controller;

  @override
  void initState() {
    super.initState();
    controller.addListener(_syncTicker);
    _syncTicker();
  }

  @override
  void dispose() {
    controller.removeListener(_syncTicker);
    _queueTicker?.cancel();
    _queueTicker = null;
    super.dispose();
  }

  /// 仅在队列页可见且已登录时轮询，切走其它 Tab 立即停止。
  ///
  /// 10 秒兜底（原来 2 秒）：队列变化由 `/sse/task/runningNum` 实时推进，
  /// 这条计时器只负责「SSE 断了也不会一直停在旧数据」的兜底，2 秒一次
  /// 等于每屏多打 5 倍请求。
  void _syncTicker() {
    final active = controller.currentTab == 2 && controller.isAuthenticated;
    if (active && _queueTicker == null) {
      _queueTicker = Timer.periodic(
        const Duration(seconds: 10),
        (_) => controller.refreshTasksOnly(),
      );
    } else if (!active && _queueTicker != null) {
      _queueTicker?.cancel();
      _queueTicker = null;
    }
  }

  Future<bool> _confirm(BuildContext context, String message) async {
    final t = BaoTokens.of(context);
    final result = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: t.canvas,
        title: const Text('请确认'),
        content: Text(message, style: TextStyle(fontSize: 14, color: t.ink2)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text('取消', style: TextStyle(color: t.ink3)),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text('确定', style: TextStyle(color: t.red)),
          ),
        ],
      ),
    );
    return result == true;
  }

  @override
  Widget build(BuildContext context) {
    final t = BaoTokens.of(context);
    final allGroups = controller.tasks;
    final visible = allGroups.where((item) {
      if (!controller.isQueueStatusSelected(item.status)) return false;
      final type = controller.queueTypeFilter;
      return type.isEmpty || item.type == type;
    }).toList();

    final typeIdx = _typeOptions.indexWhere(
      (e) => e.$1 == controller.queueTypeFilter,
    );
    final allStatusSelected =
        controller.queueStatusFilters.length == _statusOptions.length;
    final doneCount = allGroups
        .where((e) => e.isCompleted || e.isCanceled)
        .length;

    return ColoredBox(
      color: Colors.transparent,
      child: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
              child: Row(
                children: [
                  Text(
                    '队列',
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.3,
                      color: t.ink1,
                    ),
                  ),
                  if (allGroups.isNotEmpty) ...[
                    const SizedBox(width: 8),
                    Text(
                      '${allGroups.length} 项',
                      style: numStyle(TextStyle(fontSize: 12, color: t.ink3)),
                    ),
                  ],
                  const Spacer(),
                  // 与桌面端一致：队列为空时不展示批量操作入口。
                  if (allGroups.isNotEmpty) ...[
                    _QueueBatchAction(
                      label: '暂停全部',
                      onTap: () async {
                        final (ok, failed) = await controller.pauseAllTasks();
                        if (!context.mounted) return;
                        if (failed > 0) {
                          showFlushToast(context, '$failed 个任务暂停失败');
                        } else if (ok == 0) {
                          showFlushToast(context, '没有可暂停的任务');
                        } else {
                          showFlushToast(context, '已暂停 $ok 个任务');
                        }
                      },
                    ),
                    const SizedBox(width: 12),
                    _QueueBatchAction(
                      label: '取消全部',
                      color: t.red,
                      onTap: () async {
                        if (controller.cancelableTasks.isEmpty) {
                          showFlushToast(context, '没有可取消的任务');
                          return;
                        }
                        if (!await _confirm(
                          context,
                          '确定要取消当前任务类型下所有可取消的未结束任务吗？',
                        )) {
                          return;
                        }
                        final (ok, failed) = await controller.cancelAllTasks();
                        if (!context.mounted) return;
                        if (failed > 0) {
                          showFlushToast(context, '$failed 个任务取消失败');
                        } else {
                          showFlushToast(context, '已取消 $ok 个任务');
                        }
                      },
                    ),
                    const SizedBox(width: 12),
                    _QueueBatchAction(
                      label: '清除记录',
                      color: doneCount > 0 ? t.ink2 : t.ink3,
                      onTap: () async {
                        if (doneCount == 0) {
                          showFlushToast(context, '没有可清除的记录');
                          return;
                        }
                        await controller.clearFinishedQueueRecords();
                        if (!context.mounted) return;
                        showFlushToast(context, '已清除 $doneCount 条记录');
                      },
                    ),
                  ],
                ],
              ),
            ),

            // 任务类型筛选（对齐 biliLive-tools 类型下拉）
            FlushUnderlineTabs(
              labels: [for (final e in _typeOptions) e.$2],
              selectedIndex: typeIdx < 0 ? 0 : typeIdx,
              gap: 18,
              padding: const EdgeInsets.symmetric(horizontal: 20),
              onSelected: (idx) =>
                  controller.setQueueTypeFilter(_typeOptions[idx].$1),
            ),

            // 状态多选（对齐 biliLive-tools 状态复选框组）
            SizedBox(
              height: 46,
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.fromLTRB(20, 9, 20, 9),
                child: Row(
                  children: [
                    _StatusFilterChip(
                      label: '全部状态',
                      color: t.navActive,
                      selected: allStatusSelected,
                      onTap: controller.toggleAllQueueStatuses,
                    ),
                    const SizedBox(width: 8),
                    for (final option in _statusOptions) ...[
                      _StatusFilterChip(
                        label: option.$2,
                        color: _statusColor(t, option.$1),
                        selected: controller.isQueueStatusSelected(option.$1),
                        onTap: () => controller.toggleQueueStatus(option.$1),
                      ),
                      const SizedBox(width: 8),
                    ],
                  ],
                ),
              ),
            ),

            Expanded(
              child: RefreshIndicator(
                color: t.navActive,
                backgroundColor: t.canvas,
                onRefresh: () => controller.refreshTasksOnly(),
                child: visible.isEmpty
                    ? ListView(
                        physics: const AlwaysScrollableScrollPhysics(),
                        children: [
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 56),
                            child: Center(
                              child: Text(
                                allGroups.isEmpty
                                    ? '暂无任务，快去添加一个试试吧'
                                    : '没有符合筛选条件的任务',
                                style: TextStyle(fontSize: 13, color: t.ink3),
                              ),
                            ),
                          ),
                        ],
                      )
                    : ListView.builder(
                        physics: const AlwaysScrollableScrollPhysics(),
                        padding: const EdgeInsets.only(bottom: 20),
                        itemCount: visible.length,
                        itemBuilder: (context, index) {
                          final item = visible[index];
                          final isLastGroup = index == visible.length - 1;
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              QueueTaskItemRow(
                                item: item,
                                controller: controller,
                                hasBorder:
                                    item.children.isEmpty && !isLastGroup,
                              ),
                              for (var i = 0; i < item.children.length; i++)
                                Padding(
                                  padding: const EdgeInsets.only(left: 14),
                                  child: Container(
                                    decoration: BoxDecoration(
                                      border: Border(
                                        left: BorderSide(
                                          color: t.lineStrong,
                                          width: 1,
                                        ),
                                      ),
                                    ),
                                    child: QueueTaskItemRow(
                                      item: item.children[i],
                                      controller: controller,
                                      hasBorder:
                                          i < item.children.length - 1 ||
                                          !isLastGroup,
                                      indented: true,
                                    ),
                                  ),
                                ),
                            ],
                          );
                        },
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

Color _statusColor(BaoTokens t, String status) {
  switch (status) {
    case 'pending':
      return t.ink3;
    case 'running':
      return t.blue;
    case 'paused':
      return t.amber;
    case 'completed':
      return t.emerald;
    case 'error':
    case 'canceled':
      return t.red;
    default:
      return t.ink3;
  }
}

/// 进度条颜色（对齐桌面端 n-progress 的 `progressStatus`）：
/// 未开始/运行中为主色，暂停为警告色，已完成为成功色，错误/取消为错误色。
Color _progressColor(BaoTokens t, String status) {
  switch (status) {
    case 'paused':
      return t.amber;
    case 'completed':
      return t.emerald;
    case 'error':
    case 'canceled':
      return t.red;
    default:
      return t.blue;
  }
}

class _QueueBatchAction extends StatelessWidget {
  const _QueueBatchAction({
    required this.label,
    required this.onTap,
    this.color,
  });

  final String label;
  final VoidCallback onTap;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final t = BaoTokens.of(context);
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 2),
        child: Text(
          label,
          style: TextStyle(fontSize: 13, color: color ?? t.ink2),
        ),
      ),
    );
  }
}

class _StatusFilterChip extends StatelessWidget {
  const _StatusFilterChip({
    required this.label,
    required this.color,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final Color color;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = BaoTokens.of(context);
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
        decoration: BoxDecoration(
          color: selected ? color.withValues(alpha: .09) : Colors.transparent,
          borderRadius: BorderRadius.circular(99),
          border: Border.all(
            color: selected ? color.withValues(alpha: .45) : t.lineStrong,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
            color: selected ? color : t.ink3,
          ),
        ),
      ),
    );
  }
}

/// 单条任务（对齐 biliLive-tools `Queue/components/item.vue`）。
class QueueTaskItemRow extends StatelessWidget {
  const QueueTaskItemRow({
    super.key,
    required this.item,
    required this.controller,
    required this.hasBorder,
    this.indented = false,
  });

  final QueueTaskItem item;
  final BaoLiveController controller;
  final bool hasBorder;
  final bool indented;

  Future<void> _run(
    BuildContext context,
    Future<void> Function() action,
    String success,
  ) async {
    try {
      await action();
      await controller.refreshTasksOnly();
      if (context.mounted) showFlushToast(context, success);
    } catch (e) {
      if (context.mounted) showFlushToast(context, e.toString());
    }
  }

  Future<void> _openManuscript(BuildContext context) async {
    final out = item.output?.trim() ?? '';
    if (out.isEmpty) return;
    final isBv = out.toUpperCase().startsWith('BV');
    final appUri = Uri.parse('bilibili://video/$out');
    try {
      if (await canLaunchUrl(appUri)) {
        await launchUrl(appUri, mode: LaunchMode.externalApplication);
        return;
      }
      final webUri = Uri.parse(
        isBv
            ? 'https://www.bilibili.com/video/$out'
            : 'https://www.bilibili.com/video/av$out',
      );
      await launchUrl(webUri, mode: LaunchMode.externalApplication);
    } catch (_) {
      if (context.mounted) showFlushToast(context, '无法打开 B站');
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = BaoTokens.of(context);
    final statusColor = _statusColor(t, item.status);
    final progressColor = _progressColor(t, item.status);
    final pct = item.effectiveProgress;
    final out = item.output?.trim() ?? '';
    // 对齐桌面端 `show-progress="item.children ? false : true"`：
    // 有子任务的父任务本身不展示进度与详情。
    final showProgress = item.children.isEmpty;

    final actions = <Widget>[
      if (item.isError && item.canRestart)
        _TaskIcon(
          icon: Icons.refresh_rounded,
          tooltip: '重试任务',
          onTap: () => _run(
            context,
            () => controller.api.restartTask(item.taskId),
            '已重试任务',
          ),
        ),
      // B站投稿任务可继续追加分P视频（对齐「添加视频」）。
      if (item.type == 'bili' &&
          (item.isPending || item.isRunning || item.isPaused))
        _TaskIcon(
          icon: Icons.add_circle_outline_rounded,
          tooltip: '添加视频',
          onTap: () => _addExtraVideo(context),
        ),
      // B站分P任务可改名（对齐「编辑分P名称」）。
      if (item.type == 'biliUpload' &&
          (item.isPending || item.isRunning || item.isPaused))
        _TaskIcon(
          icon: Icons.edit_outlined,
          tooltip: '编辑分P名称',
          onTap: () => _editPartName(context),
        ),
      if (item.isPending || item.isPaused)
        _TaskIcon(
          icon: Icons.play_arrow_rounded,
          tooltip: '开始',
          onTap: () => _run(
            context,
            () => item.isPaused
                ? controller.api.resumeTask(item.taskId)
                : controller.api.startTask(item.taskId),
            '已开始任务',
          ),
        ),
      if (item.isRunning && item.actions.contains('pause'))
        _TaskIcon(
          icon: Icons.pause_rounded,
          tooltip: '暂停',
          onTap: () => _run(
            context,
            () => controller.api.pauseTask(item.taskId),
            '已暂停任务',
          ),
        ),
      if ((item.isRunning && item.actions.contains('kill')) || item.isPaused)
        _TaskIcon(
          icon: Icons.close_rounded,
          tooltip: '中止',
          onTap: () async {
            if (!await _confirmStop(context)) return;
            if (!context.mounted) return;
            await _run(context, () => controller.api.cancelTask(item), '已中止任务');
          },
        ),
      // 移动端以「复制输出路径」替代桌面端的打开文件夹 / 打开文件。
      if (item.isCompleted && !item.isBiliUpload && out.isNotEmpty)
        _TaskIcon(
          icon: Icons.copy_all_rounded,
          tooltip: '复制输出路径',
          onTap: () async {
            await Clipboard.setData(ClipboardData(text: out));
            if (context.mounted) showFlushToast(context, '已复制输出路径');
          },
        ),
      if (item.isCompleted && item.type == 'bili' && out.isNotEmpty)
        _TaskIcon(
          icon: Icons.ondemand_video_rounded,
          tooltip: '打开稿件',
          onTap: () => _openManuscript(context),
        ),
      if (item.type == 'ffmpeg' &&
          out.isNotEmpty &&
          (item.isError || item.isCompleted))
        _TaskIcon(
          icon: Icons.delete_sweep_outlined,
          tooltip: '删除文件',
          onTap: () async {
            if (!await _confirm(context, '确定要删除输出文件吗？')) return;
            if (!context.mounted) return;
            await _run(
              context,
              () => controller.removeTaskOutput(item.taskId),
              '已删除输出文件',
            );
          },
        ),
      if (item.isCompleted || item.isError || item.isPending || item.isCanceled)
        _TaskIcon(
          icon: Icons.delete_outline,
          tooltip: '删除记录',
          onTap: () => _run(
            context,
            () => controller.removeTaskRecord(item.taskId),
            '已删除记录',
          ),
        ),
    ];

    final detailParts = <String>[
      if (item.startTimeText != null) '开始时间：${item.startTimeText}',
      '持续时间：${item.durationText}',
      if (item.remainingText != null) '预计还需：${item.remainingText}',
      if (item.fileSizeText != null) '文件大小：${item.fileSizeText}',
      if ((item.customProgressMsg ?? '').trim().isNotEmpty)
        item.customProgressMsg!.trim(),
    ];

    return Container(
      padding: EdgeInsets.fromLTRB(indented ? 14 : 20, 12, 10, 12),
      decoration: BoxDecoration(
        border: Border(
          bottom: hasBorder
              ? BorderSide(color: t.line, width: 1)
              : BorderSide.none,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 名称 / 状态 / 错误图标在左，操作图标组在右（对齐 item.vue
          // `content-container`）。
          Row(
            children: [
              Expanded(
                child: Row(
                  children: [
                    Flexible(
                      child: Text(
                        item.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: indented ? 13.5 : 14.5,
                          fontWeight: FontWeight.w600,
                          color: t.ink1,
                        ),
                      ),
                    ),
                    const SizedBox(width: 7),
                    Text(
                      item.statusLabel,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: statusColor,
                      ),
                    ),
                    if ((item.error ?? '').trim().isNotEmpty)
                      _TaskIcon(
                        icon: Icons.error_outline_rounded,
                        tooltip: item.error!.trim(),
                        color: statusColor,
                        onTap: () =>
                            showFlushToast(context, item.error!.trim()),
                      ),
                  ],
                ),
              ),
              if (actions.isNotEmpty)
                Row(mainAxisSize: MainAxisSize.min, children: actions),
            ],
          ),
          if (showProgress) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: ThinProgressBar(
                    progress: pct / 100.0,
                    color: progressColor,
                    height: 6,
                  ),
                ),
                if (pct > 0) ...[
                  const SizedBox(width: 9),
                  Text(
                    '${pct.toStringAsFixed(1)}%',
                    style: numStyle(
                      TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: progressColor,
                      ),
                    ),
                  ),
                ],
              ],
            ),
            if (detailParts.isNotEmpty) ...[
              const SizedBox(height: 6),
              Wrap(
                spacing: 10,
                runSpacing: 3,
                children: [
                  for (final part in detailParts)
                    Text(
                      part,
                      style: numStyle(TextStyle(fontSize: 12, color: t.ink3)),
                    ),
                ],
              ),
            ],
          ],
        ],
      ),
    );
  }

  /// 从服务端挑选一个视频，追加为当前 B站投稿任务的分P。
  Future<void> _addExtraVideo(BuildContext context) async {
    final tools = BaoLiveToolsApi(controller.api);
    final path = await pickServerFile(
      context,
      tools,
      title: '选择追加到该投稿的视频',
      extensions: const ['mp4', 'flv', 'ts', 'mkv', 'mov', 'avi', 'webm'],
    );
    if (path == null || path.isEmpty || !context.mounted) return;
    var partName = path.split(RegExp(r'[\\/]')).last;
    final dot = partName.lastIndexOf('.');
    if (dot > 0) partName = partName.substring(0, dot);
    if (partName.length > 80) partName = partName.substring(0, 80);
    await _run(
      context,
      () => controller.api.addExtraVideoTask(
        item.taskId,
        filePath: path,
        partName: partName,
      ),
      '已添加视频分P',
    );
  }

  /// 修改 B站分P名称。
  Future<void> _editPartName(BuildContext context) async {
    final t = BaoTokens.of(context);
    final textController = TextEditingController(text: item.partTitle ?? '');
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: t.canvas,
        title: const Text('编辑分P名称'),
        content: TextField(
          controller: textController,
          autofocus: true,
          style: TextStyle(fontSize: 14, color: t.ink1),
          decoration: const InputDecoration(hintText: '请输入分P名称'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text('取消', style: TextStyle(color: t.ink3)),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(textController.text.trim()),
            child: Text('保存', style: TextStyle(color: t.navActive)),
          ),
        ],
      ),
    );
    textController.dispose();
    if (name == null || name.isEmpty || !context.mounted) return;
    await _run(
      context,
      () => controller.api.editVideoPartName(item.taskId, name),
      '已修改分P名称',
    );
  }

  Future<bool> _confirmStop(BuildContext context) {
    final message = item.type == 'ffmpeg'
        ? '确定要中止任务吗？注意保存进度需要额外时间'
        : '确定要中止任务吗？';
    return _confirm(context, message);
  }

  Future<bool> _confirm(BuildContext context, String message) async {
    final t = BaoTokens.of(context);
    final result = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: t.canvas,
        title: const Text('请确认'),
        content: Text(message, style: TextStyle(fontSize: 14, color: t.ink2)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text('取消', style: TextStyle(color: t.ink3)),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text('确定', style: TextStyle(color: t.red)),
          ),
        ],
      ),
    );
    return result == true;
  }
}

class _TaskIcon extends StatelessWidget {
  const _TaskIcon({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.color,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final t = BaoTokens.of(context);
    return Tooltip(
      message: tooltip,
      child: InkResponse(
        onTap: onTap,
        radius: 16,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          child: Icon(icon, size: 19, color: color ?? t.ink2),
        ),
      ),
    );
  }
}
