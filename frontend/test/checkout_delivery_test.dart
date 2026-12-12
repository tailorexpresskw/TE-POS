import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tailor_express_pos/api.dart';
import 'package:tailor_express_pos/app.dart';
import 'package:tailor_express_pos/invoice.dart';

void main() {
  for (final width in [1440.0, 390.0]) {
    testWidgets('Reception includes delivery in first invoice at $width', (
      tester,
    ) async {
      tester.view.physicalSize = Size(width, 950);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final writes = <Json>[];
      Json? saved;
      Api.client = MockClient((request) async {
        dynamic result;
        switch (request.url.path) {
          case '/api/auth/status':
            result = {'authenticated': true};
          case '/api/boot':
            result = {
              'member': {
                'id': 'rec',
                'name': 'Reception',
                'role': 'reception',
                'branches': ['zahra'],
              },
              'branches': [
                {'id': 'zahra', 'name': 'Zahra Complex'},
              ],
              'catalogue': [
                {
                  'id': '1001',
                  'name': 'Hem',
                  'category': 'Skirt',
                  'price': 2000,
                  'active': 1,
                },
              ],
              'methods': ['Cash'],
              'staff': [],
              'coupons': [],
              'statuses': ['Ongoing'],
            };
          case '/api/delivery-options':
            expect(request.url.queryParameters['branch'], 'zahra');
            result = {
              'areas': [
                {'name': 'Test Area', 'chargeFils': 2000},
              ],
              'configured': true,
            };
          case '/api/orders':
            expect(request.method, 'POST');
            final body = Json.from(jsonDecode(request.body));
            writes.add(body);
            saved = {
              ...body,
              'bill': 'ZC-FIRST',
              'document_type': 'invoice',
              'total': 4000,
              'paid': 4000,
              'subtotal': 2000,
              'discount': 0,
              'extra': 2000,
              'delivery_fee': 2000,
              'delivery_details': body['delivery'],
              'customer_name': 'Test Recipient',
              'phone': '55551234',
              'address': 'Block 1, Street 2',
              'status': 'Ongoing',
              'cashier': 'Reception',
              'created_at': '2026-12-12T12:00:00Z',
              'version': 0,
              'customer_id': null,
              'due_date': '',
              'notes': '',
              'staff': '',
              'aggregator': '',
            };
            result = saved;
          case '/api/data':
            result = {
              'orders': saved == null ? [] : [saved],
              'payments': [],
              'expenses': [],
            };
          default:
            if (saved != null &&
                request.url.path == '/api/orders/${saved!['id']}') {
              result = {
                'order': saved,
                'related': [],
                'tasks': [],
                'payments': [],
                'attachments': [],
              };
            } else {
              result = {'jobs': [], 'summary': {}, 'items': [], 'unread': 0};
            }
        }
        return http.Response(jsonEncode(result), 200);
      });
      await tester.pumpWidget(const PosRoot());
      await tester.pumpAndSettle();
      await tester.tap(find.text('Zahra Complex').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('POS'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Hem'));
      await tester.pumpAndSettle();
      if (width < 1050) {
        await tester.tap(find.textContaining('Cart ·'));
        await tester.pumpAndSettle();
      }
      await tester.tap(find.text('Pay & Print'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add home delivery'));
      await tester.pumpAndSettle();
      expect(find.text('Home delivery on this invoice'), findsOneWidget);
      expect(writes, isEmpty);
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Customer name'),
        'Test Recipient',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Customer phone'),
        '55551234',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Full delivery address'),
        'Block 1, Street 2',
      );
      final deliveryDate = find.byKey(const ValueKey('delivery-date-picker'));
      final readyTime = find.byKey(const ValueKey('ready-time-picker'));
      final month = DateTime.now().toUtc().add(const Duration(hours: 3));
      await tester.ensureVisible(deliveryDate);
      await tester.tap(deliveryDate);
      await tester.pumpAndSettle();
      expect(find.byType(DatePickerDialog), findsOneWidget);
      await tester.tap(find.text('20').last);
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      final expectedDate = DateTime(
        month.year,
        month.month,
        20,
      ).toIso8601String().substring(0, 10);
      expect(
        tester.widget<TextFormField>(deliveryDate).controller!.text,
        expectedDate,
      );
      await tester.ensureVisible(readyTime);
      await tester.tap(readyTime);
      await tester.pumpAndSettle();
      await tester.tap(find.text('21').last);
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(find.byType(TimePickerDialog), findsOneWidget);
      await tester.tap(find.byIcon(Icons.keyboard_outlined));
      await tester.pumpAndSettle();
      final clockFields = find.descendant(
        of: find.byType(TimePickerDialog),
        matching: find.byType(TextField),
      );
      await tester.enterText(clockFields.at(0), '0');
      await tester.enterText(clockFields.at(1), '30');
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      final expectedReady = DateTime.utc(
        month.year,
        month.month,
        21,
        0,
        30,
      ).subtract(const Duration(hours: 3)).toIso8601String();
      // Cancelling a calendar must leave the selected schedule intact.
      final readyLabel = tester
          .widget<TextFormField>(readyTime)
          .controller!
          .text;
      await tester.tap(readyTime);
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(DatePickerDialog),
          matching: find.text('Cancel'),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextFormField>(readyTime).controller!.text,
        readyLabel,
      );
      await tester.tap(find.text('Add delivery to invoice'));
      await tester.pumpAndSettle();
      final state = tester.state<AppState>(find.byType(PosApp));
      expect(state.total, 4000);
      expect(state.extra, 0);
      expect(state.deliveryFee, 2000);
      final deliveryRow = find.byKey(const ValueKey('cart-delivery-fee'));
      expect(deliveryRow, findsOneWidget);
      expect(
        find.descendant(of: deliveryRow, matching: find.text('Delivery fee')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: deliveryRow, matching: find.text('1')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: deliveryRow, matching: find.text('2.000')),
        findsNWidgets(2),
      );
      expect(
        find.descendant(
          of: deliveryRow,
          matching: find.textContaining('Test Area'),
        ),
        findsOneWidget,
      );
      expect(
        state.cart.length,
        1,
      ); // Dispatch fee is displayed once without becoming tailor work.
      final amountField = find.widgetWithText(
        TextFormField,
        'Amount received (KWD)',
      );
      expect(
        tester
            .widget<EditableText>(
              find.descendant(
                of: amountField,
                matching: find.byType(EditableText),
              ),
            )
            .controller
            .text,
        '4.000',
      );
      expect(
        writes,
        isEmpty,
      ); // Editing delivery does not send an inventory request.
      expect(find.textContaining('Block 1, Street 2'), findsWidgets);
      await tester.tap(find.text('Record & print'));
      await tester.pumpAndSettle();
      expect(writes.length, 1);
      expect(writes.single['extra'], 0);
      expect(writes.single['delivery']['fee'], 2000);
      expect(writes.single['delivery']['address'], 'Block 1, Street 2');
      expect(writes.single['delivery']['dueDate'], expectedDate);
      expect(writes.single['delivery']['readyTimeAt'], expectedReady);
      expect(writes.single['payments'][0]['amount'], 4000);
      expect(writes.single['lines'].length, 1);
      expect(state.draftDelivery, isNull);
      expect(find.text('Home delivery included: 2.000 KWD'), findsOneWidget);
      for (final mobile in [false, true]) {
        final html = invoiceHtml(saved!, 'Zahra Complex', mobile: mobile);
        expect(html, contains('Home delivery'));
        expect(html, contains('Block 1, Street 2'));
        expect(html, contains('55551234'));
        expect(html, contains('4.000'));
        expect(html, isNot(contains('>Extra<')));
      }
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 2));
    });
  }
}
