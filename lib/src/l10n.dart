import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/widgets.dart';
import 'package:intl/intl.dart';

import '../l10n/app_localizations.dart';

// Some platforms supply a Chinese region without a script code.
Locale resolveAppLocale(List<Locale>? preferred, Iterable<Locale> supported) {
  final locales = preferred?.map((locale) {
    if (locale.languageCode != 'zh' || locale.scriptCode != null) return locale;
    return switch (locale.countryCode) {
      'HK' ||
      'MO' ||
      'TW' => const Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hant'),
      'CN' ||
      'SG' => const Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hans'),
      _ => locale,
    };
  }).toList();
  return basicLocaleListResolution(locales, supported);
}

AppLocalizations appStrings([Locale? override]) => lookupAppLocalizations(
  resolveAppLocale(
    override == null ? PlatformDispatcher.instance.locales : [override],
    AppLocalizations.supportedLocales,
  ),
);

extension L10nX on BuildContext {
  AppLocalizations get l10n => AppLocalizations.of(this)!;

  // intl stores traditional Chinese date symbols under zh_TW.
  String get dateLocale =>
      l10n.localeName == 'zh_Hant' ? 'zh_TW' : l10n.localeName;

  String shortWeekday(int day) {
    // January 6, 2020 was a Monday.
    return DateFormat.E(dateLocale).format(DateTime(2020, 1, 5 + day));
  }

  /// Chinese course-time templates already supply 周 or 週.
  String courseTimeWeekday(int day) {
    final label = shortWeekday(day);
    return Localizations.localeOf(this).languageCode == 'zh'
        ? label.replaceFirst(RegExp(r'^(星期|週|周)'), '')
        : label;
  }
}
