import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/baolive_models.dart';
import '../services/api_client.dart';
import '../services/app_log.dart';
import '../services/baolive_controller.dart';
import '../services/update_service.dart';
import '../theme/backdrop.dart';
import '../theme/flush_theme.dart';
import '../widgets/bare_icons.dart';
import '../widgets/flush_primitives.dart';
import 'bili_auth_sheet.dart';
import 'douyu_auth_sheet.dart';
import 'update_sheet.dart';

/// 1:1 Pure-White Flush Mine / Settings Screen (`④ 我的`).
/// Clean 3-section hierarchy on unbroken `#FFFFFF` canvas (zero gray cards):
/// Top: Storage metric & bar
/// 1. 连接与账号 (Server & Passkey, Bilibili, Douyu)
/// 2. 偏好与提醒 (Palette, Rooms Default View, Notifications Sheet, Haptic Feedback)
/// 3. 关于与版本 (About biliLive-monitor, Current Version / In-app Update)
class MineScreen extends StatelessWidget {
  const MineScreen({
    super.key,
    required this.controller,
    required this.onOpenServerSwitch,
  });

  final BaoLiveController controller;
  final VoidCallback onOpenServerSwitch;

  @override
  Widget build(BuildContext context) {
    final t = BaoTokens.of(context);
    final now = DateTime.now();
    final disk = controller.diskSpace;

    final freeGbText = disk != null ? disk.freeGb.toStringAsFixed(1) : '--';
    final totalGbText = disk != null ? '${disk.totalGb.round()} GB' : '-- GB';
    final estHours = disk?.estimatedRecordHours ?? 0;
    final usedFrac = disk?.usedFraction ?? 0.0;
    final reclaimBytes = controller.reclaimableBytes;
    final reclaimFrac = (disk != null && disk.totalBytes > 0)
        ? (reclaimBytes / disk.totalBytes).clamp(0.0, 0.35)
        : 0.0;

    final biliUser = controller.biliUsers.isNotEmpty
        ? controller.biliUsers.first
        : null;
    final biliDays = biliUser?.remainingDays(now);
    final biliExpiring = biliUser?.isExpiringSoon(now) ?? false;

    final douyuUser = controller.douyuUsers.isNotEmpty
        ? controller.douyuUsers.first
        : null;
    final douyuDays = douyuUser?.remainingDays(now);
    final douyuExpiring = douyuUser?.isExpiringSoon(now) ?? false;

    final verLabel = controller.serverVersion.isNotEmpty
        ? 'v${controller.serverVersion} 在线'
        : '已连接';
    final serverStatusText = controller.latencyMs > 0
        ? '在线 · ${controller.latencyMs}ms ›'
        : '已连接 ›';

    final notifyOnCount =
        (controller.liveNotifyEnabled ? 1 : 0) +
        (controller.alertNotifyEnabled ? 1 : 0) +
        (controller.diskNotifyEnabled ? 1 : 0);
    final notifySummary = switch (notifyOnCount) {
      3 => '已开启 ›',
      0 => '已关闭 ›',
      1 =>
        controller.liveNotifyEnabled
            ? '仅开播 ›'
            : (controller.alertNotifyEnabled ? '仅异常 ›' : '仅磁盘 ›'),
      _ => '已开 $notifyOnCount 项 ›',
    };

    final hasUpdate = controller.availableUpdate != null;

    return ColoredBox(
      color: Colors.transparent,
      child: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    '我的',
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.3,
                      color: t.ink1,
                    ),
                  ),
                  GestureDetector(
                    onTap: onOpenServerSwitch,
                    behavior: HitTestBehavior.opaque,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        StatusDot(color: t.emerald, size: 6.5),
                        const SizedBox(width: 6),
                        Text(
                          verLabel,
                          style: numStyle(
                            TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: t.emerald,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),

            Expanded(
              child: RefreshIndicator(
                color: t.navActive,
                backgroundColor: t.canvas,
                onRefresh: () => controller.refreshAll(),
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
                  children: [
                    // Top Asset: Storage Metric Directly Flush on #FFFFFF
                    Container(
                      padding: const EdgeInsets.only(bottom: 22),
                      decoration: BoxDecoration(
                        border: Border(
                          bottom: BorderSide(color: t.line, width: 1),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                disk != null
                                    ? '可用存储 (约可录 $estHours 小时)'
                                    : '可用存储',
                                style: TextStyle(fontSize: 13, color: t.ink2),
                              ),
                              GestureDetector(
                                onTap: () async {
                                  controller.triggerHaptic();
                                  final msg = await controller
                                      .cleanCompletedOutputs();
                                  if (context.mounted) {
                                    showFlushToast(context, msg);
                                  }
                                },
                                child: Text(
                                  reclaimBytes > 0
                                      ? '释放 ${formatBytes(reclaimBytes)} ›'
                                      : '清理缓存 ›',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: t.blue,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.baseline,
                            textBaseline: TextBaseline.alphabetic,
                            children: [
                              Text(
                                freeGbText,
                                style: numStyle(
                                  TextStyle(
                                    fontSize: 28,
                                    height: 1,
                                    fontWeight: FontWeight.w700,
                                    color: t.ink1,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              Text(
                                'GB / $totalGbText',
                                style: numStyle(
                                  TextStyle(fontSize: 13, color: t.ink3),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          // 没拿到磁盘信息时不再画一条 0% 的进度条（看起来像
                          // 一根白色横杠）。这里直接省略，页面高度不变，也不会
                          // 把下方「通知提醒」等行挤到折叠线之外。
                          if (disk != null)
                            ThinProgressBar(
                              progress: (usedFrac - reclaimFrac).clamp(
                                0.0,
                                1.0,
                              ),
                              color: t.blue,
                              secondaryFraction: reclaimFrac,
                              secondaryColor: t.amber,
                              height: 6,
                            ),
                        ],
                      ),
                    ),

                    // Section 1: Connection & Accounts
                    const _FlushSectionTitle('连接与账号'),

                    _MineFlushRow(
                      icon: BareIconKind.server,
                      title: '服务器',
                      trailing: Text(
                        serverStatusText,
                        style: numStyle(
                          TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: t.emerald,
                          ),
                        ),
                      ),
                      onTap: onOpenServerSwitch,
                    ),

                    _MineFlushRow(
                      icon: BareIconKind.tvBili,
                      title: '哔哩哔哩账号',
                      trailing: Text(
                        biliUser == null
                            ? '去绑定 ›'
                            : (biliDays != null
                                  ? (biliExpiring
                                        ? '剩 ${biliDays.clamp(0, 99)} 天 · 续期 ›'
                                        : '有效 $biliDays 天 ›')
                                  : '${biliUser.name} ›'),
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: biliUser == null
                              ? t.blue
                              : (biliExpiring ? t.amber : t.emerald),
                        ),
                      ),
                      onTap: () => openBiliAuthSheet(
                        context: context,
                        controller: controller,
                      ),
                    ),

                    // 电脑端「账号」页能刷新/删除 B 站账号，手机端此前只有扫码登录，
                    // 过期后只能重复登录、也无法移除旧账号。
                    if (biliUser != null)
                      _MineFlushRow(
                        icon: BareIconKind.tvBili,
                        title: 'B 站账号管理',
                        trailing: Text(
                          '刷新 / 删除 ›',
                          style: TextStyle(fontSize: 13, color: t.ink3),
                        ),
                        onTap: () => _openBiliAccountSheet(context, biliUser),
                      ),

                    _MineFlushRow(
                      icon: BareIconKind.accDouyu,
                      title: '斗鱼直播账号',
                      hasBorder: false,
                      trailing: Text(
                        douyuUser == null
                            ? '未绑定 ›'
                            : (douyuDays != null
                                  ? (douyuExpiring
                                        ? '剩 ${douyuDays.clamp(0, 99)} 天 · 续期 ›'
                                        : '有效 $douyuDays 天 ›')
                                  : '${douyuUser.name} ›'),
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: douyuUser == null
                              ? t.blue
                              : (douyuExpiring ? t.amber : t.emerald),
                        ),
                      ),
                      onTap: () => openDouyuAuthSheet(
                        context: context,
                        controller: controller,
                      ),
                    ),

                    // Section 2: Preferences & Alerts
                    const _FlushSectionTitle('偏好与提醒'),

                    _MineFlushRow(
                      icon: BareIconKind.palette,
                      title: '主题配色',
                      trailing: Text(
                        '${controller.palette.label} ›',
                        style: TextStyle(fontSize: 13, color: t.ink2),
                      ),
                      onTap: () => _openPaletteSheet(context),
                    ),

                    _MineFlushRow(
                      icon: BareIconKind.moon,
                      title: '深色模式',
                      trailing: Text(
                        '${_appearanceLabel(controller.appearanceMode)} ›',
                        style: TextStyle(fontSize: 13, color: t.ink2),
                      ),
                      onTap: () => _openAppearanceSheet(context),
                    ),

                    _MineFlushRow(
                      icon: BareIconKind.layoutView,
                      title: '背景样式',
                      trailing: Text(
                        '${controller.backdrop.label} ›',
                        style: TextStyle(fontSize: 13, color: t.ink2),
                      ),
                      onTap: () => _openBackdropSheet(context),
                    ),

                    _MineFlushRow(
                      icon: BareIconKind.layoutView,
                      title: '录制页视图',
                      trailing: Text(
                        controller.roomsCardMode ? '房间卡片 ›' : '渐隐长条 ›',
                        style: TextStyle(fontSize: 13, color: t.ink2),
                      ),
                      onTap: () => _openRoomsViewSheet(context),
                    ),

                    _MineFlushRow(
                      icon: BareIconKind.bell,
                      title: '通知提醒',
                      trailing: Text(
                        notifySummary,
                        style: TextStyle(
                          fontSize: 13,
                          color: notifyOnCount > 0 ? t.ink2 : t.ink3,
                        ),
                      ),
                      onTap: () => _openNotifySheet(context),
                    ),

                    _MineFlushRow(
                      icon: BareIconKind.haptic,
                      title: '触感反馈',
                      hasBorder: false,
                      trailing: FlushSwitch(value: controller.hapticsEnabled),
                      onTap: () => controller.setHapticsEnabled(
                        !controller.hapticsEnabled,
                      ),
                    ),

                    // Section 3: About & Version
                    const _FlushSectionTitle('关于与版本'),

                    _MineFlushRow(
                      icon: BareIconKind.tutorial,
                      title: '使用教程',
                      trailing: Text(
                        '›',
                        style: TextStyle(fontSize: 13, color: t.ink3),
                      ),
                      onTap: controller.replayTutorial,
                    ),

                    _MineFlushRow(
                      icon: BareIconKind.info,
                      title: '隐私说明',
                      trailing: Text(
                        '›',
                        style: TextStyle(fontSize: 13, color: t.ink3),
                      ),
                      onTap: () => _openPrivacySheet(context),
                    ),

                    _MineFlushRow(
                      icon: BareIconKind.tutorial,
                      title: '开源许可',
                      trailing: Text(
                        '›',
                        style: TextStyle(fontSize: 13, color: t.ink3),
                      ),
                      onTap: () => _openLicensePage(context),
                    ),

                    _MineFlushRow(
                      icon: BareIconKind.info,
                      title: '关于 biliLive-monitor',
                      trailing: Text(
                        'GitHub ›',
                        style: TextStyle(fontSize: 13, color: t.ink3),
                      ),
                      onTap: () => _openAboutSheet(context),
                    ),

                    _MineFlushRow(
                      icon: BareIconKind.versionTag,
                      title: '当前版本',
                      hasBorder: false,
                      trailing: Text(
                        hasUpdate
                            ? '新版本 v${controller.availableUpdate!.version} ›'
                            : '$kAppVersion ($kAppBuildNumber) ›',
                        style: numStyle(
                          TextStyle(
                            fontSize: 13,
                            fontWeight: hasUpdate
                                ? FontWeight.w600
                                : FontWeight.w500,
                            color: hasUpdate ? t.orange : t.ink3,
                          ),
                        ),
                      ),
                      onTap: () => openUpdateSheet(
                        context: context,
                        controller: controller,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _openBiliAccountSheet(BuildContext context, PlatformUser user) {
    showFlushBottomSheet(
      context: context,
      builder: (ctx) {
        final t = BaoTokens.of(ctx);
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              user.name,
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: t.ink1,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'UID ${user.uid} · ${user.platform == 'bili' ? '哔哩哔哩' : user.platform}',
              style: TextStyle(fontSize: 12, color: t.ink3),
            ),
            const SizedBox(height: 8),
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('刷新登录凭证'),
              subtitle: const Text(
                '让电脑端重新拉取一次 cookie（对应 PUT /user/update_auth）',
                style: TextStyle(fontSize: 12),
              ),
              onTap: () async {
                Navigator.of(ctx).pop();
                await _runAccountAction(
                  context,
                  () => controller.api.updateBiliUserAuth(user.uid),
                  '已请求刷新 B 站凭证',
                );
              },
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('删除此账号'),
              subtitle: const Text(
                '只从电脑端账号列表移除，不会影响 B 站上的内容',
                style: TextStyle(fontSize: 12),
              ),
              onTap: () async {
                Navigator.of(ctx).pop();
                final ok = await showDialog<bool>(
                  context: context,
                  builder: (dctx) => AlertDialog(
                    title: const Text('删除 B 站账号？'),
                    content: Text('将从电脑端移除「${user.name}」的登录凭证。'),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.of(dctx).pop(false),
                        child: const Text('取消'),
                      ),
                      FilledButton(
                        onPressed: () => Navigator.of(dctx).pop(true),
                        child: const Text('删除'),
                      ),
                    ],
                  ),
                );
                if (ok != true) return;
                if (!context.mounted) return;
                await _runAccountAction(
                  context,
                  () => controller.api.deleteBiliUser(user.uid),
                  '已删除 B 站账号',
                );
              },
            ),
          ],
        );
      },
    );
  }

  Future<void> _runAccountAction(
    BuildContext context,
    Future<void> Function() action,
    String successText,
  ) async {
    try {
      await action();
      await controller.refreshAll(silent: true);
      if (context.mounted) showFlushToast(context, successText);
    } catch (e) {
      // 不再把原始异常（含 Dart 类型名、"Exception:" 前缀）直接甩给用户，
      // 详细信息进客户端日志，界面只给一句能行动的话。
      AppLog.swallow('account', '账号操作失败：$successText', e);
      if (context.mounted) {
        final reason = e is ApiAuthException
            ? '访问密码不对或已失效'
            : (e is ApiEndpointException ? e.message : '');
        showFlushToast(
          context,
          reason.isEmpty ? '操作失败，详情见「诊断 › 客户端日志」' : '操作失败：$reason',
        );
      }
    }
  }

  void _openPaletteSheet(BuildContext context) {
    showFlushBottomSheet(
      context: context,
      builder: (ctx) => ListenableBuilder(
        listenable: controller,
        builder: (context, _) {
          final t = BaoTokens.of(context);
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '主题配色',
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  color: t.ink1,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '浅色与深色共用该配色，深色模式可单独设置',
                style: TextStyle(fontSize: 12, color: t.ink3),
              ),

              const SizedBox(height: 12),
              for (var i = 0; i < BaoPaletteId.values.length; i++)
                _SheetOptionRow(
                  label: BaoPaletteId.values[i].label,
                  selected: controller.palette == BaoPaletteId.values[i],
                  swatchColor: BaoTokens.ofPalette(
                    BaoPaletteId.values[i],
                    dark: t.isDark,
                  ).headBg,
                  hasBorder: i < BaoPaletteId.values.length - 1,
                  onTap: () {
                    controller.setPalette(BaoPaletteId.values[i]);
                    Navigator.of(ctx).pop();
                  },
                ),
            ],
          );
        },
      ),
    );
  }

  void _openBackdropSheet(BuildContext context) {
    showFlushBottomSheet(
      context: context,
      builder: (ctx) => ListenableBuilder(
        listenable: controller,
        builder: (context, _) {
          final t = BaoTokens.of(context);
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '背景样式',
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  color: t.ink1,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '所有页面共用，深浅色会自动适配；选完点下方“完成”收起',
                style: TextStyle(fontSize: 12, color: t.ink3),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Text('装饰浓度', style: TextStyle(fontSize: 12, color: t.ink3)),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Row(
                      children: [
                        for (final item in const [
                          (0.55, '淡'),
                          (1.0, '标准'),
                          (1.6, '浓'),
                        ])
                          Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: GestureDetector(
                              onTap: () =>
                                  controller.setBackdropStrength(item.$1),
                              child: Builder(
                                builder: (context) {
                                  final selected =
                                      (controller.backdropStrength - item.$1)
                                          .abs() <
                                      0.1;
                                  return Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                      vertical: 5,
                                    ),
                                    decoration: BoxDecoration(
                                      color: selected ? t.ink1 : null,
                                      borderRadius: BorderRadius.circular(999),
                                      border: Border.all(
                                        color: selected ? t.ink1 : t.line,
                                      ),
                                    ),
                                    child: Text(
                                      item.$2,
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: selected
                                            ? FontWeight.w600
                                            : FontWeight.w500,
                                        color: selected ? t.canvas : t.ink2,
                                      ),
                                    ),
                                  );
                                },
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              // 12 种样式，超过一屏时内部滚动，不会顶出屏幕。
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (var i = 0; i < BaoBackdropId.values.length; i++)
                        _SheetOptionRow(
                          label: BaoBackdropId.values[i].label,
                          selected:
                              controller.backdrop == BaoBackdropId.values[i],
                          hasBorder: i < BaoBackdropId.values.length - 1,
                          leading: BaoBackdropSwatch(
                            id: BaoBackdropId.values[i],
                            size: 28,
                            strength: controller.backdropStrength,
                          ),
                          onTap: () =>
                              controller.setBackdrop(BaoBackdropId.values[i]),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: TextButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: const Text('完成'),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  void _openAppearanceSheet(BuildContext context) {
    const modes = [('system', '跟随系统'), ('light', '浅色'), ('dark', '深色')];
    showFlushBottomSheet(
      context: context,
      builder: (ctx) => ListenableBuilder(
        listenable: controller,
        builder: (context, _) {
          final t = BaoTokens.of(context);
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '深色模式',
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  color: t.ink1,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '可脱离系统设置，单独控制 App 的深浅色',
                style: TextStyle(fontSize: 12, color: t.ink3),
              ),
              const SizedBox(height: 12),
              for (var i = 0; i < modes.length; i++)
                _SheetOptionRow(
                  label: modes[i].$2,
                  selected: controller.appearanceMode == modes[i].$1,
                  hasBorder: i < modes.length - 1,
                  onTap: () {
                    controller.setAppearanceMode(modes[i].$1);
                    Navigator.of(ctx).pop();
                  },
                ),
            ],
          );
        },
      ),
    );
  }

  static String _appearanceLabel(String mode) {
    switch (mode) {
      case 'light':
        return '浅色';
      case 'dark':
        return '深色';
      default:
        return '跟随系统';
    }
  }

  void _openRoomsViewSheet(BuildContext context) {
    showFlushBottomSheet(
      context: context,
      builder: (ctx) => ListenableBuilder(
        listenable: controller,
        builder: (context, _) {
          final t = BaoTokens.of(context);
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '录制页默认视图',
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  color: t.ink1,
                ),
              ),

              const SizedBox(height: 12),
              _SheetOptionRow(
                label: '渐隐长条',

                selected: !controller.roomsCardMode,
                hasBorder: true,
                onTap: () {
                  controller.setRoomsCardMode(false);
                  Navigator.of(ctx).pop();
                },
              ),
              _SheetOptionRow(
                label: '房间卡片',

                selected: controller.roomsCardMode,
                hasBorder: false,
                onTap: () {
                  controller.setRoomsCardMode(true);
                  Navigator.of(ctx).pop();
                },
              ),
            ],
          );
        },
      ),
    );
  }

  void _openNotifySheet(BuildContext context) {
    showFlushBottomSheet(
      context: context,
      builder: (ctx) => ListenableBuilder(
        listenable: controller,
        builder: (context, _) {
          final t = BaoTokens.of(context);
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '通知提醒',
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  color: t.ink1,
                ),
              ),

              const SizedBox(height: 10),
              _MineFlushRow(
                icon: BareIconKind.tabRooms,
                title: '主播开播提醒',
                trailing: FlushSwitch(value: controller.liveNotifyEnabled),
                onTap: () {
                  controller.triggerHaptic();
                  controller.setLiveNotify(!controller.liveNotifyEnabled);
                },
              ),
              _MineFlushRow(
                icon: BareIconKind.bell,
                title: '录制与上传异常提醒',
                trailing: FlushSwitch(value: controller.alertNotifyEnabled),
                onTap: () {
                  controller.triggerHaptic();
                  controller.setAlertNotify(!controller.alertNotifyEnabled);
                },
              ),
              _MineFlushRow(
                icon: BareIconKind.disk,
                title: '磁盘空间不足提醒',
                trailing: FlushSwitch(value: controller.diskNotifyEnabled),
                onTap: () {
                  controller.triggerHaptic();
                  controller.setDiskNotify(!controller.diskNotifyEnabled);
                },
              ),
              _MineFlushRow(
                icon: BareIconKind.server,
                title: '后台保持在线',
                subtitle: controller.keepAliveEnabled
                    ? '切到后台仍每 2 分钟同步一次，开播提醒不断'
                    : '后台不发请求：更省电，但开播提醒要等回到前台',
                hasBorder: false,
                trailing: FlushSwitch(value: controller.keepAliveEnabled),
                onTap: () {
                  controller.triggerHaptic();
                  controller.setKeepAlive(!controller.keepAliveEnabled);
                },
              ),
            ],
          );
        },
      ),
    );
  }

  /// 隐私说明：本 App 只和自己的电脑端通信，说清"发什么、不发什么"。
  void _openPrivacySheet(BuildContext context) {
    showFlushBottomSheet(
      context: context,
      builder: (ctx) {
        final t = BaoTokens.of(ctx);
        Widget bullet(String text) => Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 6, right: 8),
                child: Container(
                  width: 4,
                  height: 4,
                  decoration: BoxDecoration(
                    color: t.ink3,
                    shape: BoxShape.circle,
                  ),
                ),
              ),
              Expanded(
                child: Text(
                  text,
                  style: TextStyle(fontSize: 13, height: 1.6, color: t.ink2),
                ),
              ),
            ],
          ),
        );
        return SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '隐私说明',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: t.ink1,
                ),
              ),
              const SizedBox(height: 12),
              bullet(
                '本 App 只与你自己的 biliLive-tools 电脑端通信：服务器地址、passKey 全部保存在手机本地。',
              ),
              bullet(
                '不向抖音、B 站等平台发起任何请求，也不采集设备标识、位置、通讯录或剪贴板历史。剪贴板只在点击「添加」时读取一次，用来识别直播间链接。',
              ),
              bullet('日志只存本机（可在「日志」页导出），用于排查"检查开播失败 / 录制中断"这类问题，不上传任何服务器。'),
              bullet('通知只在本地弹出，开播提醒的判定完全由电脑端推送的状态决定。'),
              bullet('卸载 App 或清除数据后，本机保存的地址、passKey 与日志一并删除。'),
            ],
          ),
        );
      },
    );
  }

  void _openLicensePage(BuildContext context) {
    showLicensePage(
      context: context,
      applicationName: 'biliLive-monitor',
      applicationVersion: 'v$kAppVersion ($kAppBuildNumber)',
      applicationLegalese: 'Flutter 及其依赖包的开源许可，详见下方列表。',
    );
  }

  void _openAboutSheet(BuildContext context) {
    showFlushBottomSheet(
      context: context,
      builder: (ctx) {
        final t = BaoTokens.of(context);
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const BareDuotoneIcon(BareIconKind.brandMark, size: 28),
                const SizedBox(width: 10),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'biliLive-monitor',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        color: t.ink1,
                      ),
                    ),
                    Text(
                      'v$kAppVersion ($kAppBuildNumber)',
                      style: numStyle(TextStyle(fontSize: 12, color: t.ink3)),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 16),
            Text(
              'biliLive-tools 手机端',
              style: TextStyle(fontSize: 13, height: 1.6, color: t.ink2),
            ),
            const SizedBox(height: 10),
            Text(
              '服务端 renmu123/biliLive-tools',
              style: TextStyle(fontSize: 12, color: t.ink3),
            ),
            const SizedBox(height: 16),
            FlushTwoActionRow(
              leftLabel: '关闭',
              leftColor: t.ink2,
              onLeftTap: () => Navigator.of(ctx).pop(),
              rightLabel: 'GitHub',
              rightColor: t.blue,
              onRightTap: () async {
                Navigator.of(ctx).pop();
                await launchUrl(
                  Uri.parse('https://github.com/$kUpdateRepo'),
                  mode: LaunchMode.externalApplication,
                );
              },
            ),
          ],
        );
      },
    );
  }
}

class _FlushSectionTitle extends StatelessWidget {
  const _FlushSectionTitle(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    final t = BaoTokens.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 22, bottom: 2),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: t.ink3,
          letterSpacing: 0.2,
        ),
      ),
    );
  }
}

class _SheetOptionRow extends StatelessWidget {
  const _SheetOptionRow({
    required this.label,
    required this.selected,
    required this.hasBorder,
    required this.onTap,
    this.swatchColor,
    this.leading,
  });

  final String label;
  final bool selected;
  final bool hasBorder;
  final Color? swatchColor;
  final Widget? leading;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = BaoTokens.of(context);
    return InkWell(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 14),
        decoration: BoxDecoration(
          border: Border(
            bottom: hasBorder
                ? BorderSide(color: t.line, width: 1)
                : BorderSide.none,
          ),
        ),
        child: Row(
          children: [
            if (leading != null) ...[leading!, const SizedBox(width: 10)],
            if (swatchColor != null) ...[
              Container(
                width: 18,
                height: 18,
                decoration: BoxDecoration(
                  color: swatchColor,
                  shape: BoxShape.circle,
                  border: Border.all(color: t.line, width: 1),
                ),
              ),
              const SizedBox(width: 10),
            ],
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  color: selected ? t.blue : t.ink1,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MineFlushRow extends StatelessWidget {
  const _MineFlushRow({
    required this.icon,
    required this.title,
    required this.trailing,
    required this.onTap,
    this.subtitle,
    this.hasBorder = true,
  });

  final BareIconKind icon;
  final String title;
  final String? subtitle;
  final Widget trailing;
  final VoidCallback onTap;
  final bool hasBorder;

  @override
  Widget build(BuildContext context) {
    final t = BaoTokens.of(context);
    return InkWell(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 15),
        decoration: BoxDecoration(
          border: Border(
            bottom: hasBorder
                ? BorderSide(color: t.line, width: 1)
                : BorderSide.none,
          ),
        ),
        child: Row(
          children: [
            BareDuotoneIcon(icon, size: 19),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                      color: t.ink1,
                    ),
                  ),
                  if (subtitle != null && subtitle!.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 3),
                      child: Text(
                        subtitle!,
                        style: TextStyle(fontSize: 11, color: t.ink3),
                      ),
                    ),
                ],
              ),
            ),
            trailing,
          ],
        ),
      ),
    );
  }
}
