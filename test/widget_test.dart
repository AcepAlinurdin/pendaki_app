import 'package:flutter_test/flutter_test.dart';

import 'package:jejak/main.dart';

void main() {
  testWidgets('App builds without crashing', (WidgetTester tester) async {
    await tester.pumpWidget(const JejakApp());
    expect(find.text('Navigasi'), findsOneWidget);
  });
}
