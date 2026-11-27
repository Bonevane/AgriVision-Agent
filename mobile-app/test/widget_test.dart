import 'package:flutter_test/flutter_test.dart';

import 'l10n_helper.dart';

import 'package:wheat_agent_mobile/app/flavor.dart';
import 'package:wheat_agent_mobile/screens/farmer_home_screen.dart';
import 'package:wheat_agent_mobile/screens/home_screen.dart';
import 'package:flutter/material.dart';

// Pumps the home screens directly rather than bootstrap(): bootstrap() starts
// FlutterGemma, which needs the native plugin. The screens' own ONNX loads
// fail the same way under `flutter test`; those errors are expected here and
// swallowed, so these tests only cover that each flavour builds its UI.
Future<void> _pump(WidgetTester tester, Widget home) async {
  final errors = <FlutterErrorDetails>[];
  final previous = FlutterError.onError;
  FlutterError.onError = errors.add;
  await tester.pumpWidget(localizedApp(home));
  await tester.pump();
  FlutterError.onError = previous;
  final layoutErrors = errors.where((e) => e.exceptionAsString().contains('overflowed'));
  expect(layoutErrors, isEmpty, reason: layoutErrors.map((e) => e.exceptionAsString()).join('\n'));
}

void main() {
  testWidgets('Research flavour shows all four tabs', (tester) async {
    await _pump(tester, const HomeScreen(config: FlavorConfig.research));

    expect(find.text('AgriVision Research'), findsOneWidget);
    expect(find.text('Vision'), findsOneWidget);
    expect(find.text('Gemma Chat'), findsOneWidget);
    expect(find.text('Agent'), findsOneWidget);
    expect(find.text('Benchmark'), findsOneWidget);
  });

  testWidgets('Farmer flavour shows Scan, Diary and Advisor only', (tester) async {
    await _pump(tester, const FarmerHomeScreen(config: FlavorConfig.farmer));

    expect(find.text('AgriVision'), findsOneWidget);
    expect(find.text('Scan'), findsOneWidget);
    expect(find.text('Advisor'), findsOneWidget);
    expect(find.text('Diary'), findsOneWidget);
    expect(find.text('Benchmark'), findsNothing);
    expect(find.text('Take photo of a leaf'), findsOneWidget);
    expect(find.text('Choose from gallery'), findsOneWidget);
  });

  test('Farmer flavour is locked to the small model pair', () {
    expect(FlavorConfig.farmer.classifier.name, 'vitTiny');
    expect(FlavorConfig.farmer.segmenter.name, 'pidnetS');
  });
}
