import 'package:material_ui/material_ui.dart';

/// Space around the fields of an editor sheet, under its [SheetHeader].
const sheetBodyPadding = EdgeInsets.fromLTRB(16, 8, 16, 16);

/// The top of an editor sheet: a title that screen readers announce as a
/// heading, and a Close button. [onClose] defaults to closing the sheet with
/// no result.
class SheetHeader extends StatelessWidget {
  const SheetHeader({
    super.key,
    required this.title,
    this.maxLines,
    this.onClose,
  });

  final String title;
  final int? maxLines;
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 8, 0),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              header: true,
              child: Text(
                title,
                maxLines: maxLines,
                overflow: maxLines == null ? null : TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
          ),
          IconButton(
            tooltip: 'Close',
            icon: const Icon(Icons.close),
            onPressed: onClose ?? () => Navigator.of(context).pop(),
          ),
        ],
      ),
    );
  }
}
