import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tailor_express_pos/api.dart';
import 'package:tailor_express_pos/app.dart';

void main() {
  test('direct links select Tracking and Administration at sign-in', () {
    expect(
      AppState.entryScreen(
        Uri.parse('https://te-pos.onrender.com/pos/?view=tracking'),
      ),
      7,
    );
    expect(
      AppState.entryScreen(
        Uri.parse('https://te-pos.onrender.com/pos/?view=staff'),
      ),
      6,
    );
    expect(
      AppState.entryScreen(Uri.parse('https://te-pos.onrender.com/pos/')),
      0,
    );
  });

  for (final role in [
    'admin',
    'manager',
    'supervisor',
    'reception',
    'tailor',
  ]) {
    for (final width in [1440.0, 390.0]) {
      testWidgets('$role dashboard and tracking at ${width.toInt()}px', (
        tester,
      ) async {
        tester.view.physicalSize = Size(width, 900);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final calls = <String>[];
        final queries = <Uri>[];
        Json? savedMember;
        Json? savedBranch;
        var status = 'Pending', version = 0;
        Json job() => {
          'id': 'job-1',
          'bill': 'ZC-TEST-1',
          'branch': 'zahra',
          'customer_name': 'Test Customer',
          'lines': [
            {
              'id': '1001',
              'name': 'Hem- Skirt',
              'qty': 1,
              'note': 'Hem to 90 cm',
            },
          ],
          'notes': '',
          'due_date': '2026-11-03',
          'tailor_id': 'tailor-1',
          'tailor_name': 'Test Tailor',
          'tailor_active': 1,
          'job_status': status,
          'order_status': 'Ongoing',
          if (role == 'tailor')
            'tasks': [
              {
                'id': 'work-1',
                'name': 'Hem- Skirt',
                'quantity': 1,
                'tailor_id': 'tailor-1',
                'status': status,
              },
            ],
          'version': version,
          'assigned_at': '2026-11-02T10:00:00Z',
          'created_at': '2026-11-02T10:00:00Z',
        };
        Api.client = MockClient((request) async {
          calls.add(request.url.path);
          queries.add(request.url);
          dynamic data;
          switch (request.url.path) {
            case '/api/auth/status':
              data = {
                'authenticated': true,
                'needsSetup': false,
                'canSetup': false,
              };
              break;
            case '/api/boot':
              data = {
                'member': {
                  'id': role == 'tailor' ? 'tailor-1' : role,
                  'name': 'Test User',
                  'role': role,
                  'branches': ['zahra'],
                },
                'branches': [
                  {'id': 'zahra', 'name': 'Zahra Complex'},
                  if (role == 'admin' || role == 'supervisor')
                    {'id': 'avenues', 'name': 'Avenues'},
                  ?savedBranch,
                ],
                'catalogue': [],
                'methods': ['Cash'],
                'coupons': [],
                'statuses': ['Ongoing', 'Prepared'],
                'jobStatuses': [
                  'Pending',
                  'In Progress',
                  'On Hold',
                  'Completed',
                ],
                'staff': [
                  {
                    'id': 'tailor-1',
                    'name': 'Test Tailor',
                    'role': 'tailor',
                    'branches': ['zahra'],
                  },
                ],
              };
              break;
            case '/api/tracking':
              data = {
                'jobs': [
                  job(),
                  if (role == 'reception')
                    {
                      ...job(),
                      'id': 'job-2',
                      'bill': 'ZC-TEST-2',
                      'tailor_id': null,
                      'tailor_name': '',
                    },
                ],
                'summary': {
                  'total': 1,
                  'unassigned': role == 'reception' ? 1 : 0,
                  'pending': status == 'Pending' ? 1 : 0,
                  'in_progress': status == 'In Progress' ? 1 : 0,
                  'on_hold': 0,
                  'completed': 0,
                  'overdue': 0,
                },
                'matched': 1,
              };
              break;
            case '/api/tracking/job-1':
              if (request.method == 'POST') {
                final body = jsonDecode(request.body);
                expect(
                  body['status'],
                  version == 0 ? 'In Progress' : 'Awaiting Review',
                );
                expect(body['version'], version);
                expect(body['taskIds'], ['work-1']);
                status = body['status'];
                version++;
                data = job();
              } else {
                data = {'job': job(), 'events': [], 'attachments': []};
              }
              break;
            case '/api/members':
              savedMember = Json.from(jsonDecode(request.body));
              if (savedMember!['username'] == 'taken.tailor') {
                return http.Response(
                  jsonEncode({'error': 'This username is already in use.'}),
                  409,
                  headers: {'content-type': 'application/json'},
                );
              }
              data = {'id': 'new-manager'};
              break;
            case '/api/branches':
              savedBranch = {
                'id': 'new-branch',
                ...Json.from(jsonDecode(request.body)),
              };
              data = savedBranch;
              break;
            case '/api/admin':
              data = {
                'members': [
                  {
                    'id': 'tailor-1',
                    'name': 'Test Tailor',
                    'username': 'test.tailor',
                    'role': 'tailor',
                    'active': 1,
                    'branches': '["zahra"]',
                  },
                ],
                'audit': [
                  {
                    'action': 'security.off_shift',
                    'actor': 'tailor-1',
                    'entity': 'tailor-1',
                    'detail':
                        '{"source":"login","reason":"Outside scheduled shift"}',
                    'created_at': '2026-11-02T10:00:00Z',
                  },
                ],
                'summary': [],
              };
              break;
            case '/api/data':
              data = {'orders': [], 'payments': [], 'expenses': []};
              break;
            case '/api/dashboard':
              data = {
                'totals': {
                  'invoices': 1,
                  'total': 2000,
                  'due': 0,
                  'open_jobs': 1,
                },
                'branches': [
                  {
                    'id': 'zahra',
                    'name': 'Zahra Complex',
                    'invoices': 1,
                    'total': 2000,
                    'due': 0,
                    'unassigned': role == 'reception' ? 1 : 0,
                    'open_jobs': 1,
                  },
                ],
              };
              break;
            default:
              data = {};
          }
          return http.Response(
            jsonEncode(data),
            200,
            headers: {'content-type': 'application/json'},
          );
        });
        await tester.pumpWidget(const PosRoot());
        await tester.pumpAndSettle();
        if (role != 'tailor') {
          await tester.tap(find.text('Zahra Complex').last);
          await tester.pumpAndSettle();
        }
        final title = role == 'admin'
            ? 'Admin Dashboard'
            : role == 'reception'
            ? 'Reception Dashboard'
            : role == 'manager'
            ? 'Branch Manager Dashboard'
            : role == 'supervisor'
            ? 'Supervisor Dashboard'
            : 'My Tailor Tracking';
        expect(find.text(title), findsOneWidget);
        expect(tester.takeException(), isNull);
        if (role == 'reception') {
          expect(find.text('Awaiting tailor assignment'), findsOneWidget);
          expect(find.byTooltip('Assign tailor'), findsOneWidget);
        }
        if (role == 'manager') {
          expect(find.text('Branch reports'), findsOneWidget);
          expect(find.text('Administration'), findsNothing);
          expect(
            queries
                .where((q) => q.path == '/api/tracking')
                .last
                .queryParameters['branch'],
            'zahra',
          );
        }
        if (role == 'supervisor') {
          expect(find.text('Assigned branches'), findsOneWidget);
          expect(find.text('Manage users'), findsNothing);
          expect(find.text('Administration'), findsNothing);
          expect(
            queries
                .where((q) => q.path == '/api/dashboard')
                .last
                .queryParameters['branch'],
            'all',
          );
          expect(
            queries
                .where((q) => q.path == '/api/tracking')
                .last
                .queryParameters['branch'],
            'all',
          );
        }
        if (role == 'tailor') {
          expect(calls.contains('/api/data'), isFalse);
          expect(calls.contains('/api/dashboard'), isFalse);
          expect(find.text('POS'), findsNothing);
          expect(find.text('Reports'), findsNothing);
          expect(find.text('Administration'), findsNothing);
        }
        if (role == 'admin') {
          final appState = tester.state<AppState>(find.byType(PosApp));
          appState.update(() => appState.trackingBranch = 'zahra');
          await appState.goScreen(0);
          await tester.pumpAndSettle();
          expect(
            queries
                .where((q) => q.path == '/api/tracking')
                .last
                .queryParameters['branch'],
            'all',
          );
        }
        if (role != 'tailor') {
          await tester.ensureVisible(find.text('Pending').first);
          await tester.tap(find.text('Pending').first);
          await tester.pumpAndSettle();
        }
        expect(
          find.text(
            role == 'tailor'
                ? 'My Tailor Tracking'
                : 'Tailor Tracking & Assignment',
          ),
          findsOneWidget,
        );
        expect(find.text('ZC-TEST-1'), findsOneWidget);
        expect(tester.takeException(), isNull);
        if (role == 'tailor') {
          expect(find.text('Assign tailor'), findsNothing);
          expect(find.text('Invoice / WhatsApp'), findsNothing);
          expect(find.text('Mark ready'), findsNothing);
          expect(find.text('Work details'), findsOneWidget);
          await tester.ensureVisible(find.text('Start work'));
          await tester.tap(find.text('Start work'));
          await tester.pumpAndSettle();
          expect(status, 'In Progress');
          expect(find.text('Start work'), findsNothing);
          await tester.ensureVisible(find.text('Mark ready'));
          await tester.tap(find.text('Mark ready'));
          await tester.pumpAndSettle();
          expect(status, 'Awaiting Review');
          expect(find.text('Ready for review').hitTestable(), findsOneWidget);
          expect(tester.takeException(), isNull);
        }
        if (role == 'admin') {
          final appState = tester.state<AppState>(find.byType(PosApp));
          final save = appState.inviteStaff();
          await tester.pumpAndSettle();
          final dialog = find.byType(Dialog);
          final fields = find.descendant(
            of: dialog,
            matching: find.byType(TextField),
          );
          await tester.enterText(fields.at(0), 'New Supervisor');
          await tester.enterText(fields.at(1), 'multi.supervisor');
          await tester.enterText(fields.at(2), 'a-long-test-password');
          await tester.ensureVisible(find.text('Role'));
          await tester.tap(
            find.descendant(
              of: dialog,
              matching: find.byType(DropdownButtonFormField<String>),
            ),
          );
          await tester.pumpAndSettle();
          await tester.tap(find.text('Supervisor').last);
          await tester.pumpAndSettle();
          await tester.tap(
            find
                .descendant(of: dialog, matching: find.byType(CheckboxListTile))
                .first,
          );
          final lastBranch = find
              .descendant(of: dialog, matching: find.byType(CheckboxListTile))
              .last;
          await tester.ensureVisible(lastBranch);
          await tester.tap(lastBranch);
          await tester.ensureVisible(find.text('Allow refunds'));
          await tester.tap(find.text('Allow refunds'));
          await tester.ensureVisible(find.text('Allow cancellations'));
          await tester.tap(find.text('Allow cancellations'));
          await tester.ensureVisible(find.text('Save staff access'));
          await tester.tap(find.text('Save staff access'));
          await tester.pumpAndSettle();
          await save;
          expect(savedMember?['username'], 'multi.supervisor');
          expect(savedMember?['role'], 'supervisor');
          expect(savedMember?['branches'], ['zahra', 'avenues']);
          expect(savedMember?['permissions'], {'refund': true, 'cancel': true});
          appState.update(() => appState.screen = 6);
          await tester.pumpAndSettle();
          await tester.ensureVisible(find.text('Add staff access'));
          await tester.tap(find.text('Add staff access'));
          await tester.pumpAndSettle();
          await tester.enterText(fields.at(0), 'New Accountant');
          await tester.enterText(fields.at(1), 'a');
          await tester.enterText(fields.at(2), '1234');
          final staffRoleField = find.descendant(
            of: dialog,
            matching: find.byType(DropdownButtonFormField<String>),
          );
          await tester.ensureVisible(staffRoleField);
          await tester.tap(staffRoleField);
          await tester.pumpAndSettle();
          await tester.tap(find.text('Accounting').last);
          await tester.pumpAndSettle();
          final accountingBranch = find
              .descendant(of: dialog, matching: find.byType(CheckboxListTile))
              .first;
          await tester.ensureVisible(accountingBranch);
          await tester.tap(accountingBranch);
          await tester.tap(find.text('Save staff access'));
          await tester.pumpAndSettle();
          expect(dialog, findsNothing);
          expect(savedMember?['username'], 'a');
          expect(savedMember?['password'], '1234');
          expect(savedMember?['role'], 'accounting');
          expect(savedMember?['branches'], ['zahra']);
          final blockedLogin = find.text('Sign-in blocked by working hours');
          await tester.ensureVisible(blockedLogin);
          expect(blockedLogin.hitTestable(), findsOneWidget);
          expect(
            find.textContaining('· Test Tailor').hitTestable(),
            findsOneWidget,
          );
          await tester.tap(find.text('Add tailor'));
          await tester.pumpAndSettle();
          expect(find.text('Add tailor account'), findsOneWidget);
          await tester.enterText(fields.at(0), 'New Tailor');
          await tester.enterText(fields.at(1), 'taken.tailor');
          await tester.enterText(fields.at(2), '1234');
          final roleField = find.descendant(
            of: dialog,
            matching: find.byType(DropdownButtonFormField<String>),
          );
          expect(
            tester.state<FormFieldState<String>>(roleField).value,
            'tailor',
          );
          await tester.tap(find.text('Save staff access'));
          await tester.pumpAndSettle();
          expect(
            find.text('Select at least one branch for this account.'),
            findsOneWidget,
          );
          final firstBranch = find
              .descendant(of: dialog, matching: find.byType(CheckboxListTile))
              .first;
          await tester.ensureVisible(firstBranch);
          await tester.tap(firstBranch);
          await tester.tap(find.text('Save staff access'));
          await tester.pumpAndSettle();
          expect(find.text('This username is already in use.'), findsOneWidget);
          await tester.ensureVisible(fields.at(1));
          await tester.enterText(fields.at(1), 't');
          await tester.tap(find.text('Save staff access'));
          await tester.pumpAndSettle();
          expect(dialog, findsNothing);
          expect(savedMember?['username'], 't');
          expect(savedMember?['password'], '1234');
          expect(savedMember?['role'], 'tailor');
          expect(savedMember?['branches'], ['zahra']);
          expect(savedMember?['permissions'], isEmpty);
          await tester.ensureVisible(find.text('Add branch'));
          await tester.tap(find.text('Add branch'));
          await tester.pumpAndSettle();
          final branchFields = find.descendant(
            of: find.byType(Dialog),
            matching: find.byType(TextFormField),
          );
          await tester.enterText(branchFields.at(0), 'New Branch');
          await tester.enterText(branchFields.at(1), 'NB');
          await tester.tap(find.text('Save'));
          await tester.pumpAndSettle();
          expect(savedBranch?['name'], 'New Branch');
          expect(appState.branches.any((b) => b['id'] == 'new-branch'), isTrue);
          expect(tester.takeException(), isNull);
        }
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 2));
      });
    }
  }
  testWidgets(
    'sign-in never offers account creation even before initial setup',
    (tester) async {
      Api.client = MockClient(
        (request) async => http.Response(
          jsonEncode({
            'needsSetup': true,
            'authenticated': false,
            'canSetup': false,
          }),
          200,
        ),
      );
      await tester.pumpWidget(const PosRoot());
      await tester.pumpAndSettle();
      expect(find.text('Create account & open POS'), findsNothing);
      expect(find.text('Your name'), findsNothing);
      expect(find.byType(TextFormField), findsNWidgets(2));
      expect(
        tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
        isNull,
      );
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 2));
    },
  );
}
