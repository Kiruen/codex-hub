import 'package:flutter_test/flutter_test.dart';
import 'package:codex_mobile/main.dart';

void main() {
  testWidgets('CodexMobileApp renders Codex header', (WidgetTester tester) async {
    await tester.pumpWidget(const CodexMobileApp());
    expect(find.text('Codex'), findsOneWidget);
  });
}
