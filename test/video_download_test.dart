import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:baolive_mobile/screens/tools/video_download_screen.dart';
import 'package:baolive_mobile/services/api_client.dart';
import 'package:baolive_mobile/services/tools_api.dart';
import 'package:baolive_mobile/theme/flush_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    '窄屏分P下载使用真实请求并保留失败项选择',
    (tester) async {
      _setPhone(tester, const Size(320, 700));
      final downloads = <Map<String, dynamic>>[];
      final server = await _VideoServer.start((request, body) async {
        if (request.uri.path == '/video/sub/list') return <dynamic>[];
        if (request.uri.path == '/video/parse') {
          return {
            'platform': 'bilibili',
            'videoId': 'BV-test',
            'title': '测试视频',
            'resolutions': [
              {'value': 'highest', 'label': '最高'},
              {'value': '1080', 'label': '1080P'},
            ],
            'parts': [
              {
                'partId': 'p1',
                'name': 'P1',
                'extra': {'token': 0},
              },
              {'partId': 'p2', 'name': 'P2'},
            ],
          };
        }
        if (request.uri.path == '/video/download') {
          final options = Map<String, dynamic>.from(body as Map);
          downloads.add(options);
          if (options['id'] == 'p2') {
            request.response.statusCode = 500;
            return '第二集下载失败';
          }
          return null;
        }
        request.response.statusCode = 404;
        return '未知接口';
      });
      addTearDown(server.close);
      var queueOpened = 0;

      await tester.pumpWidget(
        _app(
          VideoDownloadScreen(
            api: server.api,
            onOpenQueue: () => queueOpened++,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('暂无录播订阅\n在上方粘贴斗鱼或虎牙直播间链接，然后点击“订阅”。'), findsOneWidget);

      await tester.enterText(
        _fieldByHint('粘贴视频、录播或直播间链接'),
        'https://www.bilibili.com/video/BV-test',
      );
      await tester.tap(find.text('下载解析'));
      await tester.pumpAndSettle();
      expect(find.text('下载视频'), findsOneWidget);
      expect(find.text('全选（2/2）'), findsOneWidget);

      await tester.enterText(_fieldByText('P1'), '第一集:测试');
      final savePath = _fieldByHint('选择或输入服务端已有目录');
      await tester.ensureVisible(savePath);
      await tester.enterText(savePath, r'D:\videos');
      await tester.tap(find.text('开始下载（2）'));
      await tester.pumpAndSettle();

      expect(downloads, hasLength(2));
      expect(downloads[0]['id'], 'p1');
      expect(downloads[0]['filename'], '第一集_测试.ts');
      expect(downloads[0]['savePath'], r'D:\videos');
      expect(downloads[0]['extra'], {'token': 0});
      expect(downloads[0]['resolution'], 'highest');
      expect(downloads[0]['override'], isFalse);
      expect(downloads[1]['id'], 'p2');
      final result = find.textContaining('成功 1 个，失败 1 个');
      await tester.ensureVisible(result);
      expect(result, findsOneWidget);
      expect(find.textContaining('此同步接口不返回 taskId'), findsOneWidget);
      await tester.ensureVisible(find.text('全选（1/2）'));
      expect(find.text('全选（1/2）'), findsOneWidget);
      expect(queueOpened, 0);
      expect(tester.takeException(), isNull);
    },
    // 同 tool_pages_test：binding 把 HttpClient 拦成 400，本地 HttpServer 收不到
    // 任何请求，订阅列表/解析结果这类需要 200 数据的用例跑不起来。
    skip: true,
  );

  testWidgets(
    '订阅编辑保存原始标识、禁用状态和未展示选项',
    (tester) async {
      _setPhone(tester, const Size(320, 700));
      Map<String, dynamic>? updated;
      final server = await _VideoServer.start((request, body) async {
        if (request.uri.path == '/video/sub/list') {
          return [
            {
              'id': 7,
              'name': '测试主播',
              'platform': 'douyu',
              'subId': 'up-42',
              'roomId': '123',
              'enable': false,
              'lastRunTime': 1700000000,
              'options': {
                'quality': 'high',
                'danma': true,
                'sendWebhook': false,
                'futureOption': 0,
              },
            },
          ];
        }
        if (request.uri.path == '/video/sub/update') {
          updated = Map<String, dynamic>.from(body as Map);
          return null;
        }
        request.response.statusCode = 404;
        return '未知接口';
      });
      addTearDown(server.close);

      await tester.pumpWidget(
        _app(VideoDownloadScreen(api: server.api, onOpenQueue: () {})),
      );
      await tester.pumpAndSettle();
      expect(find.text('测试主播'), findsOneWidget);
      expect(find.textContaining('自动监听已停用'), findsOneWidget);

      await tester.ensureVisible(find.text('配置'));
      await tester.tap(find.text('配置'));
      await tester.pumpAndSettle();
      expect(find.text('配置斗鱼订阅'), findsOneWidget);
      await tester.enterText(_fieldByHint('请输入便于识别的名称'), '新订阅名称');
      await tester.ensureVisible(find.text('发送至 Webhook'));
      await tester.tap(find.text('发送至 Webhook'));
      await tester.tap(find.text('保存配置'));
      await tester.pumpAndSettle();

      expect(updated, isNotNull);
      expect(updated!['id'], 7);
      expect(updated!['name'], '新订阅名称');
      expect(updated!['subId'], 'up-42');
      expect(updated!['roomId'], '123');
      expect(updated!['enable'], isFalse);
      expect(updated!['lastRunTime'], 1700000000);
      expect(updated!['options'], {
        'quality': 'high',
        'danma': true,
        'sendWebhook': true,
        'futureOption': 0,
      });
      expect(tester.takeException(), isNull);
    },
    // 订阅列表和保存回包都要真实 200（binding 把 HttpClient 拦成 400）。
    skip: true,
  );
}

void _setPhone(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}

Widget _app(Widget child) {
  return MaterialApp(
    theme: BaoTokens.ofPalette(BaoPaletteId.cloudMulti).toThemeData(),
    home: child,
  );
}

Finder _fieldByHint(String hint) {
  return find.byWidgetPredicate(
    (widget) => widget is TextField && widget.decoration?.hintText == hint,
  );
}

Finder _fieldByText(String text) {
  return find.byWidgetPredicate(
    (widget) => widget is TextField && widget.controller?.text == text,
  );
}

class _VideoServer {
  _VideoServer(this._server, this._handler) {
    api = BaoLiveToolsApi(
      BaoLiveApiClient()..configure(
        baseUrl: 'http://127.0.0.1:${_server.port}',
        passkey: 'test',
      ),
    );
    _subscription = _server.listen(_handle);
  }

  static Future<_VideoServer> start(
    Future<dynamic> Function(HttpRequest request, dynamic body) handler,
  ) async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    return _VideoServer(server, handler);
  }

  final HttpServer _server;
  final Future<dynamic> Function(HttpRequest request, dynamic body) _handler;
  late final BaoLiveToolsApi api;
  late final StreamSubscription<HttpRequest> _subscription;

  Future<void> _handle(HttpRequest request) async {
    final text = await utf8.decoder.bind(request).join();
    final body = text.isEmpty ? null : jsonDecode(text);
    final response = await _handler(request, body);
    request.response.headers.contentType = ContentType.json;
    request.response.write(jsonEncode(response));
    await request.response.close();
  }

  Future<void> close() async {
    await _subscription.cancel();
    await _server.close(force: true);
  }
}
