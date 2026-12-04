import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:heisenbudget/core/theme.dart';
import 'package:heisenbudget/data/database/app_database.dart';
import 'package:heisenbudget/data/repositories/budget_repository.dart';
import 'package:heisenbudget/features/favorites/quick_log.dart';
import 'package:heisenbudget/features/history/history_screen.dart';
import 'package:heisenbudget/features/settings/category_manager_screen.dart';
import 'package:heisenbudget/features/settings/favorites_screen.dart';
import 'package:heisenbudget/features/settings/recurring_screen.dart';
import 'package:heisenbudget/providers/budget_providers.dart';
import 'package:heisenbudget/providers/category_providers.dart';
import 'package:heisenbudget/providers/favorite_providers.dart';
import 'package:heisenbudget/providers/history_providers.dart';
import 'package:heisenbudget/providers/recurring_providers.dart';
import 'package:material_ui/material_ui.dart';

import 'favorites_test.dart' show addFavorite, allFavorites, allTx;
import 'recurring_ui_test.dart'
    show addRentRule, allRules, openRecurringList, d;
import 'test_helpers.dart';

class _BrokenBudgets extends BudgetRepository {
  _BrokenBudgets(super.db);

  @override
  Future<List<BudgetLimitRow>> getAll() => throw StateError('unreadable');
}

void main() {
  group('a list that cannot be read says so and can be tried again', () {
    Future<void> pump(
      WidgetTester tester,
      TestEnv env,
      Widget screen,
      Override override,
    ) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [...env.overrides, override],
          child: MaterialApp(theme: lightTheme(), home: screen),
        ),
      );
      await settle(tester);
    }

    testWidgets('History', (tester) async {
      final env = await createEnv(tester);
      var failing = true;
      await pump(
        tester,
        env,
        const HistoryScreen(),
        historyListProvider.overrideWith(
          (ref) => failing
              ? Stream.error(StateError('x'))
              : Stream.value(const HistoryPage([], hasMore: false)),
        ),
      );
      expect(find.text('Could not load your history.'), findsOneWidget);
      failing = false;
      await tester.tap(find.text('Try again'));
      await settle(tester);
      expect(find.byKey(const ValueKey('history-error')), findsNothing);
      await disposeEnv(tester, env);
    });

    testWidgets('Repeating transactions', (tester) async {
      final env = await createEnv(tester);
      var failing = true;
      await pump(
        tester,
        env,
        const RecurringScreen(),
        recurringRulesProvider.overrideWith(
          (ref) => failing
              ? Stream.error(StateError('x'))
              : Stream.value(<RecurringRuleRow>[]),
        ),
      );
      expect(
        find.text('Could not load your repeating transactions.'),
        findsOneWidget,
      );
      expect(find.textContaining('Nothing repeats yet'), findsNothing);
      failing = false;
      await tester.tap(find.text('Try again'));
      await settle(tester);
      expect(find.textContaining('Nothing repeats yet'), findsOneWidget);
      await disposeEnv(tester, env);
    });

    testWidgets('Favorites', (tester) async {
      final env = await createEnv(tester);
      var failing = true;
      await pump(
        tester,
        env,
        const FavoritesScreen(),
        favoritesProvider.overrideWith(
          (ref) => failing
              ? Stream.error(StateError('x'))
              : Stream.value(<FavoriteRow>[]),
        ),
      );
      expect(find.text('Could not load your favorites.'), findsOneWidget);
      expect(find.textContaining('No favorites yet'), findsNothing);
      failing = false;
      await tester.tap(find.text('Try again'));
      await settle(tester);
      expect(find.textContaining('No favorites yet'), findsOneWidget);
      await disposeEnv(tester, env);
    });

    testWidgets('Categories, with no Add button while it cannot be read', (
      tester,
    ) async {
      final env = await createEnv(tester);
      var failing = true;
      await pump(
        tester,
        env,
        const CategoryManagerScreen(),
        allCategoriesProvider.overrideWith(
          (ref) => failing
              ? Stream.error(StateError('x'))
              : Stream.value(<CategoryRow>[]),
        ),
      );
      expect(find.text('Could not load your categories.'), findsOneWidget);
      expect(find.byKey(const ValueKey('add-category-expense')), findsNothing);
      failing = false;
      await tester.tap(find.text('Try again'));
      await settle(tester);
      expect(find.byKey(const ValueKey('categories-error')), findsNothing);
      expect(
        find.byKey(const ValueKey('add-category-expense')),
        findsOneWidget,
      );
      await disposeEnv(tester, env);
    });
  });

  group('the Add and Edit sheet', () {
    testWidgets('a swipe down does not close it, so nothing typed is lost', (
      tester,
    ) async {
      final env = await createEnv(tester);
      await openForm(tester, env);
      await tester.enterText(find.byKey(const ValueKey('amount-field')), '12');
      await tester.pump();

      await tester.fling(
        find.text('Add transaction'),
        const Offset(0, 600),
        2000,
      );
      await settle(tester);

      expect(find.text('Add transaction'), findsOneWidget);
      expect(await savedTransactions(tester, env), isEmpty);
      await disposeEnv(tester, env);
    });

    testWidgets('an edit sheet has a Close button that asks when changed', (
      tester,
    ) async {
      final env = await createEnv(tester);
      final id = await addExpense(tester, env, 4550, DateTime(2026, 10, 3));
      await openForm(tester, env, editId: id);
      await tester.enterText(find.byKey(const ValueKey('amount-field')), '99');
      await tester.pump();

      await tester.tap(find.byTooltip('Close'));
      await settle(tester);
      expect(find.text('Discard your changes?'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('keep-editing')));
      await settle(tester);
      expect(find.text('Edit transaction'), findsOneWidget);
      await disposeEnv(tester, env);
    });

    testWidgets('Duplicate asks first when the edit has unsaved changes', (
      tester,
    ) async {
      final env = await createEnv(tester);
      final id = await addExpense(tester, env, 4550, DateTime(2026, 10, 3));
      await openForm(tester, env, editId: id);
      await tester.enterText(find.byKey(const ValueKey('amount-field')), '99');
      await tester.pump();

      await tester.tap(find.byKey(const ValueKey('form-duplicate')));
      await settle(tester);
      expect(find.text('Discard your changes?'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('keep-editing')));
      await settle(tester);
      expect(find.text('Edit transaction'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('form-duplicate')));
      await settle(tester);
      await tester.tap(find.byKey(const ValueKey('discard-entry')));
      await settle(tester);
      expect(find.text('Add transaction'), findsOneWidget);
      await disposeEnv(tester, env);
    });

    testWidgets('Duplicate with nothing changed does not ask', (tester) async {
      final env = await createEnv(tester);
      final id = await addExpense(tester, env, 4550, DateTime(2026, 10, 3));
      await openForm(tester, env, editId: id);

      await tester.tap(find.byKey(const ValueKey('form-duplicate')));
      await settle(tester);
      expect(find.text('Discard your changes?'), findsNothing);
      expect(find.text('Add transaction'), findsOneWidget);
      await disposeEnv(tester, env);
    });
  });

  group('an ended repeating transaction', () {
    Future<void> openEnded(WidgetTester tester, TestEnv env) async {
      final id = await addRentRule(
        tester,
        env,
        d(2026, 10, 1),
        end: d(2026, 11, 15),
      );
      await tester.pumpWidget(wholeApp(env));
      await settle(tester);
      await openRecurringList(tester);
      await tester.tap(find.byKey(ValueKey('rule-$id')));
      await settle(tester);
    }

    testWidgets('is described by its own day, not today', (tester) async {
      final env = await createEnv(tester, now: d(2026, 12, 3));
      await openEnded(tester, env);

      final subtitle =
          tester
                  .widget<ListTile>(find.byKey(const ValueKey('rule-repeat')))
                  .subtitle!
              as Text;
      expect(subtitle.data, contains('Monthly on the 1st'));
      expect(subtitle.data, isNot(contains('3rd')));
      await disposeEnv(tester, env);
    });

    testWidgets('a new schedule with the old end explains and keeps Save', (
      tester,
    ) async {
      final env = await createEnv(tester, now: d(2026, 12, 20));
      await openEnded(tester, env);

      await tester.tap(find.byKey(const ValueKey('rule-repeat')));
      await settle(tester);
      await tester.tap(find.byKey(const ValueKey('repeat-weekly')));
      await settle(tester);
      await tester.tap(find.byKey(const ValueKey('repeat-done')));
      await settle(tester);

      expect(find.byKey(const ValueKey('rule-end-error')), findsOneWidget);
      await tester.ensureVisible(find.byKey(const ValueKey('rule-save')));
      await tester.tap(find.byKey(const ValueKey('rule-save')));
      await settle(tester);

      final save = tester.widget<FilledButton>(
        find.byKey(const ValueKey('rule-save')),
      );
      expect(save.onPressed, isNotNull);
      expect((await allRules(tester, env)).single.unit.name, 'month');
      await disposeEnv(tester, env);
    });
  });

  testWidgets('a favorite still counts as logged when the budget check fails', (
    tester,
  ) async {
    final env = await createEnv(tester);
    await addFavorite(tester, env);
    final favorite = (await allFavorites(tester, env)).single;
    late WidgetRef captured;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...env.overrides,
          budgetRepositoryProvider.overrideWithValue(_BrokenBudgets(env.db)),
        ],
        child: MaterialApp(
          theme: lightTheme(),
          home: Consumer(
            builder: (context, ref, _) {
              captured = ref;
              return const Scaffold();
            },
          ),
        ),
      ),
    );
    await tester.runAsync(() => logFavoriteNow(captured, favorite));
    expect(await allTx(tester, env), hasLength(1));
    await disposeEnv(tester, env);
  });

  testWidgets('a favorite that cannot be saved says so and keeps Save', (
    tester,
  ) async {
    final env = await createEnv(tester);
    final id = await addFavorite(tester, env);
    await tester.pumpWidget(wrap(env, const FavoritesScreen()));
    await settle(tester);
    await tester.tap(find.byKey(ValueKey('favorite-row-$id')));
    await settle(tester);
    await tester.runAsync(() => env.db.customStatement('DROP TABLE favorites'));
    await tester.tap(find.byKey(const ValueKey('favorite-save')));
    await settle(tester);

    expect(
      find.text('Could not save this favorite. Try again.'),
      findsOneWidget,
    );
    expect(
      tester
          .widget<FilledButton>(find.byKey(const ValueKey('favorite-save')))
          .onPressed,
      isNotNull,
    );
    await disposeEnv(tester, env);
  });
}
