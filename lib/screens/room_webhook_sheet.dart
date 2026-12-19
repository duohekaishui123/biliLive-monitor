import 'package:flutter/cupertino.dart' show CupertinoPicker;
import 'package:flutter/material.dart';

import '../models/baolive_models.dart';
import '../models/tool_models.dart';
import '../services/app_log.dart';
import '../services/baolive_controller.dart';
import '../services/tools_api.dart';
import '../theme/flush_theme.dart';
import '../widgets/flush_primitives.dart';
import 'recorder_options.dart';

/// 房间级 Webhook 配置，对齐桌面端「设置 → Webhook → 房间配置」
/// （`CommonWebhookSetting.vue` + `RoomSettingDialog.vue`）。
///
/// 数据写在服务端 `config.webhook.rooms[channelId]`，字段与桌面端一致；
/// 每项右侧的「全局」勾选表示跟随全局 webhook 配置，未勾选的字段会写入
/// 房间配置的 `noGlobal` 列表。
Future<void> openRoomWebhookSheet({
  required BuildContext context,
  required BaoLiveController controller,
  required RecorderItem room,
}) {
  return showFlushBottomSheet<void>(
    context: context,
    builder: (ctx) => _RoomWebhookSheet(controller: controller, room: room),
  );
}

const _afterConvertOptions = <ConfigOption>[
  ('删除不符合最小处理大小的文件', 'removeSmallFile'),
  ('删除转封装为mp4的原文件', 'removeAfterConvert2Mp4'),
  ('删除视频处理或同步后的原文件', 'removeVideo'),
  ('删除弹幕转换或同步后的原文件', 'removeXml'),
];

const _afterUploadOptions = <ConfigOption>[
  ('无操作', 'none'),
  ('上传后删除', 'delete'),
  ('审核通过后删除', 'deleteAfterCheck'),
];

class _RoomWebhookSheet extends StatefulWidget {
  const _RoomWebhookSheet({required this.controller, required this.room});

  final BaoLiveController controller;
  final RecorderItem room;

  @override
  State<_RoomWebhookSheet> createState() => _RoomWebhookSheetState();
}

class _RoomWebhookSheetState extends State<_RoomWebhookSheet> {
  static const _textKeys = [
    'minSize',
    'title',
    'partTitleTemplate',
    'partMergeMinute',
    'hotProgressSample',
    'hotProgressHeight',
    'hotProgressColor',
    'hotProgressFillColor',
  ];

  final _ctrls = <String, TextEditingController>{
    for (final key in _textKeys) key: TextEditingController(),
  };
  final _videoStartCtrl = TextEditingController();
  final _videoEndCtrl = TextEditingController();
  final _uploadStartCtrl = TextEditingController();
  final _uploadEndCtrl = TextEditingController();

  bool _loading = true;
  bool _saving = false;
  String? _error;

  /// 是否发送至 webhook（对应桌面端 addModal 的 `sendToWebhook`）。
  bool _sendToWebhook = false;
  bool _initialSendToWebhook = false;

  final Map<String, dynamic> _values = {};
  final Set<String> _customized = {};

  List<ConfigOption> _ffmpegOptions = const [];
  List<ConfigOption> _danmuOptions = const [];
  List<ConfigOption> _uploadOptions = const [];
  List<ConfigOption> _syncOptions = const [];

  BaoLiveToolsApi get _tools => BaoLiveToolsApi(widget.controller.api);

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final c in _ctrls.values) {
      c.dispose();
    }
    _videoStartCtrl.dispose();
    _videoEndCtrl.dispose();
    _uploadStartCtrl.dispose();
    _uploadEndCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    _sendToWebhook = widget.room.sendToWebhook;
    _initialSendToWebhook = _sendToWebhook;
    try {
      final recorderCfg = await widget.controller.api.getRecorderConfig(
        widget.room.id,
      );
      if (recorderCfg.containsKey('sendToWebhook')) {
        _sendToWebhook = recorderCfg['sendToWebhook'] == true;
        _initialSendToWebhook = _sendToWebhook;
      }
    } catch (_) {
      // 读取失败时沿用列表里的状态。
    }
    try {
      final config = await _tools.getConfig();
      final webhook = config['webhook'];
      final global = <String, dynamic>{};
      if (webhook is Map) {
        webhook.forEach((key, value) {
          if (key != 'rooms') global[key.toString()] = value;
        });
      }
      Map<String, dynamic> roomCfg = {};
      if (webhook is Map && webhook['rooms'] is Map) {
        final raw = (webhook['rooms'] as Map)[widget.room.channelId];
        if (raw is Map) roomCfg = Map<String, dynamic>.from(raw);
      }

      _values
        ..clear()
        ..addAll(global)
        ..addAll(roomCfg);
      _customized
        ..clear()
        ..addAll(
          (roomCfg['noGlobal'] as List? ?? const []).map((e) => e.toString()),
        );
      for (final key in _textKeys) {
        _ctrls[key]!.text = _values[key]?.toString() ?? '';
      }
      final videoTime = _values['videoHandleTime'];
      if (videoTime is List && videoTime.length >= 2) {
        _videoStartCtrl.text = videoTime[0]?.toString() ?? '';
        _videoEndCtrl.text = videoTime[1]?.toString() ?? '';
      }
      final uploadTime = _values['uploadHandleTime'];
      if (uploadTime is List && uploadTime.length >= 2) {
        _uploadStartCtrl.text = uploadTime[0]?.toString() ?? '';
        _uploadEndCtrl.text = uploadTime[1]?.toString() ?? '';
      }

      final sync = config['sync'];
      if (sync is Map && sync['syncConfigs'] is List) {
        _syncOptions = [
          for (final item in (sync['syncConfigs'] as List).whereType<Map>())
            ('${item['name'] ?? item['id']}', (item['id'] ?? '').toString()),
        ];
      }

      // 预设列表加载失败不阻塞基础配置。
      Future<void> loadOptions(
        Future<List<ToolPreset>> Function() fetch,
        void Function(List<ConfigOption>) assign,
      ) async {
        try {
          final presets = await fetch();
          assign([for (final p in presets) (p.name, p.id)]);
        } catch (e) {
          AppLog.swallow('preset', '加载预设下拉选项', e, level: AppLogLevel.debug);
        }
      }

      await loadOptions(_tools.getFfmpegOptions, (v) => _ffmpegOptions = v);
      await loadOptions(
        () => _tools.getPresets('danmu'),
        (v) => _danmuOptions = v,
      );
      await loadOptions(
        () => _tools.getPresets('biliup'),
        (v) => _uploadOptions = v,
      );
    } catch (e) {
      _error = e.toString();
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  bool _follow(String key) => !_customized.contains(key);

  void _setFollow(String key, bool follow) {
    setState(() {
      if (follow) {
        _customized.remove(key);
      } else {
        _customized.add(key);
      }
    });
  }

  dynamic _val(String key) => _values[key];

  bool _boolVal(String key) => _values[key] == true;

  void _setVal(String key, dynamic value) =>
      setState(() => _values[key] = value);

  /// 时间行：点一下弹「时 : 分 : 秒」三列滚轮，不再让用户手打 08:00:00。
  Widget _timeRow({
    required String key,
    required String title,
    required TextEditingController controller,
    bool hasBorder = true,
  }) {
    return ConfigValueRow(
      title: title,
      value: controller.text.trim().isEmpty ? '未设置' : controller.text.trim(),
      hasBorder: hasBorder,
      followGlobal: _follow(key),
      onFollowGlobal: (v) => _setFollow(key, v),
      onTap: () => _pickTime(controller: controller, key: key, title: title),
    );
  }

  Future<void> _pickTime({
    required TextEditingController controller,
    required String key,
    required String title,
  }) async {
    final parts = controller.text.trim().split(':');
    var hour = (int.tryParse(parts.isNotEmpty ? parts[0] : '') ?? 0).clamp(
      0,
      23,
    );
    var minute = (int.tryParse(parts.length > 1 ? parts[1] : '') ?? 0).clamp(
      0,
      59,
    );
    var second = (int.tryParse(parts.length > 2 ? parts[2] : '') ?? 0).clamp(
      0,
      59,
    );
    final t = BaoTokens.of(context);
    final hourCtrl = FixedExtentScrollController(initialItem: hour);
    final minuteCtrl = FixedExtentScrollController(initialItem: minute);
    final secondCtrl = FixedExtentScrollController(initialItem: second);

    final picked = await showModalBottomSheet<bool>(
      context: context,
      backgroundColor: t.canvas,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (ctx) {
        Widget wheel(
          int count,
          FixedExtentScrollController scroll,
          ValueChanged<int> onChanged,
        ) {
          return Expanded(
            child: CupertinoPicker(
              itemExtent: 34,
              scrollController: scroll,
              onSelectedItemChanged: onChanged,
              children: [
                for (var i = 0; i < count; i++)
                  Center(
                    child: Text(
                      i.toString().padLeft(2, '0'),
                      style: TextStyle(fontSize: 17, color: t.ink1),
                    ),
                  ),
              ],
            ),
          );
        }

        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 12, 2),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        title,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: t.ink1,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: () => Navigator.of(ctx).pop(false),
                      child: const Text('取消'),
                    ),
                    FilledButton(
                      onPressed: () => Navigator.of(ctx).pop(true),
                      child: const Text('确定'),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Row(
                  children: [
                    Text('时', style: TextStyle(fontSize: 11, color: t.ink3)),
                    const Spacer(),
                    Text('分', style: TextStyle(fontSize: 11, color: t.ink3)),
                    const Spacer(),
                    Text('秒', style: TextStyle(fontSize: 11, color: t.ink3)),
                  ],
                ),
              ),
              SizedBox(
                height: 168,
                child: Row(
                  children: [
                    wheel(24, hourCtrl, (v) => hour = v),
                    wheel(60, minuteCtrl, (v) => minute = v),
                    wheel(60, secondCtrl, (v) => second = v),
                  ],
                ),
              ),
              const SizedBox(height: 8),
            ],
          ),
        );
      },
    );

    hourCtrl.dispose();
    minuteCtrl.dispose();
    secondCtrl.dispose();
    if (picked != true || !mounted) return;
    final text =
        '${hour.toString().padLeft(2, '0')}:'
        '${minute.toString().padLeft(2, '0')}:'
        '${second.toString().padLeft(2, '0')}';
    setState(() {
      controller.text = text;
      _customized.add(key);
    });
  }

  List<String> _afterConvertActions() {
    final raw = _values['afterConvertAction'];
    if (raw is List) return raw.map((e) => e.toString()).toList();
    return const [];
  }

  Future<void> _pick(String key, String title, List<ConfigOption> options) {
    return showConfigOptionPicker(
      context,
      title: title,
      options: options,
      current: _val(key),
      clearable: true,
    ).then((picked) {
      if (picked == null) return;
      setState(() {
        if (picked == '') {
          _values.remove(key);
        } else {
          _values[key] = picked;
        }
      });
    });
  }

  Widget _presetRow(String key, String title, List<ConfigOption> options) {
    return ConfigValueRow(
      title: title,
      value: optionLabel(options, _val(key)) ?? '未选择',
      followGlobal: _follow(key),
      onFollowGlobal: (v) => _setFollow(key, v),
      onTap: () => _pick(key, title, options),
    );
  }

  Widget _switchRow(String key, String title, {bool hasBorder = true}) {
    return ConfigSwitchRow(
      title: title,
      value: _boolVal(key),
      followGlobal: _follow(key),
      onFollowGlobal: (v) => _setFollow(key, v),
      onChanged: (v) => _setVal(key, v),
      hasBorder: hasBorder,
    );
  }

  Widget _textRow(String key, String title, String hint) {
    return ConfigTextRow(
      title: title,
      controller: _ctrls[key]!,
      hint: hint,
      followGlobal: _follow(key),
      onFollowGlobal: (v) => _setFollow(key, v),
    );
  }

  Future<void> _pickAfterConvertActions() async {
    final t = BaoTokens.of(context);
    final selected = _afterConvertActions().toSet();
    await showFlushBottomSheet<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '处理后操作',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: t.ink1,
              ),
            ),
            const SizedBox(height: 6),
            for (final option in _afterConvertOptions)
              InkWell(
                onTap: () => setSheetState(() {
                  final value = option.$2 as String;
                  if (selected.contains(value)) {
                    selected.remove(value);
                  } else {
                    selected.add(value);
                  }
                }),
                child: Container(
                  padding: const EdgeInsets.symmetric(vertical: 13),
                  decoration: BoxDecoration(
                    border: Border(bottom: BorderSide(color: t.line, width: 1)),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          option.$1,
                          style: TextStyle(fontSize: 14, color: t.ink1),
                        ),
                      ),
                      Icon(
                        selected.contains(option.$2)
                            ? Icons.check_box_rounded
                            : Icons.check_box_outline_blank_rounded,
                        size: 18,
                        color: selected.contains(option.$2)
                            ? t.navActive
                            : t.ink3,
                      ),
                    ],
                  ),
                ),
              ),
            FlushTwoActionRow(
              leftLabel: '取消',
              leftColor: t.ink2,
              onLeftTap: () => Navigator.of(ctx).pop(),
              rightLabel: '确定',
              onRightTap: () {
                _setVal('afterConvertAction', selected.toList());
                Navigator.of(ctx).pop();
              },
              topBorder: true,
              bottomBorder: false,
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _save({bool removeOverride = false}) async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      final config = await _tools.getConfig();
      final webhook = <String, dynamic>{
        if (config['webhook'] is Map)
          ...Map<String, dynamic>.from(config['webhook'] as Map),
      };
      final rooms = <String, dynamic>{
        if (webhook['rooms'] is Map)
          ...Map<String, dynamic>.from(webhook['rooms'] as Map),
      };

      if (removeOverride) {
        rooms.remove(widget.room.channelId);
      } else {
        final roomCfg = <String, dynamic>{};
        for (final key in _customized) {
          if (_textKeys.contains(key)) {
            roomCfg[key] = _ctrls[key]!.text.trim();
            continue;
          }
          if (key == 'videoHandleTime') {
            roomCfg[key] = [
              _videoStartCtrl.text.trim(),
              _videoEndCtrl.text.trim(),
            ];
            continue;
          }
          if (key == 'uploadHandleTime') {
            roomCfg[key] = [
              _uploadStartCtrl.text.trim(),
              _uploadEndCtrl.text.trim(),
            ];
            continue;
          }
          if (_values.containsKey(key)) roomCfg[key] = _values[key];
        }
        roomCfg['noGlobal'] = _customized.toList();
        rooms[widget.room.channelId] = roomCfg;
      }

      webhook['rooms'] = rooms;
      config['webhook'] = webhook;
      await _tools.saveConfig(config);

      // 「发送至webhook」属于录制器配置，与 webhook 覆盖配置一起保存。
      if (!removeOverride && _sendToWebhook != _initialSendToWebhook) {
        await widget.controller.api.updateRecorderConfig(widget.room.id, {
          'sendToWebhook': _sendToWebhook,
        });
        await widget.controller.refreshAll(silent: true);
      }
      if (!mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      Navigator.of(context).pop();
      showFlushToastOn(
        messenger,
        removeOverride ? '已恢复为全局 Webhook 配置' : '已保存 Webhook 配置',
      );
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = BaoTokens.of(context);
    final uid = _val('uid');
    final accountOptions = <ConfigOption>[
      ('无', ''),
      for (final u in widget.controller.biliUsers)
        ('${u.name}(${u.uid})', u.uid),
    ];

    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.85,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '${widget.room.ownerName} · Webhook配置',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: t.ink1,
                  ),
                ),
              ),
              GestureDetector(
                onTap: _saving ? null : () => _save(removeOverride: true),
                child: Text(
                  '恢复全局',
                  style: TextStyle(fontSize: 13, color: t.ink3),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          if (_loading)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 40),
              child: Center(
                child: SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: t.navActive,
                  ),
                ),
              ),
            )
          else
            Flexible(
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_error != null)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Text(
                          _error!,
                          style: TextStyle(fontSize: 12, color: t.red),
                        ),
                      ),

                    ConfigSwitchRow(
                      title: '发送至webhook',
                      value: _sendToWebhook,
                      onChanged: (v) => setState(() => _sendToWebhook = v),
                    ),

                    const ConfigGroupLabel(text: '文件处理'),
                    _textRow('minSize', '最小处理文件', '单位 MB，小于该大小的视频不处理'),
                    _switchRow('convert2Mp4', '转封装为mp4'),
                    _switchRow('danmu', '弹幕压制'),
                    if (_boolVal('danmu'))
                      _switchRow('burnWithoutDanmu', '无弹幕仍压制'),
                    _presetRow('ffmpegPreset', '视频预设', _ffmpegOptions),
                    _presetRow('danmuPreset', '弹幕预设', _danmuOptions),
                    if (_boolVal('danmu') &&
                        _val('ffmpegPreset') != null &&
                        _val('danmuPreset') != null) ...[
                      _switchRow('hotProgress', '高能进度条'),
                      if (_boolVal('hotProgress')) ...[
                        _textRow('hotProgressSample', '采样间隔', '单位秒'),
                        _textRow('hotProgressHeight', '高度', '单位像素'),
                        _textRow('hotProgressColor', '默认颜色', '例如 #FFFFFF'),
                        _textRow('hotProgressFillColor', '覆盖颜色', '例如 #FF0000'),
                      ],
                    ],
                    _presetRow('syncId', '同步器', _syncOptions),
                    ConfigValueRow(
                      title: '处理后操作',
                      value: _afterConvertActions().isEmpty
                          ? '不做处理'
                          : '已选 ${_afterConvertActions().length} 项',
                      followGlobal: _follow('afterConvertAction'),
                      onFollowGlobal: (v) =>
                          _setFollow('afterConvertAction', v),
                      onTap: _pickAfterConvertActions,
                    ),
                    _switchRow('limitVideoConvertTime', '限制处理时间'),
                    if (_boolVal('limitVideoConvertTime')) ...[
                      _timeRow(
                        key: 'videoHandleTime',
                        title: '处理开始时间',
                        controller: _videoStartCtrl,
                        hasBorder: false,
                      ),
                      _timeRow(
                        key: 'videoHandleTime',
                        title: '处理结束时间',
                        controller: _videoEndCtrl,
                      ),
                    ],

                    const ConfigGroupLabel(text: '上传配置'),
                    ConfigValueRow(
                      title: '上传账号',
                      value: optionLabel(accountOptions, uid) ?? '无',
                      followGlobal: _follow('uid'),
                      onFollowGlobal: (v) => _setFollow('uid', v),
                      onTap: () => _pick('uid', '上传账号', accountOptions),
                    ),
                    _presetRow('uploadPresetId', '预设', _uploadOptions),
                    _textRow(
                      'title',
                      '视频标题',
                      '支持 {{title}}、{{user}}、{{now}} 占位符',
                    ),
                    _switchRow('useLiveCover', '使用直播封面'),
                    _switchRow('autoPartMerge', '断播续传'),
                    if (_boolVal('autoPartMerge')) ...[
                      _textRow('partMergeMinute', '分p间隔时间', '单位分钟'),
                      _textRow('partTitleTemplate', '分P标题', '置空使用上传预设配置'),
                    ],
                    ConfigValueRow(
                      title: '上传后操作',
                      value:
                          optionLabel(
                            _afterUploadOptions,
                            _val('afterUploadDeletAction'),
                          ) ??
                          '无操作',
                      followGlobal: _follow('afterUploadDeletAction'),
                      onFollowGlobal: (v) =>
                          _setFollow('afterUploadDeletAction', v),
                      onTap: () => _pick(
                        'afterUploadDeletAction',
                        '上传后操作',
                        _afterUploadOptions,
                      ),
                    ),
                    _switchRow('limitUploadTime', '限制上传时间'),
                    if (_boolVal('limitUploadTime')) ...[
                      _timeRow(
                        key: 'uploadHandleTime',
                        title: '上传开始时间',
                        controller: _uploadStartCtrl,
                        hasBorder: false,
                      ),
                      _timeRow(
                        key: 'uploadHandleTime',
                        title: '上传结束时间',
                        controller: _uploadEndCtrl,
                      ),
                    ],
                    if (uid != null && uid != '') ...[
                      _switchRow('uploadNoDanmu', '上传非弹幕版'),
                      if (_boolVal('uploadNoDanmu')) ...[
                        _switchRow('uploadToSameMedia', '上传到同一稿件'),
                        if (!_boolVal('uploadToSameMedia'))
                          _presetRow(
                            'noDanmuVideoPreset',
                            '非弹幕版上传预设',
                            _uploadOptions,
                          ),
                      ],
                    ],
                  ],
                ),
              ),
            ),

          FlushTwoActionRow(
            leftLabel: '取消',
            leftColor: t.ink2,
            onLeftTap: () => Navigator.of(context).pop(),
            rightLabel: '保存',
            onRightTap: _loading || _saving ? null : _save,
            topBorder: true,
            bottomBorder: false,
            verticalPadding: 14,
            busySide: _saving ? 1 : null,
          ),
        ],
      ),
    );
  }
}
