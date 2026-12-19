import 'package:flutter/material.dart';

import '../theme/flush_theme.dart';
import 'flush_primitives.dart';

class ToolPageScaffold extends StatelessWidget {
  const ToolPageScaffold({
    super.key,
    required this.title,
    required this.body,
    this.subtitle,
    this.actions,
    this.bottom,
    this.scrollable = true,
    this.onRefresh,
  });

  final String title;
  final String? subtitle;
  final Widget body;
  final List<Widget>? actions;
  final Widget? bottom;
  final bool scrollable;
  final Future<void> Function()? onRefresh;

  @override
  Widget build(BuildContext context) {
    final t = BaoTokens.of(context);
    final content = scrollable
        ? SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
            child: body,
          )
        : body;
    return Scaffold(
      backgroundColor: t.pageBg,
      appBar: AppBar(
        titleSpacing: 4,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
            ),
            if (subtitle != null)
              Text(
                subtitle!,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w400,
                  color: t.ink3,
                ),
              ),
          ],
        ),
        actions: actions,
      ),
      body: SafeArea(
        top: false,
        child: onRefresh == null
            ? content
            : RefreshIndicator(onRefresh: onRefresh!, child: content),
      ),
      bottomNavigationBar: bottom == null
          ? null
          : SafeArea(top: false, child: bottom!),
    );
  }
}

class ToolSection extends StatelessWidget {
  const ToolSection({
    super.key,
    required this.title,
    this.description,
    required this.children,
  });

  final String title;
  final String? description;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final t = BaoTokens.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            title,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: t.ink1,
            ),
          ),
          if (description != null) ...[
            const SizedBox(height: 5),
            Text(
              description!,
              style: TextStyle(fontSize: 12, height: 1.5, color: t.ink3),
            ),
          ],
          const SizedBox(height: 8),
          ...children,
        ],
      ),
    );
  }
}

class ToolTextField extends StatelessWidget {
  const ToolTextField({
    super.key,
    required this.label,
    required this.controller,
    this.hint,
    this.helper,
    this.suffix,
    this.keyboardType,
    this.maxLines = 1,
    this.obscureText = false,
    this.enabled = true,
    this.onChanged,
  });

  final String label;
  final TextEditingController controller;
  final String? hint;
  final String? helper;
  final Widget? suffix;
  final TextInputType? keyboardType;
  final int maxLines;
  final bool obscureText;
  final bool enabled;
  final ValueChanged<String>? onChanged;

  @override
  Widget build(BuildContext context) {
    final t = BaoTokens.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: TextStyle(fontSize: 12, color: t.ink2)),
          Row(
            crossAxisAlignment: maxLines > 1
                ? CrossAxisAlignment.start
                : CrossAxisAlignment.center,
            children: [
              Expanded(
                child: TextField(
                  controller: controller,
                  enabled: enabled,
                  keyboardType: keyboardType,
                  maxLines: maxLines,
                  // maxLines 必须 >= minLines，否则 TextField 会直接断言崩溃；
                  // 之前写死 3，遇到 maxLines: 2 的单行双行输入框就红屏。
                  minLines: maxLines > 1 ? (maxLines < 3 ? maxLines : 3) : 1,
                  obscureText: obscureText,
                  onChanged: onChanged,
                  style: TextStyle(fontSize: 14, color: t.ink1),
                  decoration: InputDecoration(
                    hintText: hint,
                    hintStyle: TextStyle(color: t.ink3, fontSize: 13),
                    isDense: true,
                    filled: true,
                    fillColor: t.canvas,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 10,
                    ),
                    // 电脑端设置页每个输入项都是一个圆角方框（Element Plus
                    // 的 el-input）。之前这里是下划线，深色/浅色下都看不出
                    // 字段边界，整页像一堆漂浮文字。
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: BorderSide(color: t.line),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: BorderSide(color: t.line),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: BorderSide(color: t.navActive, width: 1.4),
                    ),
                    disabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: BorderSide(color: t.line),
                    ),
                  ),
                ),
              ),
              if (suffix != null) ...[
                const SizedBox(width: 8),
                Padding(
                  padding: EdgeInsets.only(top: maxLines > 1 ? 8 : 0),
                  child: suffix!,
                ),
              ],
            ],
          ),
          if (helper != null)
            Padding(
              padding: const EdgeInsets.only(top: 5),
              child: Text(
                helper!,
                style: TextStyle(fontSize: 11, height: 1.4, color: t.ink3),
              ),
            ),
        ],
      ),
    );
  }
}

class ToolPathField extends StatelessWidget {
  const ToolPathField({
    super.key,
    required this.label,
    required this.controller,
    required this.onBrowse,
    this.hint = '点击选择服务端路径，也可手动输入',
    this.browseLabel = '选择',
    this.enabled = true,
  });

  final String label;
  final TextEditingController controller;
  final VoidCallback onBrowse;
  final String hint;
  final String browseLabel;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final t = BaoTokens.of(context);
    return ToolTextField(
      label: label,
      controller: controller,
      hint: hint,
      enabled: enabled,
      suffix: SizedBox(
        height: 40,
        child: TextButton(
          onPressed: enabled ? onBrowse : null,
          style: TextButton.styleFrom(
            foregroundColor: t.navActive,
            padding: const EdgeInsets.symmetric(horizontal: 12),
          ),
          child: Text(browseLabel),
        ),
      ),
    );
  }
}

class ToolDropdown<T> extends StatelessWidget {
  const ToolDropdown({
    super.key,
    required this.label,
    required this.value,
    required this.items,
    required this.onChanged,
    this.itemLabel,
    this.helper,
  });

  final String label;
  final T? value;
  final List<T> items;
  final ValueChanged<T?>? onChanged;
  final String Function(T)? itemLabel;
  final String? helper;

  @override
  Widget build(BuildContext context) {
    final t = BaoTokens.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: TextStyle(fontSize: 12, color: t.ink2)),
          DropdownButtonFormField<T>(
            initialValue: value,
            isExpanded: true,
            icon: const Icon(Icons.keyboard_arrow_down, size: 20),
            style: TextStyle(fontSize: 14, color: t.ink1),
            decoration: InputDecoration(
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(vertical: 8),
              enabledBorder: UnderlineInputBorder(
                borderSide: BorderSide(color: t.lineStrong),
              ),
              focusedBorder: UnderlineInputBorder(
                borderSide: BorderSide(color: t.navActive, width: 1.5),
              ),
            ),
            items: items
                .map(
                  (item) => DropdownMenuItem<T>(
                    value: item,
                    child: Text(
                      itemLabel?.call(item) ?? item.toString(),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                )
                .toList(),
            onChanged: onChanged,
          ),
          if (helper != null)
            Padding(
              padding: const EdgeInsets.only(top: 5),
              child: Text(
                helper!,
                style: TextStyle(fontSize: 11, color: t.ink3),
              ),
            ),
        ],
      ),
    );
  }
}

class ToolSwitchRow extends StatelessWidget {
  const ToolSwitchRow({
    super.key,
    required this.title,
    required this.value,
    required this.onChanged,
    this.subtitle,
  });

  final String title;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final t = BaoTokens.of(context);
    return InkWell(
      onTap: () => onChanged(!value),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: TextStyle(fontSize: 14, color: t.ink1)),
                  if (subtitle != null) ...[
                    const SizedBox(height: 3),
                    Text(
                      subtitle!,
                      style: TextStyle(fontSize: 12, color: t.ink3),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 12),
            FlushSwitch(value: value, onChanged: onChanged),
          ],
        ),
      ),
    );
  }
}

class ToolPrimaryButton extends StatelessWidget {
  const ToolPrimaryButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.busy = false,
    this.icon,
    this.color,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool busy;
  final IconData? icon;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final t = BaoTokens.of(context);
    return SizedBox(
      width: double.infinity,
      height: 48,
      child: FilledButton.icon(
        onPressed: busy ? null : onPressed,
        style: FilledButton.styleFrom(
          backgroundColor: color ?? t.navActive,
          disabledBackgroundColor: (color ?? t.navActive).withValues(alpha: .4),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        ),
        icon: busy
            ? const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: Colors.white,
                ),
              )
            : Icon(icon ?? Icons.play_arrow_rounded, size: 20),
        label: Text(busy ? '处理中，请保持网络连接' : label),
      ),
    );
  }
}

class ToolMessage extends StatelessWidget {
  const ToolMessage({
    super.key,
    required this.message,
    this.error = false,
    this.onRetry,
  });

  final String message;
  final bool error;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final t = BaoTokens.of(context);
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.symmetric(vertical: 8),
      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 14),
      decoration: BoxDecoration(
        color: error ? t.red.withValues(alpha: .05) : t.rowHover,
        border: Border.all(
          color: error ? t.red.withValues(alpha: .25) : t.line,
        ),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            error ? Icons.error_outline : Icons.info_outline,
            size: 18,
            color: error ? t.red : t.blue,
          ),
          const SizedBox(width: 9),
          Expanded(
            child: SelectableText(
              message,
              style: TextStyle(
                fontSize: 13,
                height: 1.5,
                color: error ? t.red : t.ink2,
              ),
            ),
          ),
          if (onRetry != null)
            TextButton(onPressed: onRetry, child: const Text('重试')),
        ],
      ),
    );
  }
}

class ToolEmpty extends StatelessWidget {
  const ToolEmpty({super.key, required this.message, this.action});

  final String message;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final t = BaoTokens.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 48, horizontal: 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.inbox_outlined, size: 36, color: t.ink3),
            const SizedBox(height: 12),
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, height: 1.5, color: t.ink3),
            ),
            if (action != null) ...[const SizedBox(height: 12), action!],
          ],
        ),
      ),
    );
  }
}

String toolErrorMessage(Object error) {
  if (error is Exception) {
    final text = error.toString();
    return text.startsWith('Exception: ') ? text.substring(11) : text;
  }
  return error.toString();
}

void showToolResult(
  BuildContext context,
  String message, {
  bool error = false,
}) {
  // 统一到 showFlushToast：工具页与首页/录制页的提示外观、停留时长一致。
  showFlushToast(context, message, error: error);
}
