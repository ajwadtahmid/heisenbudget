import 'package:flutter_test/flutter_test.dart';
import 'package:heisenbudget/core/formatters.dart';
import 'package:heisenbudget/domain/transaction_type.dart';
import 'package:heisenbudget/features/budgets/budget_setup_sheet.dart';
import 'package:heisenbudget/features/settings/category_manager_screen.dart';
import 'package:heisenbudget/features/shared/transaction_tile.dart';
import 'package:heisenbudget/features/transaction_form/new_category_dialog.dart';
import 'package:heisenbudget/features/welcome/welcome_flow.dart';
import 'package:material_ui/material_ui.dart';

import 'test_helpers.dart';

/// A 360 x 640 dp phone with the system text at [scale].
void smallPhone(WidgetTester tester, {double scale = 2.0}) {
  tester.view.physicalSize = const Size(360, 640);
  tester.view.devicePixelRatio = 1;
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(() {
    tester.view.reset();
    tester.platformDispatcher.clearTextScaleFactorTestValue();
  });
}

void main() {
  test('a day header can leave the year off', () {
    expect(
      formatDayHeader(DateTime(2026, 10, 5), withYear: false),
      'Mon, Oct 5',
    );
    expect(formatDayHeader(DateTime(2026, 10, 5)), 'Mon, Oct 5, 2026');
  });

  group('a transaction row', () {
    Future<void> pumpTile(WidgetTester tester, TestEnv env) async {
      await addExpense(
        tester,
        env,
        1250,
        DateTime(2026, 10, 3),
        note: 'with Sam',
      );
      final item = (await savedTransactions(tester, env)).single;
      await tester.pumpWidget(
        wrap(
          env,
          Scaffold(
            body: TransactionTile(item: item, currencySymbol: r'$'),
          ),
        ),
      );
    }

    testWidgets('keeps the amount beside the title at normal text', (
      tester,
    ) async {
      final env = await createEnv(tester);
      smallPhone(tester, scale: 1.0);
      await pumpTile(tester, env);
      expect(
        tester.widget<ListTile>(find.byType(ListTile)).trailing,
        isNotNull,
      );
      await disposeEnv(tester, env);
    });

    testWidgets('puts the amount under the title at large text', (
      tester,
    ) async {
      final env = await createEnv(tester);
      smallPhone(tester);
      await pumpTile(tester, env);

      expect(tester.widget<ListTile>(find.byType(ListTile)).trailing, isNull);
      final title = tester.getRect(find.textContaining('Food'));
      final amount = tester.getRect(find.textContaining('12.50'));
      expect(amount.top, greaterThanOrEqualTo(title.bottom));
      expect(tester.takeException(), isNull);
      await disposeEnv(tester, env);
    });
  });

  group('the categories page', () {
    Future<int> foodId(WidgetTester tester, TestEnv env) =>
        categoryId(tester, env, 'Food', TransactionType.expense);

    testWidgets('has a button per action at normal text', (tester) async {
      final env = await createEnv(tester);
      smallPhone(tester, scale: 1.0);
      await tester.pumpWidget(wrap(env, const CategoryManagerScreen()));
      await settle(tester);
      final id = await foodId(tester, env);

      expect(find.byKey(ValueKey('merge-$id')), findsOneWidget);
      expect(find.byKey(ValueKey('category-menu-$id')), findsNothing);
      await disposeEnv(tester, env);
    });

    testWidgets('folds the actions into one menu at large text', (
      tester,
    ) async {
      final env = await createEnv(tester);
      smallPhone(tester);
      await tester.pumpWidget(wrap(env, const CategoryManagerScreen()));
      await settle(tester);
      final id = await foodId(tester, env);

      expect(find.byKey(ValueKey('merge-$id')), findsNothing);
      await tester.tap(find.byKey(ValueKey('category-menu-$id')));
      await settle(tester);
      expect(find.text('Edit'), findsOneWidget);
      expect(find.text('Merge into another'), findsOneWidget);
      await tester.tap(find.text('Archive'));
      await settle(tester);
      expect(find.text('Archived “Food”'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await disposeEnv(tester, env);
    });
  });

  group('Set several limits', () {
    Future<(TestEnv, int)> open(WidgetTester tester, double scale) async {
      final env = await createEnv(tester);
      smallPhone(tester, scale: scale);
      final all = (await tester.runAsync(() => env.cats.watchAll().first))!;
      final food = all.firstWhere(
        (c) => c.name == 'Food' && c.type == TransactionType.expense,
      );
      await tester.pumpWidget(
        wrap(
          env,
          Builder(
            builder: (context) => Scaffold(
              body: ElevatedButton(
                onPressed: () => showBudgetSetup(context, [food]),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await settle(tester);
      return (env, food.id);
    }

    testWidgets('keeps the amount beside the name at normal text', (
      tester,
    ) async {
      final (env, id) = await open(tester, 1.0);
      final name = tester.getRect(find.text('Food'));
      final amount = tester.getRect(find.byKey(ValueKey('setup-amount-$id')));
      expect(amount.left, greaterThan(name.right));
      await disposeEnv(tester, env);
    });

    testWidgets('scrolls the intro with the list and puts each amount under '
        'its name at large text', (tester) async {
      final (env, id) = await open(tester, 2.0);

      expect(
        find.ancestor(
          of: find.textContaining('Monthly limits, starting this month'),
          matching: find.byType(ListView),
        ),
        findsOneWidget,
      );
      await tester.scrollUntilVisible(
        find.text('Food'),
        100,
        scrollable: find.byType(Scrollable).last,
      );
      final name = tester.getRect(find.text('Food'));
      final amount = tester.getRect(find.byKey(ValueKey('setup-amount-$id')));
      expect(amount.top, greaterThanOrEqualTo(name.bottom));
      expect(tester.takeException(), isNull);
      await disposeEnv(tester, env);
    });
  });

  testWidgets('the new category dialog keeps its Name field above a keyboard '
      'on a small phone at 200% text', (tester) async {
    final env = await createEnv(tester);
    smallPhone(tester);
    tester.view.viewInsets = const FakeViewPadding(bottom: 260);
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpWidget(
      wrap(
        env,
        Builder(
          builder: (context) => Scaffold(
            body: ElevatedButton(
              onPressed: () => showCategoryNameDialog(
                context,
                type: TransactionType.expense,
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await settle(tester);

    expect(tester.takeException(), isNull);
    final field = tester.getRect(
      find.byKey(const ValueKey('category-name-field')),
    );
    expect(field.top, greaterThanOrEqualTo(0));
    expect(field.bottom, lessThanOrEqualTo(640 - 260));
    await disposeEnv(tester, env);
  });

  testWidgets('a refused Save brings the amount message into view on a '
      'small phone at 200% text', (tester) async {
    final env = await createEnv(tester);
    smallPhone(tester);
    await openForm(tester, env);
    await tester.enterText(
      find.byKey(const ValueKey('amount-field')),
      '99999999999999',
    );
    await tester.pump();
    // Scroll down to Save, as a person would.
    await tester.dragUntilVisible(
      find.byKey(const ValueKey('save-button')),
      find.byType(ListView).last,
      const Offset(0, -150),
    );
    await tester.ensureVisible(find.byKey(const ValueKey('save-button')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('save-button')));
    await settle(tester);

    expect(find.text('Amount is too large'), findsOneWidget);
    final message = tester.getRect(find.text('Amount is too large'));
    expect(message.top, greaterThanOrEqualTo(0));
    expect(message.bottom, lessThanOrEqualTo(640));
    await disposeEnv(tester, env);
  });

  group('the welcome pages', () {
    // Whether the pages fit a real phone is checked on a device: the test
    // font is far wider than the real one.
    Future<double> logoSize(WidgetTester tester, double scale) async {
      final env = await createEnv(tester, prefs: {'onboarding_done': false});
      smallPhone(tester, scale: scale);
      await tester.pumpWidget(wrap(env, const WelcomeFlow()));
      await settle(tester);
      final logo = find.byKey(const ValueKey('welcome-logo'));
      final size = logo.evaluate().isEmpty ? Size.zero : tester.getSize(logo);
      for (var i = 0; i < 2; i++) {
        await tester.tap(find.byKey(const ValueKey('welcome-next')));
        await settle(tester);
      }
      expect(find.byKey(const ValueKey('opening-field')), findsOneWidget);
      expect(tester.takeException(), isNull);
      await disposeEnv(tester, env);
      return size.width;
    }

    testWidgets('are full size at normal text', (tester) async {
      expect(await logoSize(tester, 1.0), 72);
    });

    testWidgets('drop the logo at large text and still reach every page', (
      tester,
    ) async {
      expect(await logoSize(tester, 2.0), 0);
    });
  });
}
