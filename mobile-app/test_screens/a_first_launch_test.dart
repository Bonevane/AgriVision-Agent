// First launch and "my field". See harness.dart.
import 'package:flutter_test/flutter_test.dart';
import 'package:wheat_agent_mobile/screens/farmer/my_field_screen.dart';
import 'package:wheat_agent_mobile/screens/farmer/onboarding.dart';

import 'harness.dart';

const _s = 'First launch';

void main() => runScenes([
      Scene('01_language',
          section: _s,
          title: 'Choose language',
          note: 'Each language in its own script, big enough to tap without reading. Punjabi is listed, disabled.',
          build: (c) async => LanguageScreen(onPicked: (_) {})),
      Scene('02_welcome',
          section: _s,
          title: 'Welcome',
          note: 'Three pictured steps, then location asked once with the reason, before Android\'s own prompt.',
          build: (c) async => WelcomeScreen(onFinish: ({required askLocation}) async {})),
      Scene('03_field_new',
          section: _s,
          title: 'My field (new)',
          note: 'Sowing date in two taps: month, then start / middle / end. Skippable.',
          build: (c) async => MyFieldScreen(rules: c.f.rules, onboarding: true, onDone: (_) {}, now: clock)),
      Scene('04_field_set',
          section: _s,
          title: 'My field (filled)',
          note: 'The crop stage the app will assume from the sowing date. Also opened from home.',
          build: (c) async => MyFieldScreen(rules: c.f.rules, initial: c.f.field, now: clock)),
      Scene('05_field_date',
          section: _s,
          title: 'Exact sowing date',
          note: 'For farmers who know the date. Flutter\'s Urdu calendar shows Latin weekday letters.',
          accepted: {'tap-target': 'Flutter\'s own calendar: day cells are about 44 dp. Not ours to change.'},
          build: (c) async => MyFieldScreen(rules: c.f.rules, initial: c.f.field, now: clock),
          then: (t, l) => t.tap(find.text(l.exactDate))),
    ]);
