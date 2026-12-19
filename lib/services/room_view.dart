import '../models/baolive_models.dart';

/// 房间列表的筛选 / 排序 / 统计。
///
/// 抽成纯函数并由 `BaoLiveController` 缓存结果，原因：之前这些计算写在
/// `build()` 里，900 个房间 × 5 个 tab（`IndexedStack` 全部构建）× 每 10~25 秒
/// 一次轮询 = 每次刷新都要复制、建索引、排序 5 遍，是切页与轮询掉帧的主因。
///
/// 筛选口径与电脑端 Recorder 工具条一致：备注 / 房间号 / 主播名 / 标题模糊匹配，
/// 平台、录制状态、监听状态各自独立生效。
class RoomViewQuery {
  const RoomViewQuery({
    this.search = '',
    this.platform = '',
    this.status = '',
    this.monitor = '',
    this.sortField = '',
    this.sortDesc = true,
  });

  final String search;
  final String platform;
  final String status; // '' | recording | idle | check-error | title-blocked
  final String monitor; // '' | '1' 自动 | '2' 手动
  final String
  sortField; // '' | weight | living | state | monitorStatus | recordTime
  final bool sortDesc;

  /// 命中同一份缓存的条件指纹。
  String get signature =>
      '$search|$platform|$status|$monitor|$sortField|$sortDesc';

  RoomViewQuery copyWith({
    String? search,
    String? platform,
    String? status,
    String? monitor,
    String? sortField,
    bool? sortDesc,
  }) {
    return RoomViewQuery(
      search: search ?? this.search,
      platform: platform ?? this.platform,
      status: status ?? this.status,
      monitor: monitor ?? this.monitor,
      sortField: sortField ?? this.sortField,
      sortDesc: sortDesc ?? this.sortDesc,
    );
  }
}

/// 默认顺序：服务端按展示权重降序返回；权重相同保留服务端原序。
List<RecorderItem> sortRoomsByWeight(List<RecorderItem> source) {
  final order = {for (var i = 0; i < source.length; i++) source[i].id: i};
  final list = List<RecorderItem>.of(source);
  list.sort((a, b) {
    final byWeight = b.weight.compareTo(a.weight);
    if (byWeight != 0) return byWeight;
    return (order[a.id] ?? 0).compareTo(order[b.id] ?? 0);
  });
  return list;
}

int _compare(RecorderItem a, RecorderItem b, RoomViewQuery q) {
  int byWeight() => b.weight.compareTo(a.weight);

  int result;
  switch (q.sortField) {
    case 'weight':
      result = a.weight.compareTo(b.weight);
    case 'living':
      result = (a.living ? 1 : 0).compareTo(b.living ? 1 : 0);
    case 'state':
      result = (a.isRecording ? 1 : 0).compareTo(b.isRecording ? 1 : 0);
    case 'monitorStatus':
      // 自动监控排在手动之前（降序时）。
      result = (!a.disableAutoCheck ? 1 : 0).compareTo(
        !b.disableAutoCheck ? 1 : 0,
      );
    case 'recordTime':
      result = (a.lastRecordTimeMs ?? 0).compareTo(b.lastRecordTimeMs ?? 0);
    default:
      return byWeight();
  }
  if (result == 0) return byWeight();
  return q.sortDesc ? -result : result;
}

bool matchesRoom(RecorderItem r, RoomViewQuery q) {
  if (q.search.isNotEmpty) {
    final query = q.search.toLowerCase();
    final hit =
        r.ownerName.toLowerCase().contains(query) ||
        r.remarks.toLowerCase().contains(query) ||
        r.channelId.toLowerCase().contains(query) ||
        r.roomTitle.toLowerCase().contains(query);
    if (!hit) return false;
  }
  if (q.platform.isNotEmpty && r.providerId != q.platform) return false;
  switch (q.status) {
    case 'recording':
      if (!r.isRecording) return false;
    case 'idle':
      // 对齐桌面端 getRecorders：空闲 = state 为 idle 且当前未开播。
      if (r.state != 'idle' || r.living) return false;
    case 'check-error':
    case 'title-blocked':
      if (r.state != q.status) return false;
  }
  if (q.monitor == '1' && r.disableAutoCheck) return false;
  if (q.monitor == '2' && !r.disableAutoCheck) return false;
  return true;
}

/// 过滤 + 排序一次完成；结果稳定，不会因为刷新而让同权重房间乱跳。
List<RecorderItem> filterAndSortRooms(
  List<RecorderItem> source,
  RoomViewQuery q,
) {
  final kept = <RecorderItem>[];
  for (final r in source) {
    if (matchesRoom(r, q)) kept.add(r);
  }
  if (kept.isEmpty) return const [];
  final order = {for (var i = 0; i < kept.length; i++) kept[i].id: i};
  kept.sort((a, b) {
    final result = _compare(a, b, q);
    if (result != 0) return result;
    return (order[a.id] ?? 0).compareTo(order[b.id] ?? 0);
  });
  return kept;
}

int countRecording(List<RecorderItem> rooms) {
  var count = 0;
  for (final r in rooms) {
    if (r.isRecording) count++;
  }
  return count;
}
