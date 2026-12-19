import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'models/baolive_models.dart';
import 'screens/home_screen.dart';
import 'screens/login_screen.dart';
import 'screens/mine_screen.dart';
import 'screens/queue_screen.dart';
import 'screens/room_detail_screen.dart';
import 'screens/rooms_screen.dart';
import 'screens/tools_screen.dart';
import 'screens/quick_add_sheet.dart';
import 'screens/update_sheet.dart';
import 'services/app_log.dart';
import 'services/baolive_controller.dart';
import 'theme/backdrop.dart';
import 'theme/flush_theme.dart';
import 'widgets/bare_icons.dart';
import 'widgets/coach_tour.dart';
import 'widgets/flush_primitives.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  final controller = BaoLiveController()..init();
  runApp(BaoLiveApp(controller: controller));
}

class BaoLiveApp extends StatelessWidget {
  const BaoLiveApp({super.key, required this.controller});

  final BaoLiveController controller;

  @override
  Widget build(BuildContext context) {
    // Only palette changes may rebuild MaterialApp: rebuilding it on every
    // controller notification (12s poll, task SSE, tab switch, …) used to
    // rebuild the whole app tree including all four tabs.
    return ValueListenableBuilder<String>(
      valueListenable: controller.appearanceTick,
      builder: (context, appearance, _) {
        return ValueListenableBuilder<BaoPaletteId>(
          valueListenable: controller.paletteTick,
          builder: (context, palette, _) {
            return MaterialApp(
              title: 'biliLive 监控',
              debugShowCheckedModeBanner: false,
              // 系统组件（输入框长按菜单、对话框、日期选择等）使用中文文案。
              locale: const Locale('zh', 'CN'),
              supportedLocales: const [Locale('zh', 'CN'), Locale('en')],
              localizationsDelegates: const [
                GlobalMaterialLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
                GlobalCupertinoLocalizations.delegate,
              ],
              theme: BaoTokens.ofPalette(palette).toThemeData().copyWith(
                pageTransitionsTheme: const PageTransitionsTheme(
                  builders: {
                    TargetPlatform.android: CupertinoPageTransitionsBuilder(),
                    TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
                  },
                ),
              ),
              // 深色配色沿用当前主题；是否启用由「我的 → 深色模式」决定。
              darkTheme: BaoTokens.ofPalette(palette, dark: true).toThemeData(),
              // 系统字号最多放大到 1.3×：实测 1.3× 起首页就出现 RenderFlex 溢出
              // （1.3× 溢 1.5px / 1.6× 溢 12px / 2.0× 溢 25px），钳制后配合
              // 各页面的“内容自适应高度”一起用。视障用户仍可放大到 1.3 倍。
              // 下限放到 0.85：系统字号调小的人不该被强行放大（小屏会挤爆），
              // 上限 1.3 是为了挡住 2.0 那种极端缩放导致的溢出。
              builder: (context, child) => MediaQuery.withClampedTextScaling(
                minScaleFactor: 0.85,
                maxScaleFactor: 1.3,
                child: child ?? const SizedBox.shrink(),
              ),
              themeMode: switch (appearance) {
                'light' => ThemeMode.light,
                'dark' => ThemeMode.dark,
                _ => ThemeMode.system,
              },
              // 状态栏 / 导航栏图标随深浅色自动切换（本应用多数页面没有 AppBar）。
              home: Builder(
                builder: (context) {
                  final t = BaoTokens.of(context);
                  return AnnotatedRegion<SystemUiOverlayStyle>(
                    value:
                        (t.isDark
                                ? SystemUiOverlayStyle.light
                                : SystemUiOverlayStyle.dark)
                            .copyWith(
                              statusBarColor: Colors.transparent,
                              systemNavigationBarColor: t.pageBg,
                              systemNavigationBarIconBrightness: t.isDark
                                  ? Brightness.light
                                  : Brightness.dark,
                            ),
                    child: BaoLiveRootShell(controller: controller),
                  );
                },
              ),
            );
          },
        );
      },
    );
  }
}

class BaoLiveRootShell extends StatefulWidget {
  const BaoLiveRootShell({super.key, required this.controller});

  final BaoLiveController controller;

  @override
  State<BaoLiveRootShell> createState() => _BaoLiveRootShellState();
}

class _BaoLiveRootShellState extends State<BaoLiveRootShell>
    with WidgetsBindingObserver {
  bool _switchingServer = false;
  bool _quickAddDialogShowing = false;
  bool _updateDialogShowing = false;
  String? _autoPromptedVersion;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.controller.addListener(_onControllerEvent);
    WidgetsBinding.instance.addPostFrameCallback((_) => _onControllerEvent());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.controller.removeListener(_onControllerEvent);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // 后台不再轮询 597KB 的全量房间列表；回前台立刻补一次（`setAppActive`
    // 内部会在 true 时触发 refreshAll）。
    widget.controller.setAppActive(state == AppLifecycleState.resumed);
    // 日志改成 400ms 批量落盘后，切后台/退出前要主动 flush 一次，
    // 否则最后几百毫秒的日志（往往正是崩溃前那几条）会丢。
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.hidden) {
      AppLog.instance.flush();
    }
    if (state == AppLifecycleState.resumed &&
        widget.controller.isAuthenticated) {
      widget.controller.refreshAll(silent: true);
      // Sense clipboard for copied live stream links automatically on resume
      widget.controller.checkClipboardForLiveUrl();
      widget.controller.checkAppUpdateIfStale();
    }
  }

  void _onControllerEvent() {
    if (!mounted || !widget.controller.isAuthenticated) return;

    // 1. Handle OS Share / Clipboard auto-detected live room URL
    final pendingUrl = widget.controller.pendingQuickAddUrl;
    if (pendingUrl != null && !_quickAddDialogShowing) {
      final url = widget.controller.consumePendingQuickAddUrl();
      if (url != null) {
        _quickAddDialogShowing = true;
        WidgetsBinding.instance.addPostFrameCallback((_) async {
          if (!mounted) return;
          await openQuickAddSheet(
            context: context,
            controller: widget.controller,
            initialUrl: url,
          );
          _quickAddDialogShowing = false;
        });
      }
    }

    // 2. Handle Notification tap deep-link to Room Detail
    final routeRoomId = widget.controller.pendingRouteRoomId;
    if (routeRoomId != null) {
      final targetId = widget.controller.consumePendingRouteRoomId();
      if (targetId != null) {
        final match = widget.controller.recorders
            .where((r) => r.id == targetId)
            .toList();
        if (match.isNotEmpty) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _openRoomDetail(match.first);
          });
        }
      }
    }

    // 3. Auto-prompt when a newer app release is detected (after onboarding,
    //    never over another modal, and once per version unless manually checked).
    _maybePromptUpdate();
  }

  void _maybePromptUpdate() {
    if (!mounted || _switchingServer) return;
    final c = widget.controller;
    if (!c.isAuthenticated || !c.onboardingSeen) return;
    if (_quickAddDialogShowing || _updateDialogShowing) return;

    final rel = c.pendingUpdatePrompt;
    if (rel == null || _autoPromptedVersion == rel.version) return;

    _autoPromptedVersion = rel.version;
    _updateDialogShowing = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted ||
          !widget.controller.isAuthenticated ||
          _switchingServer ||
          !widget.controller.onboardingSeen) {
        _updateDialogShowing = false;
        _autoPromptedVersion = null;
        return;
      }
      await openUpdateSheet(
        context: context,
        controller: widget.controller,
        preloaded: rel,
        isAutoPrompt: true,
      );
      _updateDialogShowing = false;
    });
  }

  void _openRoomDetail(RecorderItem room) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) =>
            RoomDetailScreen(controller: widget.controller, initialRoom: room),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) => _buildShell(context),
    );
  }

  Widget _buildShell(BuildContext context) {
    final c = widget.controller;
    final t = BaoTokens.of(context);

    if (c.isBooting) {
      return _BootSplash(tokens: t);
    }

    if (!c.isAuthenticated || _switchingServer) {
      return LoginScreen(
        controller: c,
        isSwitching: _switchingServer && c.isAuthenticated,
        onCancelSwitch: () {
          if (mounted) setState(() => _switchingServer = false);
        },
      );
    }

    final body = IndexedStack(
      index: c.currentTab.clamp(0, 4),
      children: [
        HomeScreen(controller: c, onOpenRoom: _openRoomDetail),
        RoomsScreen(controller: c, onOpenRoom: _openRoomDetail),
        QueueScreen(controller: c),
        ToolsScreen(controller: c),
        MineScreen(
          controller: c,
          onOpenServerSwitch: () => setState(() => _switchingServer = true),
        ),
      ],
    );

    // 首屏用的是本地快照时给一条轻提示：用户能分清「这是旧数据」和
    // 「服务端真的没有变化」，也能点一下手动重试。
    final showStaleHint =
        c.isServingSnapshot && (c.currentTab == 0 || c.currentTab == 1);

    final bodyArea = Column(
      children: [
        if (showStaleHint)
          _StaleSnapshotBanner(
            tokens: t,
            at: c.snapshotAt,
            onRetry: () => c.refreshAll(),
          ),
        Expanded(child: body),
      ],
    );

    // Wait for the first data load so the tour points at real rooms, even on
    // a slow remote server.
    final showTour = !c.onboardingSeen && c.currentTab == 0 && c.hasLoadedOnce;

    final scaffold = Scaffold(
      backgroundColor: Colors.transparent,
      body: BaoBackdrop(
        id: c.backdrop,
        strength: c.backdropStrength,
        child: bodyArea,
      ),
      bottomNavigationBar: DecoratedBox(
        decoration: BoxDecoration(
          color: t.canvas.withValues(alpha: 0.94),
          border: Border(top: BorderSide(color: t.line, width: 1)),
        ),
        child: SafeArea(
          top: false,
          child: SizedBox(
            height: 56,
            child: Row(
              children: [
                _BottomNavCell(
                  label: '首页',
                  active: c.currentTab == 0,
                  icon: BareIconKind.tabHome,
                  activeIcon: BareIconKind.tabHomeActive,
                  showAlertDot: false,
                  onTap: () => c.setTab(0),
                ),
                _BottomNavCell(
                  key: TourTargets.roomsTab,
                  label: '录制',
                  active: c.currentTab == 1,
                  icon: BareIconKind.tabRooms,
                  activeIcon: BareIconKind.tabRoomsActive,
                  showAlertDot: false,
                  onTap: () => c.setTab(1),
                ),
                _BottomNavCell(
                  key: TourTargets.queueTab,
                  label: '队列',
                  active: c.currentTab == 2,
                  icon: BareIconKind.tabQueue,
                  activeIcon: BareIconKind.tabQueueActive,
                  showAlertDot: c.hasQueueError,
                  onTap: () => c.setTab(2),
                ),
                _BottomNavCell(
                  label: '工具',
                  active: c.currentTab == 3,
                  icon: BareIconKind.tabTools,
                  activeIcon: BareIconKind.tabToolsActive,
                  showAlertDot: false,
                  onTap: () => c.setTab(3),
                ),
                _BottomNavCell(
                  key: TourTargets.mineTab,
                  label: '我的',
                  active: c.currentTab == 4,
                  icon: BareIconKind.tabMine,
                  activeIcon: BareIconKind.tabMineActive,
                  showAlertDot: c.hasAccountWarning || c.hasAppUpdate,
                  onTap: () => c.setTab(4),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    if (!showTour) return scaffold;
    return Stack(
      children: [
        scaffold,
        CoachTour(
          key: ValueKey('tour-${c.tourRun}'),
          steps: kHomeTourSteps,
          startDelay: const Duration(milliseconds: 400),
          onFinish: c.markOnboardingSeen,
        ),
      ],
    );
  }
}

/// 冷启动品牌页：以前这一段是纯空屏，用户在弱网下看到纯白一片不知道
/// 是在加载还是卡死。现在给品牌标识 + 进度条 + 一句状态说明。
class _BootSplash extends StatelessWidget {
  const _BootSplash({required this.tokens});

  final BaoTokens tokens;

  @override
  Widget build(BuildContext context) {
    final t = tokens;
    return Scaffold(
      backgroundColor: t.pageBg,
      body: Stack(
        children: [
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [t.pageBg, t.canvas],
                ),
              ),
            ),
          ),
          // 两团柔光，避免大面积纯色显得像白屏。
          Positioned(
            top: -60,
            right: -40,
            child: _BootGlow(color: t.red.withValues(alpha: 0.10), size: 220),
          ),
          Positioned(
            bottom: -70,
            left: -50,
            child: _BootGlow(color: t.red.withValues(alpha: 0.06), size: 260),
          ),
          Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 66,
                  height: 66,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: t.canvas,
                    border: Border.all(
                      color: t.red.withValues(alpha: 0.22),
                      width: 1.4,
                    ),
                    boxShadow: t.cardShadows,
                  ),
                  child: Icon(Icons.podcasts_rounded, size: 30, color: t.red),
                ),
                const SizedBox(height: 20),
                Text(
                  'biliLive 监控',
                  style: TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.4,
                    color: t.ink1,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  '正在连接电脑端，读取直播间…',
                  style: TextStyle(fontSize: 13, color: t.ink3),
                ),
                const SizedBox(height: 24),
                ClipRRect(
                  borderRadius: BorderRadius.circular(2),
                  child: SizedBox(
                    width: 108,
                    child: LinearProgressIndicator(
                      minHeight: 2.5,
                      backgroundColor: t.line,
                      color: t.red,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _BootGlow extends StatelessWidget {
  const _BootGlow({required this.color, required this.size});

  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: RadialGradient(colors: [color, color.withValues(alpha: 0)]),
      ),
    );
  }
}

/// 「当前显示的是上次缓存」提示条，点右侧可立即重试。
class _StaleSnapshotBanner extends StatelessWidget {
  const _StaleSnapshotBanner({
    required this.tokens,
    required this.at,
    required this.onRetry,
  });

  final BaoTokens tokens;
  final DateTime? at;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final t = tokens;
    final stamp = at;
    final label = stamp == null
        ? '显示本地缓存，正在同步…'
        : '显示 ${_fmt(stamp)} 的缓存，正在同步…';
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onRetry,
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(14, 7, 12, 7),
          color: t.red.withValues(alpha: 0.06),
          child: Row(
            children: [
              SizedBox(
                width: 11,
                height: 11,
                child: CircularProgressIndicator(
                  strokeWidth: 1.6,
                  color: t.red.withValues(alpha: 0.8),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, color: t.ink2),
                ),
              ),
              Text(
                '重试',
                style: TextStyle(
                  fontSize: 12,
                  color: t.red,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _fmt(DateTime at) {
    final today = DateTime.now();
    final sameDay =
        at.year == today.year && at.month == today.month && at.day == today.day;
    final hm =
        '${at.hour.toString().padLeft(2, '0')}:${at.minute.toString().padLeft(2, '0')}';
    if (sameDay) return '今天 $hm';
    return '${at.month}-${at.day} $hm';
  }
}

class _BottomNavCell extends StatelessWidget {
  const _BottomNavCell({
    super.key,
    required this.label,
    required this.active,
    required this.icon,
    required this.activeIcon,
    required this.showAlertDot,
    required this.onTap,
  });

  final String label;
  final bool active;
  final BareIconKind icon;
  final BareIconKind activeIcon;
  final bool showAlertDot;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = BaoTokens.of(context);
    final color = active ? t.navActive : t.ink3;

    return Expanded(
      // 底部导航是纯自绘图标+文字，读屏默认只会念「首页」两个字而不说是
      // 标签还是按钮。这里补 button/selected 语义，TalkBack 才能念出
      // 「首页，已选中，标签」。
      child: Semantics(
        button: true,
        selected: active,
        label: showAlertDot ? '$label，有新提醒' : label,
        child: InkWell(
          onTap: onTap,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  BareDuotoneIcon(
                    active ? activeIcon : icon,
                    size: 20,
                    primaryOverride: color,
                  ),
                  const SizedBox(height: 3),
                  Text(
                    label,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: active ? FontWeight.w600 : FontWeight.w400,
                      color: color,
                    ),
                  ),
                ],
              ),
              if (showAlertDot)
                Positioned(
                  top: 8,
                  right: 30,
                  child: StatusDot(color: t.red, size: 5.5),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
