import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wheat_agent_mobile/field/my_field.dart';
import 'package:wheat_agent_mobile/rules/rust_rules.dart';
import 'package:wheat_agent_mobile/screens/farmer/my_field_screen.dart';

import 'l10n_helper.dart';

void main() {
  final rules = RustRules.parse(File('assets/rules/rust_rules.json').readAsStringSync());

  test('crop stage from the sowing date, for a mid-November sowing', () {
    final sown = DateTime(2026, 11, 15);
    expect(estimateCropStage(sown, DateTime(2026, 11, 10)), isNull); // before sowing
    expect(estimateCropStage(sown, DateTime(2026, 12, 20)), CropStage.tillering);
    expect(estimateCropStage(sown, DateTime(2027, 1, 25)), CropStage.jointing);
    expect(estimateCropStage(sown, DateTime(2027, 2, 15)), CropStage.flagLeaf);
    expect(estimateCropStage(sown, DateTime(2027, 3, 5)), CropStage.heading);
    expect(estimateCropStage(sown, DateTime(2027, 3, 25)), CropStage.grainFill);
    expect(estimateCropStage(sown, DateTime(2027, 4, 20)), CropStage.ripening);
    expect(estimateCropStage(sown, DateTime(2027, 6, 1)), isNull); // harvested
  });

  test('late-sown wheat moves through the stages faster', () {
    final day = DateTime(2027, 2, 18); // 60 days after a 20 December sowing
    expect(estimateCropStage(DateTime(2026, 12, 20), day), CropStage.jointing);
    expect(
      estimateCropStage(
        DateTime(2026, 12, 20).subtract(const Duration(days: 11)),
        day.subtract(const Duration(days: 11)),
      ),
      CropStage.tillering,
    );
  });

  test('sowing months belong to the current season', () {
    expect(sowingMonths(DateTime(2026, 11, 28)).map((d) => (d.year, d.month)), [
      (2026, 10),
      (2026, 11),
      (2026, 12),
      (2027, 1),
    ]);
    expect(sowingMonths(DateTime(2027, 2, 3)).map((d) => (d.year, d.month)), [
      (2026, 10),
      (2026, 11),
      (2026, 12),
      (2027, 1),
    ]);
  });

  test('my field survives a round trip through JSON', () {
    final f = MyField(sownOn: DateTime(2026, 11, 15), variety: 'akbar_2019', acres: 4);
    expect(MyField.fromJson(f.toJson()), f);
    expect(MyField.fromJson(const MyField().toJson()), const MyField());
    expect(f.seasonOver(DateTime(2027, 7, 1)), isTrue);
    expect(f.daysSinceSowing(DateTime(2026, 11, 28)), 13);
  });

  testWidgets('two taps set the sowing date and show the stage', (tester) async {
    tester.view.physicalSize = const Size(720, 1600);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    MyField? saved;
    var closed = false;
    await tester.pumpWidget(
      localizedApp(
        MyFieldScreen(
          rules: rules,
          onboarding: true,
          now: () => DateTime(2026, 11, 28),
          onDone: (f) {
            saved = f;
            closed = true;
          },
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Your crop now, about'), findsNothing);
    await tester.tap(find.text('Nov'));
    await tester.pump();
    await tester.tap(find.text('Middle'));
    await tester.pumpAndSettle();
    expect(find.text('Your crop now, about'), findsOneWidget);
    expect(find.text('Tillering (plants spreading)'), findsOneWidget);
    expect(find.textContaining('Day 13 after sowing'), findsOneWidget);

    await tester.scrollUntilVisible(find.byTooltip('More'), 200);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Akbar-2019'));
    await tester.tap(find.byTooltip('More'));
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(closed, isTrue);
    expect(saved, MyField(sownOn: DateTime(2026, 11, 15), variety: 'akbar_2019', acres: 2));
  });

  testWidgets('months after today cannot be picked', (tester) async {
    tester.view.physicalSize = const Size(720, 1600);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(localizedApp(MyFieldScreen(rules: rules, now: () => DateTime(2026, 11, 28))));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Jan'));
    await tester.pumpAndSettle();
    expect(find.text('Your crop now, about'), findsNothing);
    await tester.tap(find.text('Start'));
    await tester.pumpAndSettle();
    expect(find.text('Your crop now, about'), findsNothing);
  });

  testWidgets('skip in onboarding saves nothing', (tester) async {
    var closed = false;
    MyField? saved = const MyField();
    await tester.pumpWidget(
      localizedApp(
        MyFieldScreen(
          rules: rules,
          onboarding: true,
          onDone: (f) {
            saved = f;
            closed = true;
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Skip for now'));
    expect(closed, isTrue);
    expect(saved, isNull);
  });
}
