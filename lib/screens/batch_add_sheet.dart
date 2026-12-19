import 'package:flutter/material.dart';

import '../services/api_client.dart';
import '../services/baolive_controller.dart';
import '../theme/flush_theme.dart';
import '../widgets/flush_primitives.dart';
import 'recorder_options.dart';

/// 批量添加直播间，流程对齐桌面端 `batchAddModal.vue` + `batchResultModal.vue`：
/// 一次粘贴多行链接 → 服务端逐条 `resolve()`（最多 20 条）→ 结果列表 →
/// 用返回的**完整配置**逐条 `POST /recorder/add`，只额外覆盖
/// `disableAutoCheck` / `sendToWebhook` 两个批量开关。
Future<void> openBatchAddSheet({
  required BuildContext context,
  required BaoLiveController controller,
}) {
  return showFlushBottomSheet<void>(
    context: context,
    builder: (_) => _BatchAddSheetBody(controller: controller),
  );
}

class _BatchAddSheetBody extends StatefulWidget {
  const _BatchAddSheetBody({required this.controller});

  final BaoLiveController controller;

  @override
  State<_BatchAddSheetBody> createState() => _BatchAddSheetBodyState();
}

class _BatchAddSheetBodyState extends State<_BatchAddSheetBody> {
  late final TextEditingController _urlsCtrl = TextEditingController();

  List<BatchResolveEntry> _results = const [];
  bool _parsing = false;
  bool _adding = false;
  bool _autoRecord = true;
  bool _sendToWebhook = false;
  String? _error;

  static const int _maxUrls = 20;

  @override
  void dispose() {
    _urlsCtrl.dispose();
    super.dispose();
  }

  List<String> get _urls => _urlsCtrl.text
      .split('\n')
      .map((line) => line.trim())
      .where((line) => line.isNotEmpty)
      .toList();

  Future<void> _parse() async {
    final urls = _urls;
    if (urls.isEmpty) {
      setState(() => _error = '请先粘贴直播间链接，一行一个');
      return;
    }
    setState(() {
      _parsing = true;
      _error = null;
      _results = const [];
    });
    try {
      final results = await widget.controller.api.batchResolveRecorderConfigs(
        urls.take(_maxUrls).toList(),
      );
      if (!mounted) return;
      setState(() => _results = results);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _parsing = false);
    }
  }

  Future<void> _addAll() async {
    final ok = _results.where((r) => r.success && r.config != null).toList();
    if (ok.isEmpty) return;
    setState(() {
      _adding = true;
      _error = null;
    });
    var added = 0;
    final failures = <String>[];
    for (final entry in ok) {
      final config = Map<String, dynamic>.from(entry.config!)
        ..['disableAutoCheck'] = !_autoRecord
        ..['sendToWebhook'] = _sendToWebhook;
      try {
        await widget.controller.api.addRecorder(config);
        added++;
      } catch (e) {
        failures.add('${entry.config!['remarks'] ?? entry.url}：$e');
      }
    }
    if (mounted) {
      setState(() => _adding = false);
      final messenger = ScaffoldMessenger.of(context);
      Navigator.of(context).pop();
      showFlushToastOn(
        messenger,
        failures.isEmpty
            ? '批量添加完成：$added 个'
            : '成功 $added 个，失败 ${failures.length} 个',
      );
    }
    await widget.controller.refreshAll(silent: true);
  }

  @override
  Widget build(BuildContext context) {
    final t = BaoTokens.of(context);
    final successCount = _results.where((r) => r.success).length;
    final failedCount = _results.length - successCount;

    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.85,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                '批量添加',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: t.ink1,
                ),
              ),
              if (_parsing || _adding)
                SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(
                    strokeWidth: 1.8,
                    color: t.navActive,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            '一行一个链接，最多 $_maxUrls 条；由电脑端逐条解析',
            style: TextStyle(fontSize: 12, color: t.ink3),
          ),
          const SizedBox(height: 8),
          Flexible(
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      border: Border.all(color: t.line),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: TextField(
                      controller: _urlsCtrl,
                      minLines: 4,
                      maxLines: 8,
                      keyboardType: TextInputType.multiline,
                      style: TextStyle(fontSize: 13, color: t.ink1),
                      decoration: InputDecoration(
                        border: InputBorder.none,
                        isDense: true,
                        hintText:
                            'https://live.douyin.com/...\nhttps://live.bilibili.com/...',
                        hintStyle: TextStyle(fontSize: 13, color: t.ink3),
                      ),
                    ),
                  ),
                  Align(
                    alignment: Alignment.centerRight,
                    child: GestureDetector(
                      onTap: _parsing || _adding ? null : _parse,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: Text(
                          '解析',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: t.navActive,
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (_error != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Text(
                        _error!,
                        style: TextStyle(fontSize: 12, color: t.red),
                      ),
                    ),
                  if (_results.isNotEmpty) ...[
                    Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Text(
                        '解析完成：成功 $successCount · 失败 $failedCount',
                        style: TextStyle(fontSize: 12, color: t.ink3),
                      ),
                    ),
                    for (final entry in _results)
                      Container(
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        decoration: BoxDecoration(
                          border: Border(
                            bottom: BorderSide(color: t.line, width: 1),
                          ),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              entry.success
                                  ? Icons.check_circle_outline_rounded
                                  : Icons.error_outline_rounded,
                              size: 16,
                              color: entry.success ? t.emerald : t.red,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    entry.success
                                        ? ((entry.config?['remarks'] ?? '')
                                                  .toString()
                                                  .isEmpty
                                              ? entry.url
                                              : entry.config!['remarks']
                                                    .toString())
                                        : entry.url,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 13,
                                      color: t.ink1,
                                    ),
                                  ),
                                  if (entry.success)
                                    Text(
                                      '${entry.config?['providerId'] ?? ''} · ${entry.config?['channelId'] ?? ''}',
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: t.ink3,
                                      ),
                                    )
                                  else
                                    Text(
                                      entry.error ?? '解析失败',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: t.red,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    const ConfigGroupLabel(text: '批量设置'),
                    ConfigSwitchRow(
                      title: '自动录制',
                      value: _autoRecord,
                      onChanged: (v) => setState(() => _autoRecord = v),
                    ),
                    ConfigSwitchRow(
                      title: '发送至webhook',
                      value: _sendToWebhook,
                      onChanged: (v) => setState(() => _sendToWebhook = v),
                      hasBorder: false,
                    ),
                  ],
                ],
              ),
            ),
          ),
          FlushTwoActionRow(
            leftLabel: '取消',
            leftColor: t.ink2,
            onLeftTap: () => Navigator.of(context).pop(),
            rightLabel: _results.isEmpty
                ? '解析'
                : (successCount == 0 ? '无可添加' : '添加 $successCount 个'),
            onRightTap: _adding || _parsing
                ? null
                : (_results.isEmpty ? _parse : _addAll),
            topBorder: true,
            bottomBorder: false,
            verticalPadding: 14,
            busySide: (_adding || _parsing) ? 1 : null,
          ),
        ],
      ),
    );
  }
}
