// Diary, the Advisor and the icon sheet. See harness.dart.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wheat_agent_mobile/logs/farm_log.dart';
import 'package:wheat_agent_mobile/screens/diary_tab.dart';
import 'package:wheat_agent_mobile/screens/farmer/advisor_tab.dart';
import 'package:wheat_agent_mobile/screens/log_activity_sheet.dart';
import 'package:wheat_agent_mobile/ui/fasal_theme.dart';

import 'harness.dart';
import 'icons.g.dart';

const _diary = 'Diary';
const _advisor = 'Advisor';

// Example conversation, written for the screenshot: not model output.
List<(bool, String)> _chat(String code) => code == 'ur'
    ? const [
        (true, 'اس سکین کے بارے میں مجھے کیا کرنا چاہیے؟'),
        (false,
            'آپ کے پتے پر تقریباً 22٪ پیلی کنگی ہے۔ اکبر 2019 مزاحم قسم ہے، پھر بھی اتنی کنگی پر سپرے کریں۔ آپ نے 5 دن پہلے نیٹیو کیا تھا، اس لیے اس بار دوسرے گروپ کی دوا لیں، جیسے ٹلٹ۔ صرف متاثرہ حصے پر سپرے کریں۔'),
        (true, 'کیا اس ہفتے بارش ہو گی؟'),
      ]
    : const [
        (true, 'What should I do about this scan?'),
        (false,
            'About 22% of your leaf has yellow rust. Akbar-2019 is resistant, but at this level you should spray. You sprayed Nativo 5 days ago, so this time use a different group, such as Tilt. Spray only the affected part of the field.'),
        (true, 'Will it rain this week?'),
      ];

void main() => runScenes([
      Scene('30_diary',
          section: _diary,
          title: 'Diary',
          note: 'Protection bar after a spray, three log buttons, entries by week with undo.',
          settle: false,
          build: (c) async =>
              frame(SafeArea(child: DiaryTab(service: ValueNotifier(await c.io(c.f.service)), now: clock)), 1)),
      Scene('31_diary_empty',
          section: _diary,
          title: 'Diary, empty',
          settle: false,
          build: (c) async => frame(
              SafeArea(child: DiaryTab(service: ValueNotifier(await c.io(() => c.f.service(history: false))), now: clock)),
              1)),
      Scene('32_sheet_log_spray',
          section: _diary,
          title: 'Log a spray',
          note: 'When, and which medicine. One tap for today.',
          settle: false,
          build: (c) async =>
              frame(SafeArea(child: DiaryTab(service: ValueNotifier(await c.io(c.f.service)), now: clock)), 1),
          then: (t, l) async {
            await t.tap(find.ancestor(of: find.byIcon(activityIcon(FarmActivity.spray)), matching: find.byType(InkWell)).first);
            await t.pump(const Duration(milliseconds: 600));
          }),
      Scene('40_advisor_intro',
          section: _advisor,
          title: 'Before download',
          build: (c) async => frame(c.f.advisor(), 2)),
      Scene('41_dialog_download',
          section: _advisor,
          title: 'Download warning',
          note: '2.6 GB, said in terms a farmer knows (hours of video).',
          build: (c) async => frame(c.f.advisor(), 2),
          then: (t, l) => t.tap(find.text(l.advisorStart))),
      Scene('42_advisor_ready',
          section: _advisor,
          title: 'Ready',
          note: 'Suggested questions; hold the mic and speak, or type, or add a photo.',
          build: (c) async => frame(c.f.advisor(ready: true), 2)),
      Scene('43_advisor_chat',
          section: _advisor,
          title: 'A conversation',
          note: 'After "Ask about this" on a result. The answer is example text written for this screenshot, '
              'showing what the farm details let the Advisor say; it is not model output.',
          settle: false,
          build: (c) async => frame(c.f.advisor(ready: true, messages: _chat(c.code), tool: c.l.toolWeather), 2)),
      Scene('44_advisor_queued',
          section: _advisor,
          title: 'Asked before download',
          note: 'The question waits and is asked once the Advisor is ready.',
          accepted: {
            'contrast': 'Flutter measures the box around each Urdu line; at 1.3x it overlaps the green bubble above. '
                'Checked by eye: the text is dark on light.',
          },
          fullLength: false,
          build: (c) async => frame(c.f.advisor(key: _queuedKey), 2),
          then: (t, l) => _queuedKey.currentState!.askAbout(l.askAboutScanShown, '')),
      Scene('90_icons',
          section: 'Icons',
          title: 'Every Material Symbol the farmer screens use',
          single: true,
          build: (c) async => Scaffold(
                body: SafeArea(
                  child: GridView.count(
                    crossAxisCount: 4,
                    padding: const EdgeInsets.all(12),
                    childAspectRatio: 0.95,
                    children: [
                      for (final (name, icon) in farmerIcons)
                        Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                          Icon(icon, size: 32, color: Fasal.primary),
                          const SizedBox(height: 6),
                          Text(name.replaceAll('_', ' '),
                              textAlign: TextAlign.center, maxLines: 2, style: const TextStyle(fontSize: 11, height: 1.2)),
                        ]),
                    ],
                  ),
                ),
              )),
    ]);

final _queuedKey = GlobalKey<FarmerAdvisorTabState>();
