import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:upprism/core/router/app_page_transitions.dart';

double _opacityOf(WidgetTester tester, String label) {
  final finder = find.ancestor(
    of: find.text(label),
    matching: find.byType(AnimatedOpacity),
  );
  return tester.widget<AnimatedOpacity>(finder.first).opacity;
}

void main() {
  Widget host(int index) => MaterialApp(
    home: FadingBranchContainer(
      currentIndex: index,
      children: const [Text('A'), Text('B'), Text('C')],
    ),
  );

  testWidgets('the tab you leave fades out fully', (tester) async {
    await tester.pumpWidget(host(2));
    await tester.pumpAndSettle();
    await tester.pumpWidget(host(0));
    await tester.pumpAndSettle();

    expect(_opacityOf(tester, 'A'), 1);
    expect(_opacityOf(tester, 'C'), 0);
    // The fade must finish even though the hidden tab's tickers stop.
    final render = tester.renderObject<RenderAnimatedOpacity>(
      find
          .ancestor(of: find.text('C'), matching: find.byType(FadeTransition))
          .first,
    );
    expect(render.opacity.value, 0);
  });

  testWidgets('only the active tab takes taps', (tester) async {
    await tester.pumpWidget(host(1));
    await tester.pumpAndSettle();
    final ignoring = tester
        .widgetList<IgnorePointer>(
          find.ancestor(
            of: find.text('C'),
            matching: find.byType(IgnorePointer),
          ),
        )
        .any((w) => w.ignoring);
    expect(ignoring, isTrue);
  });
}
