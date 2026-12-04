import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:heisenbudget/data/database/app_database.dart';
import 'package:heisenbudget/data/repositories/category_repository.dart';
import 'package:heisenbudget/data/repositories/transaction_repository.dart';
import 'package:heisenbudget/domain/period.dart';
import 'package:heisenbudget/domain/transaction_type.dart';
import 'package:heisenbudget/providers/category_providers.dart';
import 'package:heisenbudget/providers/database_providers.dart';
import 'package:heisenbudget/providers/period_providers.dart';
import 'package:heisenbudget/providers/settings_providers.dart';
import 'package:heisenbudget/providers/trends_providers.dart';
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
    now = d(2026, 11, 29);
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

  group('the period Home shows when the day changes', () {
    test('follows a month that held yesterday', () {
      container.listen(selectedPeriodProvider, (_, _) {});
      expect(container.read(periodRangeProvider).start, d(2026, 11, 1));
      now = d(2026, 12, 2);
      container.read(clockProvider.notifier).refresh();
      expect(container.read(periodRangeProvider).start, d(2026, 12, 1));
    });

    test('follows a week that held yesterday', () {
      container.listen(selectedPeriodProvider, (_, _) {});
      container.read(selectedPeriodProvider.notifier).select(ThisWeek(now));
      final before = container.read(periodRangeProvider);
      now = before.end.add(const Duration(days: 2));
      container.read(clockProvider.notifier).refresh();
      expect(container.read(periodRangeProvider).contains(now), isTrue);
    });

    test('leaves a month the person stepped to alone', () {
      container.listen(selectedPeriodProvider, (_, _) {});
      container.read(selectedPeriodProvider.notifier).step(-2);
      expect(container.read(periodRangeProvider).start, d(2026, 9, 1));
      now = d(2026, 12, 2);
      container.read(clockProvider.notifier).refresh();
      expect(container.read(periodRangeProvider).start, d(2026, 9, 1));
    });

    test('leaves a custom range alone', () {
      container.listen(selectedPeriodProvider, (_, _) {});
      container
          .read(selectedPeriodProvider.notifier)
          .select(Custom(d(2026, 11, 25), d(2026, 11, 30)));
      now = d(2026, 12, 2);
      container.read(clockProvider.notifier).refresh();
      expect(container.read(selectedPeriodProvider), isA<Custom>());
    });
  });

  test('a renamed category shows its new name on the Trends chips', () async {
    final cats = await container.read(allCategoriesProvider.future);
    final food = cats.firstWhere(
      (c) => c.name == 'Food' && c.type == TransactionType.expense,
    );
    await TransactionRepository(db).add(
      TransactionInput(
        amountCents: 5000,
        type: TransactionType.expense,
        date: d(2026, 11, 10),
        categoryId: food.id,
      ),
    );
    final choices = trendCategoryChoicesProvider(6);
    container.listen(choices, (_, _) {});
    final before = await container.read(choices.future);
    expect(before.single.name, 'Food');

    await CategoryRepository(db).rename(food.id, 'Groceries');
    await settle();
    final after = await container.read(choices.future);
    expect(after.single.name, 'Groceries');
  });
}
