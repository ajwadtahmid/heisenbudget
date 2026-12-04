import 'package:flutter_test/flutter_test.dart';
import 'package:heisenbudget/core/money_parser.dart';
import 'package:heisenbudget/core/theme.dart';
import 'package:heisenbudget/features/shared/amount_field.dart';
import 'package:material_ui/material_ui.dart';

Widget host(Widget field, {double scale = 1.0}) => MaterialApp(
  theme: lightTheme(),
  home: MediaQuery(
    data: MediaQueryData(textScaler: TextScaler.linear(scale)),
    child: Scaffold(body: Form(child: field)),
  ),
);

void main() {
  testWidgets('keeps only amount characters', (tester) async {
    final c = TextEditingController();
    await tester.pumpWidget(
      host(
        AmountField(
          fieldKey: const ValueKey('f'),
          controller: c,
          symbol: 'Rs',
          labelText: 'Amount',
        ),
      ),
    );
    await tester.enterText(find.byKey(const ValueKey('f')), 'a1b2,50-');
    expect(c.text, '12,50');
  });

  testWidgets('a signed field also keeps a minus', (tester) async {
    final c = TextEditingController();
    await tester.pumpWidget(
      host(
        AmountField(
          fieldKey: const ValueKey('f'),
          controller: c,
          symbol: r'$',
          signed: true,
          form: false,
        ),
      ),
    );
    await tester.enterText(find.byKey(const ValueKey('f')), '-5.25x');
    expect(c.text, '-5.25');
    expect(find.byType(TextField), findsOneWidget);
  });

  testWidgets('puts a space after the symbol and runs the validator', (
    tester,
  ) async {
    final c = TextEditingController(text: '0');
    await tester.pumpWidget(
      host(
        Builder(
          builder: (context) => AmountField(
            fieldKey: const ValueKey('f'),
            controller: c,
            symbol: 'Rs',
            labelText: 'Amount',
            validator: (v) => parseMoney(v ?? '').error,
          ),
        ),
      ),
    );
    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.decoration!.prefixText, 'Rs ');
    expect(
      tester
          .state<FormFieldState<String>>(find.byType(TextFormField))
          .validate(),
      isFalse,
    );
    await tester.pump();
    expect(find.text(errorNotPositive), findsOneWidget);
  });

  testWidgets('stops growing at 130% text', (tester) async {
    final c = TextEditingController(text: '12.50');
    await tester.pumpWidget(
      host(AmountField(controller: c, symbol: r'$', size: 32), scale: 2.0),
    );
    final inside = tester.element(find.byType(EditableText));
    expect(MediaQuery.textScalerOf(inside).scale(10), closeTo(13, 0.01));
  });
}
