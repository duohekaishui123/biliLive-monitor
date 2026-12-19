import 'package:flutter/material.dart';

import '../theme/flush_theme.dart';
import '../widgets/flush_primitives.dart';

/// 录制器配置选项（值与桌面端 `enums/recorder.ts` 保持一致）。
typedef ConfigOption = (String label, Object value);

const recorderTypeOptions = <ConfigOption>[
  ('自动', 'auto'),
  ('ffmpeg优先', 'ffmpeg'),
  ('mesio优先', 'mesio'),
  ('录播姬引擎优先', 'bililive'),
];

const videoFormatOptions = <ConfigOption>[
  ('自动', 'auto'),
  ('TS', 'ts'),
  ('MKV', 'mkv'),
  ('FLV', 'flv'),
  ('MP4', 'mp4'),
];

const biliQualityOptions = <ConfigOption>[
  ('原画真彩(25000)', 25000),
  ('原画(10000)', 10000),
  ('杜比(30000)', 30000),
  ('4K(20000)', 20000),
  ('2K(15000)', 15000),
  ('蓝光(400)', 400),
  ('超清(250)', 250),
  ('高清(150)', 150),
  ('流畅(80)', 80),
];

const douyuQualityOptions = <ConfigOption>[
  ('原画', 0),
  ('蓝光8M', 8),
  ('蓝光4M', 4),
  ('超清', 3),
  ('高清', 2),
];

const huyaQualityOptions = <ConfigOption>[
  ('原画', 0),
  ('真原画', -1),
  ('蓝光20M', 20000),
  ('蓝光10M', 10000),
  ('蓝光8M', 8000),
  ('蓝光4M', 4000),
  ('超清', 2000),
  ('流畅', 500),
  ('2K HDR', 14100),
  ('2K', 14000),
  ('HDR(10M)', 4200),
];

const douyinQualityOptions = <ConfigOption>[
  ('原画', 'origin'),
  ('蓝光', 'uhd'),
  ('超清', 'hd'),
  ('高清', 'sd'),
  ('标清', 'ld'),
  ('音频流', 'ao'),
  ('真原画', 'real_origin'),
];

const tiktokQualityOptions = <ConfigOption>[
  ('原画', 'origin'),
  ('蓝光', 'uhd'),
  ('超清', 'hd'),
  ('高清', 'sd'),
  ('标清', 'ld'),
  ('音频流', 'ao'),
];

const genericQualityOptions = <ConfigOption>[
  ('最高', 'highest'),
  ('高', 'high'),
  ('中', 'medium'),
  ('低', 'low'),
  ('最低', 'lowest'),
];

List<ConfigOption> qualityOptionsFor(String provider) {
  final p = provider.toLowerCase();
  if (p.contains('bili')) return biliQualityOptions;
  if (p.contains('douyu')) return douyuQualityOptions;
  if (p.contains('huya')) return huyaQualityOptions;
  if (p.contains('tiktok')) return tiktokQualityOptions;
  if (p.contains('douyin')) return douyinQualityOptions;
  return genericQualityOptions;
}

Object defaultQualityFor(String provider) {
  final p = provider.toLowerCase();
  if (p.contains('bili')) return 10000;
  if (p.contains('douyu') || p.contains('huya')) return 0;
  if (p.contains('douyin') || p.contains('tiktok')) return 'origin';
  return 'highest';
}

const biliStreamFormatOptions = <ConfigOption>[
  ('自动', 'auto'),
  ('优先flv', 'flv'),
  ('优先hls(fmp4)', 'fmp4'),
  ('优先hls(ts)', 'hls'),
  ('强制flv', 'flv_only'),
  ('强制hls(fmp4)', 'fmp4_only'),
  ('强制hls(ts)', 'hls_only'),
];

const douyinStreamFormatOptions = <ConfigOption>[
  ('自动', 'auto'),
  ('优先flv', 'flv'),
  ('优先hls', 'hls'),
  ('强制flv', 'flv_only'),
  ('强制hls', 'hls_only'),
];

const biliStreamCodecOptions = <ConfigOption>[
  ('自动', 'auto'),
  ('优先avc', 'avc'),
  ('优先hevc', 'hevc'),
  ('优先av1', 'av1'),
  ('强制avc', 'avc_only'),
  ('强制hevc', 'hevc_only'),
  ('强制av1', 'av1_only'),
];

const douyuStreamCodecOptions = <ConfigOption>[
  ('自动', 'auto'),
  ('优先avc', 'avc'),
  ('优先hevc', 'hevc'),
];

/// 录制调试等级（对齐桌面端 `recorderDebugLevelOptions`）。
const recorderDebugLevelOptions = <ConfigOption>[
  ('关闭', 'none'),
  ('基础', 'basic'),
  ('详细', 'verbose'),
];

const douyuSourceOptions = <ConfigOption>[
  ('自动', 'auto'),
  ('线路1(scdnctshh)', 'scdnctshh'),
  ('线路4(tctc-h5)', 'tctc-h5'),
  ('线路5(tct-h5)', 'tct-h5'),
  ('线路6(ali-h5)', 'ali-h5'),
  ('线路7(hw-h5)', 'hw-h5'),
  ('线路13(hs-h5)', 'hs-h5'),
];

const huyaSourceOptions = <ConfigOption>[
  ('自动', 'auto'),
  ('阿里(AL)', 'AL'),
  ('腾讯(TX)', 'TX'),
  ('华为(HW)', 'HW'),
  ('火山(HS)', 'HS'),
  ('网宿(WS)', 'WS'),
  ('阿里13(AL13)', 'AL13'),
  ('腾讯15(TX15)', 'TX15'),
  ('华为16(HW16)', 'HW16'),
  ('虎牙自建(HYZJ)', 'HYZJ'),
];

const douyuApiOptions = <ConfigOption>[
  ('自动', 'auto'),
  ('新接口', 'newAPI'),
  ('旧接口', 'oldAPI'),
];

const huyaApiOptions = <ConfigOption>[
  ('自动', 'auto'),
  ('web', 'web'),
  ('mp', 'mp'),
  ('wup', 'wup'),
];

const douyinApiOptions = <ConfigOption>[
  ('随机', 'random'),
  ('web接口', 'web'),
  ('mobile接口', 'mobile'),
  ('直播html解析', 'webHTML'),
  ('用户html解析', 'userHTML'),
  ('测试：负载均衡', 'balance'),
];

/// TikTok 请求接口（对齐桌面端 `tiktokApiTypeOptions`）。
const tiktokApiOptions = <ConfigOption>[
  ('自动', 'auto'),
  ('随机', 'random'),
  ('web接口', 'web'),
  ('直播html解析', 'webHTML'),
];

const douyinCookieModeOptions = <ConfigOption>[
  ('全部', 'all'),
  ('仅直播流', 'stream'),
  ('仅弹幕', 'danma'),
];

List<ConfigOption>? apiOptionsFor(String provider) {
  final p = provider.toLowerCase();
  if (p.contains('douyu')) return douyuApiOptions;
  if (p.contains('huya')) return huyaApiOptions;
  if (p.contains('tiktok')) return tiktokApiOptions;
  if (p.contains('douyin')) return douyinApiOptions;
  return null;
}

/// 说明文案（逐条取自电脑端 `enums/recorder.ts` 的 textInfo 与 addModal.vue 的 Tip）：
/// `<br/>` 换成换行，去掉 `<b>` 标记，中文与电脑端保持一致。
const configTips = <String, String>{
  '直播间链接':
      '如果链接无法解析，请尝试使用标准直播间链接\n'
      'B站：https://live.bilibili.com/房间号\n'
      '斗鱼：https://www.douyu.com/房间号\n'
      '虎牙：https://www.huya.com/房间号\n'
      '抖音：https://live.douyin.com/房间号\n'
      '小红书：xhslink 手机端分享链接\n'
      'TikTok：https://www.tiktok.com/@用户名/live',
  '小红书号': '如果需要使用cookie，那么这个选项必须填写，否则无法使用cookie',
  '备注': '你可以在设置中进行处理，主要用于弹幕压制以及上传功能',
  '自动录制': '开启后，该直播间开播时会自动开始录制',
  '发送至webhook': '该直播间的录制任务会发送到你配置的 webhook',
  '录制器':
      '影响最底层的录制，自动选择默认使用ffmpeg。\n'
      '如果使用ffmpeg经常出现问题，如时间戳跳变，卡顿，音画不同步等，可以尝试切换mesio或录播姬引擎，'
      '录播姬引擎不支持只录制音频。目前仅推荐小规模测试使用',
  '视频格式':
      'ffmpeg录制器：选择自动时，分段为ts，不分段为fmp4\n'
      'FLV存在分辨率变化或参数变化会花屏，请尝试修复\n'
      'MP4容器如果出现突然中断，会导致视频损坏\n'
      'mesio和录播姬引擎不支持指定',
  '分段':
      '0为不分段，默认为时间分段，单位分钟。\n'
      '如果以B,KB,MB,GB结尾，会尝试使用文件大小分段，不推荐在ffmpeg引擎中使用',
  '标题变更时分段': '监听到直播间标题变更时创建新分段；录播姬引擎支持无损分割，其他引擎会中断录制',
  '转封装为MP4': '录制完成后将视频转封装为MP4格式，并删除原始文件，如果你需要使用webhook，那么请使用webhook的转封装功能',
  '录制账号': 'B站只有登录才能录制清晰画质，推荐使用小号避免可能的风控',
  '账号': '未选择账号时将以未登录状态请求斗鱼接口，请先在用户页登录斗鱼账号',
  '画质': '如果无法找到对应画质，会结合其他选项后选择更清晰的画质',
  '流格式': '默认优先flv模式。\nB站：优先flv → hls(fmp4) → hls(ts)\n抖音/虎牙：优先flv → hls',
  '流编码': '默认优先avc模式',
  '避免hls自动分段':
      '由于B站hls流存在过期时间，ffmpeg命令行无法处理导致会被一小时强制分段，'
      '通过本地代理可以避免分段，但是会增加网络请求以及可能的不稳定性',
  '自定义Host':
      '用于替换直播流链接中的host，用于使用自定义CDN或代理服务器，留空则使用B站原始host，'
      '此参数不存在校验，请自行注意可用性',
  '禁止标题关键词':
      '如果直播间标题包含这些关键词，则不会自动录制，多个关键词请用英文逗号分隔，'
      '或者使用正则表达式（如：/回放|录播/i），录制中的直播隔约每五分钟会查询接口检查，手动录制的不会被影响',
  '线路': '如果设置的不存在，会采用默认',
  '请求接口': '不同接口对应的底层不同，如果哪天用不了，你也可以切切看，更多区别见文档',
  'Cookie': '用于自动监听直播间；抖音使用mobile接口时Cookie不会被应用',
  'Cookie模式': '全部：用于直播状态检测、取流和弹幕；仅流：用于直播状态检测和取流；仅弹幕：用于弹幕连接',
  '双屏直播流': '开启后如果是双屏直播，那么就使用拼接的流',
  '代理': '用于 TikTok API 请求和直播流录制，例如 http://127.0.0.1:7890',
  '只录制音频': '会选择纯音频流，B站只支持flv流，抖音请在画质中选择',
  '流匹配重试次数':
      '根据次数强制查询匹配画质及其他强制参数，在未选择原画的情况下，可能会导致开头漏录。'
      '匹配次数结束后如果无法匹配对应画质时会自动选择其他画质，-1为强制匹配',
  '监控开始时间': '仅在时间段内进行监控，有助于减少风控的可能，注意是监控时间段并非录制时间段',
  '监控结束时间': '仅在时间段内进行监控，有助于减少风控的可能，注意是监控时间段并非录制时间段',
  '录制开始通知': '默认使用系统通知，具体前往设置通知中修改，一般一场直播只会通知一次',
  '录制结束通知':
      '默认使用系统通知，具体前往设置通知中修改，会在一次录制结束后三分钟检查录制状态，'
      '如果为不在录制中状态，则进行通知',
  '付费直播推送': '检测到付费直播(DRM 加密直播)时推送通知。此类直播为 DRM 加密，无法自动录制，仅作提醒。',
  '展示权重': '值越大，UI显示越靠前',
  '调试模式': '如果你遇到特定直播间的录制问题，请打开此开关',
  '保存封面': '录制开始时把直播封面保存到录制目录',
  '弹幕录制': '开启后录制弹幕（电脑端同一项为「弹幕录制」开关）',
  '保存礼物': '把礼物弹幕也保存到弹幕文件',
  '高能弹幕(SC)': '把高能弹幕(SC)也保存到弹幕文件',
  '服务端时间戳': '使用服务端返回的弹幕时间戳而非本地收到的时间戳，用于处理某些主播的弹幕时间戳不准确的问题',
  '弹幕统计入库': '录制结束后，将弹幕时间分布保存到数据库，供录制历史和主播详情展示',
};

/// 配置行标题：标题 + 说明入口（与电脑端每项右侧的 ⓘ 一致）。
class ConfigTitle extends StatelessWidget {
  const ConfigTitle({super.key, required this.title, required this.style});

  final String title;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    final tip = configTips[title];
    if (tip == null) {
      return Text(
        title,
        style: style,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      );
    }
    final t = BaoTokens.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: Text(
            title,
            style: style,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => showConfigTip(context, title, tip),
          child: Padding(
            padding: const EdgeInsets.only(
              left: 4,
              top: 4,
              bottom: 4,
              right: 2,
            ),
            child: Icon(Icons.info_outline_rounded, size: 13.5, color: t.ink3),
          ),
        ),
      ],
    );
  }
}

/// 弹出配置项说明（内容与电脑端 Tip 相同）。
Future<void> showConfigTip(BuildContext context, String title, String tip) {
  final t = BaoTokens.of(context);
  return showFlushBottomSheet<void>(
    context: context,
    builder: (ctx) => Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.info_outline_rounded, size: 16, color: t.blue),
              const SizedBox(width: 7),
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
            ],
          ),
          const SizedBox(height: 10),
          Text(
            tip,
            style: TextStyle(fontSize: 13, height: 1.65, color: t.ink2),
          ),
          const SizedBox(height: 4),
        ],
      ),
    ),
  );
}

bool sameOptionValue(Object? a, Object? b) {
  if (a == null || b == null) return false;
  if (a is num && b is num) return a.toDouble() == b.toDouble();
  return a.toString() == b.toString();
}

String? optionLabel(List<ConfigOption> options, Object? value) {
  if (value == null) return null;
  for (final option in options) {
    if (sameOptionValue(value, option.$2)) return option.$1;
  }
  return value.toString();
}

/// 单选弹窗（对齐桌面端 n-select），返回所选值。
Future<Object?> showConfigOptionPicker(
  BuildContext context, {
  required String title,
  required List<ConfigOption> options,
  Object? current,
  bool clearable = false,
}) {
  final t = BaoTokens.of(context);
  return showFlushBottomSheet<Object>(
    context: context,
    builder: (ctx) => ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(ctx).height * 0.6,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Text(
              title,
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: t.ink1,
              ),
            ),
          ),
          Flexible(
            child: ListView(
              shrinkWrap: true,
              children: [
                for (var i = 0; i < options.length; i++)
                  InkWell(
                    onTap: () => Navigator.of(ctx).pop(options[i].$2),
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 13),
                      decoration: BoxDecoration(
                        border: Border(
                          bottom: i < options.length - 1
                              ? BorderSide(color: t.line, width: 1)
                              : BorderSide.none,
                        ),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Text(
                              options[i].$1,
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w500,
                                color: t.ink1,
                              ),
                            ),
                          ),
                          if (sameOptionValue(current, options[i].$2))
                            Icon(
                              Icons.check_rounded,
                              size: 16,
                              color: t.navActive,
                            ),
                        ],
                      ),
                    ),
                  ),
                if (clearable)
                  InkWell(
                    onTap: () => Navigator.of(ctx).pop(''),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 13),
                      child: Text(
                        '清除选择',
                        style: TextStyle(fontSize: 13, color: t.ink3),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

class ConfigGroupLabel extends StatelessWidget {
  const ConfigGroupLabel({super.key, required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final t = BaoTokens.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 22, bottom: 2),
      child: Row(
        children: [
          Text(
            text,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.4,
              color: t.ink1,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(child: Container(height: 1, color: t.line)),
        ],
      ),
    );
  }
}

/// 「全局」勾选：勾选表示跟随全局配置（对齐桌面端每项右侧的全局复选框）。
class ConfigGlobalToggle extends StatelessWidget {
  const ConfigGlobalToggle({
    super.key,
    required this.value,
    required this.onChanged,
  });

  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final t = BaoTokens.of(context);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => onChanged(!value),
      child: Padding(
        padding: const EdgeInsets.only(left: 8, top: 4, bottom: 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              value
                  ? Icons.check_box_rounded
                  : Icons.check_box_outline_blank_rounded,
              size: 15,
              color: value ? t.navActive : t.ink3,
            ),
            const SizedBox(width: 3),
            Text(
              '全局',
              style: TextStyle(
                fontSize: 11,
                color: value ? t.navActive : t.ink3,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 标题 + 当前值 + 箭头的单选设置行，可带「全局」勾选。
class ConfigValueRow extends StatelessWidget {
  const ConfigValueRow({
    super.key,
    required this.title,
    required this.value,
    required this.onTap,
    this.hasBorder = true,
    this.followGlobal,
    this.onFollowGlobal,
  });

  final String title;
  final String value;
  final VoidCallback? onTap;
  final bool hasBorder;
  final bool? followGlobal;
  final ValueChanged<bool>? onFollowGlobal;

  @override
  Widget build(BuildContext context) {
    final t = BaoTokens.of(context);
    final disabled = followGlobal == true;
    return Container(
      decoration: BoxDecoration(
        border: Border(
          bottom: hasBorder
              ? BorderSide(color: t.line, width: 1)
              : BorderSide.none,
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: InkWell(
              onTap: disabled ? null : onTap,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 15),
                child: Row(
                  children: [
                    Flexible(
                      child: ConfigTitle(
                        title: title,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w500,
                          color: disabled ? t.ink3 : t.ink1,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        // 跟随全局时也把电脑端真正生效的值显示出来：
                        // 以前只写「跟随全局」，用户根本不知道这个房间
                        // 实际用的是 mobile 还是 web 接口。
                        disabled
                            ? (value.trim().isEmpty ||
                                      value.trim() == '默认' ||
                                      value.trim() == '无'
                                  ? '跟随全局'
                                  : '跟随全局 · ${value.trim()}')
                            : value,
                        maxLines: 1,
                        textAlign: TextAlign.right,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          color: disabled ? t.ink3 : t.ink2,
                        ),
                      ),
                    ),
                    if (!disabled)
                      Icon(
                        Icons.chevron_right_rounded,
                        size: 18,
                        color: t.ink3,
                      ),
                  ],
                ),
              ),
            ),
          ),
          if (followGlobal != null)
            ConfigGlobalToggle(
              value: followGlobal!,
              onChanged: onFollowGlobal!,
            ),
        ],
      ),
    );
  }
}

/// 标题 + 开关的设置行，可带「全局」勾选。
class ConfigSwitchRow extends StatelessWidget {
  const ConfigSwitchRow({
    super.key,
    required this.title,
    required this.value,
    required this.onChanged,
    this.hasBorder = true,
    this.followGlobal,
    this.onFollowGlobal,
  });

  final String title;
  final bool value;
  final ValueChanged<bool>? onChanged;
  final bool hasBorder;
  final bool? followGlobal;
  final ValueChanged<bool>? onFollowGlobal;

  @override
  Widget build(BuildContext context) {
    final t = BaoTokens.of(context);
    final disabled = followGlobal == true;
    return Container(
      decoration: BoxDecoration(
        border: Border(
          bottom: hasBorder
              ? BorderSide(color: t.line, width: 1)
              : BorderSide.none,
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: InkWell(
              onTap: disabled || onChanged == null
                  ? null
                  : () => onChanged!(!value),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 15),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: ConfigTitle(
                        title: title,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w500,
                          color: disabled ? t.ink3 : t.ink1,
                        ),
                      ),
                    ),
                    FlushSwitch(value: value),
                  ],
                ),
              ),
            ),
          ),
          if (followGlobal != null)
            ConfigGlobalToggle(
              value: followGlobal!,
              onChanged: onFollowGlobal!,
            ),
        ],
      ),
    );
  }
}

/// 标题 + 文本输入的设置行，可带「全局」勾选（勾选时输入框禁用）。
class ConfigTextRow extends StatelessWidget {
  const ConfigTextRow({
    super.key,
    required this.title,
    required this.controller,
    this.hint = '',
    this.obscure = false,
    this.hasBorder = true,
    this.followGlobal,
    this.onFollowGlobal,
    this.onSubmitted,
  });

  final String title;
  final TextEditingController controller;
  final String hint;
  final bool obscure;
  final bool hasBorder;
  final bool? followGlobal;
  final ValueChanged<bool>? onFollowGlobal;
  final ValueChanged<String>? onSubmitted;

  @override
  Widget build(BuildContext context) {
    final t = BaoTokens.of(context);
    final disabled = followGlobal == true;
    return Container(
      padding: const EdgeInsets.only(top: 10),
      decoration: BoxDecoration(
        border: Border(
          bottom: hasBorder
              ? BorderSide(color: t.line, width: 1)
              : BorderSide.none,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: ConfigTitle(
                  title: title,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                    color: disabled ? t.ink3 : t.ink1,
                  ),
                ),
              ),
              if (followGlobal != null)
                ConfigGlobalToggle(
                  value: followGlobal!,
                  onChanged: onFollowGlobal!,
                ),
            ],
          ),
          TextField(
            controller: controller,
            enabled: !disabled,
            obscureText: obscure,
            onSubmitted: onSubmitted,
            style: TextStyle(fontSize: 13, color: t.ink1),
            decoration: InputDecoration(
              isDense: true,
              hintText: disabled ? '跟随全局' : hint,
              hintStyle: TextStyle(fontSize: 13, color: t.ink3),
              border: InputBorder.none,
              contentPadding: const EdgeInsets.symmetric(vertical: 9),
            ),
          ),
        ],
      ),
    );
  }
}
