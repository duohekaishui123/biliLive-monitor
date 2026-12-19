import 'dart:io';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/baolive_models.dart';
import '../services/baolive_controller.dart';
import '../services/native_bridge.dart';
import '../services/update_service.dart';
import '../theme/flush_theme.dart';
import '../widgets/flush_primitives.dart';

/// Pure-white zero-card, zero-capsule, zero-symbol in-app update sheet.
/// When [isAutoPrompt] is true, cancelling or dismissing remembers the version
/// so the user isn't nagged again until a newer release ships.
Future<void> openUpdateSheet({
  required BuildContext context,
  required BaoLiveController controller,
  AppReleaseInfo? preloaded,
  bool isAutoPrompt = false,
}) async {
  final started = await showFlushBottomSheet<bool>(
    context: context,
    builder: (ctx) =>
        _UpdateSheetBody(controller: controller, preloaded: preloaded),
  );
  if (isAutoPrompt && started != true) {
    final ver = preloaded?.version ?? controller.availableUpdate?.version;
    if (ver != null && ver.isNotEmpty) {
      await controller.dismissUpdatePrompt(ver);
    }
  }
}

class _UpdateSheetBody extends StatefulWidget {
  const _UpdateSheetBody({required this.controller, this.preloaded});

  final BaoLiveController controller;
  final AppReleaseInfo? preloaded;

  @override
  State<_UpdateSheetBody> createState() => _UpdateSheetBodyState();
}

class _UpdateSheetBodyState extends State<_UpdateSheetBody> {
  AppReleaseInfo? _release;
  bool _checking = false;
  bool _downloading = false;
  double _progress = 0.0;
  String _statusText = '';
  String? _errorText;

  @override
  void initState() {
    super.initState();
    _release = widget.preloaded ?? widget.controller.availableUpdate;
    if (_release == null) {
      _runCheck();
    }
  }

  Future<void> _runCheck() async {
    setState(() {
      _checking = true;
      _errorText = null;
    });
    try {
      final found = await widget.controller.checkAppUpdate(silent: false);
      if (!mounted) return;
      setState(() => _release = found);
    } catch (e) {
      if (mounted) setState(() => _errorText = '检查更新失败');
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  Future<void> _startUpdate() async {
    final rel = _release;
    if (rel == null) return;

    // On iOS or when no APK asset exists, open GitHub Release page directly.
    if (!Platform.isAndroid || !rel.hasApkAsset) {
      final uri = Uri.tryParse(rel.htmlUrl);
      if (uri != null) {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
      }
      if (mounted) Navigator.of(context).pop(true);
      return;
    }

    setState(() {
      _downloading = true;
      _progress = 0.0;
      _errorText = null;
      _statusText = '准备下载新版本…';
    });

    try {
      final apkPath = await widget.controller.updater.downloadApk(
        release: rel,
        onProgress: (p, txt) {
          if (mounted) {
            setState(() {
              _progress = p;
              _statusText = txt;
            });
          }
        },
      );
      final ok = await NativeBridge.instance.installApk(apkPath);
      if (!mounted) return;
      if (ok) {
        Navigator.of(context).pop(true);
      } else {
        setState(() {
          _downloading = false;
          _errorText = '请允许安装未知应用';
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _downloading = false;
          _errorText = e.toString().replaceFirst('Exception: ', '');
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = BaoTokens.of(context);
    final rel = _release;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              rel != null ? '发现新版本 v${rel.version}' : '应用更新',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: t.ink1,
              ),
            ),
            Text(
              '当前 v$kAppVersion',
              style: numStyle(TextStyle(fontSize: 12, color: t.ink3)),
            ),
          ],
        ),
        const SizedBox(height: 12),

        if (_checking)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 22),
            child: Row(
              children: [
                SizedBox(
                  width: 15,
                  height: 15,
                  child: CircularProgressIndicator(
                    strokeWidth: 1.8,
                    color: t.navActive,
                  ),
                ),
                const SizedBox(width: 10),
                Text(
                  '正在检查最新版本…',
                  style: TextStyle(fontSize: 13, color: t.ink2),
                ),
              ],
            ),
          )
        else if (rel == null) ...[
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 14),
            child: Text(
              _errorText ?? '已是最新版本',
              style: TextStyle(
                fontSize: 13,
                color: _errorText != null ? t.red : t.ink2,
              ),
            ),
          ),
          FlushTwoActionRow(
            leftLabel: '关闭',
            leftColor: t.ink2,
            onLeftTap: () => Navigator.of(context).pop(),
            rightLabel: '重新检查',
            onRightTap: _runCheck,
            topBorder: true,
            bottomBorder: false,
            verticalPadding: 14,
          ),
        ] else ...[
          // Concise release notes on pure #FFFFFF
          Container(
            width: double.infinity,
            padding: const EdgeInsets.only(bottom: 14),
            child: Text(
              rel.releaseNotes,
              maxLines: 6,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 13, height: 1.6, color: t.ink2),
            ),
          ),

          if (_downloading) ...[
            ThinProgressBar(progress: _progress, color: t.blue, height: 4),
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  _statusText,
                  style: numStyle(TextStyle(fontSize: 12, color: t.ink3)),
                ),
                Text(
                  '${(_progress * 100).round()}%',
                  style: numStyle(
                    TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: t.blue,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
          ] else if (_errorText != null) ...[
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(
                _errorText!,
                style: TextStyle(fontSize: 12, color: t.red),
              ),
            ),
          ] else if (rel.apkSizeBytes != null && rel.apkSizeBytes! > 0) ...[
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(
                formatBytes(rel.apkSizeBytes!),
                style: numStyle(TextStyle(fontSize: 12, color: t.ink3)),
              ),
            ),
          ],

          // Pure-text hairline action row (ZERO capsule buttons, ZERO symbols!)
          FlushTwoActionRow(
            leftLabel: '取消',
            leftColor: t.ink2,
            onLeftTap: _downloading
                ? null
                : () => Navigator.of(context).pop(false),
            rightLabel: _downloading ? '下载中…' : '立即更新',
            onRightTap: _downloading ? null : _startUpdate,
            topBorder: true,
            bottomBorder: false,
            verticalPadding: 14,
            busySide: _downloading ? 1 : null,
          ),
        ],
      ],
    );
  }
}
