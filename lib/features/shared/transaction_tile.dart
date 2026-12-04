import 'package:material_ui/material_ui.dart';

import '../../core/design/text_scale.dart';
import '../../core/formatters.dart';
import '../../core/theme.dart';
import '../../data/repositories/transaction_repository.dart';
import '../../domain/iso_date.dart';
import '../../domain/search.dart';
import '../../domain/transaction_type.dart';
import 'category_tile.dart';
import 'highlighted_text.dart';

/// One ledger row: icon square, category, date and note, and the amount in
/// tabular mono on the right, closed by a hairline.
class TransactionTile extends StatelessWidget {
  const TransactionTile({
    super.key,
    required this.item,
    required this.currencySymbol,
    this.onTap,
    this.onLongPress,
    this.highlight,
    this.showDate = false,
    this.showRule = true,
    this.contentPadding = const EdgeInsets.symmetric(horizontal: Gap.page),
  });

  final TransactionWithCategory item;
  final String currencySymbol;
  final VoidCallback? onTap;

  /// Opens the row's menu (edit, duplicate, favorite, delete).
  final VoidCallback? onLongPress;

  /// Search words to emphasise in the category and note.
  final SearchQuery? highlight;

  /// Home shows the date under each row; History groups by day instead.
  final bool showDate;

  /// The inset hairline under the row. History leaves it off the last row of
  /// a day, so a line always means "same day".
  final bool showRule;

  /// Horizontal inset of the row. Pass [EdgeInsets.zero] inside a list that
  /// already has its own padding.
  final EdgeInsetsGeometry contentPadding;

  @override
  Widget build(BuildContext context) {
    final tx = item.transaction;
    final category = item.category;
    final isIncome = tx.type == TransactionType.income;
    final c = context.appColors;
    final theme = Theme.of(context);

    // Received/Spent are never told apart by colour alone: + and - as well.
    final signed = isIncome ? tx.amountCents : -tx.amountCents;
    final amount = formatMoney(signed, currencySymbol, showPlus: true);

    // "Corner Cafe · Food": the title, when there is one, then the category.
    final categoryText = category.isArchived
        ? '${category.name} (archived)'
        : category.name;
    final heading = tx.title == null
        ? categoryText
        : '${tx.title} · $categoryText';

    // A small mark when a repeating rule made this one.
    final repeats = tx.recurringRuleId != null;
    final subtitleParts = [
      if (showDate) formatDate(fromIsoDate(tx.date)),
      if (tx.note != null) tx.note!,
    ];

    final channel = isIncome ? c.received : c.spent;
    final amountText = Text(amount, style: monoText(size: 16, color: channel));
    // At large text the amount beside the title leaves it a few letters, so
    // the amount goes under the title and the title gets the whole row.
    final stacked = isLargeText(context);
    final details = subtitleParts.isEmpty && !repeats
        ? null
        : Row(
            children: [
              if (repeats) ...[
                Icon(
                  Icons.repeat,
                  size: 14,
                  color: c.dim,
                  semanticLabel: 'Repeating',
                ),
                if (subtitleParts.isNotEmpty) const SizedBox(width: 4),
              ],
              if (subtitleParts.isNotEmpty)
                Flexible(
                  child: HighlightedText(
                    subtitleParts.join(' · '),
                    query: highlight,
                  ),
                ),
            ],
          );

    return MergeSemantics(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            onTap: onTap,
            onLongPress: onLongPress,
            contentPadding: contentPadding,
            minVerticalPadding: 10,
            leading: CategoryTile(
              iconKey: category.icon,
              archived: category.isArchived,
            ),
            title: HighlightedText(heading, query: highlight, maxLines: 2),
            subtitle: stacked
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      FittedBox(fit: BoxFit.scaleDown, child: amountText),
                      ?details,
                    ],
                  )
                : details,
            trailing: stacked
                ? null
                : ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 150),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerRight,
                      child: amountText,
                    ),
                  ),
            titleTextStyle: theme.textTheme.bodyLarge?.copyWith(
              color: c.text,
              fontWeight: FontWeight.w500,
            ),
          ),
          // The rule under a row stops short of the screen edges, in line
          // with the row's own padding.
          if (showRule)
            Padding(
              padding: EdgeInsets.symmetric(
                horizontal: contentPadding
                    .resolve(Directionality.of(context))
                    .left,
              ),
              child: Divider(height: 1, thickness: 1, color: c.hairline),
            ),
        ],
      ),
    );
  }
}
