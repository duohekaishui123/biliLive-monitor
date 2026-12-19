import 'package:flutter/material.dart';

import '../models/baolive_models.dart';
import '../theme/flush_theme.dart';
import 'flush_primitives.dart';

/// Flush real-time SSE danmaku feed for `RoomDetailScreen`.
class RoomDanmuList extends StatelessWidget {
  const RoomDanmuList({super.key, required this.items, required this.isIdle});

  final List<DanmuMessage> items;
  final bool isIdle;

  @override
  Widget build(BuildContext context) {
    final t = BaoTokens.of(context);
    if (items.isEmpty) {
      return Center(
        child: Text(
          isIdle ? '暂无弹幕' : '等待实时弹幕流入…',
          style: TextStyle(fontSize: 13, color: t.ink3),
        ),
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
      itemCount: items.length,
      separatorBuilder: (_, _) => const SizedBox(height: 11),
      itemBuilder: (context, index) {
        final d = items[index];
        return RichText(
          text: TextSpan(
            style: TextStyle(
              fontSize: 13,
              height: 1.48,
              color: d.isHighlight ? t.orange : t.ink1,
              fontWeight: d.isHighlight ? FontWeight.w600 : FontWeight.w400,
            ),
            children: [
              TextSpan(
                text: '${d.user}：',
                style: TextStyle(
                  color: d.isHighlight ? t.orange : t.blue,
                  fontWeight: FontWeight.w500,
                ),
              ),
              TextSpan(text: d.text),
            ],
          ),
        );
      },
    );
  }
}

/// Flush recorded VOD history list with one-line failure diagnosis.
class RoomHistoryList extends StatelessWidget {
  const RoomHistoryList({
    super.key,
    required this.history,
    required this.uploadFailReason,
    required this.onPlayVod,
  });

  final List<RecordHistoryEntry> history;
  final String? uploadFailReason;
  final ValueChanged<RecordHistoryEntry> onPlayVod;

  @override
  Widget build(BuildContext context) {
    final t = BaoTokens.of(context);
    if (history.isEmpty) {
      return Center(
        child: Text('暂无往期录播记录', style: TextStyle(fontSize: 13, color: t.ink3)),
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
      itemCount: history.length,
      itemBuilder: (context, index) {
        final h = history[index];
        final showDiag =
            index == 0 &&
            uploadFailReason != null &&
            uploadFailReason!.isNotEmpty;

        return InkWell(
          onTap: () => onPlayVod(h),
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 15),
            decoration: BoxDecoration(
              border: Border(
                bottom: index < history.length - 1
                    ? BorderSide(color: t.line, width: 1)
                    : BorderSide.none,
              ),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        h.formattedDateTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: t.ink1,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        h.metaLine,
                        style: numStyle(TextStyle(fontSize: 12, color: t.ink3)),
                      ),
                    ],
                  ),
                ),
                if (showDiag) ...[
                  GestureDetector(
                    onTap: () =>
                        showFlushToast(context, '原因：$uploadFailReason'),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      child: Text(
                        '诊断',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: t.amber,
                        ),
                      ),
                    ),
                  ),
                ],
                Text(
                  '回放 ›',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: t.blue,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
