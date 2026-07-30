import 'package:flutter_test/flutter_test.dart';

import 'package:wheat_agent_mobile/main.dart';

void main() {
  testWidgets('App boots and shows Vision + Gemma Chat + Agent tabs', (tester) async {
    await tester.pumpWidget(const WheatAgentApp());

    expect(find.text('Vision'), findsOneWidget);
    expect(find.text('Gemma Chat'), findsOneWidget);
    expect(find.text('Agent'), findsOneWidget);
  });
}
