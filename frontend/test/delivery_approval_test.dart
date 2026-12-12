import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tailor_express_pos/api.dart';
import 'package:tailor_express_pos/app.dart';

void main() {
  for (final role in ['admin', 'supervisor', 'manager']) {
    for (final width in [1440.0, 390.0]) {
      for (final checked in [true, false]) {
        testWidgets(
          '$role delivery approval at $width; work checked: $checked',
          (tester) async {
            tester.view.physicalSize = Size(width, 950);
            tester.view.devicePixelRatio = 1;
            addTearDown(tester.view.resetPhysicalSize);
            addTearDown(tester.view.resetDevicePixelRatio);
            final writes = <Json>[];
            final order = <String, dynamic>{
              'id': 'sale',
              'bill': 'TEST-001',
              'branch': 'zahra',
              'document_type': 'invoice',
              'status': 'Ongoing',
              'job_status': checked ? 'Completed' : 'Awaiting Review',
              'delivery_details': {'fee': 2000},
            };
            final delivery = <String, dynamic>{
              'id': 'delivery',
              'revision': 0,
              'approved_at': '',
              'desired_status': 'draft',
              'remote_status': '',
              'remote_id': '',
              'sync_state': 'draft',
              'last_error': '',
              'delivery_invoice_id': 'sale',
              'driver_name': '',
              'eta_label': '',
              'delivered_at': '',
              'payload': {
                'invoiceNo': 'TEST-001',
                'customerName': 'Test',
                'customerPhone': '55551234',
                'address': 'Block 1',
                'areaName': 'Test area',
                'dueDate': '',
                'readyTimeAt': '',
                'chargeFils': 2000,
              },
            };
            Api.client = MockClient((request) async {
              dynamic result;
              switch (request.url.path) {
                case '/api/auth/status':
                  result = {'authenticated': true};
                case '/api/boot':
                  result = {
                    'member': {
                      'id': 'staff',
                      'name': role,
                      'role': role,
                      'branches': ['zahra'],
                    },
                    'branches': [
                      {'id': 'zahra', 'name': 'Zahra Complex'},
                    ],
                    'catalogue': [],
                    'methods': ['Cash'],
                    'staff': [],
                    'coupons': [],
                    'statuses': ['Ongoing'],
                  };
                case '/api/orders/sale':
                  result = {
                    'order': order,
                    'related': [],
                    'tasks': [
                      {
                        'id': 'work',
                        'status': checked ? 'Completed' : 'Awaiting Review',
                        'name': 'Hem',
                        'quantity': 1,
                        'tailor_id': 'tailor',
                        'tailor_name': 'Test Tailor',
                      },
                    ],
                  };
                case '/api/tracking/sale':
                  result = {
                    'job': {
                      ...order,
                      'version': 0,
                      'customer_name': 'Test',
                      'tasks': [
                        {
                          'id': 'work',
                          'status': 'Awaiting Review',
                          'name': 'Hem',
                          'quantity': 1,
                          'tailor_id': 'tailor',
                          'tailor_name': 'Test Tailor',
                        },
                      ],
                    },
                  };
                case '/api/orders/sale/delivery':
                  if (request.method == 'POST') {
                    writes.add(Json.from(jsonDecode(request.body)));
                    delivery.addAll({
                      'approved_at': '2026-12-13T09:00:00Z',
                      'desired_status': 'ready',
                      'sync_state': 'pending',
                    });
                  }
                  result = {'configured': true, 'delivery': delivery};
                default:
                  result = {
                    'orders': [],
                    'payments': [],
                    'expenses': [],
                    'jobs': [],
                    'summary': {},
                    'items': [],
                    'unread': 0,
                  };
              }
              return http.Response(jsonEncode(result), 200);
            });
            await tester.pumpWidget(const PosRoot());
            await tester.pumpAndSettle();
            final app = tester.state<AppState>(find.byType(PosApp));
            final pending = app.customerDelivery({'id': 'sale'});
            await tester.pumpAndSettle();
            expect(find.text('Customer home delivery'), findsOneWidget);
            final send = find.ancestor(
              of: find.text('Send delivery request'),
              matching: find.byWidgetPredicate(
                (widget) => widget is FilledButton,
              ),
            );
            await tester.ensureVisible(send);
            expect(
              tester.widget<FilledButton>(send).onPressed != null,
              role != 'manager' && checked,
            );
            if (role != 'manager' && checked) {
              await tester.tap(send);
              await tester.pumpAndSettle();
              expect(writes.single, {'action': 'send', 'revision': 0});
            } else {
              expect(writes, isEmpty);
            }
            if (!checked) {
              expect(
                find.text('Waiting for finished-work check'),
                findsOneWidget,
              );
              expect(
                find.textContaining('awaiting a Reception/Admin check'),
                findsOneWidget,
              );
              final shortcut = find.text('Open service tracking / work check');
              await tester.ensureVisible(shortcut);
              await tester.tap(shortcut);
              await tester.pumpAndSettle();
              expect(find.text('Work TEST-001'), findsOneWidget);
              expect(
                find.text('Check finished work'),
                role == 'admin' ? findsOneWidget : findsNothing,
              );
              Navigator.of(app.context).pop();
            } else {
              await tester.tap(find.text('Close'));
            }
            await tester.pumpAndSettle();
            await pending;
            await tester.pumpWidget(const SizedBox.shrink());
            await tester.pump(const Duration(seconds: 2));
            expect(tester.takeException(), isNull);
          },
        );
      }
    }
  }
}
