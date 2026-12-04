import 'package:material_ui/material_ui.dart';

import '../../core/theme.dart';

/// An outlined 48dp control: icon, a label, and an optional trailing icon.
/// Used for the Filter and Sort controls under the History title. Passing
/// [onTap] makes it a button; inside a PopupMenuButton the menu handles taps.
class ControlFace extends StatelessWidget {
  const ControlFace({
    super.key,
    required this.icon,
    required this.label,
    this.tooltip,
    this.trailing,
    this.onTap,
    this.highlighted = false,
  });

  final IconData icon;
  final String label;
  final String? tooltip;
  final IconData? trailing;
  final VoidCallback? onTap;

  /// Draws the border and icon in the accent (an active filter).
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    final c = context.appColors;
    final face = Container(
      constraints: const BoxConstraints(minHeight: 48),
      padding: EdgeInsets.only(left: 12, right: trailing == null ? 14 : 6),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(Radii.input),
        border: Border.all(
          color: highlighted ? c.accent : Theme.of(context).colorScheme.outline,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 20, color: highlighted ? c.accent : c.dim),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              label,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.labelLarge
                  ?.copyWith(color: highlighted ? c.accent : c.text),
            ),
          ),
          if (trailing != null) Icon(trailing, color: c.dim),
        ],
      ),
    );
    if (onTap == null) return face;
    return Tooltip(
      message: tooltip ?? label,
      child: InkWell(
        borderRadius: BorderRadius.circular(Radii.input),
        onTap: onTap,
        child: face,
      ),
    );
  }
}

/// A day's date and net total. Pinned: it stays at the top while that day's
/// rows scroll under it, then the next day pushes it away.
class DayHeaderDelegate extends SliverPersistentHeaderDelegate {
  DayHeaderDelegate({
    required this.label,
    required this.net,
    this.netColor,
    required this.colors,
    required this.labelStyle,
  });

  final String label;
  final String? net;

  /// The total's colour; the dim label colour when null.
  final Color? netColor;
  final AppColors colors;
  final TextStyle? labelStyle;

  @override
  double get minExtent => 38;

  @override
  double get maxExtent => 38;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    return Container(
      height: 38,
      // The date sits low, close to the day's card it heads.
      alignment: Alignment.bottomLeft,
      padding: const EdgeInsets.fromLTRB(Gap.page, 0, Gap.page, 6),
      // The ground, black like the rows: solid so it hides the rows
      // scrolling under the pinned header.
      color: colors.ground,
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.bottomLeft,
        children: [
          // A short accent tick in the gutter marks where each day starts.
          Positioned(
            left: Gap.s - Gap.page,
            bottom: 1,
            child: Container(
              width: 3,
              height: 14,
              decoration: BoxDecoration(
                color: colors.accent,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          LayoutBuilder(
            builder: (context, box) => Row(
              children: [
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: labelStyle?.copyWith(
                      letterSpacing: 0.8,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                if (net != null) ...[
                  const SizedBox(width: 12),
                  // At most half the row, so a huge total never takes the
                  // date; it sits at the right edge, not beside the date.
                  ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: box.maxWidth / 2),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerRight,
                      child: Text(
                        net!,
                        style: monoText(
                          size: 14,
                          color: netColor ?? colors.dim,
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  bool shouldRebuild(DayHeaderDelegate old) =>
      label != old.label ||
      net != old.net ||
      netColor != old.netColor ||
      !identical(colors, old.colors) ||
      labelStyle != old.labelStyle;
}

/// The top of one day in History: the date as a title, how many transactions
/// it holds, and the day's net in a tinted pill at the right. A hairline sits
/// above every day but the first.
class DaySummaryHeader extends StatelessWidget {
  const DaySummaryHeader({
    super.key,
    required this.label,
    required this.count,
    required this.net,
    required this.netCents,
    required this.first,
  });

  final String label;
  final int count;
  final String net;
  final int netCents;
  final bool first;

  @override
  Widget build(BuildContext context) {
    final c = context.appColors;
    final theme = Theme.of(context);
    final tone = netCents > 0
        ? c.received
        : netCents < 0
        ? c.spent
        : c.dim;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (!first)
          Padding(
            padding: const EdgeInsets.fromLTRB(Gap.page, Gap.s, Gap.page, 0),
            child: Divider(height: 1, thickness: 1, color: c.hairline),
          ),
        Padding(
          padding: EdgeInsets.fromLTRB(
            Gap.page,
            first ? Gap.l : Gap.m,
            Gap.page,
            4,
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Semantics(
                  header: true,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        label,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleSmall,
                      ),
                      Text(
                        count == 1 ? '1 transaction' : '$count transactions',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: c.dim,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 12),
              // At most half the row, so a huge total never takes the date.
              LayoutBuilder(
                builder: (context, _) => ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: MediaQuery.sizeOf(context).width / 2,
                  ),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerRight,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: tone.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(Radii.chip),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        child: Text(
                          net,
                          style: monoText(size: 14, color: tone),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
