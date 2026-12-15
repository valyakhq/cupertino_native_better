import 'package:cupertino_native_better/cupertino_native_better.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

// valyak fork, v1.7.0-valyak.5: a popup item can be disabled
// (CNButtonDataPopupItem.enabled). It stays in the menu, greyed out by
// SwiftUI's `.disabled`, and turning it off or on updates the button in
// place, never with a new native view.
void iosTest(String description, WidgetTesterCallback body) => testWidgets(
  description,
  body,
  variant: TargetPlatformVariant.only(TargetPlatform.iOS),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final creates = <Map<Object?, Object?>>[];
  final calls = <MethodCall>[];

  setUp(() {
    CNGlassButtonGroup.debugUseNativeGlass = true;
    PlatformViewGuard.debugReset();
    creates.clear();
    calls.clear();
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform_views, (
      call,
    ) async {
      if (call.method == 'create') {
        final args = call.arguments as Map<Object?, Object?>;
        final params = args['params'] as Uint8List;
        creates.add(
          const StandardMessageCodec().decodeMessage(
                ByteData.sublistView(params),
              )
              as Map<Object?, Object?>,
        );
      }
      return null;
    });
    for (var id = 0; id < 64; id++) {
      messenger.setMockMethodCallHandler(
        MethodChannel('CupertinoNativeGlassButtonGroup_$id'),
        (call) async {
          calls.add(call);
          return null;
        },
      );
    }
  });

  tearDown(() {
    CNGlassButtonGroup.debugUseNativeGlass = null;
    PlatformViewGuard.debugReset(ready: kReleaseMode);
  });

  Widget group({required bool secondEnabled, List<int>? picked}) => MaterialApp(
    home: Scaffold(
      body: Center(
        child: CNGlassButtonGroup(
          buttons: [
            CNButtonData.popup(
              icon: CNSymbol('ellipsis'),
              popupItems: [
                const CNButtonDataPopupItem(label: 'Help'),
                CNButtonDataPopupItem(
                  label: 'Stop sharing',
                  enabled: secondEnabled,
                ),
              ],
              onMenuSelected: (index) => picked?.add(index),
            ),
          ],
        ),
      ),
    ),
  );

  Future<void> settle(WidgetTester tester) async {
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump();
  }

  test('an item is enabled unless told otherwise', () {
    expect(const CNButtonDataPopupItem(label: 'A').enabled, isTrue);
    expect(
      const CNButtonDataPopupItem(label: 'A', enabled: false).enabled,
      isFalse,
    );
  });

  iosTest('the native view gets each item\'s enabled flag', (tester) async {
    await tester.pumpWidget(group(secondEnabled: false));
    await settle(tester);

    expect(creates, hasLength(1));
    final buttons = creates.single['buttons']! as List<Object?>;
    final popup = buttons.single! as Map<Object?, Object?>;
    expect(popup['menuLabels'], ['Help', 'Stop sharing']);
    expect(popup['menuEnabled'], [true, false]);
  });

  iosTest('turning an item on or off updates the button in place, '
      'with no new view', (tester) async {
    List<Object?> sentFlags() => [
      for (final call in calls)
        if (call.method == 'updateButton')
          ((call.arguments as Map<Object?, Object?>)['button']!
              as Map<Object?, Object?>)['menuEnabled'],
    ];

    await tester.pumpWidget(group(secondEnabled: false));
    await settle(tester);
    expect(creates, hasLength(1));

    await tester.pumpWidget(group(secondEnabled: true));
    await settle(tester);
    expect(sentFlags(), [
      [true, true],
    ]);

    await tester.pumpWidget(group(secondEnabled: false));
    await settle(tester);
    expect(sentFlags(), [
      [true, true],
      [true, false],
    ]);

    expect(creates, hasLength(1));
    for (final call in calls.where((c) => c.method == 'updateButton')) {
      expect((call.arguments as Map<Object?, Object?>)['index'], 0);
    }
    expect(calls.where((call) => call.method == 'updateButtons'), isEmpty);
  });

  testWidgets('the Flutter form passes the flag to its popup items', (
    tester,
  ) async {
    CNGlassButtonGroup.debugUseNativeGlass = false;
    await tester.pumpWidget(group(secondEnabled: false));
    await tester.pump();

    final button = tester.widget<CNPopupMenuButton>(
      find.byType(CNPopupMenuButton),
    );
    final items = button.items.whereType<CNPopupMenuItem>().toList();
    expect([for (final item in items) item.enabled], [true, false]);
    // Let the popup's own timers run out.
    await tester.pump(const Duration(seconds: 1));
  });
}
