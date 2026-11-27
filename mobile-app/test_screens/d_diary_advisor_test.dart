// Diary, the Advisor and the icon sheet. See harness.dart.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wheat_agent_mobile/advisor/model.dart';
import 'package:wheat_agent_mobile/logs/farm_log.dart';
import 'package:wheat_agent_mobile/screens/diary_tab.dart';
import 'package:wheat_agent_mobile/screens/farmer/advisor_tab.dart';
import 'package:wheat_agent_mobile/screens/log_activity_sheet.dart';
import 'package:wheat_agent_mobile/ui/fasal_theme.dart';

import 'harness.dart';
import 'icons.g.dart';

const _diary = 'Diary';
const _advisor = 'Advisor';

// The model's words for the live conversation (scripted, not model output);
// the steps, the verdict and the forecast come from the real tools.
List<ModelReply> _script(String code) => [
      const ToolCallsReply([ToolCall('get_spray_advice')]),
      TextReply(code == 'ur'
          ? 'ابھی سپرے نہ کریں۔ آپ نے 5 دن پہلے نیٹیو کیا تھا، وہ ابھی فصل کو بچا رہا ہے۔ ایک ہفتے بعد نئی پیلی دھاریاں دیکھیں۔'
          : 'Do not spray yet. You sprayed Nativo 5 days ago and it is still protecting the crop. Look again in a week for new yellow stripes.'),
      const ToolCallsReply([ToolCall('get_weather')]),
      TextReply(code == 'ur'
          ? 'کل ہلکی بارش کا امکان ہے، تقریباً 4 ملی میٹر۔ پچھلی تین راتیں ٹھنڈی اور نم تھیں جو کنگی کے لیے موزوں ہیں، اس لیے 3 دن میں کھیت دیکھ لیں۔'
          : 'Light rain is likely tomorrow, about 4 mm. The last three nights were cool and damp, which suits rust, so check your field within 3 days.'),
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
          note: 'The real Advisor loop and tools on this season\'s data (scan, diary, field, weather): the steps, '
              'the verdict card and the forecast are real. Only the model\'s wording is scripted, since the 2.6 GB '
              'model does not run here.',
          settle: false,
          fullLength: true,
          build: (c) async {
            final service = await c.io(c.f.service);
            return frame(c.f.advisor(ready: true, key: _chatKey, live: c.f.liveAdvisor(service, _script(c.code))), 2);
          },
          then: (t, l) async {
            final tab = _chatKey.currentState!;
            await t.runAsync(() => tab.ask(l.askAboutScanShown));
            await t.runAsync(() => tab.ask(l.suggestWeather));
            await t.pump();
          }),
      Scene('43b_advisor_working',
          section: _advisor,
          title: 'Working',
          note: 'Each tool the Advisor uses shows as a step while it runs; the big button stops the answer.',
          settle: false,
          build: (c) async => frame(
              c.f.advisor(
                  ready: true,
                  messages: [(true, c.l.suggestWeather)],
                  tool: 'get_weather'),
              2)),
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
final _chatKey = GlobalKey<FarmerAdvisorTabState>();
