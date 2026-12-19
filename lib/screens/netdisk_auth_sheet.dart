import 'dart:async';

import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/api_client.dart';
import '../theme/flush_theme.dart';
import '../widgets/flush_primitives.dart';

/// 网盘授权弹层——把电脑端「文件同步」里的登录流程搬到手机上。
///
/// 之前 App 只有 `isLogin` / `sync` / `uploadTest` 三条接口，所以手机上永远
/// 只能看到「未登录」，必须回电脑端授权一次。现在接服务端的
/// `sync/quarkAuthStart|quarkAuthPoll`（扫码，服务端自己落 auth）、
/// `sync/baiduPCSLogin`（粘贴 cookie）、`sync/pan123Login`（开放平台密钥）、
/// `sync/aliyunpanLogin`（拉起官方授权页）。
Future<bool> openNetdiskAuthSheet({
  required BuildContext context,
  required BaoLiveApiClient client,
  required String syncType,
}) async {
  final changed = await showFlushBottomSheet<bool>(
    context: context,
    builder: (_) => _NetdiskAuthBody(client: client, syncType: syncType),
  );
  return changed ?? false;
}

class _NetdiskAuthBody extends StatefulWidget {
  const _NetdiskAuthBody({required this.client, required this.syncType});

  final BaoLiveApiClient client;
  final String syncType;

  @override
  State<_NetdiskAuthBody> createState() => _NetdiskAuthBodyState();
}

class _NetdiskAuthBodyState extends State<_NetdiskAuthBody> {
  final _cookie = TextEditingController();
  final _clientId = TextEditingController();
  final _clientSecret = TextEditingController();

  Timer? _pollTimer;
  bool _busy = false;
  bool _done = false;
  String? _error;
  String? _hint;
  String? _qrData;
  String? _pageCode;
  String? _deviceId;

  @override
  void dispose() {
    _pollTimer?.cancel();
    _cookie.dispose();
    _clientId.dispose();
    _clientSecret.dispose();
    super.dispose();
  }

  String get _title {
    switch (widget.syncType) {
      case 'quark':
        return '夸克网盘授权';
      case 'baiduPCS':
        return '百度网盘授权';
      case 'pan123':
        return '123 网盘授权';
      case 'aliyunpan':
        return '阿里云盘授权';
      default:
        return '网盘授权';
    }
  }

  Future<void> _startQuark() async {
    setState(() {
      _busy = true;
      _error = null;
      _hint = '正在获取授权二维码…';
    });
    try {
      final data = await widget.client.quarkAuthStart();
      final url = (data?['url'] ?? '').toString();
      final pageCode = (data?['pageCode'] ?? '').toString();
      final deviceId = (data?['clientDeviceId'] ?? '').toString();
      if (url.isEmpty || pageCode.isEmpty || deviceId.isEmpty) {
        throw const ApiEndpointException('服务端没有返回夸克授权链接');
      }
      if (!mounted) return;
      setState(() {
        _qrData = url;
        _pageCode = pageCode;
        _deviceId = deviceId;
        _hint = '用夸克 App 扫码，授权后会自动写入电脑端配置';
      });
      _pollTimer?.cancel();
      _pollTimer = Timer.periodic(
        const Duration(seconds: 2),
        (_) => _pollQuark(),
      );
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pollQuark() async {
    final pageCode = _pageCode;
    final deviceId = _deviceId;
    if (pageCode == null || deviceId == null || _done) return;
    try {
      final res = await widget.client.quarkAuthPoll(
        pageCode: pageCode,
        clientDeviceId: deviceId,
      );
      final auth = res?['auth'];
      if (auth is Map && auth.isNotEmpty) {
        _pollTimer?.cancel();
        if (mounted) {
          setState(() {
            _done = true;
            _hint = '授权成功，服务端已保存夸克令牌';
          });
        }
      }
    } catch (e) {
      // 轮询期间的网络抖动不打断流程，下一轮会重试。
      if (mounted) setState(() => _hint = '等待授权…（$e）');
    }
  }

  Future<void> _loginBaidu() async {
    final cookie = _cookie.text.trim();
    if (cookie.isEmpty) {
      setState(() => _error = '请先粘贴百度网盘 cookie');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final msg = await widget.client.baiduPCSLogin(cookie: cookie);
      if (!mounted) return;
      setState(() {
        _done = true;
        _hint = (msg == null || msg.isEmpty) ? '百度网盘登录成功' : msg;
      });
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _login123() async {
    if (_clientId.text.trim().isEmpty || _clientSecret.text.trim().isEmpty) {
      setState(() => _error = '请填写 clientId 和 clientSecret');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final msg = await widget.client.pan123Login(
        clientId: _clientId.text.trim(),
        clientSecret: _clientSecret.text.trim(),
      );
      if (!mounted) return;
      setState(() {
        _done = true;
        _hint = (msg == null || msg.isEmpty) ? '123 网盘登录成功' : msg;
      });
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openAliyun() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final url = await widget.client.aliyunpanLogin(type: 'getUrl');
      if (!mounted) return;
      if (url == null || url.trim().isEmpty) {
        setState(() => _error = '服务端没有返回授权地址');
        return;
      }
      await launchUrl(
        Uri.parse(url.trim()),
        mode: LaunchMode.externalApplication,
      );
      setState(() => _hint = '已在浏览器打开授权页，完成后回到这里点「检查登录状态」');
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = BaoTokens.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          _title,
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w700,
            color: t.ink1,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          '授权结果直接写进电脑端配置，成功后回到上一页点「检查登录状态」。',
          style: TextStyle(fontSize: 12, color: t.ink3),
        ),
        const SizedBox(height: 14),
        if (widget.syncType == 'quark') ...[
          if (_qrData != null)
            Center(
              child: Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: QrImageView(data: _qrData!, size: 190),
              ),
            ),
          const SizedBox(height: 10),
          FilledButton(
            onPressed: _busy || _done ? null : _startQuark,
            child: Text(_qrData == null ? '获取授权二维码' : '重新获取二维码'),
          ),
        ] else if (widget.syncType == 'baiduPCS') ...[
          TextField(
            controller: _cookie,
            minLines: 2,
            maxLines: 4,
            decoration: const InputDecoration(
              labelText: '百度网盘 cookie',
              hintText: '从电脑端百度网盘客户端里复制的完整 cookie',
              border: OutlineInputBorder(),
              isDense: true,
            ),
          ),
          const SizedBox(height: 10),
          FilledButton(
            onPressed: _busy ? null : _loginBaidu,
            child: const Text('登录'),
          ),
        ] else if (widget.syncType == 'pan123') ...[
          TextField(
            controller: _clientId,
            decoration: const InputDecoration(
              labelText: 'Client ID',
              border: OutlineInputBorder(),
              isDense: true,
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _clientSecret,
            decoration: const InputDecoration(
              labelText: 'Client Secret',
              border: OutlineInputBorder(),
              isDense: true,
            ),
          ),
          const SizedBox(height: 10),
          FilledButton(
            onPressed: _busy ? null : _login123,
            child: const Text('登录'),
          ),
        ] else if (widget.syncType == 'aliyunpan') ...[
          FilledButton(
            onPressed: _busy ? null : _openAliyun,
            child: const Text('打开官方授权页'),
          ),
        ] else
          Text(
            '该同步方式不需要单独授权，直接在电脑端填写配置即可。',
            style: TextStyle(fontSize: 12, color: t.ink3),
          ),
        if (_hint != null) ...[
          const SizedBox(height: 12),
          Text(
            _hint!,
            style: TextStyle(
              fontSize: 12,
              color: _done ? t.blue : t.ink3,
              height: 1.4,
            ),
          ),
        ],
        if (_error != null) ...[
          const SizedBox(height: 12),
          Text(
            _error!,
            style: const TextStyle(fontSize: 12, color: BaoSemantic.danger),
          ),
        ],
        const SizedBox(height: 14),
        OutlinedButton(
          onPressed: () => Navigator.of(context).pop(_done),
          child: Text(_done ? '完成' : '关闭'),
        ),
      ],
    );
  }
}
