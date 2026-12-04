import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/design/text_scale.dart';
import '../../core/money_parser.dart';
import '../../core/theme.dart';

/// A money amount field: number keyboard, only amount characters, mono text
/// with the currency symbol in front, and a text size that stops at 130%.
///
/// [size] is the readout size (32 for the Add sheet's big amount, 28 for
/// sheets, 14 for a field inside a list row). [form] false builds a plain
/// `TextField` for places outside a `Form`.
class AmountField extends StatelessWidget {
  const AmountField({
    super.key,
    this.fieldKey,
    required this.controller,
    required this.symbol,
    this.labelText,
    this.hintText,
    this.helperText,
    this.errorText,
    this.errorMaxLines,
    this.size = 28,
    this.signed = false,
    this.form = true,
    this.alwaysShowLabel = false,
    this.dense = false,
    this.focusNode,
    this.autofocus = false,
    this.validator,
    this.onChanged,
    this.onSubmitted,
  });

  /// The key of the `TextFormField` or `TextField` inside, which tests and
  /// callers find the field by.
  final Key? fieldKey;
  final TextEditingController controller;
  final String symbol;
  final String? labelText;
  final String? hintText;
  final String? helperText;
  final String? errorText;
  final int? errorMaxLines;
  final double size;
  final bool signed;
  final bool form;
  final bool alwaysShowLabel;
  final bool dense;
  final FocusNode? focusNode;
  final bool autofocus;
  final FormFieldValidator<String>? validator;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;

  @override
  Widget build(BuildContext context) {
    final c = context.appColors;
    final big = size >= 32;
    final keyboard = TextInputType.numberWithOptions(
      decimal: true,
      signed: signed,
    );
    final formatters = [
      FilteringTextInputFormatter.allow(
        signed ? signedAmountInputPattern : amountInputPattern,
      ),
    ];
    final style = monoText(size: size, weight: FontWeight.w600, color: c.text);
    final decoration = InputDecoration(
      labelText: labelText,
      hintText: hintText,
      helperText: helperText,
      errorText: errorText,
      errorMaxLines: errorMaxLines,
      isDense: dense ? true : null,
      floatingLabelBehavior: alwaysShowLabel
          ? FloatingLabelBehavior.always
          : null,
      prefixText: '$symbol ',
      prefixStyle: monoText(size: size, weight: FontWeight.w500, color: c.dim),
      contentPadding: big
          ? const EdgeInsets.symmetric(horizontal: 16, vertical: 18)
          : null,
    );
    return ClampedTextScale(
      child: form
          ? TextFormField(
              key: fieldKey,
              controller: controller,
              focusNode: focusNode,
              autofocus: autofocus,
              keyboardType: keyboard,
              inputFormatters: formatters,
              style: style,
              cursorHeight: big ? 30 : null,
              decoration: decoration,
              validator: validator,
              onChanged: onChanged,
              onFieldSubmitted: onSubmitted,
            )
          : TextField(
              key: fieldKey,
              controller: controller,
              focusNode: focusNode,
              autofocus: autofocus,
              keyboardType: keyboard,
              inputFormatters: formatters,
              style: style,
              cursorHeight: big ? 30 : null,
              decoration: decoration,
              onChanged: onChanged,
              onSubmitted: onSubmitted,
            ),
    );
  }
}
