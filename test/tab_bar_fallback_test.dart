import 'dart:async';

import 'package:cupertino_native_better/cupertino_native_better.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

// valyak fork, v1.7.0-valyak.4: CNTabBar.fallbackBuilder (shown before the
// native bar is ready, then under it until its size reply) and
// refreshLabelsOnCreate (the launch selection cycle).
void iosTest(String description, WidgetTesterCallback body) => testWidgets(
  description,
  body,
  variant: TargetPlatformVariant.only(TargetPlatform.iOS),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const fallbackKey = Key('fallback');
  final calls = <String>[];

  // UIKit's side of platform views: every call succeeds.
  Future<Object?> platformViews(MethodCall call) async => null;

  // Every id the framework could hand the bar's view.
  void answerBars(Future<Object?> Function(MethodCall call) handler) {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    for (var id = 0; id < 64; id++) {
      messenger.setMockMethodCallHandler(
        MethodChannel('CupertinoNativeTabBar_$id'),
        handler,
      );
    }
  }

  setUp(() {
    CNTabBar.debugUseNativeGlass = true;
    PlatformViewGuard.debugReset();
    calls.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform_views, platformViews);
  });

  tearDown(() {
    CNTabBar.debugUseNativeGlass = null;
    PlatformViewGuard.debugReset(ready: kReleaseMode);
  });

  Widget bar({
    WidgetBuilder? fallback,
    bool refresh = true,
    double? height,
    List<NavigatorObserver> observers = const [],
  }) => CupertinoApp(
    navigatorObservers: observers,
    home: CupertinoPageScaffold(
      child: Align(
        alignment: Alignment.bottomCenter,
        child: CNTabBar(
          items: const [
            CNTabBarItem(label: 'Home'),
            CNTabBarItem(label: 'Account'),
          ],
          currentIndex: 0,
          onTap: (_) {},
          autoHideOnPageTransition: false,
          fallbackBuilder: fallback,
          refreshLabelsOnCreate: refresh,
          height: height,
        ),
      ),
    ),
  );

  Widget lookAlike(BuildContext context) =>
      const SizedBox(key: fallbackKey, height: 83);

  iosTest('shows the given fallback, not its own bar, before ready', (
    tester,
  ) async {
    await tester.pumpWidget(bar(fallback: lookAlike));

    expect(find.byKey(fallbackKey), findsOneWidget);
    expect(find.byType(CupertinoTabBar), findsNothing);
    expect(find.byType(UiKitView), findsNothing);
    // Let the guard and the create-time timers run out.
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 300));
  });

  iosTest('without a fallback, draws its own bar before ready', (tester) async {
    await tester.pumpWidget(bar());

    expect(find.byType(CupertinoTabBar), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 300));
  });

  iosTest('drops the fallback once the view reports its size', (tester) async {
    // The bar's channel answers from the start: the view's id is the next
    // one the framework hands out, so answer every id it could take.
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    for (var id = 0; id < 64; id++) {
      messenger.setMockMethodCallHandler(
        MethodChannel('CupertinoNativeTabBar_$id'),
        (call) async {
          calls.add(call.method);
          return call.method == 'getIntrinsicSize'
              ? const {'height': 83.0}
              : null;
        },
      );
    }
    await tester.pumpWidget(bar(fallback: lookAlike, refresh: false));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();
    final element = tester.element(find.byType(UiKitView));
    await tester.pump();

    expect(calls, contains('getIntrinsicSize'));
    expect(find.byKey(fallbackKey), findsNothing);
    expect(tester.element(find.byType(UiKitView)), same(element));

    await tester.pump(const Duration(milliseconds: 300));
    expect(calls, isNot(contains('refresh')));
  });

  iosTest('before the size reply, the fallback sizes the bar', (tester) async {
    final reply = Completer<Map<String, double>>();
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    for (var id = 0; id < 64; id++) {
      messenger.setMockMethodCallHandler(
        MethodChannel('CupertinoNativeTabBar_$id'),
        (call) async => call.method == 'getIntrinsicSize' ? reply.future : null,
      );
    }
    await tester.pumpWidget(bar(fallback: lookAlike, refresh: false));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();

    final view = find.byType(UiKitView);
    final element = tester.element(view);
    expect(find.byKey(fallbackKey), findsOneWidget);
    // The view is laid out at the fallback's height, not the 50 pt guess.
    expect(tester.getSize(view).height, 83);
    expect(tester.getSize(find.byType(CNTabBar)).height, 83);

    reply.complete(const {'height': 70.0});
    await tester.pump();
    await tester.pump();

    expect(find.byKey(fallbackKey), findsNothing);
    expect(tester.element(find.byType(UiKitView)), same(element));
    expect(tester.getSize(find.byType(CNTabBar)).height, 70);
  });

  iosTest('with a fixed height, the fallback takes it and still waits', (
    tester,
  ) async {
    final reply = Completer<Map<String, double>>();
    answerBars(
      (call) async => call.method == 'getIntrinsicSize' ? reply.future : null,
    );
    await tester.pumpWidget(
      bar(fallback: lookAlike, refresh: false, height: 60),
    );
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();

    expect(find.byKey(fallbackKey), findsOneWidget);
    expect(tester.getSize(find.byType(CNTabBar)).height, 60);

    // The reply's size is not used: the height is the caller's.
    reply.complete(const {'height': 90.0});
    await tester.pump();
    await tester.pump();
    expect(find.byKey(fallbackKey), findsNothing);
    expect(tester.getSize(find.byType(CNTabBar)).height, 60);
  });

  iosTest('a view made again after a modal waits behind the fallback', (
    tester,
  ) async {
    var asked = 0;
    final second = Completer<Map<String, double>>();
    answerBars((call) async {
      if (call.method != 'getIntrinsicSize') return null;
      asked++;
      return asked == 1 ? const {'height': 83.0} : second.future;
    });
    await tester.pumpWidget(
      bar(
        fallback: lookAlike,
        refresh: false,
        observers: [CNTabBarRouteObserver()],
      ),
    );
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();
    await tester.pump();
    expect(find.byKey(fallbackKey), findsNothing);

    // A sheet hides the bar by destroying its view.
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    navigator.push(_FakeSheetRoute());
    await tester.pumpAndSettle();
    expect(find.byType(UiKitView), findsNothing);

    navigator.pop();
    await tester.pumpAndSettle();
    expect(find.byType(UiKitView), findsOneWidget);
    expect(find.byKey(fallbackKey), findsOneWidget);

    second.complete(const {'height': 83.0});
    await tester.pump();
    await tester.pump();
    expect(find.byKey(fallbackKey), findsNothing);
  });

  iosTest('drops the fallback when the size call fails', (tester) async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    for (var id = 0; id < 64; id++) {
      messenger.setMockMethodCallHandler(
        MethodChannel('CupertinoNativeTabBar_$id'),
        (call) async => throw PlatformException(code: 'none'),
      );
    }
    await tester.pumpWidget(bar(fallback: lookAlike, refresh: false));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();
    await tester.pump();

    expect(find.byType(UiKitView), findsOneWidget);
    expect(find.byKey(fallbackKey), findsNothing);
  });

  iosTest('cycles the labels after create by default (upstream)', (
    tester,
  ) async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    for (var id = 0; id < 64; id++) {
      messenger.setMockMethodCallHandler(
        MethodChannel('CupertinoNativeTabBar_$id'),
        (call) async {
          calls.add(call.method);
          return null;
        },
      );
    }
    await tester.pumpWidget(bar());
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(calls.where((c) => c == 'refresh'), hasLength(2));
  });
}

// Counted as a sheet by CNTabBarRouteObserver (its type name says Sheet).
class _FakeSheetRoute extends PopupRoute<void> {
  @override
  Color? get barrierColor => null;

  @override
  bool get barrierDismissible => false;

  @override
  String? get barrierLabel => null;

  @override
  Duration get transitionDuration => const Duration(milliseconds: 100);

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) => const SizedBox();
}
