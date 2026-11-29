import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:geolocator/geolocator.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../app/locale_controller.dart';
import '../../field/my_field.dart';
import '../../l10n/app_localizations.dart';
import '../../rules/rust_rules.dart';
import '../../ui/fasal_theme.dart';
import '../../ui/fasal_widgets.dart';
import '../../ui/listen_button.dart';
import 'my_field_screen.dart';

/// First launch (UX audit 1.1–1.4): choose the language, see what the app does,
/// be asked for location once, with the reason, before any system prompt, and
/// optionally tell the app about the field.
/// Shows [child] once done; remembered in shared preferences.
class OnboardingGate extends StatefulWidget {
  final LocaleController locale;
  final Widget child;

  /// For tests: skip the preferences read.
  final bool? onboarded;

  const OnboardingGate({super.key, required this.locale, required this.child, this.onboarded});

  static const prefsKey = 'onboarded_v1';

  @override
  State<OnboardingGate> createState() => _OnboardingGateState();
}

class _OnboardingGateState extends State<OnboardingGate> {
  bool? _done;
  bool _languagePicked = false;
  bool _askField = false;
  RustRules? _rules;

  @override
  void initState() {
    super.initState();
    if (widget.onboarded != null) {
      _done = widget.onboarded;
    } else {
      _read();
    }
  }

  Future<void> _read() async {
    var done = false;
    try {
      done = (await SharedPreferences.getInstance()).getBool(OnboardingGate.prefsKey) ?? false;
    } catch (_) {}
    if (mounted) setState(() => _done = done);
  }

  Future<void> _finish({required bool askLocation}) async {
    if (askLocation) {
      try {
        if (await Geolocator.checkPermission() == LocationPermission.denied) {
          await Geolocator.requestPermission();
        }
      } catch (_) {
        // No location on this device: the app works without it.
      }
    }
    try {
      _rules = RustRules.parse(await rootBundle.loadString('assets/rules/rust_rules.json'));
    } catch (_) {}
    if (mounted) setState(() => _askField = true);
  }

  Future<void> _fieldDone(MyField? f) async {
    if (f != null) await MyFieldController.write(f);
    try {
      await (await SharedPreferences.getInstance()).setBool(OnboardingGate.prefsKey, true);
    } catch (_) {}
    if (mounted) setState(() => _done = true);
  }

  @override
  Widget build(BuildContext context) {
    final done = _done;
    if (done == null) return const Scaffold(body: Center(child: LoadingCookie(size: 40, color: Fasal.primary)));
    if (done) return widget.child;
    if (!_languagePicked) {
      return LanguageScreen(onPicked: (l) async {
        await widget.locale.set(l);
        if (mounted) setState(() => _languagePicked = true);
      });
    }
    if (_askField) return MyFieldScreen(rules: _rules, onboarding: true, onDone: _fieldDone);
    return WelcomeScreen(onFinish: _finish);
  }
}

/// Each language named in its own script, big enough to tap without reading.
class LanguageScreen extends StatelessWidget {
  final ValueChanged<Locale> onPicked;
  const LanguageScreen({super.key, required this.onPicked});

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final t = Theme.of(context).textTheme;
    final urduStyle = t.displaySmall!.copyWith(fontFamily: Fasal.urduFont, height: 1.9);
    return Scaffold(
      body: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Container(
          padding: EdgeInsets.fromLTRB(24, MediaQuery.of(context).padding.top + 40, 24, 28),
          decoration: const BoxDecoration(
            color: Fasal.primaryContainer,
            borderRadius: BorderRadius.vertical(bottom: Radius.circular(48)),
          ),
          child: Column(children: [
            const DecoratedBox(
              decoration: ShapeDecoration(color: Fasal.primary, shape: CookieBorder(lobes: 12, depth: 0.06)),
              child: SizedBox.square(
                dimension: 112,
                child: Icon(Symbols.grass_rounded, size: 56, fill: 1, color: Fasal.tertiaryContainer),
              ),
            ),
            const SizedBox(height: Space.l),
            Text('ایگری وژن', style: urduStyle.copyWith(color: Fasal.onPrimaryContainer)),
            Num('AgriVision', size: 18, color: Fasal.onPrimaryContainer),
          ]),
        ),
        Expanded(
          child: ListView(padding: const EdgeInsets.fromLTRB(20, Space.xxl, 20, 20), children: [
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              const Icon(Symbols.translate_rounded),
              const SizedBox(width: 8),
              Flexible(child: Text(l.chooseLanguage, style: t.titleLarge)),
            ]),
            const SizedBox(height: Space.l + 4),
            SegmentedGroup(outer: 28, children: [
              _LanguageRow(
                // White on the green row: the theme's text colour would be dark on dark.
                label: Text('اردو', textDirection: TextDirection.rtl, style: urduStyle.copyWith(color: Fasal.onPrimary)),
                onTap: () => onPicked(const Locale('ur')),
                highlight: true,
              ),
              _LanguageRow(
                label: Num('English', size: 28, weight: FontWeight.w600),
                onTap: () => onPicked(const Locale('en')),
              ),
              Opacity(
                opacity: 0.6,
                child: _LanguageRow(
                  label: Text('پنجابی', textDirection: TextDirection.rtl, style: urduStyle.copyWith(fontSize: 28)),
                  trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                    const Icon(Symbols.schedule_rounded, size: 20),
                    const SizedBox(width: 4),
                    Text(l.comingSoon, style: t.bodyMedium),
                  ]),
                ),
              ),
            ]),
          ]),
        ),
      ]),
    );
  }
}

class _LanguageRow extends StatelessWidget {
  final Widget label;
  final VoidCallback? onTap;
  final Widget? trailing;
  final bool highlight;
  const _LanguageRow({required this.label, this.onTap, this.trailing, this.highlight = false});

  @override
  Widget build(BuildContext context) => Material(
        color: highlight ? Fasal.primary : Colors.transparent,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 80),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Row(children: [
                Expanded(
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: DefaultTextStyle.merge(
                      style: TextStyle(color: highlight ? Fasal.onPrimary : Fasal.onSurface),
                      child: label,
                    ),
                  ),
                ),
                trailing ?? Icon(Symbols.arrow_forward_rounded, color: highlight ? Fasal.onPrimary : Fasal.onSurfaceVariant),
              ]),
            ),
          ),
        ),
      );
}

/// What the app does in three pictured steps, and the location ask with its reason.
class WelcomeScreen extends StatelessWidget {
  final Future<void> Function({required bool askLocation}) onFinish;
  const WelcomeScreen({super.key, required this.onFinish});

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final t = Theme.of(context).textTheme;
    // The connector stretches to the text's height, so long Urdu lines never collide.
    Widget step(IconData icon, Color color, String title, String sub, {bool last = false}) => IntrinsicHeight(
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            SizedBox(
              width: 52,
              child: Column(children: [
                Icon(icon, size: 44, fill: 1, opticalSize: 48, color: color),
                if (!last)
                  Expanded(
                    child: Container(
                      width: 3,
                      margin: const EdgeInsets.symmetric(vertical: Space.s),
                      decoration: BoxDecoration(color: Fasal.outlineVariant, borderRadius: BorderRadius.circular(2)),
                    ),
                  ),
              ]),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Padding(
                padding: EdgeInsets.only(bottom: last ? 0 : Space.xl + 4),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(title, style: t.titleLarge),
                  Text(sub, style: t.bodyLarge!.copyWith(color: Fasal.onSurfaceVariant)),
                ]),
              ),
            ),
          ]),
        );
    return Scaffold(
      body: SafeArea(
        child: Column(children: [
          Expanded(
            child: ListView(padding: const EdgeInsets.fromLTRB(20, Space.xxl, 20, Space.l), children: [
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(child: Text(l.welcomeTitle, style: t.headlineLarge)),
                ListenButton(
                  text: [l.welcomeTitle, l.welcomeStep1, l.welcomeStep2, l.welcomeStep3, l.locationBody].join('. '),
                ),
              ]),
              const SizedBox(height: Space.xxl),
              step(Symbols.photo_camera_rounded, Fasal.primary, l.welcomeStep1, l.welcomeStep1Sub),
              step(Symbols.speed_rounded, Fasal.tertiary, l.welcomeStep2, l.welcomeStep2Sub),
              step(Symbols.sprinkler_rounded, Fasal.error, l.welcomeStep3, l.welcomeStep3Sub, last: true),
              const SizedBox(height: Space.xxl),
              Container(
                padding: const EdgeInsets.all(Space.l + 4),
                decoration: BoxDecoration(color: Fasal.waterContainer, borderRadius: BorderRadius.circular(28)),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Padding(
                    padding: EdgeInsets.only(top: 6),
                    child: Icon(Symbols.location_on_rounded, size: 30, fill: 1, color: Fasal.water),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(l.locationTitle, style: t.titleMedium!.copyWith(color: Fasal.onWaterContainer)),
                      Text(l.locationBody, style: t.bodyMedium!.copyWith(color: Fasal.onWaterContainer)),
                    ]),
                  ),
                ]),
              ),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, Space.s, 16, Space.l),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              FilledButton.icon(
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(64)),
                onPressed: () => onFinish(askLocation: true),
                icon: const Icon(Symbols.my_location_rounded, fill: 1),
                label: Text(l.allowAndStart),
              ),
              const SizedBox(height: Space.s),
              TextButton(
                style: TextButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                onPressed: () => onFinish(askLocation: false),
                child: Text(l.startWithoutLocation),
              ),
            ]),
          ),
        ]),
      ),
    );
  }
}
