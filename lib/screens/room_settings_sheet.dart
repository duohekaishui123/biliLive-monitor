import 'dart:async';
import 'package:flutter/material.dart';

import '../models/baolive_models.dart';
import '../services/baolive_controller.dart';
import '../theme/flush_theme.dart';
import '../widgets/flush_primitives.dart';
import 'recorder_options.dart';

/// 直播间设置（编辑）弹窗：分组、字段与「全局」勾选完全对齐电脑端
/// `Recorder/components/addModal.vue`（文件 / 直播流 / 其他 / 弹幕）。
///
/// 关键点：电脑端每个可跟随字段右侧都有一个「全局」勾选框，保存时把**未勾选**
/// 的字段写入 `noGlobalFollowFields`，服务端 `RecorderConfig.get()` 只有看到
/// 这个数组里出现该字段，才会采用房间级的值。旧版安卓只提交字段值、从不写
/// `noGlobalFollowFields`，服务端仍按全局配置取值，于是电脑端「改了没反应」。
/// 本弹窗保存时统一提交该数组与全量字段，保证与电脑端一致。
Future<void> openRoomSettingsSheet({
  required BuildContext context,
  required BaoLiveController controller,
  required RecorderItem room,
}) {
  return showFlushBottomSheet<void>(
    context: context,
    builder: (ctx) => RoomSettingsSheet(controller: controller, room: room),
  );
}

class RoomSettingsSheet extends StatefulWidget {
  const RoomSettingsSheet({
    super.key,
    required this.controller,
    required this.room,
  });

  final BaoLiveController controller;
  final RecorderItem room;

  @override
  State<RoomSettingsSheet> createState() => _RoomSettingsSheetState();
}

class _RoomSettingsSheetState extends State<RoomSettingsSheet> {
  bool _loading = true;
  bool _saving = false;

  /// `GET /recorder/:id` 返回的合并配置（已按全局配置解析出的生效值）。
  Map<String, dynamic> _cfg = <String, dynamic>{};

  /// 不跟随全局的字段，对应服务端 `noGlobalFollowFields`。
  final Set<String> _customized = <String>{};

  final _segmentCtrl = TextEditingController();
  final _customHostCtrl = TextEditingController();
  final _titleKeywordsCtrl = TextEditingController();
  final _cookieCtrl = TextEditingController();
  final _proxyCtrl = TextEditingController();
  final _qualityRetryCtrl = TextEditingController();
  final _handleStartCtrl = TextEditingController();
  final _handleEndCtrl = TextEditingController();
  final _weightCtrl = TextEditingController();
  final _redIdCtrl = TextEditingController();

  bool _autoRecord = true;
  bool _sendToWebhook = false;
  bool _onlyAudio = false;
  bool _notifyStart = true;
  bool _notifyEnd = false;
  bool _chargeNotify = true;
  bool _fixingUid = false;

  String get _provider => widget.room.providerId.toLowerCase();
  bool get _isBili => _provider.contains('bili');
  bool get _isDouyu => _provider.contains('douyu');
  bool get _isHuya => _provider.contains('huya');
  bool get _isDouyin => _provider.contains('douyin');
  bool get _isTikTok => _provider.contains('tiktok');
  bool get _isXhs => _provider.contains('xhs');

  @override
  void initState() {
    super.initState();
    unawaited(widget.controller.loadGlobalDefaults());
    unawaited(_load());
  }

  @override
  void dispose() {
    for (final c in [
      _segmentCtrl,
      _customHostCtrl,
      _titleKeywordsCtrl,
      _cookieCtrl,
      _proxyCtrl,
      _qualityRetryCtrl,
      _handleStartCtrl,
      _handleEndCtrl,
      _weightCtrl,
      _redIdCtrl,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  static String _asText(dynamic value) {
    if (value == null) return '';
    if (value is num) {
      return value % 1 == 0 ? value.toInt().toString() : '$value';
    }
    return value.toString();
  }

  /// 该字段「跟随全局」时电脑端真正生效的值（读 `GET /config` 的 recorder 段，
  /// 与服务端 `RecorderConfig.get()` 的取值表一致）。
  dynamic _globalFor(String key) =>
      widget.controller.globalDefaults.valueFor(key, widget.room.providerId);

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
      default:
        return null;
    }
  }

  dynamic _val(String key) {
    if (_customized.contains(key)) {
      return _cfg.containsKey(key) ? _cfg[key] : _defaultFor(key);
    }
    final global = _globalFor(key);
    if (global != null) return global;
    return _cfg.containsKey(key) ? _cfg[key] : _defaultFor(key);
  }

  bool _follow(String key) => !_customized.contains(key);

  void _setFollow(String key, bool follow) {
    setState(() {
      if (follow) {
        _customized.remove(key);
      } else {
        _customized.add(key);
        // 取消「全局」时以电脑端真实生效值起步（而不是房间配置里那份
        // 早已失效的默认值），避免一保存就悄悄改掉接口/画质。
        final global = _globalFor(key);
        if (global != null) _cfg[key] = global;
      }
    });
  }

  void _setVal(String key, dynamic value) => setState(() => _cfg[key] = value);

  Future<void> _load() async {
    try {
      final cfg = await widget.controller.api.getRecorderConfig(widget.room.id);
      if (!mounted) return;
      final customized = <String>{};
      final rawFollow = cfg['noGlobalFollowFields'];
      if (rawFollow is List) {
        for (final item in rawFollow) {
          final key = item?.toString();
          if (key != null && key.isNotEmpty) customized.add(key);
        }
      }
      final weight = cfg['weight'];
      final handle = cfg['handleTime'];
      setState(() {
        _cfg = Map<String, dynamic>.from(cfg);
        _customized
          ..clear()
          ..addAll(customized);
        _autoRecord = cfg['disableAutoCheck'] != true;
        _sendToWebhook = cfg['sendToWebhook'] == true;
        _onlyAudio = cfg['onlyAudio'] == true;
        // 电脑端 `defaultRecordConfig.liveStartNotification` 是 false，
        // 老房间没这个键时同样按“关”显示，避免两端判断不一致。
        _notifyStart = cfg['liveStartNotification'] == true;
        _notifyEnd = cfg['liveEndNotification'] == true;
        _chargeNotify = cfg['chargeLiveNotification'] != false;
        _segmentCtrl.text = _asText(cfg['segment']);
        _customHostCtrl.text = _asText(cfg['customHost']);
        _titleKeywordsCtrl.text = _asText(cfg['titleKeywords']);
        _cookieCtrl.text = _asText(cfg['cookie']);
        _proxyCtrl.text = _asText(cfg['proxy']);
        _qualityRetryCtrl.text = _asText(cfg['qualityRetry']);
        _weightCtrl.text = _asText(weight ?? 10);
        if (handle is List && handle.length >= 2) {
          _handleStartCtrl.text = _asText(handle[0]);
          _handleEndCtrl.text = _asText(handle[1]);
        }
        if (_isXhs) {
          final uid = _asText(cfg['uid']);
          final idx = uid.indexOf('-');
          _redIdCtrl.text = idx >= 0 ? uid.substring(idx + 1) : '';
        }
      });
      widget.controller.setRoomLiveNotifyCached(widget.room.id, _notifyStart);
    } catch (e) {
      if (mounted) showFlushToast(context, '读取房间配置失败：$e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// 当前配置看起来是 mobile / userHTML，但房间没有 sec_uid → 电脑端会静默走 web。
  bool get _mobileNeedsUid {
    final api = _val('api')?.toString();
    if (api != 'mobile' && api != 'userHTML') return false;
    return _asText(_val('uid')).trim().isEmpty;
  }

  /// 让电脑端重新解析一次房间链接拿 sec_uid，再 PUT 回这个房间。
  /// 请求由电脑端发出（客户端不直连抖音），且只在用户点按这一刻触发一次。
  Future<void> _fillSecUid() async {
    if (_fixingUid) return;
    final url = widget.room.channelUrl.trim();
    if (url.isEmpty) {
      showFlushToast(context, '这个房间没有房间链接，无法自动补 sec_uid');
      return;
    }
    setState(() => _fixingUid = true);
    try {
      final res = await widget.controller.api.resolveChannel(url);
      final uid = (res?.uid ?? '').trim();
      if (uid.isEmpty) {
        if (!mounted) return;
        setState(() => _fixingUid = false);
        showFlushToast(context, '电脑端这次没解析出 sec_uid，可以换成主播主页链接再试');
        return;
      }
      await widget.controller.api.updateRecorder(widget.room.id, {'uid': uid});
      if (!mounted) return;
      setState(() {
        _cfg['uid'] = uid;
        _fixingUid = false;
      });
      showFlushToast(context, '已把 sec_uid 写回电脑端');
      unawaited(widget.controller.refreshAll(silent: true));
    } catch (e) {
      if (!mounted) return;
      setState(() => _fixingUid = false);
      showFlushToast(context, '补 sec_uid 失败：$e');
    }
  }

  Future<void> _pick(
    String key,
    String title,
    List<ConfigOption> options,
  ) async {
    // 仍在跟随全局时这一行是禁用态（ConfigValueRow 的 onTap 为 null），
    // 但设置页里还有从别处触发的路径，这里给个明确反馈，避免“点了没反应”。
    if (_follow(key)) {
      showFlushToast(context, '这项还跟随全局设置，请先关掉右侧「全局」开关');
      return;
    }
    final picked = await showConfigOptionPicker(
      context,
      title: title,
      options: options,
      current: _val(key),
    );
    if (picked != null) _setVal(key, picked);
  }

  Future<void> _pickAccount() async {
    if (_follow('uid')) {
      showFlushToast(context, '账号还跟随全局设置，请先关掉右侧「全局」开关');
      return;
    }
    final users = _isDouyu
        ? widget.controller.douyuUsers
        : widget.controller.biliUsers;
    final options = <ConfigOption>[
      ('无', ''),
      for (final u in users) ('${u.name}(${u.uid})', u.uid),
    ];
    final picked = await showConfigOptionPicker(
      context,
      title: '录制账号',
      options: options,
      current: _val('uid'),
    );
    if (picked == null) return;
    setState(() => _cfg['uid'] = picked == '' ? null : picked);
  }

  /// 组装与电脑端 `recorderApi.update(id, { id, ...config })` 一致的请求体。
  Map<String, dynamic> _buildBody() {
    final body = <String, dynamic>{};

    // 基础
    body['disableAutoCheck'] = !_autoRecord;
    body['sendToWebhook'] = _sendToWebhook;
    body['onlyAudio'] = _onlyAudio;
    body['liveStartNotification'] = _notifyStart;
    body['liveEndNotification'] = _notifyEnd;
    if (_isBili) body['chargeLiveNotification'] = _chargeNotify;

    final weight = int.tryParse(_weightCtrl.text.trim());
    if (weight != null) body['weight'] = weight;

    if (_autoRecord) {
      final start = _handleStartCtrl.text.trim();
      final end = _handleEndCtrl.text.trim();
      body['handleTime'] = [
        start.isEmpty ? null : start,
        end.isEmpty ? null : end,
      ];
    }

    // 文件
    body['recorderType'] = _val('recorderType');
    body['videoFormat'] = _val('videoFormat');
    final segment = _segmentCtrl.text.trim();
    if (segment.isNotEmpty) {
      body['segment'] = int.tryParse(segment) ?? segment;
    }
    if (_isBili) {
      body['segmentOnTitleChange'] = _val('segmentOnTitleChange') == true;
    }
    body['convert2Mp4'] = _val('convert2Mp4') == true;

    // 直播流
    body['quality'] = _val('quality');
    body['formatName'] = _val('formatName');
    body['codecName'] = _val('codecName');
    body['api'] = _val('api');
    body['source'] = _val('source');
    body['useM3U8Proxy'] = _val('useM3U8Proxy') == true;
    body['doubleScreen'] = _val('doubleScreen') == true;
    body['cookieMode'] = _val('cookieMode');
    body['customHost'] = _customHostCtrl.text.trim();
    body['cookie'] = _cookieCtrl.text.trim();
    body['proxy'] = _proxyCtrl.text.trim();
    body['titleKeywords'] = _titleKeywordsCtrl.text.trim();

    final retry = int.tryParse(_qualityRetryCtrl.text.trim());
    if (retry != null) {
      body['qualityRetry'] = retry;
    } else if (_val('qualityRetry') != null) {
      body['qualityRetry'] = _val('qualityRetry');
    }

    if (_isBili || _isDouyu) {
      final uid = _val('uid');
      if (uid != null) body['uid'] = uid;
    } else if (_isXhs) {
      // 小红书以 `房间号-小红书号` 的形式存 uid（对齐桌面端 xhsRedId 计算属性）。
      final redId = _redIdCtrl.text.trim();
      final roomId = widget.room.channelId.isNotEmpty
          ? widget.room.channelId
          : _asText(_cfg['channelId']);
      body['uid'] = redId.isEmpty ? roomId : '$roomId-$redId';
    }

    // 弹幕
    body['disableProvideCommentsWhenRecording'] =
        _val('disableProvideCommentsWhenRecording') == true;
    body['saveGiftDanma'] = _val('saveGiftDanma') == true;
    body['saveSCDanma'] = _val('saveSCDanma') == true;
    body['useServerTimestamp'] = _val('useServerTimestamp') != false;
    body['saveDanmaStats2DB'] = _val('saveDanmaStats2DB') == true;

    // 其他
    body['saveCover'] = _val('saveCover') == true;
    body['debugLevel'] = (_val('debugLevel') ?? 'none').toString();

    // 「全局」未勾选的字段必须写进该数组，否则服务端继续用全局配置。
    final follow = _customized.toList()..sort();
    body['noGlobalFollowFields'] = follow;
    return body;
  }

  Future<void> _save() async {
    if (_saving || _loading) return;
    setState(() => _saving = true);
    try {
      await widget.controller.api.putRecorderConfig(
        widget.room.id,
        _buildBody(),
      );
      widget.controller.setRoomLiveNotifyCached(widget.room.id, _notifyStart);
      await widget.controller.refreshAll(silent: true);
      if (!mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      Navigator.of(context).pop();
      showFlushToastOn(messenger, '已保存，电脑端同步生效');
    } catch (e) {
      if (mounted) showFlushToast(context, '保存失败：$e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = BaoTokens.of(context);

    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.86,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '${widget.room.ownerName} · 直播间设置',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: t.ink1,
                  ),
                ),
              ),
              Text(
                [
                  widget.room.platformLabel,
                  if (widget.room.channelId.isNotEmpty) widget.room.channelId,
                ].join(' · '),
                style: TextStyle(fontSize: 12, color: t.ink3),
              ),
            ],
          ),
          const SizedBox(height: 4),

          if (_loading)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 48),
              child: Center(
                child: SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 1.8),
                ),
              ),
            )
          else
            Flexible(
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _readonlyRow('房间号', widget.room.channelId),
                    _readonlyRow('备注', _asText(_cfg['remarks'])),
                    ConfigSwitchRow(
                      title: '自动录制',
                      value: _autoRecord,
                      onChanged: (v) => setState(() => _autoRecord = v),
                    ),
                    ConfigSwitchRow(
                      title: '发送至webhook',
                      value: _sendToWebhook,
                      hasBorder: false,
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
                    ..._streamRows(),

                    if (!_isXhs)
                      ConfigTextRow(
                        title: '禁止标题关键词',
                        controller: _titleKeywordsCtrl,
                        hint: '例如：回放,录播,重播 或 /回放|录播/i',
                      ),
                    if (_isBili || _isDouyu)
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
                        hasBorder: !_autoRecord,
                      ),
                    if (_autoRecord)
                      ConfigTextRow(
                        title: '监控开始时间',
                        controller: _handleStartCtrl,
                        hint: '例如 00:00:00，留空不限制',
                      ),
                    if (_autoRecord)
                      ConfigTextRow(
                        title: '监控结束时间',
                        controller: _handleEndCtrl,
                        hint: '例如 08:00:00',
                        hasBorder: false,
                      ),

                    const ConfigGroupLabel(text: '其他'),
                    if (_autoRecord)
                      ConfigSwitchRow(
                        title: '录制开始通知',
                        value: _notifyStart,
                        onChanged: (v) => setState(() => _notifyStart = v),
                      ),
                    if (_autoRecord)
                      ConfigSwitchRow(
                        title: '录制结束通知',
                        value: _notifyEnd,
                        onChanged: (v) => setState(() => _notifyEnd = v),
                      ),
                    if (_autoRecord && _isBili)
                      ConfigSwitchRow(
                        title: '付费直播推送',
                        value: _chargeNotify,
                        onChanged: (v) => setState(() => _chargeNotify = v),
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
                    if (!_isXhs)
                      ConfigSwitchRow(
                        title: '保存封面',
                        value: _val('saveCover') == true,
                        followGlobal: _follow('saveCover'),
                        onFollowGlobal: (v) => _setFollow('saveCover', v),
                        onChanged: (v) => _setVal('saveCover', v),
                        hasBorder: false,
                      ),

                    if (!_isXhs) ...[
                      const ConfigGroupLabel(text: '弹幕'),
                      ConfigSwitchRow(
                        title: '弹幕录制',
                        value:
                            _val('disableProvideCommentsWhenRecording') != true,
                        followGlobal: _follow(
                          'disableProvideCommentsWhenRecording',
                        ),
                        onFollowGlobal: (v) => _setFollow(
                          'disableProvideCommentsWhenRecording',
                          v,
                        ),
                        onChanged: (v) =>
                            _setVal('disableProvideCommentsWhenRecording', !v),
                      ),
                      if (_val('disableProvideCommentsWhenRecording') != true &&
                          !_isTikTok)
                        ConfigSwitchRow(
                          title: '保存礼物',
                          value: _val('saveGiftDanma') == true,
                          followGlobal: _follow('saveGiftDanma'),
                          onFollowGlobal: (v) => _setFollow('saveGiftDanma', v),
                          onChanged: (v) => _setVal('saveGiftDanma', v),
                        ),
                      if (_val('disableProvideCommentsWhenRecording') != true &&
                          (_isBili || _isDouyu))
                        ConfigSwitchRow(
                          title: '高能弹幕(SC)',
                          value: _val('saveSCDanma') == true,
                          followGlobal: _follow('saveSCDanma'),
                          onFollowGlobal: (v) => _setFollow('saveSCDanma', v),
                          onChanged: (v) => _setVal('saveSCDanma', v),
                        ),
                      if (_val('disableProvideCommentsWhenRecording') != true &&
                          !_isHuya &&
                          !_isTikTok)
                        ConfigSwitchRow(
                          title: '服务端时间戳',
                          value: _val('useServerTimestamp') != false,
                          followGlobal: _follow('useServerTimestamp'),
                          onFollowGlobal: (v) =>
                              _setFollow('useServerTimestamp', v),
                          onChanged: (v) => _setVal('useServerTimestamp', v),
                        ),
                      if (_val('disableProvideCommentsWhenRecording') != true)
                        ConfigSwitchRow(
                          title: '弹幕统计入库',
                          value: _val('saveDanmaStats2DB') == true,
                          followGlobal: _follow('saveDanmaStats2DB'),
                          onFollowGlobal: (v) =>
                              _setFollow('saveDanmaStats2DB', v),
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
            rightLabel: _saving ? '保存中…' : '保存',
            onRightTap: (_saving || _loading) ? null : _save,
            topBorder: true,
            bottomBorder: false,
            verticalPadding: 14,
            busySide: _saving ? 1 : null,
          ),
        ],
      ),
    );
  }

  /// 直播流分组：按平台对齐电脑端 addModal 的字段与顺序。
  List<Widget> _streamRows() {
    if (_isBili) {
      return [
        _accountRow(),
        _qualityRow(),
        ConfigValueRow(
          title: '流格式',
          value:
              optionLabel(biliStreamFormatOptions, _val('formatName')) ?? '自动',
          followGlobal: _follow('formatName'),
          onFollowGlobal: (v) => _setFollow('formatName', v),
          onTap: () => _pick('formatName', '流格式', biliStreamFormatOptions),
        ),
        ConfigValueRow(
          title: '流编码',
          value: optionLabel(biliStreamCodecOptions, _val('codecName')) ?? '自动',
          followGlobal: _follow('codecName'),
          onFollowGlobal: (v) => _setFollow('codecName', v),
          onTap: () => _pick('codecName', '流编码', biliStreamCodecOptions),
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
      ];
    }
    if (_isDouyu) {
      return [
        _qualityRow(),
        ConfigValueRow(
          title: '线路',
          value: optionLabel(douyuSourceOptions, _val('source')) ?? '自动',
          followGlobal: _follow('source'),
          onFollowGlobal: (v) => _setFollow('source', v),
          onTap: () => _pick('source', '线路', douyuSourceOptions),
        ),
        ConfigValueRow(
          title: '请求接口',
          value: optionLabel(douyuApiOptions, _val('api')) ?? '自动',
          followGlobal: _follow('api'),
          onFollowGlobal: (v) => _setFollow('api', v),
          onTap: () => _pick('api', '请求接口', douyuApiOptions),
        ),
        if (_val('api') != 'oldAPI')
          ConfigValueRow(
            title: '流编码',
            value:
                optionLabel(douyuStreamCodecOptions, _val('codecName')) ?? '自动',
            followGlobal: _follow('codecName'),
            onFollowGlobal: (v) => _setFollow('codecName', v),
            onTap: () => _pick('codecName', '流编码', douyuStreamCodecOptions),
          ),
        _accountRow(),
      ];
    }
    if (_isHuya) {
      return [
        _qualityRow(),
        ConfigValueRow(
          title: '流格式',
          value:
              optionLabel(douyinStreamFormatOptions, _val('formatName')) ??
              '自动',
          followGlobal: _follow('formatName'),
          onFollowGlobal: (v) => _setFollow('formatName', v),
          onTap: () => _pick('formatName', '流格式', douyinStreamFormatOptions),
        ),
        ConfigValueRow(
          title: '线路',
          value: optionLabel(huyaSourceOptions, _val('source')) ?? '自动',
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
      ];
    }
    if (_isDouyin || _isTikTok) {
      return [
        _qualityRow(),
        ConfigValueRow(
          title: '流格式',
          value:
              optionLabel(douyinStreamFormatOptions, _val('formatName')) ??
              '自动',
          followGlobal: _follow('formatName'),
          onFollowGlobal: (v) => _setFollow('formatName', v),
          onTap: () => _pick('formatName', '流格式', douyinStreamFormatOptions),
        ),
        if (_isTikTok)
          ConfigValueRow(
            title: '流编码',
            value:
                optionLabel(biliStreamCodecOptions, _val('codecName')) ?? '自动',
            followGlobal: _follow('codecName'),
            onFollowGlobal: (v) => _setFollow('codecName', v),
            onTap: () => _pick('codecName', '流编码', biliStreamCodecOptions),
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
        // 「假 mobile」预警：电脑端 getRoomInfo 对 api=mobile / userHTML 但没
        // sec_uid 的房间会静默退回 web（douyin_api.ts:511-516），这里直接提示
        // 并给一键从房间链接补 sec_uid 的入口。
        if (_isDouyin && _mobileNeedsUid)
          _UidFixRow(busy: _fixingUid, onFix: _fillSecUid),
        ConfigTextRow(
          title: 'Cookie',
          controller: _cookieCtrl,
          hint: _isTikTok ? '遇到风控时可填写 TikTok Cookie' : '用于自动监听直播间',
          obscure: true,
          followGlobal: _follow('cookie'),
          onFollowGlobal: (v) => _setFollow('cookie', v),
        ),
        if (_isDouyin && _cookieCtrl.text.trim().isNotEmpty)
          ConfigValueRow(
            title: 'Cookie模式',
            value:
                optionLabel(douyinCookieModeOptions, _val('cookieMode')) ??
                '全部',
            followGlobal: _follow('cookieMode'),
            onFollowGlobal: (v) => _setFollow('cookieMode', v),
            onTap: () =>
                _pick('cookieMode', 'Cookie模式', douyinCookieModeOptions),
          ),
        if (_isDouyin)
          ConfigSwitchRow(
            title: '双屏直播流',
            value: _val('doubleScreen') == true,
            followGlobal: _follow('doubleScreen'),
            onFollowGlobal: (v) => _setFollow('doubleScreen', v),
            onChanged: (v) => _setVal('doubleScreen', v),
          ),
        if (_isTikTok)
          ConfigTextRow(
            title: '代理',
            controller: _proxyCtrl,
            hint: '例如：http://127.0.0.1:7890',
            followGlobal: _follow('proxy'),
            onFollowGlobal: (v) => _setFollow('proxy', v),
          ),
      ];
    }
    if (_isXhs) {
      return [
        ConfigTextRow(
          title: '小红书号',
          controller: _redIdCtrl,
          hint: '使用 Cookie 时必填',
          followGlobal: _follow('uid'),
          onFollowGlobal: (v) => _setFollow('uid', v),
        ),
        ConfigTextRow(
          title: 'Cookie',
          controller: _cookieCtrl,
          hint: '用于自动监听直播间',
          obscure: true,
          followGlobal: _follow('cookie'),
          onFollowGlobal: (v) => _setFollow('cookie', v),
          hasBorder: false,
        ),
      ];
    }
    return [_qualityRow()];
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

  Widget _accountRow() {
    final users = _isDouyu
        ? widget.controller.douyuUsers
        : widget.controller.biliUsers;
    final options = <ConfigOption>[
      ('无', ''),
      for (final u in users) ('${u.name}(${u.uid})', u.uid),
    ];
    return ConfigValueRow(
      title: '录制账号',
      value: optionLabel(options, _val('uid')) ?? '无',
      followGlobal: _follow('uid'),
      onFollowGlobal: (v) => _setFollow('uid', v),
      onTap: _pickAccount,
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
              value.isEmpty ? '—' : value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 13, color: t.ink3),
            ),
          ),
        ],
      ),
    );
  }
}

/// 设置页里的「假 mobile」预警行：说明原因 + 一键从房间链接补 sec_uid。
class _UidFixRow extends StatelessWidget {
  const _UidFixRow({required this.busy, required this.onFix});

  final bool busy;
  final Future<void> Function() onFix;

  @override
  Widget build(BuildContext context) {
    final t = BaoTokens.of(context);
    return Container(
      margin: const EdgeInsets.only(top: 6, bottom: 2),
      padding: const EdgeInsets.fromLTRB(12, 11, 10, 11),
      decoration: BoxDecoration(
        color: t.amber.withValues(alpha: t.isDark ? 0.10 : 0.07),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: t.amber.withValues(alpha: 0.35)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.info_outline_rounded, size: 16, color: t.amber),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '这个房间没有 sec_uid',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: t.ink1,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  '选了 mobile / 用户 HTML 接口但没有 sec_uid，电脑端会自动退回 web 接口，等于“假 mobile”。',
                  style: TextStyle(fontSize: 12, height: 1.45, color: t.ink3),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          TextButton(
            onPressed: busy ? null : () => onFix(),
            style: TextButton.styleFrom(
              minimumSize: const Size(0, 34),
              padding: const EdgeInsets.symmetric(horizontal: 10),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: busy
                ? const SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Text('补 sec_uid', style: TextStyle(fontSize: 13)),
          ),
        ],
      ),
    );
  }
}
