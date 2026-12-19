import 'package:flutter/material.dart';

import '../../models/tool_models.dart';
import '../../services/tools_api.dart';
import '../../theme/flush_theme.dart';
import '../../widgets/server_file_picker.dart';
import '../../widgets/tool_controls.dart';

class VideoDownloadScreen extends StatefulWidget {
  const VideoDownloadScreen({
    super.key,
    required this.api,
    required this.onOpenQueue,
  });

  final BaoLiveToolsApi api;

  // 下载接口不返回 taskId，保留统一工具页参数，但不主动打开任务队列。
  final VoidCallback onOpenQueue;

  @override
  State<VideoDownloadScreen> createState() => _VideoDownloadScreenState();
}

class _VideoDownloadScreenState extends State<VideoDownloadScreen> {
  final _urlController = TextEditingController();
  List<VideoSubscription> _subscriptions = const [];
  bool _loadingSubscriptions = true;
  String? _subscriptionError;
  int _loadRequest = 0;
  bool _parsingVideo = false;
  bool _parsingSubscription = false;
  bool _savingSubscription = false;
  int? _checkingId;
  String? _checkingName;
  int? _deletingId;
  String? _operationMessage;
  bool _operationFailed = false;

  bool get _operationBusy =>
      _parsingVideo ||
      _parsingSubscription ||
      _savingSubscription ||
      _checkingId != null ||
      _deletingId != null;

  @override
  void initState() {
    super.initState();
    _urlController.addListener(_onUrlChanged);
    _loadSubscriptions();
  }

  void _onUrlChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _urlController.dispose();
    super.dispose();
  }

  Future<void> _loadSubscriptions() async {
    final request = ++_loadRequest;
    setState(() {
      _loadingSubscriptions = true;
      _subscriptionError = null;
    });
    try {
      final subscriptions = await widget.api.getVideoSubscriptions();
      if (!mounted || request != _loadRequest) return;
      setState(() => _subscriptions = subscriptions);
    } catch (error) {
      if (!mounted || request != _loadRequest) return;
      setState(() {
        _subscriptions = const [];
        _subscriptionError = toolErrorMessage(error);
      });
    } finally {
      if (mounted && request == _loadRequest) {
        setState(() => _loadingSubscriptions = false);
      }
    }
  }

  Future<void> _parseVideo() async {
    if (_operationBusy) return;
    final url = _urlController.text.trim();
    if (url.isEmpty) {
      showToolResult(context, '请输入视频链接', error: true);
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _parsingVideo = true;
      _operationMessage = null;
      _operationFailed = false;
    });
    try {
      final video = await widget.api.parseVideo(url);
      if (!mounted) return;
      if (video.parts.isEmpty) {
        setState(() {
          _operationMessage = '解析成功，但没有获取到可下载的分P。';
          _operationFailed = true;
        });
        return;
      }
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        isDismissible: false,
        enableDrag: false,
        useSafeArea: true,
        backgroundColor: BaoTokens.of(context).canvas,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
        ),
        builder: (_) => Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.viewInsetsOf(context).bottom,
          ),
          child: FractionallySizedBox(
            heightFactor: .96,
            child: _DownloadSheet(api: widget.api, video: video),
          ),
        ),
      );
    } catch (error) {
      if (mounted) {
        setState(() {
          _operationMessage = '视频解析失败：${toolErrorMessage(error)}';
          _operationFailed = true;
        });
      }
    } finally {
      if (mounted) setState(() => _parsingVideo = false);
    }
  }

  Future<void> _parseSubscription() async {
    if (_operationBusy) return;
    final url = _urlController.text.trim();
    if (url.isEmpty) {
      showToolResult(context, '请输入斗鱼或虎牙直播间链接', error: true);
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _parsingSubscription = true;
      _operationMessage = null;
      _operationFailed = false;
    });
    Map<String, dynamic>? parsed;
    try {
      parsed = await widget.api.parseVideoSubscription(url);
    } catch (error) {
      if (mounted) {
        setState(() {
          _operationMessage = '订阅解析失败：${toolErrorMessage(error)}';
          _operationFailed = true;
        });
      }
    } finally {
      if (mounted) setState(() => _parsingSubscription = false);
    }
    if (parsed == null || !mounted) return;
    await _openSubscriptionEditor(parsed: parsed);
  }

  Future<void> _openSubscriptionEditor({
    Map<String, dynamic>? parsed,
    VideoSubscription? existing,
  }) async {
    if (_operationBusy) return;
    final isNew = existing == null;
    final initial = existing == null
        ? Map<String, dynamic>.from(parsed ?? const {})
        : <String, dynamic>{
            'id': existing.id,
            'name': existing.name,
            'platform': existing.platform,
            'subId': existing.subId,
            'roomId': existing.roomId,
            'enable': existing.enabled,
            'lastRunTime': existing.lastRunTime,
            'options': Map<String, dynamic>.from(existing.options),
          };
    final result = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: BaoTokens.of(context).canvas,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (_) => Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: FractionallySizedBox(
          heightFactor: .9,
          child: _SubscriptionEditor(initial: initial, isNew: isNew),
        ),
      ),
    );
    if (result == null || !mounted) return;
    await _saveSubscription(result, isNew: isNew);
  }

  Future<void> _saveSubscription(
    Map<String, dynamic> data, {
    required bool isNew,
  }) async {
    setState(() {
      _savingSubscription = true;
      _operationMessage = null;
      _operationFailed = false;
    });
    try {
      await widget.api.saveVideoSubscription(data, isNew: isNew);
      if (!mounted) return;
      showToolResult(context, isNew ? '订阅成功' : '订阅配置已更新');
      await _loadSubscriptions();
    } catch (error) {
      if (mounted) {
        setState(() {
          _operationMessage = '保存订阅失败：${toolErrorMessage(error)}';
          _operationFailed = true;
        });
      }
    } finally {
      if (mounted) setState(() => _savingSubscription = false);
    }
  }

  Future<void> _checkSubscription(VideoSubscription subscription) async {
    if (_operationBusy) return;
    setState(() {
      _checkingId = subscription.id;
      _checkingName = subscription.name;
      _operationMessage = null;
      _operationFailed = false;
    });
    try {
      await widget.api.checkVideoSubscription(subscription.id);
      if (!mounted) return;
      showToolResult(context, '订阅检查已完成');
      await _loadSubscriptions();
    } catch (error) {
      if (mounted) {
        setState(() {
          _operationMessage =
              '检查“${subscription.name}”失败：${toolErrorMessage(error)}';
          _operationFailed = true;
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          _checkingId = null;
          _checkingName = null;
        });
      }
    }
  }

  Future<void> _removeSubscription(VideoSubscription subscription) async {
    if (_operationBusy) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('删除订阅'),
        content: Text('确定删除“${subscription.name}”吗？此操作不会删除已下载的视频。'),
        actions: [
          TextButton(
            style: TextButton.styleFrom(minimumSize: const Size(64, 44)),
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              minimumSize: const Size(64, 44),
              backgroundColor: BaoTokens.of(context).red,
            ),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      _deletingId = subscription.id;
      _operationMessage = null;
      _operationFailed = false;
    });
    try {
      await widget.api.removeVideoSubscription(subscription.id);
      if (!mounted) return;
      showToolResult(context, '订阅已删除');
      await _loadSubscriptions();
    } catch (error) {
      if (mounted) {
        setState(() {
          _operationMessage = '删除订阅失败：${toolErrorMessage(error)}';
          _operationFailed = true;
        });
      }
    } finally {
      if (mounted) setState(() => _deletingId = null);
    }
  }

  Future<void> _showHelp() async {
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('支持的链接'),
        content: const SingleChildScrollView(
          child: SelectableText(
            '下载\n'
            'B站视频：https://www.bilibili.com/video/BV1Hs421M755/\n'
            'B站直播回放：https://live.bilibili.com/32736947\n'
            '斗鱼录播：https://v.douyu.com/show/yVY8WwDpGmovLOz9\n'
            '虎牙录播：https://www.huya.com/video/play/1062079466.html\n'
            '快手录播：https://live.kuaishou.com/playback/3xfhg6rsxsbrddq\n'
            '抖音录播：https://www.douyin.com/vsdetail/7553114817708594226\n\n'
            '订阅（仅斗鱼、虎牙）\n'
            '斗鱼：https://www.douyu.com/93589\n'
            '虎牙：https://www.huya.com/910323',
          ),
        ),
        actions: [
          TextButton(
            style: TextButton.styleFrom(minimumSize: const Size(64, 44)),
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('知道了'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = BaoTokens.of(context);
    final urlEmpty = _urlController.text.trim().isEmpty;
    return ToolPageScaffold(
      title: '视频下载',
      subtitle: '服务端解析与下载 · 斗鱼/虎牙录播订阅',
      onRefresh: _operationBusy ? null : _loadSubscriptions,
      actions: [
        IconButton(
          tooltip: '链接示例',
          onPressed: _operationBusy ? null : _showHelp,
          icon: const Icon(Icons.help_outline_rounded),
        ),
        IconButton(
          tooltip: '刷新订阅',
          onPressed: _operationBusy || _loadingSubscriptions
              ? null
              : _loadSubscriptions,
          icon: const Icon(Icons.refresh_rounded),
        ),
        const SizedBox(width: 4),
      ],
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ToolSection(
            title: '视频或直播间链接',
            description: '支持 B站视频及直播回放、斗鱼/虎牙/抖音/快手录播下载；仅斗鱼、虎牙直播间支持订阅。',
            children: [
              ToolTextField(
                label: '链接',
                controller: _urlController,
                hint: '粘贴视频、录播或直播间链接',
                helper: 'B站也支持 App 分享的短链接。订阅按钮不要传入录播视频链接。',
                enabled: !_operationBusy,
                maxLines: 2,
              ),
              const SizedBox(height: 8),
              ToolPrimaryButton(
                label: '下载解析',
                icon: Icons.download_outlined,
                busy: _parsingVideo,
                onPressed: _operationBusy || urlEmpty ? null : _parseVideo,
              ),
              const SizedBox(height: 10),
              ToolPrimaryButton(
                label: '订阅',
                icon: Icons.playlist_add_rounded,
                busy: _parsingSubscription,
                color: t.violet,
                onPressed: _operationBusy || urlEmpty
                    ? null
                    : _parseSubscription,
              ),
              if (_parsingVideo || _parsingSubscription)
                ToolMessage(
                  message: _parsingVideo
                      ? '正在向服务端解析视频，请保持网络连接。解析完成后可编辑分P文件名和下载选项。'
                      : '正在向服务端解析直播间订阅信息，请保持网络连接。',
                ),
            ],
          ),
          if (_checkingId != null)
            ToolMessage(
              message:
                  '正在运行“${_checkingName ?? ''}”的订阅检查。服务端会同步检查并处理新录播，可能耗时较长，请保持网络连接；请求返回后才会显示结果。',
            ),
          if (_savingSubscription) const ToolMessage(message: '正在保存订阅配置，请稍候。'),
          if (_operationMessage != null)
            ToolMessage(message: _operationMessage!, error: _operationFailed),
          ToolSection(
            title: '斗鱼 / 虎牙订阅',
            description: '运行会立即检查新录播；自动监听、清晰度、弹幕和 Webhook 均可在配置中修改。',
            children: [_buildSubscriptions(context)],
          ),
        ],
      ),
    );
  }

  Widget _buildSubscriptions(BuildContext context) {
    if (_loadingSubscriptions) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 36),
        child: Column(
          children: [
            CircularProgressIndicator(),
            SizedBox(height: 14),
            Text('正在加载订阅…'),
          ],
        ),
      );
    }
    if (_subscriptionError != null) {
      return ToolMessage(
        message: '订阅列表加载失败：$_subscriptionError',
        error: true,
        onRetry: _operationBusy ? null : _loadSubscriptions,
      );
    }
    if (_subscriptions.isEmpty) {
      return const ToolEmpty(message: '暂无录播订阅\n在上方粘贴斗鱼或虎牙直播间链接，然后点击“订阅”。');
    }

    final t = BaoTokens.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final platform in const ['douyu', 'huya'])
          _buildSubscriptionGroup(platform, t),
      ],
    );
  }

  Widget _buildSubscriptionGroup(String platform, BaoTokens t) {
    final items = _subscriptions
        .where((item) => item.platform == platform)
        .toList();
    final platformName = platform == 'douyu' ? '斗鱼' : '虎牙';
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '$platformName订阅 · ${items.length}',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: t.ink2,
            ),
          ),
          const SizedBox(height: 6),
          if (items.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 14),
              child: Text(
                '暂无$platformName订阅',
                style: TextStyle(fontSize: 12, color: t.ink3),
              ),
            )
          else
            for (final item in items) _buildSubscriptionRow(item),
        ],
      ),
    );
  }

  Widget _buildSubscriptionRow(VideoSubscription item) {
    final t = BaoTokens.of(context);
    final checking = _checkingId == item.id;
    final deleting = _deletingId == item.id;
    final quality = item.options['quality']?.toString() ?? 'highest';
    return Container(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: t.line)),
      ),
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  item.name.isEmpty ? '未命名订阅' : item.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: t.ink1,
                  ),
                ),
              ),
              if (deleting)
                const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              else
                Icon(
                  item.enabled
                      ? Icons.schedule_rounded
                      : Icons.pause_circle_outline,
                  size: 20,
                  color: item.enabled ? t.emerald : t.ink3,
                ),
            ],
          ),
          const SizedBox(height: 5),
          Text(
            '房间号：${item.roomId} · ${item.enabled ? '自动监听已开启' : '自动监听已停用'}\n'
            '清晰度：$quality · 上次检查：${_formatSubscriptionTime(item.lastRunTime)}',
            style: TextStyle(fontSize: 12, height: 1.55, color: t.ink3),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 4,
            runSpacing: 4,
            children: [
              TextButton.icon(
                style: TextButton.styleFrom(minimumSize: const Size(72, 44)),
                onPressed: _operationBusy
                    ? null
                    : () => _checkSubscription(item),
                icon: checking
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.play_arrow_rounded, size: 19),
                label: Text(checking ? '检查中' : '运行'),
              ),
              TextButton.icon(
                style: TextButton.styleFrom(minimumSize: const Size(72, 44)),
                onPressed: _operationBusy
                    ? null
                    : () => _openSubscriptionEditor(existing: item),
                icon: const Icon(Icons.settings_outlined, size: 19),
                label: const Text('配置'),
              ),
              TextButton.icon(
                style: TextButton.styleFrom(
                  minimumSize: const Size(72, 44),
                  foregroundColor: t.red,
                ),
                onPressed: _operationBusy
                    ? null
                    : () => _removeSubscription(item),
                icon: const Icon(Icons.delete_outline_rounded, size: 19),
                label: const Text('删除'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _DownloadSheet extends StatefulWidget {
  const _DownloadSheet({required this.api, required this.video});

  final BaoLiveToolsApi api;
  final ParsedVideo video;

  @override
  State<_DownloadSheet> createState() => _DownloadSheetState();
}

class _DownloadSheetState extends State<_DownloadSheet> {
  final _savePathController = TextEditingController();
  late final List<_DownloadPartDraft> _parts;
  late final List<VideoResolution> _resolutions;
  late String _resolution;
  String _danmu = 'none';
  bool _onlyAudio = false;
  bool _onlyDanmu = false;
  bool _override = false;
  bool _downloading = false;
  int _completedRequests = 0;
  int _totalRequests = 0;
  String? _activePartName;
  String? _resultMessage;
  bool _resultFailed = false;

  bool get _supportsDanmu =>
      widget.video.platform == 'bilibili' || widget.video.platform == 'douyu';
  bool get _supportsOnlyAudio => widget.video.platform == 'bilibili';
  bool get _supportsOnlyDanmu => widget.video.platform == 'douyu';
  List<_DownloadPartDraft> get _selectedParts =>
      _parts.where((part) => part.selected).toList();
  bool get _allSelected =>
      _parts.isNotEmpty && _parts.every((part) => part.selected);
  bool get _canDownload =>
      !_downloading &&
      _selectedParts.isNotEmpty &&
      _savePathController.text.trim().isNotEmpty;

  @override
  void initState() {
    super.initState();
    _parts = widget.video.parts
        .map(
          (part) => _DownloadPartDraft(
            part: part,
            nameController: TextEditingController(
              text: _nonEmptyFileName(part.name),
            ),
          ),
        )
        .toList();
    final seen = <String>{};
    _resolutions = widget.video.resolutions
        .where((resolution) => seen.add(resolution.value))
        .toList();
    _resolution = _resolutions.any((item) => item.value == 'highest')
        ? 'highest'
        : _resolutions.isEmpty
        ? 'highest'
        : _resolutions.first.value;
    _savePathController.addListener(_onFormChanged);
  }

  void _onFormChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _savePathController.dispose();
    for (final part in _parts) {
      part.nameController.dispose();
    }
    super.dispose();
  }

  Future<void> _pickSavePath() async {
    if (_downloading) return;
    final path = await pickServerDirectory(
      context,
      widget.api,
      title: '选择视频保存目录',
      initialPath: _savePathController.text.trim(),
    );
    if (path != null && mounted) _savePathController.text = path;
  }

  void _toggleAll(bool? _) {
    if (_downloading) return;
    final select = !_allSelected;
    setState(() {
      for (final part in _parts) {
        part.selected = select;
      }
      _resultMessage = null;
    });
  }

  Future<void> _download() async {
    if (!_canDownload) return;
    final selected = _selectedParts;
    final names = selected
        .map((part) => _sanitizeFileName(part.nameController.text))
        .toList();
    if (names.any((name) => name.isEmpty)) {
      showToolResult(context, '所选分P的文件名不能为空', error: true);
      return;
    }
    if (names.toSet().length != names.length) {
      showToolResult(context, '所选分P的文件名不能重复', error: true);
      return;
    }
    if (_supportsOnlyDanmu && _onlyDanmu && _danmu == 'none') {
      showToolResult(context, '仅下载弹幕时，请将弹幕格式设为 XML', error: true);
      return;
    }

    FocusScope.of(context).unfocus();
    final savePath = _savePathController.text.trim();
    final failures = <_PartFailure>[];
    final failedParts = <_DownloadPartDraft>{};
    var succeeded = 0;
    setState(() {
      _downloading = true;
      _completedRequests = 0;
      _totalRequests = selected.length;
      _activePartName = null;
      _resultMessage = null;
      _resultFailed = false;
    });

    try {
      for (var index = 0; index < selected.length; index++) {
        if (!mounted) return;
        final draft = selected[index];
        final name = names[index];
        setState(() => _activePartName = name);
        try {
          await widget.api.downloadVideo({
            'id': draft.part.partId,
            'platform': widget.video.platform,
            'savePath': savePath,
            'filename': '$name.ts',
            'resolution': _resolution,
            if (draft.part.extra != null) 'extra': draft.part.extra,
            'danmu': _supportsDanmu ? _danmu : 'none',
            'override': _override,
            'onlyAudio': _supportsOnlyAudio && _onlyAudio,
            'onlyDanmu': _supportsOnlyDanmu && _onlyDanmu,
          });
          succeeded++;
        } catch (error) {
          failedParts.add(draft);
          failures.add(
            _PartFailure(name: name, message: toolErrorMessage(error)),
          );
        } finally {
          _completedRequests++;
          if (mounted) setState(() {});
        }
      }
      if (!mounted) return;
      final result = StringBuffer(
        '已依次等待 $_totalRequests 个分P请求返回：成功 $succeeded 个，失败 ${failures.length} 个。',
      );
      if (failures.isNotEmpty) {
        for (final failure in failures) {
          result.write('\n${failure.name}：${failure.message}');
        }
        result.write('\n已保留失败分P的选择，可修改选项后重试。');
      }
      result.write('\n此同步接口不返回 taskId，不会打开任务队列；请在服务端目录核对实际文件。');
      setState(() {
        for (final draft in selected) {
          draft.selected = failedParts.contains(draft);
        }
        _resultMessage = result.toString();
        _resultFailed = failures.isNotEmpty;
      });
    } finally {
      if (mounted) {
        setState(() {
          _downloading = false;
          _activePartName = null;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = BaoTokens.of(context);
    final selectedCount = _selectedParts.length;
    final partiallySelected = selectedCount > 0 && !_allSelected;
    return PopScope(
      canPop: !_downloading,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _downloading) {
          showToolResult(context, '请等待当前下载请求全部返回后再关闭', error: true);
        }
      },
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Padding(
                  padding: EdgeInsets.only(top: 12),
                  child: Icon(Icons.download_outlined),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 7),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          '下载视频',
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          widget.video.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12, color: t.ink3),
                        ),
                      ],
                    ),
                  ),
                ),
                IconButton(
                  tooltip: '关闭',
                  onPressed: _downloading
                      ? null
                      : () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: SingleChildScrollView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ToolSection(
                    title: '选择分P与编辑文件名',
                    description:
                        '文件名不含扩展名；请求使用 .ts，B站视频会由服务端转为 .mp4。非法文件名字符会替换为下划线。',
                    children: [
                      CheckboxListTile(
                        value: _allSelected
                            ? true
                            : partiallySelected
                            ? null
                            : false,
                        tristate: true,
                        onChanged: _downloading ? null : _toggleAll,
                        controlAffinity: ListTileControlAffinity.leading,
                        contentPadding: EdgeInsets.zero,
                        title: Text('全选（$selectedCount/${_parts.length}）'),
                      ),
                      for (var index = 0; index < _parts.length; index++)
                        _buildPartRow(index),
                    ],
                  ),
                  ToolSection(
                    title: '下载选项',
                    children: [
                      if (_resolutions.isNotEmpty)
                        ToolDropdown<String>(
                          label: '清晰度',
                          value: _resolution,
                          items: _resolutions
                              .map((item) => item.value)
                              .toList(),
                          itemLabel: (value) => _resolutions
                              .firstWhere((item) => item.value == value)
                              .label,
                          helper: '多分P没有对应清晰度时，由服务端选择可用清晰度。',
                          onChanged: _downloading
                              ? null
                              : (value) {
                                  if (value != null) {
                                    setState(() => _resolution = value);
                                  }
                                },
                        ),
                      if (_supportsDanmu)
                        ToolDropdown<String>(
                          label: '弹幕',
                          value: _danmu,
                          items: const ['none', 'xml'],
                          itemLabel: (value) => value == 'xml' ? 'XML' : '不下载',
                          onChanged: _downloading
                              ? null
                              : (value) {
                                  if (value != null) {
                                    setState(() => _danmu = value);
                                  }
                                },
                        ),
                      if (_supportsOnlyAudio)
                        ToolSwitchRow(
                          title: '仅音频',
                          subtitle: '仅下载 B站视频的音频轨道',
                          value: _onlyAudio,
                          onChanged: (value) {
                            if (!_downloading) {
                              setState(() => _onlyAudio = value);
                            }
                          },
                        ),
                      if (_supportsOnlyDanmu)
                        ToolSwitchRow(
                          title: '仅弹幕',
                          subtitle: '只下载斗鱼录播弹幕，必须选择 XML 格式',
                          value: _onlyDanmu,
                          onChanged: (value) {
                            if (!_downloading) {
                              setState(() => _onlyDanmu = value);
                            }
                          },
                        ),
                      ToolSwitchRow(
                        title: '覆盖已存在文件',
                        subtitle: _override ? '同名文件将被覆盖' : '关闭时跳过已存在的同名文件',
                        value: _override,
                        onChanged: (value) {
                          if (!_downloading) setState(() => _override = value);
                        },
                      ),
                    ],
                  ),
                  ToolSection(
                    title: '保存位置',
                    children: [
                      ToolPathField(
                        label: '服务端保存目录',
                        controller: _savePathController,
                        hint: '选择或输入服务端已有目录',
                        browseLabel: '浏览',
                        enabled: !_downloading,
                        onBrowse: _pickSavePath,
                      ),
                    ],
                  ),
                  if (_downloading)
                    ToolMessage(
                      message:
                          '正在逐个等待下载请求返回（$_completedRequests/$_totalRequests）'
                          '${_activePartName == null ? '' : '，当前：$_activePartName'}。\n'
                          '长视频可能耗时很久，请保持此页面和网络连接。这里仅统计已返回的请求数，不显示模拟下载进度。',
                    ),
                  if (_resultMessage != null)
                    ToolMessage(message: _resultMessage!, error: _resultFailed),
                ],
              ),
            ),
          ),
          Container(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 14),
            decoration: BoxDecoration(
              color: t.canvas,
              border: Border(top: BorderSide(color: t.line)),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  _downloading
                      ? '请求处理中，请勿关闭页面'
                      : selectedCount == 0
                      ? '请选择至少一个分P'
                      : _savePathController.text.trim().isEmpty
                      ? '请填写服务端保存目录'
                      : '将依次处理 $selectedCount 个分P，每个请求都会真实调用服务端',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, height: 1.4, color: t.ink3),
                ),
                const SizedBox(height: 10),
                ToolPrimaryButton(
                  label: '开始下载（$selectedCount）',
                  icon: Icons.download_rounded,
                  busy: _downloading,
                  onPressed: _canDownload ? _download : null,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPartRow(int index) {
    final draft = _parts[index];
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 44,
          height: 48,
          child: Checkbox(
            value: draft.selected,
            onChanged: _downloading
                ? null
                : (value) => setState(() {
                    draft.selected = value ?? false;
                    _resultMessage = null;
                  }),
          ),
        ),
        Expanded(
          child: ToolTextField(
            label: '分P ${index + 1} · ${draft.part.name}',
            controller: draft.nameController,
            hint: '请输入文件名',
            suffix: const Text('.ts'),
            enabled: !_downloading,
            onChanged: (_) {
              if (_resultMessage != null) {
                setState(() => _resultMessage = null);
              }
            },
          ),
        ),
      ],
    );
  }
}

class _SubscriptionEditor extends StatefulWidget {
  const _SubscriptionEditor({required this.initial, required this.isNew});

  final Map<String, dynamic> initial;
  final bool isNew;

  @override
  State<_SubscriptionEditor> createState() => _SubscriptionEditorState();
}

class _SubscriptionEditorState extends State<_SubscriptionEditor> {
  late final TextEditingController _nameController;
  late final String _platform;
  late String _quality;
  late bool _danma;
  late bool _sendWebhook;
  late bool _enable;

  static const _douyuQualities = <String, String>{
    'highest': '最高',
    '1440p60a': '2K60',
    '1080p60': '1080P60',
    'high': '高清',
    'normal': '标清',
  };
  static const _huyaQualities = <String, String>{
    'highest': '最高',
    '4000': '1080P',
    '1300': '720P',
    '350': '360P',
  };

  Map<String, String> get _qualities {
    final standard = _platform == 'douyu' ? _douyuQualities : _huyaQualities;
    if (standard.containsKey(_quality)) return standard;
    return {_quality: _quality, ...standard};
  }

  @override
  void initState() {
    super.initState();
    final options = widget.initial['options'] is Map
        ? Map<String, dynamic>.from(widget.initial['options'] as Map)
        : <String, dynamic>{};
    _nameController = TextEditingController(
      text: (widget.initial['name'] ?? '').toString(),
    );
    _platform = (widget.initial['platform'] ?? 'douyu').toString();
    _quality = (options['quality'] ?? 'highest').toString();
    _danma = _asBool(options['danma']);
    _sendWebhook = _asBool(options['sendWebhook']);
    _enable = widget.initial['enable'] == null
        ? true
        : _asBool(widget.initial['enable']);
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  void _save() {
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      showToolResult(context, '订阅名称不能为空', error: true);
      return;
    }
    final options = widget.initial['options'] is Map
        ? Map<String, dynamic>.from(widget.initial['options'] as Map)
        : <String, dynamic>{};
    options['quality'] = _quality;
    options['danma'] = _platform == 'douyu' ? _danma : false;
    options['sendWebhook'] = _sendWebhook;
    final data = <String, dynamic>{
      if (!widget.isNew) 'id': widget.initial['id'],
      'name': name,
      'platform': _platform,
      'subId': (widget.initial['subId'] ?? '').toString(),
      'roomId': (widget.initial['roomId'] ?? '').toString(),
      'enable': _enable,
      if (!widget.isNew) 'lastRunTime': widget.initial['lastRunTime'] ?? 0,
      'options': options,
    };
    Navigator.of(context).pop(data);
  }

  @override
  Widget build(BuildContext context) {
    final t = BaoTokens.of(context);
    final platformName = _platform == 'douyu' ? '斗鱼' : '虎牙';
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 8, 8),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  '${widget.isNew ? '新增' : '配置'}$platformName订阅',
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              IconButton(
                tooltip: '关闭',
                onPressed: () => Navigator.of(context).pop(),
                icon: const Icon(Icons.close_rounded),
              ),
            ],
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: SingleChildScrollView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ToolTextField(
                  label: '订阅名称',
                  controller: _nameController,
                  hint: '请输入便于识别的名称',
                  helper: '房间号：${widget.initial['roomId'] ?? ''}',
                ),
                ToolDropdown<String>(
                  label: '清晰度',
                  value: _quality,
                  items: _qualities.keys.toList(),
                  itemLabel: (value) => _qualities[value] ?? value,
                  onChanged: (value) {
                    if (value != null) setState(() => _quality = value);
                  },
                ),
                ToolSwitchRow(
                  title: '自动监听',
                  subtitle: '开启后由服务端定时检查新录播',
                  value: _enable,
                  onChanged: (value) => setState(() => _enable = value),
                ),
                if (_platform == 'douyu')
                  ToolSwitchRow(
                    title: '弹幕',
                    subtitle: '下载新录播时同时保存 XML 弹幕',
                    value: _danma,
                    onChanged: (value) => setState(() => _danma = value),
                  ),
                ToolSwitchRow(
                  title: '发送至 Webhook',
                  subtitle: '录播处理事件将发送到服务端 Webhook',
                  value: _sendWebhook,
                  onChanged: (value) => setState(() => _sendWebhook = value),
                ),
                ToolMessage(message: '订阅保存在服务端。保存目录使用服务端的录播订阅配置，本页面不会修改该目录。'),
              ],
            ),
          ),
        ),
        Container(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 14),
          decoration: BoxDecoration(
            color: t.canvas,
            border: Border(top: BorderSide(color: t.line)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                height: 44,
                child: OutlinedButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('取消'),
                ),
              ),
              const SizedBox(height: 10),
              ToolPrimaryButton(
                label: widget.isNew ? '确认订阅' : '保存配置',
                icon: Icons.save_outlined,
                onPressed: _save,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _DownloadPartDraft {
  _DownloadPartDraft({required this.part, required this.nameController});

  final VideoPart part;
  final TextEditingController nameController;
  bool selected = true;
}

class _PartFailure {
  const _PartFailure({required this.name, required this.message});

  final String name;
  final String message;
}

String _sanitizeFileName(String input) {
  return input
      .trim()
      .replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1F]'), '_')
      .replaceAll(RegExp(r'[. ]+$'), '')
      .trim();
}

String _nonEmptyFileName(String input) {
  final name = _sanitizeFileName(input);
  return name.isEmpty ? '未命名' : name;
}

bool _asBool(dynamic value) => value == true || value == 1 || value == 'true';

String _formatSubscriptionTime(int timestamp) {
  if (timestamp <= 0) return '尚未运行';
  final milliseconds = timestamp < 100000000000 ? timestamp * 1000 : timestamp;
  final time = DateTime.fromMillisecondsSinceEpoch(milliseconds).toLocal();
  String two(int value) => value.toString().padLeft(2, '0');
  return '${time.year}-${two(time.month)}-${two(time.day)} '
      '${two(time.hour)}:${two(time.minute)}';
}
