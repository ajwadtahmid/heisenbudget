import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:heisenbudget/core/design/motion.dart';
import 'package:heisenbudget/core/formatters.dart';
import 'package:heisenbudget/domain/budget.dart';
import 'package:heisenbudget/providers/settings_providers.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('BudgetMonth', () {
    test('tryParse reads a month key and refuses anything else', () {
      expect(BudgetMonth.tryParse('2026-10'), const BudgetMonth(2026, 10));
      for (final bad in ['2026-13', '2026-00', '2026-1', '26-10', '', 'x']) {
        expect(BudgetMonth.tryParse(bad), isNull, reason: bad);
        expect(() => BudgetMonth.parse(bad), throwsFormatException);
      }
    });

    test('names its month for the screen', () {
      const m = BudgetMonth(2026, 10);
      expect(m.firstOfMonth, DateTime(2026, 10));
      expect(formatMonthName(m), 'October');
      expect(formatMonthShort(m), 'Oct');
      expect(formatBudgetMonth(m), 'October 2026');
    });
  });

  testWidgets('motion is no time at all with reduced motion', (tester) async {
    late Duration normal;
    late Duration reduced;
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(),
        child: Builder(
          builder: (context) {
            normal = motion(context, Motion.chart);
            return MediaQuery(
              data: const MediaQueryData(disableAnimations: true),
              child: Builder(
                builder: (context) {
                  reduced = motion(context, Motion.chart);
                  return const SizedBox();
                },
              ),
            );
          },
        ),
      ),
    );
    expect(normal, Motion.chart);
    expect(reduced, Duration.zero);
  });

  test('the currency symbol follows the setting', () async {
    SharedPreferences.setMockInitialValues({'currency_code': 'USD'});
    final prefs = await SharedPreferences.getInstance();
    final container = ProviderContainer(
      overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
    );
    addTearDown(container.dispose);
    container.listen(currencySymbolProvider, (_, _) {});
    expect(container.read(currencySymbolProvider), r'$');
  });
}
