import 'package:flutter_test/flutter_test.dart';
import 'package:heisenbudget/features/shared/confirm_dialog.dart';
import 'package:heisenbudget/features/shared/sheet_header.dart';
import 'package:material_ui/material_ui.dart';

import 'test_helpers.dart';

void main() {
  Future<bool?> open(
    WidgetTester tester,
    TestEnv env,
    String body, {
    bool destructive = false,
  }) async {
    bool? result;
    await tester.pumpWidget(
      wrap(
        env,
        Builder(
          builder: (context) => Scaffold(
            body: ElevatedButton(
              onPressed: () async => result = await confirmAction(
                context,
                title: 'Delete it?',
                body: body,
                action: 'Delete',
                confirmKey: const ValueKey('ok'),
                destructive: destructive,
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await settle(tester);
    return result;
  }

  group('confirmAction', () {
    testWidgets('is true only for the action', (tester) async {
      final env = await createEnv(tester);
      await open(tester, env, 'Short.');
      await tester.tap(find.text('Cancel'));
      await settle(tester);
      await tester.tap(find.text('open'));
      await settle(tester);
      await tester.tap(find.byKey(const ValueKey('ok')));
      await settle(tester);
      expect(find.text('Delete it?'), findsNothing);
      await disposeEnv(tester, env);
    });

    testWidgets('scrolls a long body on a small phone at 200% text', (
      tester,
    ) async {
      final env = await createEnv(tester);
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 2.0;
      addTearDown(() {
        tester.view.reset();
        tester.platformDispatcher.clearTextScaleFactorTestValue();
      });
      await open(
        tester,
        env,
        List.filled(60, 'word').join(' ') + ' This cannot be undone.',
      );
      expect(tester.takeException(), isNull);
      await tester.scrollUntilVisible(
        find.textContaining('This cannot be undone.'),
        50,
        scrollable: find.descendant(
          of: find.byType(AlertDialog),
          matching: find.byType(Scrollable),
        ),
      );
      expect(find.byKey(const ValueKey('ok')), findsOneWidget);
      await disposeEnv(tester, env);
    });

    testWidgets('paints a destructive action in the error colour', (
      tester,
    ) async {
      final env = await createEnv(tester);
      await open(tester, env, 'Body.', destructive: true);
      final button = tester.widget<FilledButton>(
        find.byKey(const ValueKey('ok')),
      );
      final context = tester.element(find.byKey(const ValueKey('ok')));
      expect(
        button.style!.backgroundColor!.resolve({}),
        Theme.of(context).colorScheme.error,
      );
      await disposeEnv(tester, env);
    });
  });

  testWidgets('a sheet header is a heading and closes the sheet', (
    tester,
  ) async {
    final env = await createEnv(tester);
    await tester.pumpWidget(
      wrap(
        env,
        Builder(
          builder: (context) => Scaffold(
            body: ElevatedButton(
              onPressed: () => showModalBottomSheet<void>(
                context: context,
                builder: (_) => const SheetHeader(title: 'New goal'),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await settle(tester);
    expect(
      tester.getSemantics(find.text('New goal')),
      matchesSemantics(label: 'New goal', isHeader: true),
    );
    await tester.tap(find.byTooltip('Close'));
    await settle(tester);
    expect(find.text('New goal'), findsNothing);
    await disposeEnv(tester, env);
  });
}
