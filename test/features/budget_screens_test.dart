import 'package:flutter_test/flutter_test.dart';
import 'package:heisenbudget/data/repositories/budget_repository.dart';
import 'package:heisenbudget/domain/budget.dart';
import 'package:heisenbudget/domain/transaction_type.dart';
import 'package:heisenbudget/features/home/home_screen.dart';
import 'package:material_ui/material_ui.dart';

import 'test_helpers.dart';

DateTime d(int y, int m, int day) => DateTime(y, m, day);

Future<int> addLimit(
  WidgetTester tester,
  TestEnv env,
  String category,
  int cents,
) async {
  final id = await categoryId(tester, env, category, TransactionType.expense);
  await tester.runAsync(
    () => BudgetRepository(env.db).setLimit(
      start: d(2026, 10, 1),
      unit: BudgetUnit.month,
      categoryId: id,
      amountCents: cents,
      today: env.now,
    ),
  );
  return id;
}

Future<void> openBudgets(WidgetTester tester, TestEnv env) async {
  await tester.pumpWidget(wholeApp(env));
  await settle(tester);
  await tester.tap(
    find.descendant(
      of: find.byType(NavigationBar),
      matching: find.text('Budgets'),
    ),
  );
  await settle(tester);
}

void main() {
  group('stopping a budget', () {
    testWidgets('says so and can be undone', (tester) async {
      final env = await createEnv(tester);
      final food = await addLimit(tester, env, 'Food', 20000);
      await openBudgets(tester, env);
      await tester.tap(find.byKey(ValueKey('gauge-$food')));
      await settle(tester);
      final stop = find.byKey(const ValueKey('budget-remove'));
      await tester.ensureVisible(stop);
      await tester.pump();
      await tester.tap(stop);
      await settle(tester);

      expect(find.byKey(ValueKey('gauge-$food')), findsNothing);
      expect(find.text('Budget stopped'), findsOneWidget);
      await tester.tap(find.text('Undo'));
      await settle(tester);
      expect(find.byKey(ValueKey('gauge-$food')), findsOneWidget);
      await disposeEnv(tester, env);
    });
  });

  group('past budgets', () {
    testWidgets('have an icon in the app bar, with budgets and without', (
      tester,
    ) async {
      final env = await createEnv(tester);
      await openBudgets(tester, env);
      expect(find.byKey(const ValueKey('budgets-past-action')), findsOneWidget);
      expect(find.byTooltip('Past budgets'), findsOneWidget);

      await addLimit(tester, env, 'Food', 20000);
      await settle(tester);
      expect(find.byKey(const ValueKey('budgets-past-action')), findsOneWidget);
      await disposeEnv(tester, env);
    });
  });

  group("Home's budget line", () {
    testWidgets('is only under the current period', (tester) async {
      final env = await createEnv(tester);
      await addLimit(tester, env, 'Food', 20000);
      await tester.pumpWidget(wrap(env, const HomeScreen()));
      await settle(tester);
      expect(find.byKey(const ValueKey('home-budget-line')), findsOneWidget);

      await swipePeriod(tester, forward: false);
      expect(find.text('Sep 1 – Sep 30, 2026'), findsOneWidget);
      expect(find.byKey(const ValueKey('home-budget-line')), findsNothing);
      await disposeEnv(tester, env);
    });
  });
}
