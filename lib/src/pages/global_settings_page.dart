import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

import '../common_widgets.dart';
import '../l10n.dart';
import '../local_notification_service.dart';
import '../models.dart';

class GlobalSettingsPage extends StatefulWidget {
  const GlobalSettingsPage({super.key});
  @override
  State<GlobalSettingsPage> createState() => _GlobalSettingsPageState();
}

class _GlobalSettingsPageState extends State<GlobalSettingsPage> {
  // BottomSheet 中“自定义日期格式”这一项的哨兵值。
  static const String _customDateFormatOption = '__custom_date_format_option__';

  final bool _widgetSync = false;
  final _notifications = LocalNotificationService.instance;
  late final AppLifecycleListener _lifecycle;
  ReminderAccess? _access;
  bool _requestingAccess = false;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: _refreshAccess);
    _refreshAccess();
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  Future<void> _refreshAccess() async {
    if (_requestingAccess) return;
    final access = await _notifications.reminderAccess();
    if (mounted && !_requestingAccess) setState(() => _access = access);
  }

  Future<void> _toggleReminder(AppState state, bool enabled) async {
    if (!enabled) {
      state.updateCourseReminderEnabled(false);
      return;
    }
    if (_requestingAccess) return;
    _requestingAccess = true;
    final access = await _notifications.reminderAccess(request: true);
    _requestingAccess = false;
    if (!mounted) return;
    setState(() => _access = access);
    state.updateCourseReminderEnabled(true);
  }

  Widget _permissionNotice(ReminderAccess access) {
    final l10n = context.l10n;
    final message = switch (access) {
      ReminderAccess.notificationsOff => l10n.reminderNotificationsOff,
      ReminderAccess.channelOff => l10n.reminderChannelOff,
      ReminderAccess.bannersOff => l10n.reminderBannersOff,
      ReminderAccess.inexact => l10n.reminderInexact,
      ReminderAccess.unavailable => l10n.reminderUnavailable,
      ReminderAccess.ready => null,
    };
    if (message == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(
        children: [
          Expanded(
            child: Text(
              message,
              style: TextStyle(color: ac(context).hint, fontSize: 13),
            ),
          ),
          if (access != ReminderAccess.unavailable)
            TextButton(
              onPressed: () async {
                final opened = await _notifications.openReminderSettings(
                  access,
                );
                if (!mounted) return;
                if (!opened) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text(l10n.reminderSettingsError)),
                  );
                }
                await _refreshAccess();
              },
              child: Text(l10n.reminderOpenSettings),
            ),
        ],
      ),
    );
  }

  void _showWip(BuildContext context) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: ac(ctx).card,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        title: Text(
          ctx.l10n.featureInDevelopmentTitle,
          style: TextStyle(
            color: ac(ctx).primaryText,
            fontSize: 16,
            fontWeight: FontWeight.w600,
          ),
        ),
        content: Text(
          ctx.l10n.featureInDevelopmentMessage,
          style: TextStyle(color: ac(ctx).hint, fontSize: 14),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(
              ctx.l10n.okAction,
              style: const TextStyle(color: kAccent),
            ),
          ),
        ],
      ),
    );
  }

  String _localeModeLabel(BuildContext context, String mode) {
    final l10n = context.l10n;
    switch (mode) {
      case kLocaleModeChineseSimplified:
        return l10n.languageForceChineseSimplified;
      case kLocaleModeChineseTraditional:
        return l10n.languageForceChineseTraditional;
      case kLocaleModeEnglish:
        return l10n.languageForceEnglish;
      case kLocaleModeJapanese:
        return l10n.languageForceJapanese;
      default:
        return l10n.languageFollowSystem;
    }
  }

  String _themeModeLabel(BuildContext context, String mode) {
    final l10n = context.l10n;
    switch (mode) {
      case kThemeModeLight:
        return l10n.themeModeLight;
      case kThemeModeDark:
        return l10n.themeModeDark;
      default:
        return l10n.themeModeFollowSystem;
    }
  }

  Widget _settingSwitch(bool value, ValueChanged<bool> onChanged) {
    return Switch(value: value, onChanged: onChanged);
  }

  Widget _courseReminderDropdown(BuildContext context, AppState appState) {
    final colors = ac(context);
    final minutes = appState.courseReminderMinutes;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        children: [
          DropdownButtonHideUnderline(
            child: DropdownButton<int>(
              value: minutes,
              isExpanded: true,
              dropdownColor: colors.card,
              borderRadius: BorderRadius.circular(12),
              iconEnabledColor: colors.hint,
              style: TextStyle(color: colors.primaryText, fontSize: 14),
              items: [
                for (final option in {...kCourseReminderMinuteOptions, minutes})
                  if (option > 0)
                    DropdownMenuItem(
                      value: option,
                      child: Text(context.l10n.courseReminderLeadTime(option)),
                    ),
              ],
              onChanged: (value) {
                if (value != null) appState.updateCourseReminderMinutes(value);
              },
            ),
          ),
          Divider(height: 0.5, thickness: 0.5, color: colors.divider),
        ],
      ),
    );
  }

  String _datePatternLabel(BuildContext context, String pattern) {
    // 在候选项中同时显示格式串和示例，便于用户直观看到效果。
    final sample = _datePatternSample(pattern);
    if (sample == null) return pattern;
    return '$pattern  ($sample)';
  }

  String? _datePatternSample(String pattern) {
    try {
      return DateFormat(pattern, context.dateLocale).format(DateTime.now());
    } catch (_) {
      return null;
    }
  }

  bool _isPresetDatePattern(String pattern) {
    const presets = {
      kDateFormatYmdSlash,
      kDateFormatYmdDash,
      kDateFormatMdySlash,
      kDateFormatDmySlash,
      kDateFormatDMonY,
      kDateFormatMonDY,
    };
    return presets.contains(pattern);
  }

  bool _isValidDatePattern(String pattern) {
    final trimmed = pattern.trim();
    if (trimmed.isEmpty) return false;
    return _datePatternSample(trimmed) != null;
  }

  Future<void> _showCustomDateFormatDialog(
    BuildContext context,
    AppState appState,
  ) async {
    final l10n = context.l10n;
    final isCurrentCustom = !_isPresetDatePattern(appState.dateFormatPattern);
    final controller = TextEditingController(
      text: isCurrentCustom ? appState.dateFormatPattern : '',
    );
    String? errorText;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          backgroundColor: ac(ctx).card,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          title: Text(
            l10n.dateFormatCustomDialogTitle,
            style: TextStyle(
              color: ac(ctx).primaryText,
              fontSize: 16,
              fontWeight: FontWeight.w600,
            ),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                l10n.dateFormatCustomDialogHelper,
                style: TextStyle(
                  color: ac(ctx).hint,
                  fontSize: 13,
                  height: 1.5,
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: controller,
                autofocus: true,
                style: TextStyle(color: ac(ctx).primaryText),
                decoration: InputDecoration(
                  hintText: l10n.dateFormatCustomDialogHint,
                  hintStyle: TextStyle(color: ac(ctx).hint),
                  errorText: errorText,
                  enabledBorder: const UnderlineInputBorder(
                    borderSide: BorderSide(color: kAccent),
                  ),
                  focusedBorder: const UnderlineInputBorder(
                    borderSide: BorderSide(color: kAccent, width: 2),
                  ),
                ),
                onChanged: (_) {
                  if (errorText != null) {
                    setS(() => errorText = null);
                  }
                },
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(
                l10n.cancelAction,
                style: TextStyle(color: ac(ctx).hint),
              ),
            ),
            TextButton(
              onPressed: () {
                final input = controller.text.trim();
                if (input.isEmpty) {
                  setS(() => errorText = l10n.dateFormatCustomDialogEmpty);
                  return;
                }
                if (!_isValidDatePattern(input)) {
                  setS(() => errorText = l10n.dateFormatCustomDialogInvalid);
                  return;
                }
                appState.updateDateFormatPattern(input);
                Navigator.pop(ctx);
              },
              child: Text(
                l10n.saveAction,
                style: const TextStyle(color: kAccent),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _showDateFormatPicker(BuildContext context, AppState appState) {
    // 预设格式 + 自定义入口共用一个选择面板。
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: ac(context).card,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (_) {
        final options = [
          kDateFormatYmdSlash,
          kDateFormatYmdDash,
          kDateFormatMdySlash,
          kDateFormatDmySlash,
          kDateFormatDMonY,
          kDateFormatMonDY,
          _customDateFormatOption,
        ];
        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 36),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                context.l10n.dateFormatSettingLabel,
                style: TextStyle(
                  color: ac(context).primaryText,
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 12),
              ...options.map((pattern) {
                final isCustomOption = pattern == _customDateFormatOption;
                final isSelected = isCustomOption
                    ? !_isPresetDatePattern(appState.dateFormatPattern)
                    : pattern == appState.dateFormatPattern;

                final label = isCustomOption
                    ? context.l10n.dateFormatCustomOptionLabel
                    : _datePatternLabel(context, pattern);

                return GestureDetector(
                  onTap: () {
                    if (isCustomOption) {
                      Navigator.pop(context);
                      _showCustomDateFormatDialog(context, appState);
                      return;
                    }
                    appState.updateDateFormatPattern(pattern);
                    Navigator.pop(context);
                  },
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      vertical: 14,
                      horizontal: 4,
                    ),
                    decoration: BoxDecoration(
                      border: Border(
                        bottom: BorderSide(
                          color: ac(context).divider,
                          width: 0.5,
                        ),
                      ),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            label,
                            style: TextStyle(
                              color: isSelected
                                  ? const Color(0xFF4ECDC4)
                                  : ac(context).primaryText,
                              fontSize: 15,
                            ),
                          ),
                        ),
                        if (isSelected)
                          const Icon(
                            Icons.check,
                            color: Color(0xFF4ECDC4),
                            size: 18,
                          ),
                      ],
                    ),
                  ),
                );
              }),
            ],
          ),
        );
      },
    );
  }

  void _showLanguagePicker(BuildContext context, AppState appState) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: ac(context).card,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (_) {
        final options = [
          kLocaleModeSystem,
          kLocaleModeChineseSimplified,
          kLocaleModeChineseTraditional,
          kLocaleModeEnglish,
          kLocaleModeJapanese,
        ];
        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 36),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                context.l10n.languageSettingLabel,
                style: TextStyle(
                  color: ac(context).primaryText,
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 12),
              ...options.map(
                (mode) => GestureDetector(
                  onTap: () {
                    appState.updateLocaleMode(mode);
                    Navigator.pop(context);
                  },
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      vertical: 14,
                      horizontal: 4,
                    ),
                    decoration: BoxDecoration(
                      border: Border(
                        bottom: BorderSide(
                          color: ac(context).divider,
                          width: 0.5,
                        ),
                      ),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            _localeModeLabel(context, mode),
                            style: TextStyle(
                              color: mode == appState.localeMode
                                  ? const Color(0xFF4ECDC4)
                                  : ac(context).primaryText,
                              fontSize: 15,
                            ),
                          ),
                        ),
                        if (mode == appState.localeMode)
                          const Icon(
                            Icons.check,
                            color: Color(0xFF4ECDC4),
                            size: 18,
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  void _showThemeModePicker(BuildContext context, AppState appState) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: ac(context).card,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (_) {
        final options = [kThemeModeSystem, kThemeModeLight, kThemeModeDark];
        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 36),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                context.l10n.darkMode,
                style: TextStyle(
                  color: ac(context).primaryText,
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 12),
              ...options.map(
                (mode) => GestureDetector(
                  onTap: () {
                    appState.updateThemeMode(mode);
                    Navigator.pop(context);
                  },
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      vertical: 14,
                      horizontal: 4,
                    ),
                    decoration: BoxDecoration(
                      border: Border(
                        bottom: BorderSide(
                          color: ac(context).divider,
                          width: 0.5,
                        ),
                      ),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            _themeModeLabel(context, mode),
                            style: TextStyle(
                              color: mode == appState.themeMode
                                  ? const Color(0xFF4ECDC4)
                                  : ac(context).primaryText,
                              fontSize: 15,
                            ),
                          ),
                        ),
                        if (mode == appState.themeMode)
                          const Icon(
                            Icons.check,
                            color: Color(0xFF4ECDC4),
                            size: 18,
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final appState = AppStateScope.of(context);
    final reminderEnabled = appState.courseReminderMinutes > 0;
    return SubPageScaffold(
      title: context.l10n.globalSettingsTitle,
      children: [
        // ── 第一组：主题、语言、日期显示格式 ──
        settingCard(context, [
          SettingRow(
            label: context.l10n.darkMode,
            icon: Icons.contrast_rounded,
            value: _themeModeLabel(context, appState.themeMode),
            onTap: () => _showThemeModePicker(context, appState),
          ),
          SettingRow(
            label: context.l10n.languageSettingLabel,
            icon: Icons.translate_rounded,
            value: _localeModeLabel(context, appState.localeMode),
            onTap: () => _showLanguagePicker(context, appState),
          ),
          SettingRow(
            label: context.l10n.dateFormatSettingLabel,
            icon: Icons.calendar_today_outlined,
            value: _datePatternLabel(context, appState.dateFormatPattern),
            showDivider: false,
            onTap: () => _showDateFormatPicker(context, appState),
          ),
        ]),

        const SizedBox(height: 18),

        settingCard(context, [
          MergeSemantics(
            child: SettingRow(
              icon: Icons.notifications_none_rounded,
              label: context.l10n.courseReminder,
              onTap: () => _toggleReminder(appState, !reminderEnabled),
              trailing: _settingSwitch(
                reminderEnabled,
                (value) => _toggleReminder(appState, value),
              ),
            ),
          ),
          if (reminderEnabled) ...[
            if (_access != null) _permissionNotice(_access!),
            _courseReminderDropdown(context, appState),
          ],
          SettingRow(
            icon: Icons.widgets_outlined,
            label: context.l10n.widgetSync,
            showDivider: false,
            trailing: _settingSwitch(_widgetSync, (_) => _showWip(context)),
          ),
        ]),

        const SizedBox(height: 18),

        // ── 第三组：使用帮助 ──
        settingCard(context, [
          SettingRow(
            icon: Icons.help_outline_rounded,
            label: context.l10n.helpUsage,
            showDivider: false,
            trailing: Icon(
              Icons.open_in_new,
              color: ac(context).hint,
              size: 16,
            ),
            onTap: () async {
              final uri = Uri.parse(
                'https://blog.lucas04.top/docs/stayup-schedule/usage-guide/',
              );
              if (await canLaunchUrl(uri)) {
                await launchUrl(uri, mode: LaunchMode.externalApplication);
              }
            },
          ),
        ]),
      ],
    );
  }
}
