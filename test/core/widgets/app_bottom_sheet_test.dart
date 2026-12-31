import 'package:adaptive_platform_ui/adaptive_platform_ui.dart'
    show PlatformInfo;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' as ui_kit;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:upprism/core/widgets/buttons/app_button.dart';
import 'package:upprism/core/widgets/overlays/app_bottom_sheet.dart';

/// Runs each test on the iOS sheet and on the Android one.
class _Platforms extends TestVariant<bool> {
  const _Platforms();

  @override
  Iterable<bool> get values => const [true, false];

  @override
  String describeValue(bool value) => value ? 'iOS' : 'Android';

  @override
  Future<void> setUp(bool value) async =>
      PlatformInfo.debugIsIOSOverride = value;

  @override
  Future<void> tearDown(bool value, Object? memento) async =>
      PlatformInfo.debugIsIOSOverride = null;
}

void main() {
  const platforms = _Platforms();

  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<void> open(
    WidgetTester tester, {
    required double height,
    bool handle = true,
    Widget footer = const SizedBox(height: 120, child: Text('Start')),
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          // The system sheet on Android is a material_ui one.
          localizationsDelegates: ui_kit.GlobalMaterialLocalizations.delegates,
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => showAppBottomSheet<void>(
                context: context,
                showDragHandle: handle,
                builder: (_) => SizedBox(
                  height: height,
                  child: const Align(
                    alignment: Alignment.topLeft,
                    child: Text('Top'),
                  ),
                ),
                footer: (_) => footer,
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  testWidgets('footer stays put while long contents scroll', (tester) async {
    await open(tester, height: 2000);
    final start = tester.getTopLeft(find.text('Start'));
    final top = tester.getTopLeft(find.text('Top'));
    expect(start.dy, lessThan(600));

    await tester.drag(
      find.byType(SingleChildScrollView),
      const Offset(0, -200),
    );
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.text('Start')), start);
    expect(tester.getTopLeft(find.text('Top')).dy, lessThan(top.dy));
  }, variant: platforms);

  testWidgets('short contents and footer both fit', (tester) async {
    await open(tester, height: 100);
    final gap =
        tester.getTopLeft(find.text('Start')).dy -
        tester.getTopLeft(find.text('Top')).dy;
    expect(gap, closeTo(116, 1));
  }, variant: platforms);

  testWidgets('dragging down past the footer closes it', (tester) async {
    // The package's own handle overflows for a frame as the sheet closes.
    await open(tester, height: 100, handle: false);
    final drag = await tester.startGesture(tester.getCenter(find.text('Top')));
    for (var i = 0; i < 40; i++) {
      await drag.moveBy(const Offset(0, 10));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await drag.up();
    await tester.pumpAndSettle();
    expect(find.text('Start'), findsNothing);
    expect(tester.takeException(), isNull);
  }, variant: platforms);

  testWidgets('a lone button fits as the footer', (tester) async {
    await open(
      tester,
      height: 2000,
      footer: AppButton.primary(label: 'Done', onPressed: () {}),
    );
    expect(tester.getRect(find.byType(AppButton)).bottom, lessThan(600));
  }, variant: platforms);

  testWidgets('an open sheet follows a switch to dark', (tester) async {
    await open(tester, height: 100);
    Color behind(String text) => tester
        .widget<Material>(
          find
              .ancestor(of: find.text(text), matching: find.byType(Material))
              .first,
        )
        .color!;
    final light = behind('Top');
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    await tester.pumpAndSettle();
    expect(behind('Top').computeLuminance(), lessThan(0.1));
    expect(light.computeLuminance(), greaterThan(0.8));
  }, variant: platforms);
}
