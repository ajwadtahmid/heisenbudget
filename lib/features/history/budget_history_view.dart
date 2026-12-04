import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/category_icons.dart';
import '../../core/formatters.dart';
import '../../core/theme.dart';
import '../../domain/budget.dart';
import '../../providers/budget_history_providers.dart';
import '../../providers/budget_providers.dart';
import '../../providers/settings_providers.dart';
import '../budgets/budget_editor.dart';
import '../budgets/budget_gauge.dart';
import '../shared/empty_state.dart';
import 'history_widgets.dart';

/// The Budgets side of History: every finished budget period, newest first,
/// with its own Filter and Sort under the pill. Read-only.
class BudgetHistoryView extends ConsumerWidget {
  const BudgetHistoryView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final filter = ref.watch(budgetHistoryFilterProvider);
    final loading = ref.watch(budgetHistoryProvider);
    final page = loading.value;
    final symbol = ref.watch(currencySymbolProvider);
    final startDay = ref.watch(monthStartDayProvider);
    final theme = Theme.of(context);
    final c = context.appColors;
    final notifier = ref.read(budgetHistoryFilterProvider.notifier);

    return LayoutBuilder(
      builder: (context, box) => Column(
        children: [
          // Controls scroll if they ever need more than half the screen.
          ConstrainedBox(
            constraints: BoxConstraints(maxHeight: box.maxHeight * 0.5),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    width: double.infinity,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(
                        Gap.page,
                        4,
                        Gap.page,
                        8,
                      ),
                      child: Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          ControlFace(
                            key: const ValueKey('budget-filter-button'),
                            tooltip: 'Filter',
                            icon: Icons.filter_list,
                            label: filter.activeCount > 0
                                ? 'Filter · ${filter.activeCount}'
                                : 'Filter',
                            highlighted: filter.hasFilters,
                            onTap: () => showBudgetHistoryFilterSheet(context),
                          ),
                          PopupMenuButton<BudgetSort>(
                            key: const ValueKey('budget-sort-button'),
                            tooltip: 'Sort',
                            initialValue: filter.sort,
                            onSelected: notifier.setSort,
                            itemBuilder: (_) => [
                              for (final option in BudgetSort.values)
                                CheckedPopupMenuItem(
                                  value: option,
                                  checked: option == filter.sort,
                                  child: Text(option.label),
                                ),
                            ],
                            child: ControlFace(
                              icon: Icons.swap_vert,
                              label: filter.sort.label,
                              trailing: Icons.arrow_drop_down,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (filter.hasFilters) const _ActiveChips(),
                ],
              ),
            ),
          ),
          Expanded(
            child: page == null
                ? (loading.hasError
                      ? const EmptyState(
                          icon: Icons.error_outline,
                          message: 'Could not load past budgets.',
                        )
                      : const Center(child: CircularProgressIndicator()))
                : page.rows.isEmpty
                ? (filter.hasFilters
                      ? EmptyState(
                          icon: Icons.search_off,
                          message: 'No results for these filters.',
                          actionLabel: 'Clear filters',
                          onAction: notifier.clear,
                        )
                      : const EmptyState(
                          icon: Icons.history,
                          message:
                              'No past budgets yet.\nFinished weeks, months '
                              'and one-time budgets appear here.',
                        ))
                : _List(
                    rows: page.rows,
                    hasMore: page.hasMore,
                    loadingMore: loading.isLoading,
                    symbol: symbol,
                    startDay: startDay,
                    theme: theme,
                    colors: c,
                  ),
          ),
        ],
      ),
    );
  }
}

class _List extends ConsumerWidget {
  const _List({
    required this.rows,
    required this.hasMore,
    required this.loadingMore,
    required this.symbol,
    required this.startDay,
    required this.theme,
    required this.colors,
  });

  final List<PastBudget> rows;
  final bool hasMore;
  final bool loadingMore;
  final String symbol;
  final int startDay;
  final ThemeData theme;
  final AppColors colors;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Group by the month each period ended in, for the headers; the order
    // within the list is the chosen sort.
    final slivers = <Widget>[];
    var start = 0;
    String monthOf(PastBudget b) => formatMonth(b.range.end);
    final grouped = ref.watch(
      budgetHistoryFilterProvider.select(
        (f) => f.sort == BudgetSort.newest || f.sort == BudgetSort.oldest,
      ),
    );

    // Budgets in force now: a finished period of one of these has nothing to
    // copy forward, because the budget carries on (or has been changed).
    final inForce = {
      for (final line
          in ref.watch(budgetOverviewProvider).value?.all ??
              const <BudgetLine>[])
        line.categoryId,
    };

    Widget tile(PastBudget b) {
      final status = buildBudgetStatus(
        limit: b.limit,
        spent: b.spent,
        range: b.range,
        today: DateTime(
          b.range.end.year,
          b.range.end.month,
          b.range.end.day + 1,
        ),
      );
      final name = b.category == null
          ? 'All spending'
          : (b.category!.isArchived
                ? '${b.category!.name} (archived)'
                : b.category!.name);
      final canCopy =
          !inForce.contains(b.categoryId) && !(b.category?.isArchived ?? false);
      final gauge = BudgetGauge(
        key: ValueKey(
          'past-${b.categoryId ?? 0}-${b.range.start.toIso8601String()}',
        ),
        name: name,
        iconKey: b.category == null
            ? null
            : categoryIconFor(b.category!.icon).key,
        periodLabel: budgetPeriodLabel(
          b.entry,
          b.range,
          startDay,
          endedEarly: b.endedEarly,
        ),
        status: status,
        range: b.range,
        symbol: symbol,
        finished: true,
      );
      if (!canCopy) return gauge;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          gauge,
          Padding(
            padding: const EdgeInsets.only(bottom: Gap.m),
            child: TextButton.icon(
              key: ValueKey(
                'copy-forward-${b.categoryId ?? 0}-'
                '${b.range.start.toIso8601String()}',
              ),
              onPressed: () => showBudgetEditor(
                context,
                categoryId: b.categoryId,
                name: name,
                copyFrom: b,
              ),
              icon: const Icon(Icons.redo, size: 18),
              label: const Text('Copy forward'),
            ),
          ),
        ],
      );
    }

    if (!grouped) {
      slivers.add(
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: Gap.page),
          sliver: SliverList.builder(
            itemCount: rows.length,
            itemBuilder: (_, i) => tile(rows[i]),
          ),
        ),
      );
    } else {
      while (start < rows.length) {
        final month = monthOf(rows[start]);
        var end = start;
        while (end < rows.length && monthOf(rows[end]) == month) {
          end++;
        }
        final group = rows.sublist(start, end);
        slivers.add(
          SliverMainAxisGroup(
            slivers: [
              SliverPersistentHeader(
                pinned: true,
                delegate: DayHeaderDelegate(
                  label: month,
                  net: null,
                  colors: colors,
                  labelStyle: theme.textTheme.labelMedium?.copyWith(
                    color: colors.dim,
                  ),
                ),
              ),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(Gap.page, 12, Gap.page, 0),
                sliver: SliverList.builder(
                  itemCount: group.length,
                  itemBuilder: (_, i) => tile(group[i]),
                ),
              ),
            ],
          ),
        );
        start = end;
      }
    }

    // More periods follow: reading starts a little before the end is reached;
    // a button stands in for people who cannot scroll to trigger it.
    void loadMore() => ref.read(budgetHistoryCountProvider.notifier).more();
    slivers.add(
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 16),
          child: Center(
            child: !hasMore
                ? const SizedBox(height: 24)
                : loadingMore
                ? const SizedBox(
                    key: ValueKey('budget-history-loading-more'),
                    width: 24,
                    height: 24,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : TextButton(
                    key: const ValueKey('budget-history-more'),
                    onPressed: loadMore,
                    child: const Text('Show more'),
                  ),
          ),
        ),
      ),
    );
    return NotificationListener<ScrollNotification>(
      onNotification: (n) {
        if (hasMore && !loadingMore && n.metrics.extentAfter < 600) {
          loadMore();
        }
        return false;
      },
      child: CustomScrollView(slivers: slivers),
    );
  }
}

/// Removable chips for each active budget filter.
class _ActiveChips extends ConsumerWidget {
  const _ActiveChips();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final filter = ref.watch(budgetHistoryFilterProvider);
    final notifier = ref.read(budgetHistoryFilterProvider.notifier);
    final names = ref.watch(budgetHistoryTargetsProvider);

    Widget chip(String key, String label, VoidCallback onDeleted) => Padding(
      padding: const EdgeInsets.only(right: 8),
      child: InputChip(
        key: ValueKey('budget-active-$key'),
        label: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 220),
          child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
        ),
        onDeleted: onDeleted,
        deleteButtonTooltipMessage: 'Remove filter',
      ),
    );

    return SizedBox(
      height: 52,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        children: [
          if (filter.period != PeriodFilter.all)
            chip(
              'period',
              filter.period.label,
              () => notifier.setPeriod(PeriodFilter.all),
            ),
          if (filter.result != ResultFilter.all)
            chip(
              'result',
              filter.result.label,
              () => notifier.setResult(ResultFilter.all),
            ),
          for (final id in filter.targets)
            chip(
              'target-$id',
              names[id] ?? 'Budget',
              () => notifier.setTargets({...filter.targets}..remove(id)),
            ),
        ],
      ),
    );
  }
}

/// The filter sheet for past budgets: period, result and which budgets.
Future<void> showBudgetHistoryFilterSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => const _BudgetFilterSheet(),
  );
}

class _BudgetFilterSheet extends ConsumerWidget {
  const _BudgetFilterSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final filter = ref.watch(budgetHistoryFilterProvider);
    final notifier = ref.read(budgetHistoryFilterProvider.notifier);
    final names = ref.watch(budgetHistoryTargetsProvider);
    final theme = Theme.of(context);

    // "All spending" first, then categories by name.
    final ids = names.keys.toList()
      ..sort((a, b) {
        if (a == overallTargetId) return -1;
        if (b == overallTargetId) return 1;
        return names[a]!.compareTo(names[b]!);
      });

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Filter', style: theme.textTheme.titleLarge),
            const SizedBox(height: 16),
            Text('Period', style: theme.textTheme.labelLarge),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final p in PeriodFilter.values)
                  ChoiceChip(
                    key: ValueKey('budget-filter-period-${p.name}'),
                    showCheckmark: false,
                    label: Text(p.label),
                    selected: filter.period == p,
                    onSelected: (_) => notifier.setPeriod(p),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            Text('Result', style: theme.textTheme.labelLarge),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final r in ResultFilter.values)
                  ChoiceChip(
                    key: ValueKey('budget-filter-result-${r.name}'),
                    showCheckmark: false,
                    label: Text(r.label),
                    selected: filter.result == r,
                    onSelected: (_) => notifier.setResult(r),
                  ),
              ],
            ),
            if (ids.isNotEmpty) ...[
              const SizedBox(height: 16),
              Text('Budgets', style: theme.textTheme.labelLarge),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final id in ids)
                    FilterChip(
                      key: ValueKey('budget-filter-target-$id'),
                      label: Text(names[id]!),
                      selected: filter.targets.contains(id),
                      onSelected: (on) {
                        final next = {...filter.targets};
                        on ? next.add(id) : next.remove(id);
                        notifier.setTargets(next);
                      },
                    ),
                ],
              ),
            ],
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton(
                      onPressed: filter.hasFilters ? notifier.clear : null,
                      child: const Text('Clear filters'),
                    ),
                  ),
                ),
                FilledButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('Done'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
