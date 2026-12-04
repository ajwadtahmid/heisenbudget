import 'package:drift/drift.dart';

import '../../core/constants.dart';
import '../../domain/budget.dart';
import '../../domain/iso_date.dart';
import '../../domain/transaction_type.dart';
import '../database/app_database.dart';

/// A stored limit as the pure budget logic reads it.
extension BudgetLimitEntry on BudgetLimitRow {
  LimitEntry get entry => LimitEntry(
    categoryId: categoryId,
    unit: lengthMonths > 0
        ? BudgetUnit.months(lengthMonths)
        : BudgetUnit.days(lengthDays),
    repeats: repeats,
    start: fromIsoDate(start),
    amountCents: amountCents,
  );
}

class BudgetRepository {
  BudgetRepository(this._db);

  final AppDatabase _db;

  $BudgetLimitsTable get _t => _db.budgetLimits;

  /// Every limit row, oldest start first.
  Stream<List<BudgetLimitRow>> watchAll() {
    return (_db.select(_t)..orderBy([
          (l) => OrderingTerm.asc(l.start),
          (l) => OrderingTerm.asc(l.id),
        ]))
        .watch();
  }

  /// Every limit row once, without watching for changes.
  Future<List<BudgetLimitRow>> getAll() {
    return (_db.select(_t)..orderBy([
          (l) => OrderingTerm.asc(l.start),
          (l) => OrderingTerm.asc(l.id),
        ]))
        .get();
  }

  /// Where a change of length starts. Switching a run of days to months
  /// starts the new row at the current month, which can begin before weeks
  /// the old row has already finished; the old row would then be cut off
  /// before them and they would leave the history. So the new row starts no
  /// earlier than the old row's current period (the same month, so its
  /// periods are unchanged).
  Future<DateTime> _startAfterFinished(
    DateTime start,
    BudgetUnit unit,
    int? categoryId,
    int? amountCents,
    DateTime today,
  ) async {
    final from = dateOnly(start);
    if (!unit.inMonths || amountCents == null) return from;
    final rows = await getAll();
    final old = resolveBudget(
      [for (final row in rows) row.entry],
      categoryId,
      today,
      monthStartDay: 1,
    );
    if (old == null || old.entry.unit.inMonths) return from;
    final current = old.range.start;
    // Only when the old row has a finished period to protect.
    if (!current.isAfter(old.entry.start)) return from;
    return current.isAfter(from) && !current.isAfter(dateOnly(today))
        ? current
        : from;
  }

  /// From [start] (the first day of a period) the budget for [categoryId]
  /// (null = all spending) is [amountCents], repeating every [unit] or, when
  /// [repeats] is false, for that one period only. A null amount means "no
  /// budget from this period on".
  ///
  /// This adds a row, or replaces the row that already starts on [start] for
  /// the same category. Earlier rows are left alone, so a change never
  /// rewrites an earlier period. Rows that start after [start] but no later
  /// than [today] sit inside the period this change replaces (a weekly budget
  /// set this week, then changed to monthly), so they are removed: otherwise
  /// the later-starting row would keep winning and the change would not show.
  Future<void> setLimit({
    required DateTime start,
    required BudgetUnit unit,
    bool repeats = true,
    int? categoryId,
    int? amountCents,
    required DateTime today,
  }) {
    if (unit.inMonths) {
      RangeError.checkValueInInterval(
        unit.months,
        1,
        maxBudgetMonths,
        'unit.months',
      );
    } else {
      RangeError.checkValueInInterval(unit.days, 1, maxBudgetDays, 'unit.days');
    }
    if (amountCents != null &&
        (amountCents < 1 || amountCents > maxAmountCents)) {
      throw RangeError.range(amountCents, 1, maxAmountCents, 'amountCents');
    }
    final through = toIsoDate(dateOnly(today));
    return _db.transaction(() async {
      final day = toIsoDate(
        await _startAfterFinished(start, unit, categoryId, amountCents, today),
      );
      if (categoryId != null) {
        final category = await (_db.select(
          _db.categories,
        )..where((c) => c.id.equals(categoryId))).getSingleOrNull();
        if (category == null || category.type != TransactionType.expense) {
          throw ArgumentError.value(
            categoryId,
            'categoryId',
            'must be an expense category',
          );
        }
      }
      await (_db.delete(_t)..where(
            (l) =>
                l.start.isBiggerThanValue(day) &
                l.start.isSmallerOrEqualValue(through) &
                (categoryId == null
                    ? l.categoryId.isNull()
                    : l.categoryId.equals(categoryId)),
          ))
          .go();
      final existing =
          await (_db.select(_t)..where(
                (l) =>
                    l.start.equals(day) &
                    (categoryId == null
                        ? l.categoryId.isNull()
                        : l.categoryId.equals(categoryId)),
              ))
              .getSingleOrNull();
      if (existing == null) {
        await _db
            .into(_t)
            .insert(
              BudgetLimitsCompanion.insert(
                categoryId: Value(categoryId),
                lengthDays: unit.days,
                lengthMonths: Value(unit.months),
                repeats: Value(repeats),
                start: day,
                amountCents: Value(amountCents),
                createdAt: DateTime.now(),
              ),
            );
      } else {
        await (_db.update(_t)..where((l) => l.id.equals(existing.id))).write(
          BudgetLimitsCompanion(
            lengthDays: Value(unit.days),
            lengthMonths: Value(unit.months),
            repeats: Value(repeats),
            amountCents: Value(amountCents),
          ),
        );
      }
    });
  }
}
