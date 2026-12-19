import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Three finalized pure-light multi-semantic palettes from the UI prototype.
/// Zero dark-mode muddy blocks, zero gray card fills, unbroken #FFFFFF canvas.
enum BaoPaletteId {
  cloudMulti('cloud-multi', '云雾多色'),
  apricotMulti('apricot-multi', '暖杏多色'),
  mintMulti('mint-multi', '薄荷多色');

  const BaoPaletteId(this.key, this.label);
  final String key;
  final String label;

  BaoPaletteId next() {
    final values = BaoPaletteId.values;
    return values[(index + 1) % values.length];
  }

  static BaoPaletteId fromKey(String? key) {
    for (final item in BaoPaletteId.values) {
      if (item.key == key) return item;
    }
    return BaoPaletteId.cloudMulti;
  }
}

@immutable
class BaoTokens extends ThemeExtension<BaoTokens> {
  const BaoTokens({
    required this.paletteId,
    required this.isDark,
    required this.headBg,
    required this.headFg,
    required this.headMuted,
    required this.headPill,
    required this.canvas,
    required this.pageBg,
    required this.rowHover,
    required this.line,
    required this.lineStrong,
    required this.trackBg,
    required this.ink1,
    required this.ink2,
    required this.ink3,
    required this.navActive,
    required this.red,
    required this.blue,
    required this.violet,
    required this.emerald,
    required this.orange,
    required this.amber,
    required this.pink,
    required this.playerBg,
    required this.mask,
  });

  final BaoPaletteId paletteId;

  /// 是否为深色令牌（跟随系统深色模式时启用）。
  final bool isDark;
  final Color headBg;
  final Color headFg;
  final Color headMuted;
  final Color headPill;

  /// 卡片面：比页面亮一档，浅色是纯白、深色比 [pageBg] 亮 3~4%。
  final Color canvas;

  /// 页面底色：垫在所有卡片之下，浅色带一点配色倾向、深色更深一档，
  /// 这样卡片才有「浮起来」的层次，而不是白卡贴白底。
  final Color pageBg;
  final Color rowHover;
  final Color line;
  final Color lineStrong;
  final Color trackBg;
  final Color ink1;
  final Color ink2;
  final Color ink3;
  final Color navActive;
  final Color red;
  final Color blue;
  final Color violet;
  final Color emerald;
  final Color orange;
  final Color amber;
  final Color pink;
  final Color playerBg;
  final Color mask;

  static const cloud = BaoTokens(
    paletteId: BaoPaletteId.cloudMulti,
    isDark: false,
    headBg: Color(0xFFEAF0F8),
    headFg: Color(0xFF181D27),
    headMuted: Color(0xFF6C778B),
    headPill: Color(0xFFFFFFFF),
    canvas: Color(0xFFFFFFFF),
    pageBg: Color(0xFFF4F6FA),
    rowHover: Color(0xFFFAFBFD),
    line: Color(0xFFEEF1F6),
    lineStrong: Color(0xFFE5EAF2),
    trackBg: Color(0xFFEDF1F7),
    ink1: Color(0xFF181D27),
    ink2: Color(0xFF5C6678),
    ink3: Color(0xFF737C8B),
    navActive: Color(0xFF2563EB),
    red: Color(0xFFE5484D),
    blue: Color(0xFF2563EB),
    violet: Color(0xFF7C3AED),
    emerald: Color(0xFF0D9F6E),
    orange: Color(0xFFEA580C),
    amber: Color(0xFFD97706),
    pink: Color(0xFFE11D74),
    playerBg: Color(0xFF232936),
    mask: Color(0x57121722),
  );

  static const apricot = BaoTokens(
    paletteId: BaoPaletteId.apricotMulti,
    isDark: false,
    headBg: Color(0xFFF6EFE6),
    headFg: Color(0xFF1F1D1A),
    headMuted: Color(0xFF7C7367),
    headPill: Color(0xFFFFFFFF),
    canvas: Color(0xFFFFFFFF),
    pageBg: Color(0xFFF8F4ED),
    rowHover: Color(0xFFFBFBF9),
    line: Color(0xFFF0EDE7),
    lineStrong: Color(0xFFE6E2DA),
    trackBg: Color(0xFFEFECE6),
    ink1: Color(0xFF1C1E22),
    ink2: Color(0xFF5F646E),
    ink3: Color(0xFF767A81),
    navActive: Color(0xFF0F766E),
    red: Color(0xFFE04F44),
    blue: Color(0xFF0284C7),
    violet: Color(0xFF6D5BD0),
    emerald: Color(0xFF0D9F6E),
    orange: Color(0xFFD96518),
    amber: Color(0xFFD07A08),
    pink: Color(0xFFD6336C),
    playerBg: Color(0xFF252830),
    mask: Color(0x5714161C),
  );

  static const mint = BaoTokens(
    paletteId: BaoPaletteId.mintMulti,
    isDark: false,
    headBg: Color(0xFFE7F3EE),
    headFg: Color(0xFF16211E),
    headMuted: Color(0xFF627871),
    headPill: Color(0xFFFFFFFF),
    canvas: Color(0xFFFFFFFF),
    pageBg: Color(0xFFF2F7F4),
    rowHover: Color(0xFFF9FCFB),
    line: Color(0xFFECF2EF),
    lineStrong: Color(0xFFE1EAE6),
    trackBg: Color(0xFFEBF1EE),
    ink1: Color(0xFF16201D),
    ink2: Color(0xFF596964),
    ink3: Color(0xFF717F7A),
    navActive: Color(0xFF0D9F6E),
    red: Color(0xFFE5484D),
    blue: Color(0xFF2563EB),
    violet: Color(0xFF7C3AED),
    emerald: Color(0xFF0D9F6E),
    orange: Color(0xFFEA580C),
    amber: Color(0xFFD97706),
    pink: Color(0xFFE11D74),
    playerBg: Color(0xFF20292A),
    mask: Color(0x57101816),
  );

  // ---------------------------------------------------------------------------
  // 深色令牌：跟随系统深色模式时使用，保留三套配色的冷暖倾向。
  // ---------------------------------------------------------------------------

  static const cloudDark = BaoTokens(
    paletteId: BaoPaletteId.cloudMulti,
    isDark: true,
    headBg: Color(0xFF171C24),
    headFg: Color(0xFFECF0F6),
    headMuted: Color(0xFF98A3B3),
    headPill: Color(0xFF232B36),
    canvas: Color(0xFF0F1318),
    pageBg: Color(0xFF0A0D12),
    rowHover: Color(0xFF161B22),
    line: Color(0xFF212832),
    lineStrong: Color(0xFF2C3542),
    trackBg: Color(0xFF242C36),
    ink1: Color(0xFFECF0F6),
    ink2: Color(0xFFA6B0BF),
    ink3: Color(0xFF74808F),
    navActive: Color(0xFF5B9DFF),
    red: Color(0xFFFF6B70),
    blue: Color(0xFF5B9DFF),
    violet: Color(0xFFA78BFA),
    emerald: Color(0xFF34D399),
    orange: Color(0xFFFB923C),
    amber: Color(0xFFFBBF24),
    pink: Color(0xFFF472B6),
    playerBg: Color(0xFF080A0D),
    mask: Color(0xA6000000),
  );

  static const apricotDark = BaoTokens(
    paletteId: BaoPaletteId.apricotMulti,
    isDark: true,
    headBg: Color(0xFF1C1916),
    headFg: Color(0xFFF1EDE7),
    headMuted: Color(0xFFA69C8E),
    headPill: Color(0xFF2A251F),
    canvas: Color(0xFF14110E),
    pageBg: Color(0xFF0E0B08),
    rowHover: Color(0xFF1B1713),
    line: Color(0xFF28221C),
    lineStrong: Color(0xFF362E26),
    trackBg: Color(0xFF2C2620),
    ink1: Color(0xFFF1EDE7),
    ink2: Color(0xFFB0A79A),
    ink3: Color(0xFF80776C),
    navActive: Color(0xFF2DD4BF),
    red: Color(0xFFFF7268),
    blue: Color(0xFF4CB8F0),
    violet: Color(0xFFA594F0),
    emerald: Color(0xFF34D399),
    orange: Color(0xFFFB9A4B),
    amber: Color(0xFFF5B942),
    pink: Color(0xFFF472B6),
    playerBg: Color(0xFF0B0908),
    mask: Color(0xA6000000),
  );

  static const mintDark = BaoTokens(
    paletteId: BaoPaletteId.mintMulti,
    isDark: true,
    headBg: Color(0xFF141C19),
    headFg: Color(0xFFE9F2EF),
    headMuted: Color(0xFF93A79F),
    headPill: Color(0xFF1F2A26),
    canvas: Color(0xFF0D1412),
    pageBg: Color(0xFF080E0C),
    rowHover: Color(0xFF141C19),
    line: Color(0xFF1F2925),
    lineStrong: Color(0xFF2A3733),
    trackBg: Color(0xFF222E2A),
    ink1: Color(0xFFE9F2EF),
    ink2: Color(0xFFA2B3AD),
    ink3: Color(0xFF71837C),
    navActive: Color(0xFF34D399),
    red: Color(0xFFFF6B70),
    blue: Color(0xFF5B9DFF),
    violet: Color(0xFFA78BFA),
    emerald: Color(0xFF34D399),
    orange: Color(0xFFFB923C),
    amber: Color(0xFFFBBF24),
    pink: Color(0xFFF472B6),
    playerBg: Color(0xFF070C0B),
    mask: Color(0xA6000000),
  );

  static BaoTokens ofPalette(BaoPaletteId id, {bool dark = false}) {
    if (dark) {
      switch (id) {
        case BaoPaletteId.cloudMulti:
          return cloudDark;
        case BaoPaletteId.apricotMulti:
          return apricotDark;
        case BaoPaletteId.mintMulti:
          return mintDark;
      }
    }
    switch (id) {
      case BaoPaletteId.cloudMulti:
        return cloud;
      case BaoPaletteId.apricotMulti:
        return apricot;
      case BaoPaletteId.mintMulti:
        return mint;
    }
  }

  static BaoTokens of(BuildContext context) {
    return Theme.of(context).extension<BaoTokens>() ?? cloud;
  }

  ThemeData toThemeData() {
    final brightness = isDark ? Brightness.dark : Brightness.light;
    final baseScheme = isDark
        ? const ColorScheme.dark()
        : const ColorScheme.light();
    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      scaffoldBackgroundColor: pageBg,
      canvasColor: pageBg,
      splashFactory: NoSplash.splashFactory,
      highlightColor: rowHover,
      hoverColor: rowHover,
      dividerColor: line,
      colorScheme: baseScheme.copyWith(
        primary: navActive,
        secondary: blue,
        surface: canvas,
        error: red,
        onPrimary: isDark ? const Color(0xFF0C1014) : Colors.white,
        onSurface: ink1,
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: canvas,
        foregroundColor: ink1,
        elevation: 0,
        scrolledUnderElevation: 0,
        systemOverlayStyle:
            (isDark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark)
                .copyWith(
                  statusBarColor: Colors.transparent,
                  systemNavigationBarColor: pageBg,
                  systemNavigationBarIconBrightness: isDark
                      ? Brightness.light
                      : Brightness.dark,
                ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: canvas,
        surfaceTintColor: Colors.transparent,
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: canvas,
        surfaceTintColor: Colors.transparent,
      ),
      extensions: <ThemeExtension<dynamic>>[this],
    );
  }

  /// 卡面浮起投影：浅色用 6% 冷灰两层（贴地 + 扩散），深色用 28% 纯黑一层。
  /// 只在「卡片压在 pageBg 上」的地方使用，列表内嵌块不叠，避免糊成一片。
  List<BoxShadow> get cardShadows => isDark
      ? const [
          BoxShadow(
            color: Color(0x47000000),
            blurRadius: 16,
            offset: Offset(0, 6),
          ),
        ]
      : const [
          BoxShadow(
            color: Color(0x0F101828),
            blurRadius: 14,
            offset: Offset(0, 4),
          ),
          BoxShadow(
            color: Color(0x08101828),
            blurRadius: 3,
            offset: Offset(0, 1),
          ),
        ];

  /// Palettes are swapped wholesale via [ofPalette]; there is no partial
  /// override, so this only exists to satisfy [ThemeExtension].
  @override
  BaoTokens copyWith() => this;

  @override
  BaoTokens lerp(ThemeExtension<BaoTokens>? other, double t) {
    if (other is! BaoTokens) return this;
    return t < 0.5 ? this : other;
  }
}

/// Tabular numeric text style matching `.num` in prototype.
TextStyle numStyle(TextStyle base) {
  return base.copyWith(
    fontFeatures: const [FontFeature.tabularFigures()],
    letterSpacing: -0.2,
  );
}

/// 字号阶梯（唯一来源，新代码请用这里的常量，不要再写字面量）。
///
/// 1.2.7 之前全项目有 24 种字号，其中 9 种是半像素（10.5/11.5/12.5/13.5/
/// 14.5/15.5/16.5/13.2/22.5），既难维护，在 1x 屏上也会因为亚像素取整
/// 出现「同一行文字高低不齐」。1.2.8 已把这些统一到整数档，本类用来固化
/// 阶梯，避免后续又漂回去。
class BaoType {
  const BaoType._();

  static const double micro = 10; // 角标、极小说明
  static const double caption = 11; // 辅助说明、时间戳
  static const double label = 12; // 列表副标题、表单标签
  static const double body = 13; // 主正文（最常用）
  static const double bodyLg = 14; // 卡片标题、正文强调
  static const double title = 16; // 区块标题
  static const double headline = 18; // 页面主标题
  static const double stat = 22; // 统计数字
  static const double display = 28; // 大号数字
  static const double hero = 30; // 首页首屏数字
}

/// 语义色（跨调色板固定，不随明暗/主题切换）。
///
/// 之前这些值以 `Color(0xFFD9534F)` 之类的字面量散落在 5 个文件里，
/// 同一个「错误红」抄了 3 份、改一次要全局搜；现在统一从这里取。
class BaoSemantic {
  const BaoSemantic._();

  /// 错误 / 危险操作（删除、失败）。
  static const Color danger = Color(0xFFD9534F);

  /// 警告（日志 WRN、降级提示）。
  static const Color warning = Color(0xFFC98A00);

  /// 成功（连接正常、保存成功）。
  static const Color success = Color(0xFF0D9F6E);

  /// 信息（链接、中性强调）。
  static const Color info = Color(0xFF2563EB);

  /// 封面渐变与图片文字遮罩的基色（近黑蓝），与原型 `.cover` 一致。
  static const Color inkBase = Color(0xFF181D27);
}
