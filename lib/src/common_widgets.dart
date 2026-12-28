import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:fluttertoast/fluttertoast.dart';
import 'l10n.dart';
import 'models.dart';

const double _kAppBarLeadingStartPadding = 12;
const double _kAppBarTextActionStartPadding = 16;

// ─────────────────────────────────────────────
// 常量定义
// ─────────────────────────────────────────────

const Color kAccent = Color(0xFFFF3B5C);

// ─────────────────────────────────────────────
// 便捷访问函数
// ─────────────────────────────────────────────

AppColors ac(BuildContext context) =>
    Theme.of(context).extension<AppColors>() ?? AppColors.light;

Future<void> showAppToast(
  BuildContext context,
  String message, {
  Toast toastLength = Toast.LENGTH_SHORT,
  ToastGravity gravity = ToastGravity.BOTTOM,
}) async {
  await HapticFeedback.mediumImpact();
  await Fluttertoast.showToast(
    msg: message,
    toastLength: toastLength,
    gravity: gravity,
  );
}

Widget buildBackLeading(
  BuildContext context, {
  required String label,
  VoidCallback? onTap,
  Color color = kAccent,
}) {
  return GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTap: onTap ?? () => Navigator.pop(context),
    child: Padding(
      padding: const EdgeInsetsDirectional.only(
        start: _kAppBarLeadingStartPadding,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.arrow_back_ios, color: color, size: 17),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: color, fontSize: 15),
            ),
          ),
        ],
      ),
    ),
  );
}

Widget buildLeadingTextAction(
  BuildContext context, {
  required String label,
  required VoidCallback onPressed,
  Color color = kAccent,
}) {
  return Align(
    alignment: Alignment.centerLeft,
    child: TextButton(
      onPressed: onPressed,
      style: TextButton.styleFrom(
        padding: const EdgeInsetsDirectional.only(
          start: _kAppBarTextActionStartPadding,
          end: 12,
        ),
      ),
      child: Text(label, style: TextStyle(color: color, fontSize: 15)),
    ),
  );
}

// ─────────────────────────────────────────────
// 通用 Widget 组件
// ─────────────────────────────────────────────

/// 子页面 Scaffold
class SubPageScaffold extends StatelessWidget {
  final String title;
  final String? centerTitle;
  final List<Widget> children;

  const SubPageScaffold({
    super.key,
    required this.title,
    this.centerTitle,
    required this.children,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: ac(context).bg,
      appBar: AppBar(
        backgroundColor: ac(context).bg,
        scrolledUnderElevation: 0,
        leading: IconButton(
          tooltip: context.l10n.backAction,
          onPressed: () => Navigator.maybePop(context),
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
        ),
        title: Text(
          centerTitle ?? title,
          style: TextStyle(
            color: ac(context).primaryText,
            fontSize: 19,
            fontWeight: FontWeight.w700,
          ),
        ),
        centerTitle: true,
      ),
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
              children: children,
            ),
          ),
        ),
      ),
    );
  }
}

Widget settingCard(BuildContext context, List<Widget> items) {
  return Material(
    color: ac(context).card,
    clipBehavior: Clip.antiAlias,
    borderRadius: BorderRadius.circular(18),
    child: Column(children: items),
  );
}

/// 设置行组件
class SettingRow extends StatelessWidget {
  final String label;
  final IconData? icon;
  final String? value;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool showDivider;

  const SettingRow({
    super.key,
    required this.label,
    this.icon,
    this.value,
    this.trailing,
    this.onTap,
    this.showDivider = true,
  });

  @override
  Widget build(BuildContext context) {
    final colors = ac(context);
    final scheme = Theme.of(context).colorScheme;
    final labelText = Text(
      label,
      style: TextStyle(
        color: colors.primaryText,
        fontSize: 15,
        fontWeight: FontWeight.w500,
      ),
    );
    return Column(
      children: [
        InkWell(
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(minHeight: 58),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: icon == null && value == null && trailing != null
                ? Center(
                    child: OverflowBar(
                      alignment: MainAxisAlignment.spaceBetween,
                      overflowSpacing: 4,
                      spacing: 8,
                      children: [labelText, trailing!],
                    ),
                  )
                : Row(
                    children: [
                      if (icon != null) ...[
                        Icon(icon, size: 21, color: scheme.primary),
                        const SizedBox(width: 12),
                      ],
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            labelText,
                            if (value != null) ...[
                              const SizedBox(height: 3),
                              Text(
                                value!,
                                style: TextStyle(
                                  color: colors.hint,
                                  fontSize: 13,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      ?trailing,
                      if (onTap != null && trailing == null)
                        Icon(
                          Icons.chevron_right_rounded,
                          size: 20,
                          color: colors.hint,
                        ),
                    ],
                  ),
          ),
        ),
        if (showDivider)
          Divider(
            height: 0.5,
            thickness: 0.5,
            indent: icon == null ? 16 : 49,
            endIndent: 16,
            color: colors.divider,
          ),
      ],
    );
  }
}
