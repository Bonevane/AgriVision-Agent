import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The app language (English or Urdu), remembered between launches.
class LocaleController extends ValueNotifier<Locale> {
  static const _key = 'app_locale';
  static const supported = [Locale('en'), Locale('ur')];

  LocaleController(super.initial);

  /// Last choice, else [fallback] (Urdu for the farmer build).
  static Future<LocaleController> load({required Locale fallback}) async {
    try {
      final code = (await SharedPreferences.getInstance()).getString(_key);
      if (code != null && supported.any((l) => l.languageCode == code)) {
        return LocaleController(Locale(code));
      }
    } catch (_) {
      // No saved choice (or prefs unavailable): use the default.
    }
    return LocaleController(fallback);
  }

  bool get isUrdu => value.languageCode == 'ur';

  Future<void> toggle() => set(isUrdu ? const Locale('en') : const Locale('ur'));

  Future<void> set(Locale l) async {
    value = l;
    try {
      await (await SharedPreferences.getInstance()).setString(_key, l.languageCode);
    } catch (_) {}
  }
}

/// Picks the Urdu or English version of a string from data files
/// (labels.json, rust_rules.json), falling back to English when Urdu is empty.
String pick(BuildContext context, String en, String ur) =>
    Localizations.localeOf(context).languageCode == 'ur' && ur.isNotEmpty ? ur : en;
