import 'dart:convert';

import '../models/baolive_models.dart';

/// 房间列表的本地快照：冷启动时先渲染上一份数据，再等网络刷新替换。
///
/// 之前每次启动都是空白等 `/recorder/list`（883 个房间实测 597KB），弱网或
/// 电脑端刚唤醒时要空等几秒。这里只存 UI 需要的最小集合，体积约 60~80KB。
class RecorderSnapshot {
  const RecorderSnapshot({required this.at, required this.rooms});

  final DateTime at;
  final List<RecorderItem> rooms;

  /// 超过这个时长的快照不再展示（数据太旧反而误导）。
  static const Duration maxAge = Duration(hours: 12);

  bool get isUsable =>
      rooms.isNotEmpty && DateTime.now().difference(at) < maxAge;

  static String encode(List<RecorderItem> rooms, DateTime at) {
    return jsonEncode({
      'v': 1,
      'at': at.millisecondsSinceEpoch,
      'rooms': [for (final r in rooms) _encodeRoom(r)],
    });
  }

  static Map<String, dynamic> _encodeRoom(RecorderItem r) {
    return {
      'id': r.id,
      'providerId': r.providerId,
      'channelId': r.channelId,
      'channelURL': r.channelUrl,
      'remarks': r.remarks,
      'state': r.state,
      'disableAutoCheck': r.disableAutoCheck,
      'tempStopIntervalCheck': r.tempStopIntervalCheck,
      'onlyAudio': r.onlyAudio,
      'sendToWebhook': r.sendToWebhook,
      'liveStartNotification': r.liveStartNotification,
      'usedStream': r.usedStream,
      'liveInfo': {
        'living': r.living,
        'title': r.roomTitle,
        'owner': r.ownerName,
        'avatar': r.avatarUrl ?? '',
        'cover': r.coverUrl ?? '',
      },
      if (r.recordStartTimeMs != null)
        'recordHandle': {
          'startTime': r.recordStartTimeMs,
          if (r.progressTimeText != null || r.recordedSizeBytes != null)
            'progress': {
              if (r.progressTimeText != null) 'time': r.progressTimeText,
              if (r.recordedSizeBytes != null) 'fileSize': r.recordedSizeBytes,
            },
        },
    };
  }

  static RecorderSnapshot? decode(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    try {
      final map = jsonDecode(raw);
      if (map is! Map) return null;
      final atRaw = map['at'];
      if (atRaw is! num) return null;
      final list = map['rooms'];
      if (list is! List) return null;
      final rooms = <RecorderItem>[];
      for (final item in list) {
        if (item is Map) {
          rooms.add(RecorderItem.fromJson(Map<String, dynamic>.from(item)));
        }
      }
      return RecorderSnapshot(
        at: DateTime.fromMillisecondsSinceEpoch(atRaw.toInt()),
        rooms: rooms,
      );
    } catch (_) {
      return null;
    }
  }
}
