import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tailor_express_pos/api.dart';
import 'package:tailor_express_pos/app.dart';

void main() {
  for (final width in [1440.0, 390.0]) {
    testWidgets('Search clears results and follows external resets at $width', (
      tester,
    ) async {
      tester.view.physicalSize = Size(width, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      var query = '';
      late StateSetter rebuild;
      final submitted = <String>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, set) {
                rebuild = set;
                return SearchInput(
                  value: query,
                  hint: 'Find invoice',
                  onChanged: (value) => set(() => query = value),
                  onSubmitted: submitted.add,
                );
              },
            ),
          ),
        ),
      );
      await tester.enterText(find.byType(TextField), '1234');
      await tester.pump();
      await tester.testTextInput.receiveAction(TextInputAction.search);
      expect(query, '1234');
      await tester.tap(find.byTooltip('Clear search'));
      await tester.pump();
      expect(query, '');
      expect(submitted, ['1234', '']);
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        '',
      );
      await tester.enterText(find.byType(TextField), 'Hem');
      await tester.pump();
      rebuild(() => query = '');
      await tester.pump();
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        '',
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'Collection calendar saves ISO dates and clears optional dates at $width',
      (tester) async {
        tester.view.physicalSize = Size(width, 900);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        Api.client = MockClient(
          (_) async => http.Response(jsonEncode({'authenticated': false}), 200),
        );
        await tester.pumpWidget(const PosRoot());
        await tester.pumpAndSettle();
        final app = tester.state<AppState>(find.byType(PosApp));
        app.dueDate = '2030-01-04';
        app.notes = 'Keep this note';
        final pending = app.orderNotes();
        await tester.pumpAndSettle();
        final dateField = find.widgetWithText(TextFormField, 'Collection date');
        expect(
          tester
              .widget<TextField>(
                find.descendant(
                  of: dateField,
                  matching: find.byType(TextField),
                ),
              )
              .readOnly,
          isTrue,
        );
        await tester.tap(dateField);
        await tester.pumpAndSettle();
        await tester.tap(
          find.descendant(
            of: find.byType(DatePickerDialog),
            matching: find.text('Cancel'),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          tester.widget<TextFormField>(dateField).controller!.text,
          '2030-01-04',
        );
        await tester.tap(find.byTooltip('Choose date'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('20').last);
        await tester.tap(find.text('OK'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Save'));
        await tester.pumpAndSettle();
        await pending;
        expect(app.dueDate, '2030-01-20');
        expect(app.notes, 'Keep this note');
        final clearing = app.orderNotes();
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Clear date'));
        await tester.tap(find.text('Save'));
        await tester.pumpAndSettle();
        await clearing;
        expect(app.dueDate, '');
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 2));
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'Amount replacement, phone keyboard and Next do not submit the form',
    (tester) async {
      Api.client = MockClient(
        (_) async => http.Response(jsonEncode({'authenticated': false}), 200),
      );
      await tester.pumpWidget(const PosRoot());
      await tester.pumpAndSettle();
      final app = tester.state<AppState>(find.byType(PosApp));
      final pending = app.form('Input test', const [
        Field('amount', 'Amount', initial: '2.000', number: true),
        Field('phone', 'Phone', keyboardType: TextInputType.phone),
      ]);
      await tester.pumpAndSettle();
      final amount = find.widgetWithText(TextFormField, 'Amount');
      final phone = find.widgetWithText(TextFormField, 'Phone');
      await tester.tap(amount);
      final controller = tester.widget<TextFormField>(amount).controller!;
      expect(controller.selection.textInside(controller.text), '2.000');
      await tester.enterText(amount, '3.500');
      await tester.testTextInput.receiveAction(TextInputAction.next);
      await tester.pump();
      final phoneEditable = tester.widget<EditableText>(
        find.descendant(of: phone, matching: find.byType(EditableText)),
      );
      expect(phoneEditable.focusNode.hasFocus, isTrue);
      expect(phoneEditable.keyboardType, TextInputType.phone);
      await tester.enterText(phone, '55551234');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(find.text('Input test'), findsOneWidget);
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(await pending, {'amount': '3.500', 'phone': '55551234'});
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 2));
    },
  );
}
