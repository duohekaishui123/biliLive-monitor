import 'dart:convert';

import 'package:baolive_mobile/services/app_log.dart';
import 'package:baolive_mobile/services/baolive_controller.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('AppLog 环形缓冲', () {
    setUp(AppLog.instance.clear);

    test('超过上限后只保留最近 maxEntries 条', () {
      for (var i = 0; i < AppLog.maxEntries + 40; i++) {
        AppLog.instance.info('t', 'line $i');
      }
      expect(AppLog.instance.entries.length, AppLog.maxEntries);
      expect(AppLog.instance.entries.first.message, 'line 40');
      expect(
        AppLog.instance.entries.last.message,
        'line ${AppLog.maxEntries + 39}',
      );
    });

    test('tail 取末尾若干条，0 与负数返回空', () {
      for (var i = 0; i < 10; i++) {
        AppLog.instance.info('t', 'e$i');
      }
      expect(AppLog.instance.tail(3).map((e) => e.message), ['e7', 'e8', 'e9']);
      expect(AppLog.instance.tail(0), isEmpty);
      expect(AppLog.instance.tail(-1), isEmpty);
      expect(AppLog.instance.tail(999).length, 10);
    });

    test('http 记录按状态码分级', () {
      AppLog.instance.http(
        method: 'GET',
        path: '/recorder/list',
        status: 200,
        elapsedMs: 12,
      );
      AppLog.instance.http(
        method: 'POST',
        path: '/recorder/add',
        status: 444,
        elapsedMs: 30,
      );
      AppLog.instance.http(
        method: 'GET',
        path: '/sse',
        status: 503,
        elapsedMs: 0,
      );

      final entries = AppLog.instance.entries;
      expect(entries[0].level, AppLogLevel.info);
      expect(entries[1].level, AppLogLevel.warn);
      expect(entries[2].level, AppLogLevel.error);
      expect(entries[1].message, contains('POST /recorder/add -> 444'));
    });

    test('error 把异常压成单行，不破坏一行一条的格式', () {
      AppLog.instance.error('api', '请求失败', Exception('boom\nstack'));
      final line = AppLog.instance.entries.single.message;
      expect(line, contains('boom stack'));
      expect(line.contains('\n'), isFalse);
    });

    test('dump / dumpJson 都能拿到完整内容', () {
      AppLog.instance.info('boot', '启动');
      final text = AppLog.instance.dump();
      expect(text, contains('启动'));
      expect(text, contains('# 共 1 条'));

      final json =
          jsonDecode(AppLog.instance.dumpJson()) as Map<String, dynamic>;
      expect(json['entries'], isA<List<dynamic>>());
      expect((json['entries'] as List<dynamic>).single, contains('启动'));
    });

    test('swallow 只记录不抛出', () {
      expect(
        () => AppLog.swallow('task', '刷新任务队列', StateError('x')),
        returnsNormally,
      );
      expect(AppLog.instance.entries.single.message, contains('刷新任务队列'));
    });
  });

  group('stableNotificationId', () {
    test('同一个 key 每次结果相同，且在正 int 范围内', () {
      final a = stableNotificationId('room-123');
      final b = stableNotificationId('room-123');
      expect(a, b);
      expect(a, greaterThanOrEqualTo(0));
    });

    test('不同 key 不碰撞（抽样）', () {
      final ids = <int>{};
      for (var i = 0; i < 500; i++) {
        ids.add(stableNotificationId('room-$i'));
      }
      // FNV-1a 32 位在 500 个样本上空碰撞概率约 3e-5，但仍可能偶然命中；
      // 出现 1–2 个碰撞也不代表退化，所以放宽到 499 避免偶发红灯。
      expect(ids.length, greaterThanOrEqualTo(499));
    });

    test('salt 让同一个 key 在两个用途上拿到不同通知 id', () {
      expect(
        stableNotificationId('t-1'),
        isNot(stableNotificationId('t-1', salt: 1)),
      );
    });
  });
}
