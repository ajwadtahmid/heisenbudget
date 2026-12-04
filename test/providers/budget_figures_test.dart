import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:heisenbudget/data/database/app_database.dart';
import 'package:heisenbudget/data/repositories/budget_repository.dart';
import 'package:heisenbudget/data/repositories/category_repository.dart';
import 'package:heisenbudget/data/repositories/transaction_repository.dart';
import 'package:heisenbudget/domain/budget.dart';
import 'package:heisenbudget/domain/date_range.dart';
import 'package:heisenbudget/domain/month_report.dart';
import 'package:heisenbudget/domain/transaction_type.dart';
import 'package:heisenbudget/providers/budget_providers.dart';
import 'package:heisenbudget/providers/category_providers.dart';
import 'package:heisenbudget/providers/database_providers.dart';
import 'package:heisenbudget/providers/month_report_providers.dart';
import 'package:heisenbudget/providers/period_providers.dart';
import 'package:heisenbudget/providers/settings_providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

DateTime d(int y, int m, int day) => DateTime(y, m, day);

Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 60));

void main() {
  late AppDatabase db;
  late ProviderContainer container;
  late DateTime now;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    db = AppDatabase.memory();
    now = d(2026, 12, 3);
    container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        sharedPreferencesProvider.overrideWithValue(prefs),
        nowProvider.overrideWithValue(() => now),
      ],
    );
    container.listen(allCategoriesProvider, (_, _) {});
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  Future<CategoryRow> category(String name) async {
    final all = await container.read(allCategoriesProvider.future);
    return all.firstWhere(
      (c) => c.name == name && c.type == TransactionType.expense,
    );
  }

  Future<void> spend(String name, int cents, DateTime date) async {
    final c = await category(name);
    await TransactionRepository(db).add(
      TransactionInput(
        amountCents: cents,
        type: TransactionType.expense,
        date: date,
        categoryId: c.id,
      ),
    );
  }

  group('changing a weekly budget to monthly', () {
    test('keeps the weeks that already finished in the history', () async {
      final repo = BudgetRepository(db);
      await repo.setLimit(
        start: d(2026, 9, 7),
        unit: BudgetUnit.week,
        amountCents: 50000,
        today: d(2026, 9, 7),
      );
      // On Oct 15 the month starts on Oct 1, before finished weeks.
      await repo.setLimit(
        start: d(2026, 10, 1),
        unit: BudgetUnit.month,
        amountCents: 200000,
        today: d(2026, 10, 15),
      );

      final entries = [for (final r in await repo.getAll()) r.entry];
      final past = pastPeriods(entries, d(2026, 10, 15), monthStartDay: 1);
      final ranges = [for (final p in past) p.range];
      expect(ranges.take(3), [
        DateRange(d(2026, 10, 5), d(2026, 10, 11)),
        DateRange(d(2026, 9, 28), d(2026, 10, 4)),
        DateRange(d(2026, 9, 21), d(2026, 9, 27)),
      ], reason: 'no finished week is cut short or dropped');
      final inForce = resolveBudget(
        entries,
        null,
        d(2026, 10, 15),
        monthStartDay: 1,
      )!;
      expect(inForce.entry.unit, BudgetUnit.month);
      expect(inForce.range, DateRange(d(2026, 10, 1), d(2026, 10, 31)));
    });
  });

  group('suggested limits', () {
    test('average only the months since the first entry', () async {
      // Data from October only; today is Dec 3, so September is before it.
      await spend('Rent', 145000, d(2026, 10, 2));
      await spend('Rent', 145000, d(2026, 11, 2));
      final c = await category('Rent');

      final cents = await suggestedLimit(
        repo: TransactionRepository(db),
        unit: BudgetUnit.month,
        current: DateRange(d(2026, 12, 1), d(2026, 12, 31)),
        monthStartDay: 1,
        categoryId: c.id,
      );
      expect(cents, 145000);
    });

    test('still count a quiet month after the first entry', () async {
      await spend('Rent', 90000, d(2026, 10, 2));
      await spend('Travel', 30000, d(2026, 11, 10));
      final c = await category('Travel');

      final cents = await suggestedLimit(
        repo: TransactionRepository(db),
        unit: BudgetUnit.month,
        current: DateRange(d(2026, 12, 1), d(2026, 12, 31)),
        monthStartDay: 1,
        categoryId: c.id,
      );
      expect(cents, 15000, reason: 'October and November, 30000 over two');
    });

    test('are null when nothing has been logged at all', () async {
      final cents = await suggestedLimit(
        repo: TransactionRepository(db),
        unit: BudgetUnit.month,
        current: DateRange(d(2026, 12, 1), d(2026, 12, 31)),
        monthStartDay: 1,
      );
      expect(cents, isNull);
    });
  });

  test('the month-end report does not suggest a limit for an archived '
      'category', () async {
    await spend('Travel', 90000, d(2026, 10, 3));
    await spend('Food', 10000, d(2026, 10, 4));
    final travel = await category('Travel');
    await CategoryRepository(db).archive(travel.id);
    final provider = monthReportProvider(const BudgetMonth(2026, 10));
    container.listen(provider, (_, _) {});
    final report = await container.read(provider.future);
    final named = [
      for (final s in report.suggestions)
        if (s is SetLimitSuggestion) s.name,
    ];
    expect(named, isNot(contains('Travel')));
    expect(named, contains('Food'));
  });

  test('the budget overview keeps its last figures while a new budget '
      'loads', () async {
    final repo = BudgetRepository(db);
    final food = await category('Food');
    final rent = await category('Rent');
    await repo.setLimit(
      start: d(2026, 12, 1),
      unit: BudgetUnit.month,
      categoryId: food.id,
      amountCents: 20000,
      today: now,
    );
    var sawLoading = false;
    container.listen(budgetOverviewProvider, (_, next) {
      if (next.isLoading) sawLoading = true;
    });
    await settle();
    expect(container.read(budgetOverviewProvider).value, isNotNull);

    await repo.setLimit(
      start: d(2026, 12, 1),
      unit: BudgetUnit.month,
      categoryId: rent.id,
      amountCents: 100000,
      today: now,
    );
    await settle();
    expect(sawLoading, isFalse);
    expect(container.read(budgetOverviewProvider).value!.lines, hasLength(2));
  });
}
