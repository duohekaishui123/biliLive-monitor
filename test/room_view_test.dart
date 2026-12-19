import 'package:baolive_mobile/models/baolive_models.dart';
import 'package:baolive_mobile/services/baolive_controller.dart';
import 'package:baolive_mobile/services/room_view.dart';
import 'package:flutter_test/flutter_test.dart';

RecorderItem _room(
  String id, {
  String state = 'idle',
  bool living = false,
  bool auto = true,
  int weight = 10,
  String owner = 'o',
  String remarks = '',
  String title = '',
  String provider = 'DouYin',
}) {
  return RecorderItem(
    id: id,
    providerId: provider,
    channelId: id,
    ownerName: owner,
    remarks: remarks,
    roomTitle: title,
    channelUrl: '',
    living: living,
    state: state,
    disableAutoCheck: !auto,
    tempStopIntervalCheck: false,
    onlyAudio: false,
    sendToWebhook: true,
    liveStartNotification: true,
    rawConfig: {'weight': weight},
  );
}

void main() {
  group('sortRoomsByWeight', () {
    test('权重降序，同权重保持原序（稳定）', () {
      final rooms = [
        _room('a', weight: 5),
        _room('b', weight: 20),
        _room('c', weight: 5),
        _room('d', weight: 20),
      ];
      final sorted = sortRoomsByWeight(rooms);
      expect(sorted.map((r) => r.id).toList(), ['b', 'd', 'a', 'c']);
    });

    test('不修改入参', () {
      final rooms = [_room('a', weight: 1), _room('b', weight: 2)];
      sortRoomsByWeight(rooms);
      expect(rooms.map((r) => r.id).toList(), ['a', 'b']);
    });
  });

  group('filterAndSortRooms', () {
    final rooms = [
      _room('1', owner: '主播甲', living: true, title: '打游戏'),
      _room('2', state: 'recording', provider: 'Bilibili'),
      _room('3', auto: false, remarks: '备用号'),
    ];

    test('无筛选时全部保留', () {
      expect(filterAndSortRooms(rooms, const RoomViewQuery()).length, 3);
    });

    test('搜索命中主播名 / 备注 / 标题', () {
      expect(
        filterAndSortRooms(rooms, const RoomViewQuery(search: '主播甲')).length,
        1,
      );
      expect(
        filterAndSortRooms(rooms, const RoomViewQuery(search: '打游戏')).length,
        1,
      );
      expect(
        filterAndSortRooms(rooms, const RoomViewQuery(search: '备用')).length,
        1,
      );
    });

    test('平台筛选', () {
      final bili = filterAndSortRooms(
        rooms,
        const RoomViewQuery(platform: 'Bilibili'),
      );
      expect(bili.map((r) => r.id).toList(), ['2']);
    });

    test('录制状态 / 监听状态筛选', () {
      expect(
        filterAndSortRooms(
          rooms,
          const RoomViewQuery(status: 'recording'),
        ).map((r) => r.id).toList(),
        ['2'],
      );
      // idle 口径与电脑端一致：state=idle 且当前未开播。
      expect(
        filterAndSortRooms(
          rooms,
          const RoomViewQuery(status: 'idle'),
        ).map((r) => r.id).toList(),
        ['3'],
      );
      expect(
        filterAndSortRooms(
          rooms,
          const RoomViewQuery(monitor: '2'),
        ).map((r) => r.id).toList(),
        ['3'],
      );
    });

    test('sortField=weight 按升/降序且同值回落到权重', () {
      final list = [_room('x', weight: 3), _room('y', weight: 9)];
      expect(
        filterAndSortRooms(
          list,
          const RoomViewQuery(sortField: 'weight', sortDesc: false),
        ).map((r) => r.id).toList(),
        ['x', 'y'],
      );
      expect(
        filterAndSortRooms(
          list,
          const RoomViewQuery(sortField: 'weight', sortDesc: true),
        ).map((r) => r.id).toList(),
        ['y', 'x'],
      );
    });
  });

  test('countRecording 只数 state=recording', () {
    expect(
      countRecording([
        _room('1', state: 'recording'),
        _room('2'),
        _room('3', state: 'recording'),
      ]),
      2,
    );
  });

  group('controller 视图缓存', () {
    test('recordingCount / sortedRooms 跟随数据更新', () {
      final c = BaoLiveController();
      c.debugSeed(
        recorders: [
          _room('1'),
          _room('2', state: 'recording'),
        ],
      );
      expect(c.recordingCount, 1);
      expect(c.sortedRooms.length, 2);

      // 上一轮修过的 bug：视图缓存只认首次计算，换数据后统计仍是旧值。
      c.debugSeed(recorders: [_room('1', state: 'recording')]);
      expect(c.recordingCount, 1);
      expect(c.sortedRooms.length, 1);
      expect(c.filteredRooms.length, 1);
    });

    test('筛选条件变化后 filteredRooms 立即反映', () {
      final c = BaoLiveController();
      c.debugSeed(
        recorders: [
          _room('1', owner: '甲', living: true),
          _room('2', owner: '乙'),
        ],
      );
      expect(c.filteredRooms.length, 2);
      c.setRoomSearch('甲');
      expect(c.filteredRooms.length, 1);
      c.setRoomSearch('');
      expect(c.filteredRooms.length, 2);
    });
  });
}
