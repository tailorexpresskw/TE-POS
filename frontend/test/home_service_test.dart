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
    testWidgets(
      'Home Service uses booking areas in a regular branch at $width',
      (tester) async {
        tester.view.physicalSize = Size(width, 950);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        Json? saved;
        final writes = <Json>[];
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
                  {
                    'id': '1358',
                    'name': 'Home service fee',
                    'category': 'Delivery fee',
                    'price': 5000,
                    'active': 1,
                  },
                ],
                'methods': ['Cash'],
                'staff': [],
                'coupons': [],
                'statuses': ['Ongoing'],
              };
            case '/api/home-service-prices':
              expect(request.url.queryParameters['branch'], 'zahra');
              result = {
                'areas': [
                  {'name': 'Five area', 'fee': 5000},
                  {'name': 'Seven area', 'fee': 7000},
                ],
              };
            case '/api/orders':
              final body = Json.from(jsonDecode(request.body));
              writes.add(body);
              saved = {
                ...body,
                'bill': 'ZC-HOME',
                'document_type': 'invoice',
                'total': 7000,
                'paid': 7000,
                'subtotal': 2000,
                'discount': 0,
                'extra': 5000,
                'home_service_details': body['homeService'],
                'delivery_fee': 0,
                'delivery_details': {},
                'customer_name': 'Walk-in customer',
                'phone': '',
                'address': '',
                'status': 'Ongoing',
                'cashier': 'Reception',
                'created_at': '2026-12-13T09:00:00Z',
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
                expect(
                  request.url.path.contains('delivery-options'),
                  isFalse,
                  reason: 'Home Service pricing does not require inventory',
                );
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
        await tester.tap(find.text('Delivery fee').last);
        await tester.pumpAndSettle();
        expect(find.text('Booking area price'), findsOneWidget);
        await tester.tap(find.text('Home service fee'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Five area - 5.000 KWD').last);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Seven area - 7.000 KWD').last);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Add fee to invoice'));
        await tester.pumpAndSettle();
        final app = tester.state<AppState>(find.byType(PosApp));
        expect(app.homeServiceFee, 7000);
        expect(app.total, 9000);
        expect(app.draftDelivery, isNull);
        expect(app.cart.length, 1);
        if (width < 1050) {
          await tester.tap(find.textContaining('Cart ·'));
          await tester.pumpAndSettle();
        }
        expect(
          find.byKey(const ValueKey('cart-home-service-fee')),
          findsOneWidget,
        );
        await tester.tap(find.byTooltip('Remove Home Service fee'));
        await tester.pumpAndSettle();
        expect(app.total, 2000);
        expect(app.draftHomeService, isNull);
        if (width < 1050) {
          await tester.tap(find.text('Items'));
          await tester.pumpAndSettle();
        }
        await tester.tap(find.text('Home service fee'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Add fee to invoice'));
        await tester.pumpAndSettle();
        expect(app.homeServiceFee, 5000);
        expect(app.total, 7000);
        if (width < 1050) {
          await tester.tap(find.textContaining('Cart ·'));
          await tester.pumpAndSettle();
        }
        await tester.tap(find.text('Pay & Print'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Record & print'));
        await tester.pumpAndSettle();
        expect(writes.length, 1);
        expect(writes.single['lines'].length, 1);
        expect(writes.single['homeService'], {
          'areaName': 'Five area',
          'fee': 5000,
        });
        expect(writes.single['extra'], 0);
        expect(writes.single.containsKey('delivery'), isFalse);
        expect(writes.single['payments'][0]['amount'], 7000);
        expect(app.draftHomeService, isNull);
        expect(
          find.textContaining('Home Service fee: 5.000 KWD'),
          findsOneWidget,
        );
        for (final mobile in [false, true]) {
          final html = invoiceHtml(saved!, 'Zahra Complex', mobile: mobile);
          expect(html, contains('Home Service fee'));
          expect(html, contains('Five area'));
          expect(html, contains('7.000'));
          expect(html, isNot(contains('>Extra<')));
        }
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 2));
        expect(tester.takeException(), isNull);
      },
    );
  }
}
