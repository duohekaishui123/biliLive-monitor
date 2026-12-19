import 'package:flutter/material.dart';

import '../theme/flush_theme.dart';

/// 时/分/秒三段式时间。
///
/// 对应电脑端设置页 `el-time-picker` 的取值：电脑端存的是
/// `["01:20:00","07:20:59"]`，三段都以 `HH:mm:ss` 形式落盘。
@immutable
class ClockTime {
  const ClockTime(this.hour, this.minute, this.second);

  final int hour;
  final int minute;
  final int second;

  static final RegExp _pattern = RegExp(
    r'^(\d{1,2}):(\d{1,2})(?::(\d{1,2}))?$',
  );

  static ClockTime? tryParse(String raw) {
    final m = _pattern.firstMatch(raw.trim());
    if (m == null) return null;
    final h = int.tryParse(m.group(1)!);
    final mi = int.tryParse(m.group(2)!);
    final s = int.tryParse(m.group(3) ?? '0');
    if (h == null || mi == null || s == null) return null;
    if (h > 23 || mi > 59 || s > 59) return null;
    return ClockTime(h, mi, s);
  }

  static ClockTime of(DateTime now) =>
      ClockTime(now.hour, now.minute, now.second);

  String format() => '${_two(hour)}:${_two(minute)}:${_two(second)}';

  ClockTime copyWith({int? hour, int? minute, int? second}) => ClockTime(
    hour ?? this.hour,
    minute ?? this.minute,
    second ?? this.second,
  );

  static String _two(int v) => v.toString().padLeft(2, '0');

  @override
  bool operator ==(Object other) =>
      other is ClockTime &&
      other.hour == hour &&
      other.minute == minute &&
      other.second == second;

  @override
  int get hashCode => Object.hash(hour, minute, second);
}

/// 弹出电脑端同款三列（时 / 分 / 秒）滚轮选择器。
///
/// 电脑端用的是 Element Plus 的 `el-time-picker`：三列滚动、选中项绿色、
/// 底部「此刻 / 确认」。这里按同样的交互和视觉复刻，只是换成手机上的
/// 底部面板（元素顺序、列数、按钮文案都一致）。
Future<ClockTime?> showClockTimePicker(
  BuildContext context, {
  ClockTime? initial,
  String? title,
}) {
  return showModalBottomSheet<ClockTime>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (ctx) => _ClockTimeSheet(initial: initial, title: title),
  );
}

class _ClockTimeSheet extends StatefulWidget {
  const _ClockTimeSheet({this.initial, this.title});

  final ClockTime? initial;
  final String? title;

  @override
  State<_ClockTimeSheet> createState() => _ClockTimeSheetState();
}

class _ClockTimeSheetState extends State<_ClockTimeSheet> {
  late ClockTime _value = widget.initial ?? const ClockTime(0, 0, 0);

  @override
  Widget build(BuildContext context) {
    final t = BaoTokens.of(context);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 0, 18, 14),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    widget.title ?? '选择时间',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: t.ink1,
                    ),
                  ),
                ),
                Text(
                  _value.format(),
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: t.emerald,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            // 三列：时 / 分 / 秒，与电脑端 el-time-picker 的列结构一致。
            Container(
              decoration: BoxDecoration(
                color: t.canvas,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: t.line),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: _WheelColumn(
                      count: 24,
                      initial: _value.hour,
                      onChanged: (v) => setState(() {
                        _value = _value.copyWith(hour: v);
                      }),
                    ),
                  ),
                  Expanded(
                    child: _WheelColumn(
                      count: 60,
                      initial: _value.minute,
                      onChanged: (v) => setState(() {
                        _value = _value.copyWith(minute: v);
                      }),
                    ),
                  ),
                  Expanded(
                    child: _WheelColumn(
                      count: 60,
                      initial: _value.second,
                      onChanged: (v) => setState(() {
                        _value = _value.copyWith(second: v);
                      }),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () {
                      setState(() {
                        _value = ClockTime.of(DateTime.now());
                      });
                    },
                    style: OutlinedButton.styleFrom(
                      side: BorderSide(color: t.line),
                      foregroundColor: t.ink2,
                      padding: const EdgeInsets.symmetric(vertical: 11),
                    ),
                    child: const Text('此刻'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton(
                    onPressed: () => Navigator.of(context).pop(_value),
                    style: FilledButton.styleFrom(
                      backgroundColor: t.emerald,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 11),
                    ),
                    child: const Text('确定'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// 单列滚轮：固定高度、选中项高亮，松手即选定（和 el-time-picker 一样
/// 滚动过程中不通值，避免面板重建打断惯性）。
class _WheelColumn extends StatefulWidget {
  const _WheelColumn({
    required this.count,
    required this.initial,
    required this.onChanged,
  });

  final int count;
  final int initial;
  final ValueChanged<int> onChanged;

  @override
  State<_WheelColumn> createState() => _WheelColumnState();
}

class _WheelColumnState extends State<_WheelColumn> {
  late final FixedExtentScrollController _controller =
      FixedExtentScrollController(initialItem: widget.initial);
  late int _selected = widget.initial;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = BaoTokens.of(context);
    return SizedBox(
      height: 196,
      child: Stack(
        alignment: Alignment.center,
        children: [
          // 中间选中条的底色，模拟电脑端的选中行。
          Positioned(
            left: 8,
            right: 8,
            child: Container(
              height: 36,
              decoration: BoxDecoration(
                color: t.emerald.withValues(alpha: .10),
                borderRadius: BorderRadius.circular(8),
              ),
            ),
          ),
          ListWheelScrollView.useDelegate(
            controller: _controller,
            itemExtent: 36,
            perspective: 0.002,
            diameterRatio: 2.2,
            physics: const FixedExtentScrollPhysics(),
            onSelectedItemChanged: (index) {
              setState(() => _selected = index);
              widget.onChanged(index);
            },
            childDelegate: ListWheelChildBuilderDelegate(
              childCount: widget.count,
              builder: (ctx, index) {
                final on = index == _selected;
                return Center(
                  child: Text(
                    ClockTime._two(index),
                    style: TextStyle(
                      fontSize: on ? 16 : 14,
                      fontWeight: on ? FontWeight.w700 : FontWeight.w400,
                      color: on ? t.emerald : t.ink2,
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
