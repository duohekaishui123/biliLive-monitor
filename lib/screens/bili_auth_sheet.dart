import 'dart:async';
import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/baolive_models.dart';
import '../services/app_log.dart';
import '../services/baolive_controller.dart';
import '../theme/flush_theme.dart';
import '../widgets/bare_icons.dart';
import '../widgets/flush_primitives.dart';

/// Pure-White One-Tap Local Bilibili App Authorization & QR Fallback Sheet.
/// Calls `POST /bili/login` -> launches `bilibili://browser/?url=...` on the same phone
/// (no 2nd device required!) and polls `GET /bili/login/poll` until completed.
Future<void> openBiliAuthSheet({
  required BuildContext context,
  required BaoLiveController controller,
}) {
  return showFlushBottomSheet<void>(
    context: context,
    builder: (ctx) => _BiliAuthSheetBody(controller: controller),
  );
}

class _BiliAuthSheetBody extends StatefulWidget {
  const _BiliAuthSheetBody({required this.controller});

  final BaoLiveController controller;

  @override
  State<_BiliAuthSheetBody> createState() => _BiliAuthSheetBodyState();
}

class _BiliAuthSheetBodyState extends State<_BiliAuthSheetBody> {
  bool _qrMode = false;
  bool _starting = false;
  String? _sessionId;
  String? _authUrl;
  String? _statusHint;
  Timer? _pollTimer;
  int _pollFailures = 0;

  @override
  void dispose() {
    _pollTimer?.cancel();
    if (_sessionId != null) {
      widget.controller.api.cancelBiliLogin(_sessionId!);
    }
    super.dispose();
  }

  Future<String?> _ensureAuthSession() async {
    if (_authUrl != null && _authUrl!.isNotEmpty) return _authUrl;
    setState(() {
      _starting = true;
      _statusHint = null;
    });
    try {
      final session = await widget.controller.api.startBiliLogin();
      if (!mounted) return null;
      _sessionId = session.id;
      _authUrl = session.url;
      _startPolling(session.id);
      setState(() {});
      return session.url;
    } catch (e) {
      if (mounted) setState(() => _statusHint = e.toString());
      return null;
    } finally {
      if (mounted) setState(() => _starting = false);
    }
  }

  void _startPolling(String id) {
    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(const Duration(seconds: 2), (_) async {
      try {
        final res = await widget.controller.api.pollBiliLogin(id);
        if (!mounted) return;
        if (res.status == 'completed') {
          _pollTimer?.cancel();
          _sessionId = null; // Prevent cancel on close
          await widget.controller.refreshAll(silent: true);
          if (!mounted) return;
          final messenger = ScaffoldMessenger.of(context);
          Navigator.of(context).pop();
          showFlushToastOn(messenger, '授权成功');
        } else if (res.status == 'error' &&
            (res.failReason?.isNotEmpty ?? false)) {
          setState(() => _statusHint = res.failReason);
        } else if (res.status == 'scan' &&
            (res.message?.contains('已扫码') ?? false)) {
          setState(() => _statusHint = res.message);
        }
      } catch (e) {
        // 2 秒一次轮询，服务端挂了会连着失败：只记第 1 次和每 30 次一次，
        // 免得把 600 条的环形日志刷空。
        _pollFailures++;
        if (_pollFailures == 1 || _pollFailures % 30 == 0) {
          AppLog.swallow('login', '轮询 B 站扫码状态（第 $_pollFailures 次失败）', e);
        }
      }
    });
  }

  Future<void> _launchOneTapBiliApp() async {
    final url = await _ensureAuthSession();
    if (url == null || url.isEmpty) return;

    final biliScheme = Uri.parse(
      'bilibili://browser/?url=${Uri.encodeComponent(url)}',
    );
    var launched = false;
    try {
      // Launch directly without gating on canLaunchUrl, which often returns
      // false on Android 11+ ROMs even when Bilibili is installed.
      launched = await launchUrl(
        biliScheme,
        mode: LaunchMode.externalApplication,
      );
    } catch (_) {
      launched = false;
    }
    if (mounted) {
      setState(() {
        _statusHint = launched ? '在 B站确认后返回即可' : '未能唤起 B站，请扫码确认';
        if (!launched) _qrMode = true;
      });
    }
  }

  Future<void> _switchToQr() async {
    setState(() => _qrMode = true);
    await _ensureAuthSession();
  }

  @override
  Widget build(BuildContext context) {
    final t = BaoTokens.of(context);
    final now = DateTime.now();
    final PlatformUser? primaryUser = widget.controller.biliUsers.isNotEmpty
        ? widget.controller.biliUsers.first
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
              '哔哩哔哩投稿账号',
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

        // Current Bilibili Account Flush Row
        Container(
          padding: const EdgeInsets.symmetric(vertical: 13),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: t.line, width: 1)),
          ),
          child: Row(
            children: [
              const BareDuotoneIcon(BareIconKind.tvBili, size: 19),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      primaryUser?.name ?? '尚未绑定 B站账号',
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
                        : SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(
                              strokeWidth: 1.8,
                              color: t.navActive,
                            ),
                          ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    _statusHint ?? '用 B站 App 扫码',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 12, color: t.ink2),
                  ),
                ],
              ),
            ),
          ),
          FlushTwoActionRow(
            leftLabel: '关闭',
            leftColor: t.ink2,
            onLeftTap: () => Navigator.of(context).pop(),
            rightLabel: '本机授权',
            onRightTap: () => setState(() => _qrMode = false),
            topBorder: true,
            bottomBorder: false,
            verticalPadding: 14,
          ),
        ] else ...[
          if (_statusHint != null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 14),
              child: Text(
                _statusHint!,
                style: TextStyle(
                  fontSize: 13,
                  height: 1.55,
                  color: t.navActive,
                ),
              ),
            )
          else
            const SizedBox(height: 8),
          // Pure-text 2-action hairline bar (ZERO capsule buttons, ZERO decorative symbols!)
          FlushTwoActionRow(
            leftLabel: '二维码扫码',
            onLeftTap: _switchToQr,
            rightLabel: '本机 App 续期',
            onRightTap: _launchOneTapBiliApp,
            topBorder: true,
            bottomBorder: false,
            verticalPadding: 14,
            busySide: _starting ? 1 : null,
          ),
        ],
      ],
    );
  }
}
