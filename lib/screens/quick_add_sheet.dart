import 'dart:async';

import 'package:flutter/material.dart';

import '../models/baolive_models.dart';
import '../services/api_client.dart';
import '../services/baolive_controller.dart';
import '../theme/flush_theme.dart';
import '../widgets/flush_primitives.dart';
import 'recorder_options.dart';

/// 添加直播间弹窗，字段与分组对齐桌面端 `Recorder/components/addModal.vue`：
/// 基础（链接 / 主播 / 房间号 / 备注 / 自动录制 / 发送至webhook）、
/// 文件、直播流、其他、弹幕。支持「全局」的字段默认跟随服务端全局配置，
/// 取消勾选后才会随添加请求下发，并写入 `noGlobalFollowFields`。
Future<void> openQuickAddSheet({
  required BuildContext context,
  required BaoLiveController controller,
  String? initialUrl,
}) {
  return showFlushBottomSheet<void>(
    context: context,
    builder: (ctx) => _QuickAddSheetBody(
      controller: controller,
      initialUrl: initialUrl ?? '',
    ),
  );
}

class _QuickAddSheetBody extends StatefulWidget {
  const _QuickAddSheetBody({
    required this.controller,
    required this.initialUrl,
  });

  final BaoLiveController controller;
  final String initialUrl;

  @override
  State<_QuickAddSheetBody> createState() => _QuickAddSheetBodyState();
}

class _QuickAddSheetBodyState extends State<_QuickAddSheetBody> {
  late final TextEditingController _urlCtrl;
  final _remarksCtrl = TextEditingController();
  final _redIdCtrl = TextEditingController();
  final _segmentCtrl = TextEditingController();
  final _customHostCtrl = TextEditingController();
  final _titleKeywordsCtrl = TextEditingController();
  final _cookieCtrl = TextEditingController();
  final _proxyCtrl = TextEditingController();
  final _qualityRetryCtrl = TextEditingController();
  final _handleStartCtrl = TextEditingController();
  final _handleEndCtrl = TextEditingController();
  final _weightCtrl = TextEditingController();

  ResolvedChannel? _resolved;
  bool _resolving = false;
  bool _submitting = false;
  String? _resolveErr;

  bool _autoRecord = true;
  bool _sendToWebhook = false;
  bool _onlyAudio = false;

  /// 电脑端 `defaultRecordConfig.liveStartNotification` 默认是 false，
  /// 这里跟它一致（以前默认开，手机加的房间会多推开播通知）。
  bool _liveStartNotify = false;
  bool _liveEndNotify = false;
  bool _chargeLiveNotify = true;

  /// 解析出来的**完整房间配置**（电脑端 `/recorder/manager/resolve` 的返回值，
  /// 含 defaultRecordConfig 全量字段），提交时整份下发，和 addModal 一样。
  final Map<String, dynamic> _values = {};

  /// 不跟随全局配置的字段（对应桌面端 `noGlobalFollowFields`）。
  final Set<String> _customized = {};

  String get _provider => (_resolved?.providerId ?? '').toLowerCase();
  bool get _isBili => _provider.contains('bili');
  bool get _isDouyu => _provider.contains('douyu');
  bool get _isHuya => _provider.contains('huya');
  bool get _isDouyin => _provider.contains('douyin');
  bool get _isTikTok => _provider.contains('tiktok');
  bool get _isXhs => _provider.contains('xhs');

  /// 该字段「跟随全局」时电脑端真正生效的值。
  dynamic _globalFor(String key) => widget.controller.globalDefaults.valueFor(
    key,
    _resolved?.providerId ?? (_values['providerId']?.toString() ?? ''),
  );

  @override
  void initState() {
    super.initState();
    _urlCtrl = TextEditingController(text: widget.initialUrl);
    unawaited(widget.controller.loadGlobalDefaults());
    if (widget.initialUrl.trim().isNotEmpty) {
      _resolveUrl(widget.initialUrl.trim());
    }
  }

  @override
  void dispose() {
    for (final c in [
      _urlCtrl,
      _remarksCtrl,
      _redIdCtrl,
      _segmentCtrl,
      _customHostCtrl,
      _titleKeywordsCtrl,
      _cookieCtrl,
      _proxyCtrl,
      _qualityRetryCtrl,
      _handleStartCtrl,
      _handleEndCtrl,
      _weightCtrl,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  /// 兜底默认值：优先用电脑端全局配置里该平台的真实值，取不到才落回
  /// `defaultRecordConfig` 的硬编码（以前直接把抖音接口猜成「随机」，
  /// 电脑端全局其实是 mobile，用户看到的信息是错的）。
  dynamic _defaultFor(String key) {
    final global = _globalFor(key);
    if (global != null) return global;
    switch (key) {
      case 'recorderType':
      case 'videoFormat':
      case 'formatName':
      case 'codecName':
      case 'source':
        return 'auto';
      case 'api':
        return (_isDouyin || _isTikTok) ? 'random' : 'auto';
      case 'quality':
        return defaultQualityFor(_provider);
      case 'cookieMode':
        return 'all';
      case 'debugLevel':
        return 'none';
      case 'useServerTimestamp':
        return true;
      case 'segmentOnTitleChange':
      case 'convert2Mp4':
      case 'useM3U8Proxy':
      case 'doubleScreen':
      case 'saveCover':
      case 'disableProvideCommentsWhenRecording':
      case 'saveGiftDanma':
      case 'saveSCDanma':
      case 'saveDanmaStats2DB':
        return false;
      default:
        return null;
    }
  }

  /// 字段当前应显示/生效的值：取消「全局」用自己的值，跟随全局用全局真值。
  dynamic _val(String key) {
    if (_customized.contains(key)) {
      return _values.containsKey(key) ? _values[key] : _defaultFor(key);
    }
    final global = _globalFor(key);
    if (global != null) return global;
    return _values.containsKey(key) ? _values[key] : _defaultFor(key);
  }

  bool _follow(String key) => !_customized.contains(key);

  void _setFollow(String key, bool follow) {
    setState(() {
      if (follow) {
        _customized.remove(key);
      } else {
        _customized.add(key);
        // 取消「全局」时从电脑端真实生效值起步，避免一改就悄悄换成
        // defaultRecordConfig 里的旧默认（例如 douyin.api 从 mobile 变 web）。
        final global = _globalFor(key);
        if (global != null) _values[key] = global;
      }
    });
  }

  void _setVal(String key, dynamic value) =>
      setState(() => _values[key] = value);

  Future<void> _pick(String key, String title, List<ConfigOption> options) {
    return showConfigOptionPicker(
      context,
      title: title,
      options: options,
      current: _val(key),
    ).then((picked) {
      if (picked != null) _setVal(key, picked);
    });
  }

  /// 解析结果是否缺关键字段：抖音 / TikTok 被风控时 owner、avatar、uid
  /// 会一起缺失（`extra.avatar` 为空），落库后卡片永久没头像。
  static bool _configIncomplete(Map<String, dynamic> config) {
    if (config['api'] == null) return true;
    final pid = (config['providerId'] ?? '').toString().toLowerCase();
    if (!pid.contains('douyin') && pid != 'tiktok') return false;
    final extra = config['extra'];
    final avatar = extra is Map
        ? (extra['avatar'] ?? '').toString().trim()
        : '';
    return avatar.isEmpty;
  }

  /// 解析链接 → 电脑端 `/recorder/manager/resolve` 返回的**完整配置**，
  /// 后续所有字段编辑都在这份配置上做，提交时整份下发（addModal 同款流程）。
  Future<void> _resolveUrl(String raw) async {
    final clean = raw.trim();
    if (clean.isEmpty) return;
    setState(() {
      _resolving = true;
      _resolveErr = null;
    });
    try {
      var config = await widget.controller.api.resolveRecorderConfig(clean);
      if (!mounted) return;
      if (config == null) {
        setState(() => _resolveErr = '无法识别该链接');
        return;
      }
      // 解析阶段就把字段取全，提交时不再补：电脑端 addModal 用的也是
      // `/recorder/manager/resolve` 这一份（39 项，含 api / extra.avatar）。
      // 抖音 web 解析偶发被风控，会返回一份没有 owner/avatar/uid 的残缺
      // 结果（同一链接下一次通常就有），这种情况当场重试一次，避免把
      // 空头像的房间带进库里。
      if (_configIncomplete(config)) {
        final again = await widget.controller.api.resolveRecorderConfig(clean);
        if (!mounted) return;
        if (again != null && !_configIncomplete(again)) config = again;
      }
      final cfg = config;
      final extra = cfg['extra'];
      final avatar = extra is Map ? extra['avatar']?.toString() : null;
      final owner = (cfg['remarks'] ?? '').toString();
      setState(() {
        _values
          ..clear()
          ..addAll(cfg);
        _customized.clear();
        final follow = cfg['noGlobalFollowFields'];
        if (follow is List) {
          for (final item in follow) {
            final key = item?.toString();
            if (key != null && key.isNotEmpty) _customized.add(key);
          }
        }
        _resolved = ResolvedChannel(
          providerId: (cfg['providerId'] ?? 'Bilibili').toString(),
          channelId: (cfg['channelId'] ?? '').toString(),
          owner: owner,
          sourceUrl: clean,
          uid: () {
            final raw = cfg['uid']?.toString().trim();
            return (raw == null || raw.isEmpty) ? null : raw;
          }(),
          avatar: (avatar != null && avatar.startsWith('http')) ? avatar : null,
        );
        _remarksCtrl.text = owner;
        _segmentCtrl.text = (cfg['segment'] ?? '').toString();
        _customHostCtrl.text = (cfg['customHost'] ?? '').toString();
        _titleKeywordsCtrl.text = (cfg['titleKeywords'] ?? '').toString();
        _cookieCtrl.text = (cfg['cookie'] ?? '').toString();
        _proxyCtrl.text = (cfg['proxy'] ?? '').toString();
        _qualityRetryCtrl.text = (cfg['qualityRetry'] ?? '').toString();
        _weightCtrl.text = (cfg['weight'] ?? '').toString();
        final handle = cfg['handleTime'];
        if (handle is List && handle.length >= 2) {
          _handleStartCtrl.text = handle[0]?.toString() ?? '';
          _handleEndCtrl.text = handle[1]?.toString() ?? '';
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _resolveErr = e.toString());
    } finally {
      if (mounted) setState(() => _resolving = false);
    }
  }

  /// B站 / 斗鱼没设录制账号时，电脑端会先弹一次「确认添加」（可勾不再提示）。
  /// 手机端没这个提示就加进去，画质/流地址过期行为会和电脑端加的不一样。
  Future<bool> _confirmAccountMissing() async {
    final providerId = _resolved?.providerId ?? '';
    final String key;
    final String content;
    if (providerId == 'Bilibili') {
      if ((_val('uid') ?? '').toString().trim().isNotEmpty) return true;
      key = 'recorder-bili-account';
      content =
          'B站录制高清画质需要设置账号，你可能尚未设置，尽可能使用小号，'
          '使用此功能默认需要你为可能的风控负责，是否继续？';
    } else if (providerId == 'DouYu') {
      if ((_val('uid') ?? '').toString().trim().isNotEmpty) return true;
      key = 'recorder-douyu-account';
      content =
          '斗鱼录制高清画质需要设置账号，未登录也可能导致流过期时间为五分钟。'
          '你可能尚未设置账号，是否继续？';
    } else {
      return true;
    }
    if (widget.controller.isDialogMuted(key)) return true;
    var muted = false;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: const Text('确认添加'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(content, style: const TextStyle(fontSize: 13)),
              const SizedBox(height: 10),
              InkWell(
                onTap: () => setLocal(() => muted = !muted),
                child: Row(
                  children: [
                    Icon(
                      muted
                          ? Icons.check_box_rounded
                          : Icons.check_box_outline_blank_rounded,
                      size: 18,
                      color: BaoTokens.of(ctx).ink2,
                    ),
                    const SizedBox(width: 6),
                    const Text('不再提示', style: TextStyle(fontSize: 13)),
                  ],
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('继续添加'),
            ),
          ],
        ),
      ),
    );
    if (ok == true && muted) {
      await widget.controller.muteDialog(key);
    }
    return ok == true;
  }

  Future<void> _submit() async {
    var target = _resolved;
    if (target == null) {
      final url = _urlCtrl.text.trim();
      if (url.isEmpty) {
        setState(() => _resolveErr = '请输入链接');
        return;
      }
      await _resolveUrl(url);
      target = _resolved;
      if (target == null) return;
    }

    // 防“假 mobile”：服务端 `getRoomInfo` 对 api=mobile / userHTML 且无 uid 的
    // 房间会静默改回 web（douyin_api.ts:511-516），App 里看不出任何异常，
    // 实际按 web 的接口和风控在跑。这里在提交前就拦住并说明怎么修。
    final pidCheck = target.providerId.toLowerCase();
    final pickedApi = _customized.contains('api') ? _val('api') : null;
    final uidForCheck = _customized.contains('uid')
        ? _val('uid')
        : (target.uid ?? _values['uid']);
    if ((pidCheck.contains('douyin') || pidCheck == 'tiktok') &&
        (pickedApi == 'mobile' || pickedApi == 'userHTML') &&
        (uidForCheck == null || uidForCheck.toString().trim().isEmpty)) {
      setState(() {
        _resolveErr = pickedApi == 'mobile'
            ? 'mobile 接口必须带 sec_uid，这条链接没解析到。改成「web 接口」，或换主播主页链接（含 sec_uid）再试，否则电脑端会自动退回 web。'
            : '用户 HTML 解析同样依赖 sec_uid，这条链接没有。改成「web 接口」或换带 sec_uid 的链接。';
      });
      return;
    }

    // 兜底：解析结果为空（旧状态残留 / 解析异常后再提交）时补一份全量。
    // 只发十几个字段会让服务端的 `api` 走「跟随全局」，抖音全局是 mobile
    // 时未开播就拿不到 avatar，卡片会没有头像。
    if (_values.isEmpty) {
      final keepRemarks = _remarksCtrl.text;
      final keepUrl = _urlCtrl.text.trim();
      await _resolveUrl(
        keepUrl.isEmpty
            ? (BaoLiveApiClient.liveUrlFor(
                    target.providerId,
                    target.channelId,
                  ) ??
                  keepUrl)
            : keepUrl,
      );
      if (mounted && keepRemarks.isNotEmpty) _remarksCtrl.text = keepRemarks;
      target = _resolved ?? target;
    }

    if (!await _confirmAccountMissing()) return;
    if (!mounted) return;

    setState(() => _submitting = true);
    try {
      // 电脑端 addModal：提交 resolve 出来的整份配置，只重算
      // noGlobalFollowFields（取消「全局」的字段）并覆盖几个房间级开关。
      final config = Map<String, dynamic>.from(_values)
        ..['providerId'] = target.providerId
        ..['channelId'] = target.channelId
        ..['remarks'] = _remarksCtrl.text.trim().isEmpty
            ? target.owner
            : _remarksCtrl.text.trim()
        ..['disableAutoCheck'] = !_autoRecord
        ..['sendToWebhook'] = _sendToWebhook
        ..['onlyAudio'] = _onlyAudio
        ..['liveStartNotification'] = _liveStartNotify
        ..['liveEndNotification'] = _liveEndNotify
        ..['chargeLiveNotification'] = _chargeLiveNotify
        ..['noGlobalFollowFields'] = _customized.toList();

      // 取消「全局」的字段用当前 UI 里的值（文本类以输入框为准）。
      for (final key in _customized) {
        final value = _val(key);
        if (value != null) config[key] = value;
      }

      // 抖音的 uid 是 sec_uid（`MS4wLjABAAAA...`），服务端 mobile 接口强依赖它：
      // 缺 uid 时 getRoomInfo 会把接口降级成 web（douyin_api.ts:511-516）。
      // 服务端对非 B站/斗鱼的 uid 恒取房间自身值，所以这份必须带上。
      final pid = target.providerId.toLowerCase();
      final secUid = target.uid;
      if ((pid.contains('douyin') || pid == 'tiktok') &&
          secUid != null &&
          secUid.isNotEmpty &&
          !_customized.contains('uid')) {
        config['uid'] = secUid;
      }

      void putText(
        String key,
        TextEditingController ctrl, {
        bool global = true,
      }) {
        if (global && !_customized.contains(key)) return;
        final text = ctrl.text.trim();
        if (text.isNotEmpty) config[key] = text;
      }

      putText('segment', _segmentCtrl);
      putText('customHost', _customHostCtrl);
      putText('cookie', _cookieCtrl);
      putText('proxy', _proxyCtrl);
      putText('titleKeywords', _titleKeywordsCtrl, global: false);
      final retry = int.tryParse(_qualityRetryCtrl.text.trim());
      if (_customized.contains('qualityRetry') && retry != null) {
        config['qualityRetry'] = retry;
      }
      final weight = int.tryParse(_weightCtrl.text.trim());
      if (weight != null) config['weight'] = weight;
      final start = _handleStartCtrl.text.trim();
      final end = _handleEndCtrl.text.trim();
      if (start.isNotEmpty || end.isNotEmpty) {
        config['handleTime'] = [
          start.isEmpty ? null : start,
          end.isEmpty ? null : end,
        ];
      }
      if (_isXhs && _redIdCtrl.text.trim().isNotEmpty) {
        final base = target.uid ?? target.channelId;
        config['uid'] = '$base-${_redIdCtrl.text.trim()}';
      }

      await widget.controller.api.addRecorder(config);
      await widget.controller.refreshAll(silent: true);
      if (!mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      Navigator.of(context).pop();
      showFlushToastOn(messenger, '已添加「${target.owner}」监控');
    } catch (e) {
      if (!mounted) return;
      setState(() => _resolveErr = e.toString());
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = BaoTokens.of(context);
    final resolved = _resolved;

    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.85,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                '添加直播间',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: t.ink1,
                ),
              ),
              if (_resolving)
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
          Flexible(
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ConfigTextRow(
                    title: '直播间链接',
                    controller: _urlCtrl,
                    hint: '输入后自动解析',
                    onSubmitted: _resolveUrl,
                  ),
                  Align(
                    alignment: Alignment.centerRight,
                    child: GestureDetector(
                      onTap: () => _resolveUrl(_urlCtrl.text),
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
                  if (_resolveErr != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Text(
                        _resolveErr!,
                        style: TextStyle(fontSize: 12, color: t.red),
                      ),
                    ),

                  if (resolved != null) ...[
                    _readonlyRow('主播名称', resolved.owner),
                    _readonlyRow('房间号', resolved.channelId),
                    if (_isXhs)
                      ConfigTextRow(
                        title: '小红书号',
                        controller: _redIdCtrl,
                        hint: '使用 Cookie 时必填（可选）',
                      ),
                    ConfigTextRow(
                      title: '备注',
                      controller: _remarksCtrl,
                      hint: '请输入备注（可选）',
                    ),
                    ConfigSwitchRow(
                      title: '自动录制',
                      value: _autoRecord,
                      onChanged: (v) => setState(() => _autoRecord = v),
                    ),
                    ConfigSwitchRow(
                      title: '发送至webhook',
                      value: _sendToWebhook,
                      onChanged: (v) => setState(() => _sendToWebhook = v),
                    ),

                    const ConfigGroupLabel(text: '文件'),
                    ConfigValueRow(
                      title: '录制器',
                      value:
                          optionLabel(
                            recorderTypeOptions,
                            _val('recorderType'),
                          ) ??
                          '自动',
                      followGlobal: _follow('recorderType'),
                      onFollowGlobal: (v) => _setFollow('recorderType', v),
                      onTap: () =>
                          _pick('recorderType', '录制器', recorderTypeOptions),
                    ),
                    ConfigValueRow(
                      title: '视频格式',
                      value:
                          optionLabel(
                            videoFormatOptions,
                            _val('videoFormat'),
                          ) ??
                          '自动',
                      followGlobal: _follow('videoFormat'),
                      onFollowGlobal: (v) => _setFollow('videoFormat', v),
                      onTap: () =>
                          _pick('videoFormat', '视频格式', videoFormatOptions),
                    ),
                    ConfigTextRow(
                      title: '分段',
                      controller: _segmentCtrl,
                      hint: '0 为不分段，默认按分钟，支持 B/KB/MB/GB',
                      followGlobal: _follow('segment'),
                      onFollowGlobal: (v) => _setFollow('segment', v),
                    ),
                    if (_isBili)
                      ConfigSwitchRow(
                        title: '标题变更时分段',
                        value: _val('segmentOnTitleChange') == true,
                        followGlobal: _follow('segmentOnTitleChange'),
                        onFollowGlobal: (v) =>
                            _setFollow('segmentOnTitleChange', v),
                        onChanged: (v) => _setVal('segmentOnTitleChange', v),
                      ),
                    ConfigSwitchRow(
                      title: '转封装为MP4',
                      value: _val('convert2Mp4') == true,
                      followGlobal: _follow('convert2Mp4'),
                      onFollowGlobal: (v) => _setFollow('convert2Mp4', v),
                      onChanged: (v) => _setVal('convert2Mp4', v),
                      hasBorder: false,
                    ),

                    const ConfigGroupLabel(text: '直播流'),
                    if (_isBili) ...[
                      _accountRow(),
                      _qualityRow(),
                      ConfigValueRow(
                        title: '流格式',
                        value:
                            optionLabel(
                              biliStreamFormatOptions,
                              _val('formatName'),
                            ) ??
                            '自动',
                        followGlobal: _follow('formatName'),
                        onFollowGlobal: (v) => _setFollow('formatName', v),
                        onTap: () =>
                            _pick('formatName', '流格式', biliStreamFormatOptions),
                      ),
                      ConfigValueRow(
                        title: '流编码',
                        value:
                            optionLabel(
                              biliStreamCodecOptions,
                              _val('codecName'),
                            ) ??
                            '自动',
                        followGlobal: _follow('codecName'),
                        onFollowGlobal: (v) => _setFollow('codecName', v),
                        onTap: () =>
                            _pick('codecName', '流编码', biliStreamCodecOptions),
                      ),
                      if (_val('formatName') != 'flv_only')
                        ConfigSwitchRow(
                          title: '避免hls自动分段',
                          value: _val('useM3U8Proxy') == true,
                          followGlobal: _follow('useM3U8Proxy'),
                          onFollowGlobal: (v) => _setFollow('useM3U8Proxy', v),
                          onChanged: (v) => _setVal('useM3U8Proxy', v),
                        ),
                      ConfigTextRow(
                        title: '自定义Host',
                        controller: _customHostCtrl,
                        hint: '例如：cn-jsyz-ct-03-32.bilivideo.com',
                        followGlobal: _follow('customHost'),
                        onFollowGlobal: (v) => _setFollow('customHost', v),
                      ),
                    ] else if (_isDouyu) ...[
                      _qualityRow(),
                      ConfigValueRow(
                        title: '线路',
                        value:
                            optionLabel(douyuSourceOptions, _val('source')) ??
                            '自动',
                        followGlobal: _follow('source'),
                        onFollowGlobal: (v) => _setFollow('source', v),
                        onTap: () => _pick('source', '线路', douyuSourceOptions),
                      ),
                      ConfigValueRow(
                        title: '请求接口',
                        value:
                            optionLabel(douyuApiOptions, _val('api')) ?? '自动',
                        followGlobal: _follow('api'),
                        onFollowGlobal: (v) => _setFollow('api', v),
                        onTap: () => _pick('api', '请求接口', douyuApiOptions),
                      ),
                      ConfigValueRow(
                        title: '流编码',
                        value:
                            optionLabel(
                              douyuStreamCodecOptions,
                              _val('codecName'),
                            ) ??
                            '自动',
                        followGlobal: _follow('codecName'),
                        onFollowGlobal: (v) => _setFollow('codecName', v),
                        onTap: () =>
                            _pick('codecName', '流编码', douyuStreamCodecOptions),
                      ),
                      _accountRow(),
                    ] else if (_isHuya) ...[
                      _qualityRow(),
                      ConfigValueRow(
                        title: '流格式',
                        value:
                            optionLabel(
                              douyinStreamFormatOptions,
                              _val('formatName'),
                            ) ??
                            '自动',
                        followGlobal: _follow('formatName'),
                        onFollowGlobal: (v) => _setFollow('formatName', v),
                        onTap: () => _pick(
                          'formatName',
                          '流格式',
                          douyinStreamFormatOptions,
                        ),
                      ),
                      ConfigValueRow(
                        title: '线路',
                        value:
                            optionLabel(huyaSourceOptions, _val('source')) ??
                            '自动',
                        followGlobal: _follow('source'),
                        onFollowGlobal: (v) => _setFollow('source', v),
                        onTap: () => _pick('source', '线路', huyaSourceOptions),
                      ),
                      ConfigValueRow(
                        title: '请求接口',
                        value: optionLabel(huyaApiOptions, _val('api')) ?? '自动',
                        followGlobal: _follow('api'),
                        onFollowGlobal: (v) => _setFollow('api', v),
                        onTap: () => _pick('api', '请求接口', huyaApiOptions),
                      ),
                    ] else if (_isDouyin || _isTikTok) ...[
                      _qualityRow(),
                      ConfigValueRow(
                        title: '流格式',
                        value:
                            optionLabel(
                              douyinStreamFormatOptions,
                              _val('formatName'),
                            ) ??
                            '自动',
                        followGlobal: _follow('formatName'),
                        onFollowGlobal: (v) => _setFollow('formatName', v),
                        onTap: () => _pick(
                          'formatName',
                          '流格式',
                          douyinStreamFormatOptions,
                        ),
                      ),
                      if (_isTikTok)
                        ConfigValueRow(
                          title: '流编码',
                          value:
                              optionLabel(
                                biliStreamCodecOptions,
                                _val('codecName'),
                              ) ??
                              '自动',
                          followGlobal: _follow('codecName'),
                          onFollowGlobal: (v) => _setFollow('codecName', v),
                          onTap: () =>
                              _pick('codecName', '流编码', biliStreamCodecOptions),
                        ),
                      ConfigValueRow(
                        title: '请求接口',
                        value:
                            optionLabel(
                              _isTikTok ? tiktokApiOptions : douyinApiOptions,
                              _val('api'),
                            ) ??
                            '随机',
                        followGlobal: _follow('api'),
                        onFollowGlobal: (v) => _setFollow('api', v),
                        onTap: () => _pick(
                          'api',
                          '请求接口',
                          _isTikTok ? tiktokApiOptions : douyinApiOptions,
                        ),
                      ),
                      ConfigTextRow(
                        title: 'Cookie',
                        controller: _cookieCtrl,
                        hint: _isTikTok
                            ? '遇到风控时可填写 TikTok Cookie'
                            : '用于自动监听直播间',
                        obscure: true,
                        followGlobal: _follow('cookie'),
                        onFollowGlobal: (v) => _setFollow('cookie', v),
                      ),
                      if (_isDouyin) ...[
                        ConfigValueRow(
                          title: 'Cookie模式',
                          value:
                              optionLabel(
                                douyinCookieModeOptions,
                                _val('cookieMode'),
                              ) ??
                              '全部',
                          followGlobal: _follow('cookieMode'),
                          onFollowGlobal: (v) => _setFollow('cookieMode', v),
                          onTap: () => _pick(
                            'cookieMode',
                            'Cookie模式',
                            douyinCookieModeOptions,
                          ),
                        ),
                        ConfigSwitchRow(
                          title: '双屏直播流',
                          value: _val('doubleScreen') == true,
                          followGlobal: _follow('doubleScreen'),
                          onFollowGlobal: (v) => _setFollow('doubleScreen', v),
                          onChanged: (v) => _setVal('doubleScreen', v),
                        ),
                      ],
                      if (_isTikTok)
                        ConfigTextRow(
                          title: '代理',
                          controller: _proxyCtrl,
                          hint: '例如：http://127.0.0.1:7890',
                          followGlobal: _follow('proxy'),
                          onFollowGlobal: (v) => _setFollow('proxy', v),
                        ),
                    ] else
                      _qualityRow(),

                    if (!_isXhs)
                      ConfigTextRow(
                        title: '禁止标题关键词',
                        controller: _titleKeywordsCtrl,
                        hint: '例如：回放,录播,重播 或 /回放|录播/i',
                      ),
                    ConfigSwitchRow(
                      title: '只录制音频',
                      value: _onlyAudio,
                      onChanged: (v) => setState(() => _onlyAudio = v),
                    ),
                    if (!_isXhs)
                      ConfigTextRow(
                        title: '流匹配重试次数',
                        controller: _qualityRetryCtrl,
                        hint: '默认 0，-1 为强制匹配',
                        followGlobal: _follow('qualityRetry'),
                        onFollowGlobal: (v) => _setFollow('qualityRetry', v),
                      ),
                    ConfigTextRow(
                      title: '监控开始时间',
                      controller: _handleStartCtrl,
                      hint: '例如 00:00:00，留空不限制',
                    ),
                    ConfigTextRow(
                      title: '监控结束时间',
                      controller: _handleEndCtrl,
                      hint: '例如 08:00:00',
                      hasBorder: false,
                    ),

                    const ConfigGroupLabel(text: '其他'),
                    ConfigSwitchRow(
                      title: '录制开始通知',
                      value: _liveStartNotify,
                      onChanged: (v) => setState(() => _liveStartNotify = v),
                    ),
                    ConfigSwitchRow(
                      title: '录制结束通知',
                      value: _liveEndNotify,
                      onChanged: (v) => setState(() => _liveEndNotify = v),
                    ),
                    ConfigSwitchRow(
                      title: '付费直播推送',
                      value: _chargeLiveNotify,
                      onChanged: (v) => setState(() => _chargeLiveNotify = v),
                    ),
                    ConfigTextRow(
                      title: '展示权重',
                      controller: _weightCtrl,
                      hint: '值越大显示越靠前，默认 10',
                    ),
                    ConfigValueRow(
                      title: '调试模式',
                      value:
                          optionLabel(
                            recorderDebugLevelOptions,
                            _val('debugLevel'),
                          ) ??
                          '关闭',
                      followGlobal: _follow('debugLevel'),
                      onFollowGlobal: (v) => _setFollow('debugLevel', v),
                      onTap: () => _pick(
                        'debugLevel',
                        '调试模式',
                        recorderDebugLevelOptions,
                      ),
                    ),
                    ConfigSwitchRow(
                      title: '保存封面',
                      value: _val('saveCover') == true,
                      followGlobal: _follow('saveCover'),
                      onFollowGlobal: (v) => _setFollow('saveCover', v),
                      onChanged: (v) => _setVal('saveCover', v),
                      hasBorder: false,
                    ),

                    const ConfigGroupLabel(text: '弹幕'),
                    ConfigSwitchRow(
                      title: '弹幕录制',
                      value:
                          _val('disableProvideCommentsWhenRecording') != true,
                      followGlobal: _follow(
                        'disableProvideCommentsWhenRecording',
                      ),
                      onFollowGlobal: (v) =>
                          _setFollow('disableProvideCommentsWhenRecording', v),
                      onChanged: (v) =>
                          _setVal('disableProvideCommentsWhenRecording', !v),
                    ),
                    ConfigSwitchRow(
                      title: '保存礼物',
                      value: _val('saveGiftDanma') == true,
                      followGlobal: _follow('saveGiftDanma'),
                      onFollowGlobal: (v) => _setFollow('saveGiftDanma', v),
                      onChanged: (v) => _setVal('saveGiftDanma', v),
                    ),
                    ConfigSwitchRow(
                      title: '高能弹幕(SC)',
                      value: _val('saveSCDanma') == true,
                      followGlobal: _follow('saveSCDanma'),
                      onFollowGlobal: (v) => _setFollow('saveSCDanma', v),
                      onChanged: (v) => _setVal('saveSCDanma', v),
                    ),
                    ConfigSwitchRow(
                      title: '服务端时间戳',
                      value: _val('useServerTimestamp') == true,
                      followGlobal: _follow('useServerTimestamp'),
                      onFollowGlobal: (v) =>
                          _setFollow('useServerTimestamp', v),
                      onChanged: (v) => _setVal('useServerTimestamp', v),
                    ),
                    ConfigSwitchRow(
                      title: '弹幕统计入库',
                      value: _val('saveDanmaStats2DB') == true,
                      followGlobal: _follow('saveDanmaStats2DB'),
                      onFollowGlobal: (v) => _setFollow('saveDanmaStats2DB', v),
                      onChanged: (v) => _setVal('saveDanmaStats2DB', v),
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
            rightLabel: '确认',
            onRightTap: _submitting ? null : _submit,
            topBorder: true,
            bottomBorder: false,
            verticalPadding: 14,
            busySide: _submitting ? 1 : null,
          ),
        ],
      ),
    );
  }

  Widget _readonlyRow(String label, String value) {
    final t = BaoTokens.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 14),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: t.line, width: 1)),
      ),
      child: Row(
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w500,
              color: t.ink1,
            ),
          ),
          const Spacer(),
          Flexible(
            child: Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 13, color: t.ink3),
            ),
          ),
        ],
      ),
    );
  }

  Widget _qualityRow() {
    final options = qualityOptionsFor(_provider);
    return ConfigValueRow(
      title: '画质',
      value: optionLabel(options, _val('quality')) ?? '默认',
      followGlobal: _follow('quality'),
      onFollowGlobal: (v) => _setFollow('quality', v),
      onTap: () => _pick('quality', '画质', options),
    );
  }

  /// B站 / 斗鱼录制账号（对齐桌面端 `config.uid`）。
  Widget _accountRow() {
    final users = _isDouyu
        ? widget.controller.douyuUsers
        : widget.controller.biliUsers;
    final options = <ConfigOption>[
      ('无', ''),
      for (final u in users) ('${u.name}(${u.uid})', u.uid),
    ];
    final current = _val('uid');
    return ConfigValueRow(
      title: _isDouyu ? '账号' : '录制账号',
      value: optionLabel(options, current) ?? '无',
      followGlobal: _follow('uid'),
      onFollowGlobal: (v) => _setFollow('uid', v),
      onTap: () async {
        final picked = await showConfigOptionPicker(
          context,
          title: _isDouyu ? '账号' : '录制账号',
          options: options,
          current: current,
        );
        if (picked == null) return;
        setState(() {
          if (picked == '') {
            _values.remove('uid');
          } else {
            _values['uid'] = picked;
          }
        });
      },
    );
  }
}
