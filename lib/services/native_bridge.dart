import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'app_log.dart';

/// Zero-dependency native bridge for Android/iOS OS integrations:
/// 1. System Share Intent (`android.intent.action.SEND` live room links)
/// 2. System Picture-in-Picture (`enterPiP` & auto-PiP when returning to desktop)
/// 3. Key event system notifications with tap-to-route deep links
class NativeBridge {
  NativeBridge._();
  static final NativeBridge instance = NativeBridge._();

  static const MethodChannel _ch = MethodChannel('dev.baolive/native');

  void Function(String sharedText)? onSharedText;
  void Function(String route)? onNotificationRoute;
  bool _initialized = false;

  /// True while the app is shown as a system picture-in-picture window.
  final ValueNotifier<bool> pipMode = ValueNotifier<bool>(false);

  Future<void> init() async {
    if (_initialized) return;
    _initialized = true;

    _ch.setMethodCallHandler((call) async {
      if (call.method == 'onSharedText' && call.arguments is String) {
        onSharedText?.call(call.arguments as String);
      } else if (call.method == 'onNotificationRoute' &&
          call.arguments is String) {
        onNotificationRoute?.call(call.arguments as String);
      } else if (call.method == 'onPipChanged' && call.arguments is bool) {
        pipMode.value = call.arguments as bool;
      }
    });

    if (!Platform.isAndroid) return;
    try {
      await _ch.invokeMethod<bool>('requestNotificationPermission');
      final initialShare = await _ch.invokeMethod<String>(
        'consumeInitialSharedText',
      );
      if (initialShare != null && initialShare.trim().isNotEmpty) {
        onSharedText?.call(initialShare.trim());
      }
      final initialRoute = await _ch.invokeMethod<String>(
        'consumeInitialNotifyRoute',
      );
      if (initialRoute != null && initialRoute.trim().isNotEmpty) {
        onNotificationRoute?.call(initialRoute.trim());
      }
    } catch (e) {
      AppLog.swallow(
        'bridge',
        '初始化原生桥（通知权限/初始分享）',
        e,
        level: AppLogLevel.debug,
      );
    }
  }

  Future<bool> enterPiP({Size? videoSize}) async {
    if (!Platform.isAndroid) return false;
    try {
      final res = await _ch.invokeMethod<bool>(
        'enterPiP',
        _ratioArgs(videoSize),
      );
      return res ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<void> setAutoPiP(bool enabled, {Size? videoSize}) async {
    if (!Platform.isAndroid) return;
    try {
      await _ch.invokeMethod<bool>('setAutoPiP', {
        'enabled': enabled,
        ..._ratioArgs(videoSize),
      });
    } catch (e) {
      AppLog.swallow('pip', '设置自动小窗', e, level: AppLogLevel.debug);
    }
  }

  Map<String, int> _ratioArgs(Size? s) {
    if (s == null || s.width <= 0 || s.height <= 0) return const {};
    return {'w': s.width.round(), 'h': s.height.round()};
  }

  Future<void> showAlertNotification({
    required int id,
    required String title,
    required String body,
    required String route,
  }) async {
    if (!Platform.isAndroid) return;
    try {
      await _ch.invokeMethod<bool>('showAlertNotification', {
        'id': id,
        'title': title,
        'body': body,
        'route': route,
      });
    } catch (e) {
      // 通知发不出去是最容易"以为没开播"的坑，必须留痕。
      AppLog.swallow('notify', '发送开播提醒', e);
    }
  }

  Future<String?> getCacheDirPath() async {
    if (!Platform.isAndroid) return null;
    try {
      return await _ch.invokeMethod<String>('getCacheDirPath');
    } catch (_) {
      return null;
    }
  }

  Future<bool> installApk(String filePath) async {
    if (!Platform.isAndroid) return false;
    try {
      final res = await _ch.invokeMethod<bool>('installApk', {
        'path': filePath,
      });
      return res ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Starts a low-importance foreground service so the Dart isolate keeps
  /// running (and the 12 s live poll keeps firing) after the app is
  /// backgrounded. Returns false when the platform refused to start it.
  Future<bool> startMonitorService({
    required String title,
    required String body,
  }) async {
    if (!Platform.isAndroid) return false;
    try {
      final res = await _ch.invokeMethod<bool>('startMonitorService', {
        'title': title,
        'body': body,
      });
      return res ?? false;
    } catch (e) {
      AppLog.swallow('service', '启动前台服务', e);
      return false;
    }
  }

  Future<void> stopMonitorService() async {
    if (!Platform.isAndroid) return;
    try {
      await _ch.invokeMethod<bool>('stopMonitorService');
    } catch (e) {
      AppLog.swallow('service', '停止前台服务', e);
    }
  }
}
