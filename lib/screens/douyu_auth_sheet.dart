import 'dart:async';
import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../models/baolive_models.dart';
import '../services/app_log.dart';
import '../services/baolive_controller.dart';
import '../theme/flush_theme.dart';
import '../widgets/bare_icons.dart';
import '../widgets/flush_primitives.dart';

/// Pure-white flush Douyu QR login & refresh sheet.
/// Talks directly to `biliLive-tools` `/douyu/login`, `/douyu/login/poll`,
/// `/douyu/login/cancel`, and `/douyu/user/update_auth`.
Future<void> openDouyuAuthSheet({
  required BuildContext context,
  required BaoLiveController controller,
}) {
  return showFlushBottomSheet<void>(
    context: context,
    builder: (ctx) => _DouyuAuthSheetBody(controller: controller),
  );
}

class _DouyuAuthSheetBody extends StatefulWidget {
  const _DouyuAuthSheetBody({required this.controller});

  final BaoLiveController controller;

  @override
  State<_DouyuAuthSheetBody> createState() => _DouyuAuthSheetBodyState();
}

class _DouyuAuthSheetBodyState extends State<_DouyuAuthSheetBody> {
  late bool _qrMode;
  bool _starting = false;
  bool _refreshing = false;
  String? _sessionId;
  String? _authUrl;
  String? _statusHint;
  bool _hasError = false;
  Timer? _pollTimer;
  int _pollFailures = 0;

  @override
  void initState() {
    super.initState();
    _qrMode = widget.controller.douyuUsers.isEmpty;
    if (_qrMode) {
      unawaited(_startQrSession());
    }
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    if (_sessionId != null) {
      widget.controller.api.cancelDouyuLogin(_sessionId!);
    }
    super.dispose();
  }

  Future<void> _startQrSession({bool reset = false}) async {
    if (!reset && _authUrl != null && _authUrl!.isNotEmpty) return;
    _pollTimer?.cancel();
    if (_sessionId != null) {
      unawaited(widget.controller.api.cancelDouyuLogin(_sessionId!));
      _sessionId = null;
    }
    setState(() {
      _starting = true;
      _authUrl = null;
      _statusHint = null;
      _hasError = false;
    });
    try {
      final session = await widget.controller.api.startDouyuLogin();
      if (!mounted) return;
      _sessionId = session.id;
      _authUrl = session.url;
      _startPolling(session.id);
      setState(() {});
    } catch (e) {
      if (mounted) {
        setState(() {
          _hasError = true;
          _statusHint = e.toString();
        });
      }
    } finally {
      if (mounted) setState(() => _starting = false);
    }
  }

  void _startPolling(String id) {
    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(const Duration(seconds: 2), (_) async {
      try {
        final res = await widget.controller.api.pollDouyuLogin(id);
        if (!mounted) return;
        if (res.status == 'completed') {
          _pollTimer?.cancel();
          _sessionId = null;
          await widget.controller.refreshAll(silent: true);
          if (!mounted) return;
          final messenger = ScaffoldMessenger.of(context);
          Navigator.of(context).pop();
          showFlushToastOn(messenger, '授权成功');
        } else if (res.status == 'error') {
          _pollTimer?.cancel();
          _sessionId = null;
          setState(() {
            _hasError = true;
            _statusHint = (res.failReason?.isNotEmpty ?? false)
                ? res.failReason
                : '二维码已失效';
          });
        }
      } catch (e) {
        // 与 B 站扫码同理：轮询失败按 1/30 采样记录，避免刷空日志。
        _pollFailures++;
        if (_pollFailures == 1 || _pollFailures % 30 == 0) {
          AppLog.swallow('login', '轮询斗鱼扫码状态（第 $_pollFailures 次失败）', e);
        }
      }
    });
  }

  Future<void> _refreshExisting(PlatformUser user) async {
    setState(() => _refreshing = true);
    try {
      await widget.controller.api.refreshDouyuUser(user.uid);
      await widget.controller.refreshAll(silent: true);
      if (!mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      Navigator.of(context).pop();
      showFlushToastOn(messenger, '已刷新');
    } catch (e) {
      if (mounted) showFlushToast(context, e.toString());
    } finally {
      if (mounted) setState(() => _refreshing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = BaoTokens.of(context);
    final now = DateTime.now();
    final PlatformUser? primaryUser = widget.controller.douyuUsers.isNotEmpty
        ? widget.controller.douyuUsers.first
        : null;
    final remDays = primaryUser?.remainingDays(now);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              '斗鱼直播账号',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: t.ink1,
              ),
            ),
            GestureDetector(
              onTap: () => Navigator.of(context).pop(),
              child: Text('关闭', style: TextStyle(fontSize: 13, color: t.ink3)),
            ),
          ],
        ),
        const SizedBox(height: 6),

        // Current Douyu Account Row
        Container(
          padding: const EdgeInsets.symmetric(vertical: 13),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: t.line, width: 1)),
          ),
          child: Row(
            children: [
              const BareDuotoneIcon(BareIconKind.accDouyu, size: 19),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      primaryUser?.name ?? '尚未绑定斗鱼账号',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: t.ink1,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      primaryUser != null ? 'UID ${primaryUser.uid}' : '未授权',
                      style: numStyle(TextStyle(fontSize: 12, color: t.ink3)),
                    ),
                  ],
                ),
              ),
              Text(
                primaryUser == null
                    ? '未登录'
                    : (remDays != null
                          ? '有效 ${remDays.clamp(0, 365)} 天'
                          : '有效'),
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: primaryUser == null
                      ? t.ink3
                      : ((remDays ?? 30) <= 5 ? t.amber : t.emerald),
                ),
              ),
            ],
          ),
        ),

        if (_qrMode) ...[
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: Center(
              child: Column(
                children: [
                  Container(
                    width: 148,
                    height: 148,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: t.canvas,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: t.lineStrong),
                    ),
                    alignment: Alignment.center,
                    child: (_authUrl != null && _authUrl!.isNotEmpty)
                        ? QrImageView(
                            data: _authUrl!,
                            size: 126,
                            backgroundColor: Colors.white,
                          )
                        : (_hasError
                              ? Text(
                                  '加载失败',
                                  style: TextStyle(fontSize: 12, color: t.ink3),
                                )
                              : SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 1.8,
                                    color: t.navActive,
                                  ),
                                )),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    _statusHint ?? '用斗鱼 App 扫码',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 12,
                      color: _hasError ? t.red : t.ink2,
                    ),
                  ),
                ],
              ),
            ),
          ),
          FlushTwoActionRow(
            leftLabel: '关闭',
            leftColor: t.ink2,
            onLeftTap: () => Navigator.of(context).pop(),
            rightLabel: '刷新二维码',
            onRightTap: () => _startQrSession(reset: true),
            topBorder: true,
            bottomBorder: false,
            busySide: _starting ? 1 : null,
          ),
        ] else if (primaryUser != null) ...[
          const SizedBox(height: 8),
          FlushTwoActionRow(
            leftLabel: '重新扫码',
            leftColor: t.ink1,
            onLeftTap: () {
              setState(() => _qrMode = true);
              unawaited(_startQrSession(reset: true));
            },
            rightLabel: '刷新授权',
            onRightTap: () => _refreshExisting(primaryUser),
            topBorder: true,
            bottomBorder: false,
            busySide: _refreshing ? 1 : null,
          ),
        ],
      ],
    );
  }
}
