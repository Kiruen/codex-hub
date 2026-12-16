import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:codex_mobile/main.dart';

void main() {
  testWidgets('CodexMobileApp renders Codex header',
      (WidgetTester tester) async {
    await tester.pumpWidget(const CodexMobileApp());
    expect(find.text('Codex'), findsOneWidget);
  });

  testWidgets(
      'HomeScreen two-stage back press shows toast first and moves to background on second press',
      (WidgetTester tester) async {
    int moveToBgCalls = 0;
    const channel = MethodChannel('com.capable.codex_mobile/app');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'moveToBackground') {
        moveToBgCalls++;
        return true;
      }
      return null;
    });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    await tester.pumpWidget(const CodexMobileApp());
    await tester.pump();

    // First system back -> shows toast, does NOT move to background
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(find.text('再按一次返回桌面（后台保活）'), findsOneWidget);
    expect(moveToBgCalls, 0);

    // Second system back within 2s -> invokes moveToBackground
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(moveToBgCalls, 1);
  });
}
