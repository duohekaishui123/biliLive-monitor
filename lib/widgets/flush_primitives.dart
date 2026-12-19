import 'package:flutter/material.dart';
import '../theme/flush_theme.dart';

/// 1px whisper-thin hairline directly on #FFFFFF canvas.
class FlushHairline extends StatelessWidget {
  const FlushHairline({super.key, this.strong = false});

  final bool strong;

  @override
  Widget build(BuildContext context) {
    final t = BaoTokens.of(context);
    return Container(
      height: 1,
      width: double.infinity,
      color: strong ? t.lineStrong : t.line,
    );
  }
}

/// 6.5px solid flat semantic status dot.
class StatusDot extends StatelessWidget {
  const StatusDot({super.key, required this.color, this.size = 6.5});

  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
    );
  }
}

/// 4px / 6px thin flat progress line directly on #FFFFFF.
class ThinProgressBar extends StatelessWidget {
  const ThinProgressBar({
    super.key,
    required this.progress,
    required this.color,
    this.secondaryFraction = 0,
    this.secondaryColor,
    this.height = 4,
  });

  final double progress;
  final Color color;
  final double secondaryFraction;
  final Color? secondaryColor;
  final double height;

  @override
  Widget build(BuildContext context) {
    final t = BaoTokens.of(context);
    final p1 = progress.clamp(0.0, 1.0);
    final p2 = secondaryFraction.clamp(0.0, 1.0 - p1);

    return ClipRRect(
      borderRadius: BorderRadius.circular(99),
      child: Container(
        height: height,
        width: double.infinity,
        color: t.trackBg,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final maxW = constraints.maxWidth;
            return Row(
              children: [
                if (p1 > 0)
                  Container(width: maxW * p1, height: height, color: color),
                if (p2 > 0 && secondaryColor != null)
                  Container(
                    width: maxW * p2,
                    height: height,
                    color: secondaryColor,
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// Clean flat 36x20 emerald switch matching `.sw` in prototype.
class FlushSwitch extends StatelessWidget {
  const FlushSwitch({super.key, required this.value, this.onChanged});

  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final t = BaoTokens.of(context);
    final core = AnimatedContainer(
      duration: const Duration(milliseconds: 160),
      curve: Curves.easeOutCubic,
      width: 36,
      height: 20,
      padding: const EdgeInsets.all(2.5),
      decoration: BoxDecoration(
        color: value ? t.emerald : t.trackBg,
        borderRadius: BorderRadius.circular(99),
      ),
      alignment: value ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        width: 15,
        height: 15,
        decoration: const BoxDecoration(
          color: Colors.white,
          shape: BoxShape.circle,
          boxShadow: [
            BoxShadow(
              color: Color(0x1F000000),
              blurRadius: 2,
              offset: Offset(0, 1),
            ),
          ],
        ),
      ),
    );

    if (onChanged == null) return core;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => onChanged!(!value),
      child: core,
    );
  }
}

/// Pure flush underline tab strip on #FFFFFF (ZERO gray segmented box!).
class FlushUnderlineTabs extends StatelessWidget {
  const FlushUnderlineTabs({
    super.key,
    required this.labels,
    required this.selectedIndex,
    required this.onSelected,
    this.trailing,
    this.gap = 24,
    this.padding = EdgeInsets.zero,
  });

  final List<String> labels;
  final int selectedIndex;
  final ValueChanged<int> onSelected;
  final Widget? trailing;
  final double gap;

  /// 标签行的左右内边距；外层已经给过 padding 的页面传 EdgeInsets.zero。
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final t = BaoTokens.of(context);
    return Container(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: t.line, width: 1)),
      ),
      child: Row(
        children: [
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: padding,
              child: Row(
                children: [
                  for (var i = 0; i < labels.length; i++) ...[
                    if (i > 0) SizedBox(width: gap),
                    _UnderlineTabItem(
                      label: labels[i],
                      active: i == selectedIndex,
                      onTap: () => onSelected(i),
                    ),
                  ],
                ],
              ),
            ),
          ),
          if (trailing != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: trailing,
            ),
        ],
      ),
    );
  }
}

class _UnderlineTabItem extends StatelessWidget {
  const _UnderlineTabItem({
    required this.label,
    required this.active,
    required this.onTap,
  });

  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = BaoTokens.of(context);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: IntrinsicWidth(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.only(bottom: 9),
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                  color: active ? t.ink1 : t.ink3,
                ),
              ),
            ),
            Container(
              height: 2,
              margin: const EdgeInsets.symmetric(horizontal: 4),
              decoration: BoxDecoration(
                color: active ? t.navActive : Colors.transparent,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Pure-white flush 2-column hairline action bar (ZERO capsule buttons!).
class FlushTwoActionRow extends StatelessWidget {
  const FlushTwoActionRow({
    super.key,
    required this.leftLabel,
    required this.onLeftTap,
    required this.rightLabel,
    required this.onRightTap,
    this.leftLeading,
    this.rightLeading,
    this.leftColor,
    this.rightColor,
    this.leftBold = false,
    this.rightBold = true,
    this.topBorder = false,
    this.bottomBorder = true,
    this.verticalPadding = 15,
    this.busySide,
  });

  final String leftLabel;
  final VoidCallback? onLeftTap;
  final String rightLabel;
  final VoidCallback? onRightTap;
  final Widget? leftLeading;
  final Widget? rightLeading;
  final Color? leftColor;
  final Color? rightColor;
  final bool leftBold;
  final bool rightBold;
  final bool topBorder;
  final bool bottomBorder;
  final double verticalPadding;
  final int? busySide; // 0 = left busy, 1 = right busy

  @override
  Widget build(BuildContext context) {
    final t = BaoTokens.of(context);
    return Container(
      decoration: BoxDecoration(
        border: Border(
          top: topBorder
              ? BorderSide(color: t.line, width: 1)
              : BorderSide.none,
          bottom: bottomBorder
              ? BorderSide(color: t.line, width: 1)
              : BorderSide.none,
        ),
      ),
      padding: EdgeInsets.symmetric(vertical: verticalPadding),
      child: IntrinsicHeight(
        child: Row(
          children: [
            Expanded(
              child: _FlushActionCell(
                label: leftLabel,
                leading: leftLeading,
                color: leftColor ?? t.ink1,
                bold: leftBold,
                busy: busySide == 0,
                onTap: onLeftTap,
              ),
            ),
            Container(
              width: 1,
              margin: const EdgeInsets.symmetric(vertical: 2),
              color: t.line,
            ),
            Expanded(
              child: _FlushActionCell(
                label: rightLabel,
                leading: rightLeading,
                color: rightColor ?? t.navActive,
                bold: rightBold,
                busy: busySide == 1,
                onTap: onRightTap,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FlushActionCell extends StatelessWidget {
  const _FlushActionCell({
    required this.label,
    required this.color,
    required this.bold,
    required this.busy,
    this.leading,
    this.onTap,
  });

  final String label;
  final Widget? leading;
  final Color color;
  final bool bold;
  final bool busy;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: busy ? null : onTap,
      child: Center(
        child: busy
            ? SizedBox(
                width: 15,
                height: 15,
                child: CircularProgressIndicator(
                  strokeWidth: 1.8,
                  color: color,
                ),
              )
            : Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (leading != null) ...[leading!, const SizedBox(width: 6)],
                  Text(
                    label,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: bold ? FontWeight.w600 : FontWeight.w500,
                      color: color,
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}

/// Pure flush-on-white underlined text input (ZERO gray input box!).
class FlushUnderlineField extends StatefulWidget {
  const FlushUnderlineField({
    super.key,
    required this.label,
    required this.controller,
    required this.hintText,
    this.leading,
    this.trailing,
    this.obscureText = false,
    this.keyboardType,
    this.onSubmitted,
    this.onChanged,
    this.focusNode,
    this.errorText,
    this.ghostSuffix,
  });

  final String label;
  final TextEditingController controller;
  final String hintText;
  final Widget? leading;
  final Widget? trailing;
  final bool obscureText;
  final TextInputType? keyboardType;
  final ValueChanged<String>? onSubmitted;
  final ValueChanged<String>? onChanged;
  final FocusNode? focusNode;

  /// Short inline error under the line (turns label and line red).
  final String? errorText;

  /// Grey text drawn right after what was typed (e.g. ":18010").
  final String? ghostSuffix;

  @override
  State<FlushUnderlineField> createState() => _FlushUnderlineFieldState();
}

class _FlushUnderlineFieldState extends State<FlushUnderlineField> {
  FocusNode? _ownFocus;
  FocusNode get _focus => widget.focusNode ?? (_ownFocus ??= FocusNode());
  bool _hasFocus = false;

  void _onFocus() {
    if (mounted) setState(() => _hasFocus = _focus.hasFocus);
  }

  @override
  void initState() {
    super.initState();
    _focus.addListener(_onFocus);
  }

  @override
  void dispose() {
    _focus.removeListener(_onFocus);
    _ownFocus?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = BaoTokens.of(context);
    final hasError = widget.errorText != null;
    final inputStyle = numStyle(
      TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: t.ink1),
    );
    final field = AnimatedContainer(
      duration: const Duration(milliseconds: 160),
      padding: const EdgeInsets.only(top: 14, bottom: 11),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(
            color: hasError ? t.red : (_hasFocus ? t.navActive : t.lineStrong),
            width: hasError || _hasFocus ? 1.5 : 1,
          ),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            widget.label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w500,
              color: hasError ? t.red : t.ink3,
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              if (widget.leading != null) ...[
                widget.leading!,
                const SizedBox(width: 10),
              ],
              Expanded(
                child: Stack(
                  alignment: Alignment.centerLeft,
                  children: [
                    if ((widget.ghostSuffix ?? '').isNotEmpty)
                      IgnorePointer(
                        child: ValueListenableBuilder<TextEditingValue>(
                          valueListenable: widget.controller,
                          builder: (context, v, _) => Text.rich(
                            TextSpan(
                              style: inputStyle,
                              children: [
                                TextSpan(
                                  text: v.text,
                                  style: const TextStyle(
                                    color: Colors.transparent,
                                  ),
                                ),
                                TextSpan(
                                  text: widget.ghostSuffix,
                                  style: TextStyle(
                                    color: t.ink3.withValues(alpha: 0.7),
                                  ),
                                ),
                              ],
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.clip,
                          ),
                        ),
                      ),
                    TextField(
                      controller: widget.controller,
                      focusNode: _focus,
                      obscureText: widget.obscureText,
                      keyboardType: widget.keyboardType,
                      onSubmitted: widget.onSubmitted,
                      onChanged: widget.onChanged,
                      style: inputStyle,
                      decoration: InputDecoration(
                        isDense: true,
                        contentPadding: EdgeInsets.zero,
                        border: InputBorder.none,
                        hintText: widget.hintText,
                        hintStyle: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w400,
                          color: t.ink3,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (widget.trailing != null) ...[
                const SizedBox(width: 8),
                widget.trailing!,
              ],
            ],
          ),
        ],
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        field,
        AnimatedSize(
          duration: const Duration(milliseconds: 160),
          alignment: Alignment.topLeft,
          child: hasError
              ? Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    widget.errorText!,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: t.red,
                    ),
                  ),
                )
              : const SizedBox(width: double.infinity),
        ),
      ],
    );
  }
}

/// Pure-white flush bottom sheet container (ZERO gray cards inside).
Future<T?> showFlushBottomSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
}) {
  final t = BaoTokens.of(context);
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    backgroundColor: t.canvas,
    barrierColor: t.mask,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
    ),
    builder: (ctx) {
      final bottomInset = MediaQuery.of(ctx).viewInsets.bottom;
      return SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.fromLTRB(20, 12, 20, 16 + bottomInset),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 34,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 12),
                  decoration: BoxDecoration(
                    color: t.lineStrong,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              builder(ctx),
            ],
          ),
        ),
      );
    },
  );
}

/// Top pill toast feedback matching `.toast` in prototype.
///
/// 全项目**唯一**的轻提示入口：以前 `showFlushToast` / `showToolResult` /
/// 直接 `ScaffoldMessenger.showSnackBar` 三套并存，同一个「已复制」在三处
/// 长得都不一样（胶囊 / 直角条 / 系统默认）。现在错误态也走这里，只是
/// 换成红色圆角条 + 5 秒停留。
void showFlushToast(
  BuildContext context,
  String message, {
  bool error = false,
}) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;
  showFlushToastOn(messenger, message, error: error);
}

/// Same toast, but from a captured [ScaffoldMessengerState]. Use this when the
/// sheet/screen is popped right before showing the toast: looking up the
/// messenger from a deactivated context throws in debug builds.
void showFlushToastOn(
  ScaffoldMessengerState messenger,
  String message, {
  bool error = false,
}) {
  final tokens = BaoTokens.of(messenger.context);
  final isDark = tokens.isDark;
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        // 深色模式下抬亮胶囊底色，避免和近黑色画布糊在一起；
        // 错误态统一用主题红，不再依赖各页面自己挑颜色。
        backgroundColor: error
            ? tokens.red
            : (isDark ? const Color(0xFF2B3442) : const Color(0xFF181C24)),
        elevation: 0,
        margin: EdgeInsets.fromLTRB(error ? 24 : 48, 0, error ? 24 : 48, 24),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        shape: error
            ? RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))
            : const StadiumBorder(),
        duration: Duration(milliseconds: error ? 5000 : 1800),
        content: Text(
          message,
          textAlign: TextAlign.center,
          maxLines: 4,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 13,
            fontWeight: FontWeight.w500,
          ),
        ),
      ),
    );
}
