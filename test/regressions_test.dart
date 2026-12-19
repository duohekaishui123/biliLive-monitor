import 'dart:convert';
import 'dart:io';

import 'package:baolive_mobile/models/baolive_models.dart';
import 'package:baolive_mobile/services/api_client.dart';
import 'package:baolive_mobile/services/tools_api.dart';
import 'package:baolive_mobile/services/update_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('RecorderItem.copyWith', () {
    test('keeps recordedSizeBytes / usedStream when not passed', () {
      final room = RecorderItem.fromJson({
        'id': '1',
        'channelId': '123',
        'providerId': 'Bilibili',
        'remarks': '主播',
        'usedStream': '原画',
        'recordHandle': {'size': 1024 * 1024 * 300},
      });

      final merged = room.copyWith(ownerName: '新名字', avatarUrl: 'https://a');

      expect(merged.ownerName, '新名字');
      expect(merged.recordedSizeBytes, 1024 * 1024 * 300);
      expect(merged.usedStream, '原画');
      expect(merged.metaSummary, contains('原画'));
      expect(merged.metaSummary, contains('MB'));
    });

    test('liveStartNotification stays null when the list omits it', () {
      final room = RecorderItem.fromJson({'id': '1', 'channelId': '1'});
      expect(room.liveStartNotification, isNull);
      expect(room.copyWith(ownerName: 'x').liveStartNotification, isNull);
    });
  });

  group('QueueTaskItem status', () {
    QueueTaskItem task(String status) => QueueTaskItem(
      taskId: 't',
      name: 'n',
      type: 'bili',
      status: status,
      progress: 0,
      durationMs: 0,
      actions: const [],
    );

    test('canceled is finished, not an error', () {
      final canceled = task('canceled');
      expect(canceled.isCanceled, isTrue);
      expect(canceled.isError, isFalse);
      expect(canceled.isActive, isFalse);
      expect(canceled.isFinished, isTrue);
      expect(canceled.conciseSubtitle, '已取消');
      // Grouping/filtering must not treat it as a failure.
      expect(
        QueueTaskItem.groupByPid([canceled]).any((t) => t.isError),
        isFalse,
      );
    });

    test('error is still a failure', () {
      expect(task('error').isError, isTrue);
      expect(task('error').isFinished, isFalse);
    });
  });

  group('PlatformUser', () {
    test('douyu without expires reports unknown validity', () {
      final user = PlatformUser.fromDouyuJson({
        'uid': 42,
        'name': 'douyu',
        'updatedAt': 1700000000,
      });
      expect(user.expiresAtMs, isNull);
      expect(user.remainingDays(DateTime.now()), isNull);
      expect(user.isExpiringSoon(DateTime.now()), isFalse);
    });

    test('douyu numeric expires (seconds) is honoured', () {
      final user = PlatformUser.fromDouyuJson({
        'uid': 42,
        'name': 'douyu',
        'expires': 1800000000,
      });
      expect(user.expiresAtMs, 1800000000000);
      expect(user.remainingDays(DateTime.now()), greaterThan(0));
    });
  });

  group('DiskSpaceInfo', () {
    test('GB payload stays untouched', () {
      final d = DiskSpaceInfo.fromJson({
        'total': 195.8,
        'free': 157.4,
        'used': 38.4,
        'usedPercentage': 19.61,
      });
      expect(d.totalGb, closeTo(195.8, 0.01));
      expect(d.freeGb, closeTo(157.4, 0.01));
    });

    test('byte payload is converted to GB', () {
      final d = DiskSpaceInfo.fromJson({
        'total': 1024 * 1024 * 1024 * 100,
        'free': 1024 * 1024 * 1024 * 50,
        'used': 1024 * 1024 * 1024 * 50,
      });
      expect(d.totalGb, closeTo(100, 0.01));
      expect(d.freeGb, closeTo(50, 0.01));
    });
  });

  group('UpdateService.compareVersions', () {
    test('orders versions numerically', () {
      expect(UpdateService.compareVersions('1.0.7', '1.0.6'), greaterThan(0));
      expect(UpdateService.compareVersions('1.0.6', '1.0.6'), 0);
      expect(UpdateService.compareVersions('1.0.5', '1.0.6'), lessThan(0));
      expect(UpdateService.compareVersions('1.10.0', '1.9.9'), greaterThan(0));
    });
  });

  group('version constants', () {
    test('kAppVersion / kAppBuildNumber match pubspec.yaml', () {
      final pubspec = File('pubspec.yaml').readAsStringSync();
      final match = RegExp(
        r'^version:\s*([0-9.]+)\+([0-9]+)',
        multiLine: true,
      ).firstMatch(pubspec);
      expect(match, isNotNull, reason: 'pubspec.yaml 缺少 version: x.y.z+build');

      expect(
        match!.group(1),
        kAppVersion,
        reason: 'pubspec 版本与 kAppVersion 不一致，会导致更新提示错乱',
      );
      expect(
        match.group(2),
        kAppBuildNumber,
        reason: 'pubspec build 号与 kAppBuildNumber 不一致',
      );
    });
  });

  test(
    'streamer detail and calendar unwrap native payload envelopes',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final requests = <Uri>[];
      server.listen((request) async {
        requests.add(request.uri);
        final payload = request.uri.path == '/recorder/detail'
            ? {
                'payload': {
                  'streamer': {'name': '测试主播'},
                  'pagination': {'page': 2, 'pageSize': 5, 'total': 8},
                  'data': <dynamic>[],
                },
              }
            : {
                'payload': [1700000000, 1700000001000],
              };
        request.response.headers.contentType = ContentType.json;
        request.response.write(jsonEncode(payload));
        await request.response.close();
      });
      final api = BaoLiveToolsApi(
        BaoLiveApiClient()..configure(
          baseUrl: 'http://127.0.0.1:${server.port}',
          passkey: 'test',
        ),
      );
      try {
        final detail = await api.getStreamerDetail(
          'recorder-1',
          page: 2,
          pageSize: 5,
        );
        expect((detail['streamer'] as Map)['name'], '测试主播');
        expect((detail['pagination'] as Map)['page'], 2);
        final calendar = await api.getRecordCalendar(
          recorderId: 'recorder-1',
          startTimeMs: 1700000000000,
          endTimeMs: 1700086400000,
        );
        expect(calendar, [1700000000, 1700000001000]);
        expect(requests[0].queryParameters['recorderId'], 'recorder-1');
        expect(requests[0].queryParameters['page'], '2');
        expect(requests[1].queryParameters['startTime'], '1700000000000');
      } finally {
        await server.close(force: true);
      }
    },
  );
}
