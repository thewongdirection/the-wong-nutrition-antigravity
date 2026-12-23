import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:the_wong_nutrition/theme/app_motion.dart';
import 'package:the_wong_nutrition/theme/fluid_scale.dart';
import 'package:the_wong_nutrition/widgets/motion/animated_count.dart';
import 'package:the_wong_nutrition/widgets/motion/shared_axis_switcher.dart';
import 'package:the_wong_nutrition/widgets/motion/staggered_entrance.dart';

/// Hosts [child] in a minimal app, optionally with reduce-motion switched on.
Widget _host(Widget child, {bool reduceMotion = false}) {
  return MaterialApp(
    home: Builder(
      builder: (context) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: reduceMotion),
        child: Scaffold(body: Center(child: child)),
      ),
    ),
  );
}

double _opacityOf(WidgetTester tester, Finder child) => tester
    .widget<Opacity>(
      find.ancestor(of: child, matching: find.byType(Opacity)).first,
    )
    .opacity;

/// The slide transitions that [SharedAxisSwitcher] itself puts around [child],
/// leaving out the ones the app's page route adds.
Finder _switcherSlides(Finder child) => find.descendant(
  of: find.byType(SharedAxisSwitcher),
  matching: find.ancestor(of: child, matching: find.byType(SlideTransition)),
);

void main() {
  group('FluidScale', () {
    test('stays at its minimum on a foldable cover screen and below', () {
      expect(FluidScale.forWidth(340).t, 0);
      expect(FluidScale.forWidth(200).t, 0);
      expect(FluidScale.forWidth(340).pagePadding, 16);
    });

    test('reaches its maximum at the content canvas width and stays there', () {
      expect(FluidScale.forWidth(1120).t, 1);
      expect(FluidScale.forWidth(4000).heroSize, 248);
    });

    test(
      'grows continuously between breakpoints, with no jump at 600 or 840',
      () {
        double previous = FluidScale.forWidth(340).heroSize;
        for (var width = 341.0; width <= 1120; width += 1) {
          final size = FluidScale.forWidth(width).heroSize;
          expect(size, greaterThan(previous));
          expect(size - previous, lessThan(0.2));
          previous = size;
        }
      },
    );

    test('falls back to the minimum for a width that is not a number', () {
      expect(FluidScale.forWidth(double.nan).t, 0);
      expect(FluidScale.forWidth(double.infinity).t, 0);
    });
  });

  group('SharedAxisSwitcher', () {
    Widget switcher(int index, {bool reduceMotion = false}) => _host(
      SharedAxisSwitcher(index: index, child: Text('Tab $index')),
      reduceMotion: reduceMotion,
    );

    testWidgets('shows both tabs mid-transition and only the new one after', (
      tester,
    ) async {
      await tester.pumpWidget(switcher(0));
      await tester.pumpWidget(switcher(1));
      await tester.pump(AppMotion.medium ~/ 2);
      expect(find.text('Tab 0'), findsOneWidget);
      expect(find.text('Tab 1'), findsOneWidget);

      await tester.pumpAndSettle();
      expect(find.text('Tab 0'), findsNothing);
      expect(find.text('Tab 1'), findsOneWidget);
    });

    testWidgets(
      'brings the next tab in from the trailing side and the previous from the leading side',
      (tester) async {
        double incomingDx(String label) => tester
            .widget<SlideTransition>(_switcherSlides(find.text(label)))
            .position
            .value
            .dx;

        await tester.pumpWidget(switcher(0));
        await tester.pumpWidget(switcher(1));
        await tester.pump(const Duration(milliseconds: 16));
        expect(incomingDx('Tab 1'), greaterThan(0));
        await tester.pumpAndSettle();

        await tester.pumpWidget(switcher(0));
        await tester.pump(const Duration(milliseconds: 16));
        expect(incomingDx('Tab 0'), lessThan(0));
        await tester.pumpAndSettle();
      },
    );

    testWidgets('only cross-fades when reduce-motion is on', (tester) async {
      await tester.pumpWidget(switcher(0, reduceMotion: true));
      await tester.pumpWidget(switcher(1, reduceMotion: true));
      await tester.pump(const Duration(milliseconds: 16));
      expect(_switcherSlides(find.text('Tab 1')), findsNothing);
      await tester.pumpAndSettle();
      expect(find.text('Tab 1'), findsOneWidget);
    });
  });

  group('StaggeredEntrance', () {
    testWidgets(
      'starts hidden, arrives later for a higher index, and ends fully shown',
      (tester) async {
        await tester.pumpWidget(
          _host(
            const Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                StaggeredEntrance(index: 0, child: Text('first')),
                StaggeredEntrance(index: 4, child: Text('fifth')),
              ],
            ),
          ),
        );
        expect(_opacityOf(tester, find.text('first')), 0);

        await tester.pump(AppMotion.staggerStep * 3);
        expect(_opacityOf(tester, find.text('first')), greaterThan(0));
        expect(_opacityOf(tester, find.text('fifth')), 0);

        await tester.pumpAndSettle();
        expect(_opacityOf(tester, find.text('first')), 1);
        expect(_opacityOf(tester, find.text('fifth')), 1);
      },
    );

    testWidgets('shows its child at once when reduce-motion is on', (
      tester,
    ) async {
      await tester.pumpWidget(
        _host(
          const StaggeredEntrance(index: 6, child: Text('item')),
          reduceMotion: true,
        ),
      );
      expect(_opacityOf(tester, find.text('item')), 1);
    });
  });

  group('AnimatedCount', () {
    String whole(double value) => value.round().toString();

    testWidgets('counts up to the value and on to a new one', (tester) async {
      await tester.pumpWidget(_host(AnimatedCount(value: 1200, format: whole)));
      expect(find.text('0'), findsOneWidget);

      await tester.pumpAndSettle();
      expect(find.text('1200'), findsOneWidget);

      await tester.pumpWidget(_host(AnimatedCount(value: 1500, format: whole)));
      await tester.pump(AppMotion.long ~/ 2);
      final midway = int.parse(tester.widget<Text>(find.byType(Text)).data!);
      expect(midway, inExclusiveRange(1200, 1500));

      await tester.pumpAndSettle();
      expect(find.text('1500'), findsOneWidget);
    });

    testWidgets('announces only the final value to screen readers', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(_host(AnimatedCount(value: 1200, format: whole)));
      expect(find.bySemanticsLabel('1200'), findsOneWidget);
      await tester.pumpAndSettle();
      handle.dispose();
    });

    testWidgets('jumps straight to the value when reduce-motion is on', (
      tester,
    ) async {
      await tester.pumpWidget(
        _host(AnimatedCount(value: 1200, format: whole), reduceMotion: true),
      );
      await tester.pump();
      expect(find.text('1200'), findsOneWidget);
    });
  });
}
