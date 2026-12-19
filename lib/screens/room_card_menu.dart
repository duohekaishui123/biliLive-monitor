import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/baolive_models.dart';
import '../services/baolive_controller.dart';
import '../theme/flush_theme.dart';
import '../widgets/flush_primitives.dart';
import 'room_settings_sheet.dart';
import 'room_webhook_sheet.dart';
import 'tools/streamer_detail_screen.dart';

/// 房间卡片右下角 ⋯ 操作菜单，操作项对齐 biliLive-tools 卡片的 action 插槽：
/// 切割、开始/停止监控、直播间设置、刷新直播间信息、
/// 观看直播、打开录制文件夹、Webhook 配置、录制详情、删除房间。
Future<void> openRoomCardMenu({
  required BuildContext context,
  required BaoLiveController controller,
  required RecorderItem room,
  VoidCallback? onOpenDetail,
}) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  return showFlushBottomSheet<void>(
    context: context,
    builder: (ctx) => _RoomCardMenuBody(
      hostContext: context,
      messenger: messenger,
      controller: controller,
      room: room,
      onOpenDetail: onOpenDetail,
    ),
  );
}

class _RoomCardMenuBody extends StatefulWidget {
  const _RoomCardMenuBody({
    required this.hostContext,
    required this.messenger,
    required this.controller,
    required this.room,
    this.onOpenDetail,
  });

  final BuildContext hostContext;
  final ScaffoldMessengerState? messenger;
  final BaoLiveController controller;
  final RecorderItem room;
  final VoidCallback? onOpenDetail;

  @override
  State<_RoomCardMenuBody> createState() => _RoomCardMenuBodyState();
}

class _RoomCardMenuBodyState extends State<_RoomCardMenuBody> {
  bool _busy = false;

  RecorderItem get _room => widget.room;
  BaoLiveController get _ctrl => widget.controller;

  void _toast(String message) {
    final messenger = widget.messenger;
    if (messenger != null) {
      showFlushToastOn(messenger, message);
    } else if (widget.hostContext.mounted) {
      showFlushToast(widget.hostContext, message);
    }
  }

  void _close() {
    if (mounted) Navigator.of(context).pop();
  }

  /// 关闭菜单后执行 action，并静默刷新列表。
  ///
  /// 注意：调用方可能在菜单关闭、等待二次确认（如删除房间）之后才走到这里，
  /// 此时 State 已 dispose，因此 busy 标记不能直接依赖 `setState`。
  Future<void> _run(
    Future<void> Function() action, {
    String? successText,
  }) async {
    if (_busy) return;
    _busy = true;
    if (mounted) setState(() {});
    _close();
    try {
      await action();
      await _ctrl.refreshAll(silent: true);
      if (successText != null) _toast(successText);
    } catch (e) {
      _toast(e.toString());
    } finally {
      _busy = false;
    }
  }

  Future<void> _toggleMonitor() async {
    final enable = _room.disableAutoCheck;
    await _run(() async {
      await _ctrl.api.updateRecorderConfig(_room.id, {
        'disableAutoCheck': !enable,
      });
      if (enable) {
        // 与桌面端一致：开始监控时顺带开启一次录制。
        await _ctrl.api.startRecord(_room.id);
      }
    }, successText: enable ? '已开始监控' : '已停止监控');
  }

  Future<void> _copyRecordFolder() async {
    await _run(() async {
      final folder = await _ctrl.api.getRecentRecordFolder(_room.id);
      if (folder == null) {
        _toast('暂无录制文件');
        return;
      }
      await Clipboard.setData(ClipboardData(text: folder));
      _toast('已复制录制目录：$folder');
    });
  }

  Future<void> _openWebhook() async {
    _close();
    await openRoomWebhookSheet(
      context: widget.hostContext,
      controller: _ctrl,
      room: _room,
    );
  }

  Future<void> _openSettings() async {
    _close();
    await openRoomSettingsSheet(
      context: widget.hostContext,
      controller: _ctrl,
      room: _room,
    );
  }

  Future<void> _openStreamerDetail() async {
    _close();
    await Navigator.of(widget.hostContext).push(
      MaterialPageRoute<void>(
        builder: (_) => StreamerDetailScreen(controller: _ctrl, room: _room),
      ),
    );
  }

  Future<void> _confirmRemove() async {
    _close();
    final t = BaoTokens.of(widget.hostContext);
    var removeHistory = false;
    final confirmed = await showFlushBottomSheet<bool>(
      context: widget.hostContext,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '是否确认删除录制？',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: t.ink1,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              '「${_room.ownerName}」将从监控列表移除',
              style: TextStyle(fontSize: 12, color: t.ink3),
            ),
            const SizedBox(height: 6),
            InkWell(
              onTap: () => setSheetState(() => removeHistory = !removeHistory),
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 14),
                decoration: BoxDecoration(
                  border: Border(bottom: BorderSide(color: t.line, width: 1)),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      '删除录制历史',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                        color: t.ink1,
                      ),
                    ),
                    FlushSwitch(value: removeHistory),
                  ],
                ),
              ),
            ),
            FlushTwoActionRow(
              leftLabel: '取消',
              leftColor: t.ink2,
              onLeftTap: () => Navigator.of(ctx).pop(false),
              rightLabel: '删除',
              rightColor: t.red,
              onRightTap: () => Navigator.of(ctx).pop(true),
              topBorder: true,
              bottomBorder: false,
            ),
          ],
        ),
      ),
    );
    if (confirmed != true) return;
    await _run(
      () => _ctrl.api.removeRecorder(_room.id, removeHistory: removeHistory),
      successText: '已删除「${_room.ownerName}」',
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = BaoTokens.of(context);
    final room = _room;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                room.ownerName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: t.ink1,
                ),
              ),
            ),
            Text(
              [
                room.platformLabel,
                if (room.channelId.isNotEmpty) room.channelId,
              ].join(' · '),
              style: TextStyle(fontSize: 12, color: t.ink3),
            ),
          ],
        ),
        const SizedBox(height: 6),

        // 开始 / 停止录制曾经被整个删掉（当时的理由是"录制交给电脑端"），
        // 但自动录制卡住时用户没法手动收尾，所以按电脑端行为补回。
        _MenuRow(
          label: room.isRecording ? '停止录制' : '开始录制',
          onTap: _busy
              ? null
              : () => _run(
                  () => _ctrl.setRoomRecording(room, start: !room.isRecording),
                  successText: room.isRecording ? '已发送停止录制' : '已发送开始录制',
                ),
          hasBorder: true,
        ),
        if (room.canCut)
          _MenuRow(
            label: '切割',
            onTap: _busy
                ? null
                : () => _run(
                    () => _ctrl.api.cutRecord(room.id),
                    successText: '已发送切割指令',
                  ),
            hasBorder: true,
          ),
        _MenuRow(
          label: room.disableAutoCheck ? '开始监控' : '停止监控',
          onTap: _busy ? null : _toggleMonitor,
          hasBorder: true,
        ),
        _MenuRow(
          label: '直播间设置',
          onTap: _busy ? null : _openSettings,
          hasBorder: true,
        ),
        _MenuRow(
          label: '刷新直播间信息',
          onTap: _busy
              ? null
              : () => _run(() async {
                  // 读服务端内存快照（`GET /recorder/:id/info`）：毫秒返回，
                  // 不向抖音/B站发请求，也不会把 mobile 房间的标题覆盖成 web 快照。
                  await _ctrl.api.getRecorderInfoLite(room.id);
                }, successText: '已同步服务端快照'),
          hasBorder: true,
        ),
        if (room.living)
          _MenuRow(
            label: '观看直播',
            onTap: _busy
                ? null
                : () {
                    _close();
                    widget.onOpenDetail?.call();
                  },
            hasBorder: true,
          ),
        _MenuRow(
          label: '打开录制文件夹',
          onTap: _busy ? null : _copyRecordFolder,
          hasBorder: true,
        ),
        _MenuRow(
          label: 'Webhook 配置',
          onTap: _busy ? null : _openWebhook,
          hasBorder: true,
        ),
        _MenuRow(
          label: '录制详情',
          onTap: _busy ? null : _openStreamerDetail,
          hasBorder: true,
        ),
        _MenuRow(
          label: '删除房间',
          danger: true,
          hasBorder: false,
          onTap: _busy ? null : _confirmRemove,
        ),
      ],
    );
  }
}

class _MenuRow extends StatelessWidget {
  const _MenuRow({
    required this.label,
    required this.onTap,
    required this.hasBorder,
    this.danger = false,
  });

  final String label;
  final VoidCallback? onTap;
  final bool hasBorder;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final t = BaoTokens.of(context);
    final color = danger ? t.red : t.ink1;
    return InkWell(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 13),
        decoration: BoxDecoration(
          border: Border(
            bottom: hasBorder
                ? BorderSide(color: t.line, width: 1)
                : BorderSide.none,
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              label,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w500,
                color: onTap == null ? t.ink3 : color,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
