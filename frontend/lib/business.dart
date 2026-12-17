part of 'app.dart';

Color paymentColor(String method) => switch (method) {
  'K-NET' => const Color(0xff347de2),
  'Upay' => const Color(0xff8a56d0),
  'Cash' => const Color(0xff248755),
  'Visa / Mastercard' => const Color(0xffba6322),
  'Bank transfer' => const Color(0xff00838f),
  _ => const Color(0xff718096),
};

extension Business on AppState {
  Widget todaySales() {
    final target = isMultiBranch ? 'all' : branch!['id'];
    final key = '${today()}:$target';
    if (todaySalesKey != key || todaySalesRequest == null) {
      todaySalesKey = key;
      todaySalesRequest = Api.get('today-sales?branch=$target');
    }
    return panel(
      FutureBuilder<dynamic>(
        future: todaySalesRequest,
        builder: (context, snapshot) {
          final data = snapshot.hasData
              ? Json.from(snapshot.data)
              : <String, dynamic>{};
          final totals = data['totals'] as Map? ?? {};
          final rows = AppState.maps(data['methods']);
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 12,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  const Text(
                    'Today’s sales',
                    style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
                  ),
                  Text(
                    '${today()} · ${isMultiBranch ? (isAdmin ? 'All branches' : 'Assigned branches') : branchName}',
                  ),
                  IconButton(
                    tooltip: 'Refresh today’s sales',
                    icon: const Icon(Icons.refresh),
                    onPressed: () => update(() => todaySalesRequest = null),
                  ),
                ],
              ),
              if (snapshot.connectionState == ConnectionState.waiting &&
                  !snapshot.hasData)
                const LinearProgressIndicator()
              else if (snapshot.hasError || totals.isEmpty)
                const Text(
                  'Today’s sales are unavailable. Tap refresh to retry.',
                )
              else ...[
                const SizedBox(height: 12),
                Wrap(
                  spacing: 28,
                  runSpacing: 12,
                  children: [
                    summaryValue(
                      'Net invoiced',
                      '${money(totals['sales'] ?? 0)} KWD',
                    ),
                    summaryValue('Invoices', '${totals['invoices'] ?? 0}'),
                    summaryValue(
                      'Balance due',
                      '${money(totals['due'] ?? 0)} KWD',
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                const Text(
                  'Expected by payment method',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 4),
                const Text(
                  'Payments less refunds and expenses recorded today.',
                ),
                const SizedBox(height: 10),
                LayoutBuilder(
                  builder: (context, constraints) => Wrap(
                    spacing: 12,
                    runSpacing: 12,
                    children: [
                      for (final row in rows)
                        SizedBox(
                          width: (constraints.maxWidth - 12).clamp(
                            150.0,
                            220.0,
                          ),
                          child: Card(
                            margin: EdgeInsets.zero,
                            color: Color.alphaBlend(
                              paymentColor(
                                row['method'],
                              ).withValues(alpha: .13),
                              posSurface(context),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.all(13),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Icon(
                                        Icons.circle,
                                        size: 11,
                                        color: paymentColor(row['method']),
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(child: Text(row['method'])),
                                    ],
                                  ),
                                  Text(
                                    '${money(row['expected'])} KWD',
                                    style: const TextStyle(
                                      fontSize: 20,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  Text(
                                    'Received ${money(row['received'])} · Refunds ${money(row['refunds'])} · Expenses ${money(row['expenses'])}',
                                    style: const TextStyle(fontSize: 11),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ],
          );
        },
      ),
    );
  }

  Widget accountingDashboard() => SingleChildScrollView(
    padding: const EdgeInsets.all(18),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: FilledButton.icon(
            onPressed: () => goScreen(5),
            icon: const Icon(Icons.receipt_long_outlined),
            label: const Text('Cash flow reconciliation'),
          ),
        ),
        const SizedBox(height: 14),
        todaySales(),
      ],
    ),
  );

  Widget readyAction(Json sale) => IconButton(
    tooltip: 'Mark order ready',
    icon: const Icon(Icons.check_circle_outline, color: green, size: 21),
    onPressed: busy
        ? null
        : () async {
            if (!await confirm(
              'Mark order ready?',
              'Confirm that the finished items are ready for collection or delivery.',
            )) {
              return;
            }
            await run(() async {
              await Api.post('orders/${sale['id']}/ready', {
                'version': sale['version'],
              });
              await loadData();
              notice('Order ready.');
            });
          },
  );

  Widget paymentLedger() => panel(
    Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Payment ledger',
          style: TextStyle(fontSize: 19, fontWeight: FontWeight.w600),
        ),
        if (payments.isEmpty)
          const ListTile(title: Text('No payments in this date range.')),
        for (final payment in payments.take(100))
          ListTile(
            leading: Icon(
              Icons.payments_outlined,
              color: paymentColor(payment['method']),
            ),
            title: Text(
              '${payment['bill'] ?? payment['order_id']} · ${payment['method']}',
            ),
            subtitle: Text(
              '${displayDate(payment['created_at'])} · ${payment['staff_name'] ?? ''}${(payment['reference'] ?? '').toString().isEmpty ? '' : ' · ${payment['reference']}'}',
            ),
            trailing: Text('${money(payment['amount'])} KWD'),
            onTap: () => accountingInvoice({'id': payment['order_id']}),
          ),
        if (payments.length > 100)
          const Text(
            'Showing the latest 100 payments. Export payments CSV for the selected date range.',
          ),
      ],
    ),
  );

  Future<void> accountingInvoice(Json sale) async {
    await run(() async {
      final data = Json.from(await Api.get('orders/${sale['id']}'));
      final invoice = Json.from(data['order']);
      if (!mounted) return;
      await modal(
        '${invoice['bill']}',
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${invoice['customer_name']} · ${branchLabel(invoice['branch'])}',
            ),
            Text(
              '${displayDate(invoice['created_at'])} · ${invoice['status']}',
            ),
            Text('Created by ${invoice['cashier']}'),
            const Divider(),
            for (final line in AppState.maps(invoice['lines']))
              ListTile(
                title: Text('${line['name']} × ${line['qty']}'),
                trailing: Text(
                  '${money((line['price'] as num) * (line['qty'] as num))} KWD',
                ),
              ),
            Text(
              'Invoice ${money(invoice['net_total'])} KWD · Due ${money(invoice['due'])} KWD',
            ),
            const Divider(),
            const Text('Payments'),
            for (final payment in AppState.maps(data['payments']))
              ListTile(
                title: Text(
                  '${payment['method']} · ${money(payment['amount'])} KWD',
                ),
                subtitle: Text(
                  '${displayDate(payment['created_at'])} · ${payment['reference']}',
                ),
              ),
          ],
        ),
      );
    });
  }

  Widget analysisPage() {
    final period = '$from-$to';
    if (analysisKey != period || analysisRequest == null) {
      analysisKey = period;
      analysisRequest = Api.get('analysis?from=$from&to=$to');
    }
    return SingleChildScrollView(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          panel(
            Wrap(
              spacing: 12,
              runSpacing: 10,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                const Text(
                  'Analysis',
                  style: TextStyle(fontSize: 23, fontWeight: FontWeight.w700),
                ),
                rangeButton(),
                OutlinedButton.icon(
                  onPressed: () {
                    final now = DateTime.now().toUtc().add(
                      const Duration(hours: 3),
                    );
                    update(() {
                      from = '${now.toIso8601String().substring(0, 7)}-01';
                      to = today();
                    });
                  },
                  icon: const Icon(Icons.calendar_month_outlined),
                  label: const Text('This month'),
                ),
                FilledButton.icon(
                  onPressed: busy
                      ? null
                      : () => run(() async {
                          final response = await Api.client.get(
                            Api.uri('analysis/export?from=$from&to=$to'),
                          );
                          if (response.statusCode >= 400) Api.decode(response);
                          browser.downloadBytes(
                            'Tailor-Express-$from-$to.xlsx',
                            response.bodyBytes,
                            'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
                          );
                        }),
                  icon: const Icon(Icons.download_outlined),
                  label: const Text('Download Excel'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          FutureBuilder<dynamic>(
            future: analysisRequest,
            builder: (context, snapshot) {
              if (snapshot.hasError) return empty(snapshot.error.toString());
              if (!snapshot.hasData) return const LinearProgressIndicator();
              final data = Json.from(snapshot.data);
              final items = AppState.maps(data['services']);
              final alerts = AppState.maps(data['alerts']);
              final security = AppState.maps(data['security']);
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  panel(
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Most sold services and items',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        if (items.isEmpty)
                          const ListTile(
                            title: Text('No sales in this date range.'),
                          ),
                        for (final item in items)
                          ListTile(
                            leading: const Icon(Icons.insights_outlined),
                            title: Text(item['name']),
                            subtitle: Text(
                              '${item['quantity']} sold after returns',
                            ),
                            trailing: Text(
                              '${money((item['gross'] as num) * 1000)} KWD',
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  panel(
                    ExpansionTile(
                      initiallyExpanded: false,
                      title: const Text('Alert history'),
                      subtitle: Text(
                        '${alerts.length + security.length} recent alerts in this period',
                      ),
                      children: [
                        for (final alert in alerts)
                          ListTile(
                            title: Text(alert['title']),
                            subtitle: Text(
                              '${alert['staff']} · ${displayDate(alert['created_at'])}\n${alert['message']}',
                            ),
                            trailing: (alert['read_at'] ?? '') == ''
                                ? null
                                : const Icon(Icons.done_all),
                          ),
                        TextButton.icon(
                          onPressed: showShiftAlerts,
                          icon: const Icon(Icons.security_outlined),
                          label: const Text('Off-shift alerts'),
                        ),
                        for (final alert in security)
                          ListTile(
                            title: const Text('Working hours alert'),
                            subtitle: Text(
                              '${alert['staff']} · ${displayDate(alert['created_at'])}\n${alert['message']} · ${alert['attempts']} attempt(s)',
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Future<void> manageDiscountCodes() async {
    await run(() async {
      final codes = AppState.maps(await Api.get('discount-codes'));
      if (!mounted) return;
      final chosen = await showDialog<Json>(
        context: context,
        builder: (ctx) => SimpleDialog(
          title: const Text('Discount codes'),
          children: [
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, <String, dynamic>{}),
              child: const Text('Add a code'),
            ),
            for (final code in codes.where(
              (code) => code.containsKey('active'),
            ))
              SimpleDialogOption(
                onPressed: () => Navigator.pop(ctx, code),
                child: Text(
                  '${code['id']} · ${code['percent']}% · ${code['name']}${code['active'] == 0 ? ' (inactive)' : ''}',
                ),
              ),
          ],
        ),
      );
      if (chosen == null || !mounted) return;
      final result = await form('Discount code', [
        if (chosen.isEmpty) const Field('id', 'Code', required: true),
        Field('name', 'Name', initial: chosen['name'] ?? '', required: true),
        Field(
          'sponsor',
          'Sponsor (optional)',
          initial: chosen['sponsor'] ?? '',
        ),
        Field(
          'percent',
          'Discount %',
          initial: '${chosen['percent'] ?? ''}',
          number: true,
          required: true,
        ),
        Field(
          'state',
          'Status',
          options: const ['Active', 'Inactive'],
          initial: chosen['active'] == 0 ? 'Inactive' : 'Active',
        ),
      ]);
      if (result == null) return;
      final percent = int.tryParse(result['percent']);
      if (percent == null || percent < 1 || percent > 100) {
        throw Exception('Enter a whole percentage from 1 to 100.');
      }
      await Api.post('discount-codes', {
        ...result,
        'id': chosen['id'] ?? result['id'],
        'percent': percent,
        'active': result['state'] == 'Inactive' ? 0 : 1,
      });
      final data = Json.from(await Api.get('boot'));
      update(() => boot = data);
      notice('Discount code saved.');
    });
  }

  Future<void> displaySettings() async {
    final choice = await showDialog<ThemeMode>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Display theme'),
        children: [
          for (final mode in ThemeMode.values)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, mode),
              child: Row(
                children: [
                  Icon(
                    posThemeMode.value == mode
                        ? Icons.radio_button_checked
                        : Icons.radio_button_unchecked,
                  ),
                  const SizedBox(width: 12),
                  Text(switch (mode) {
                    ThemeMode.system => 'System',
                    ThemeMode.light => 'Light',
                    ThemeMode.dark => 'Dark',
                  }),
                ],
              ),
            ),
        ],
      ),
    );
    if (choice == null) return;
    await run(() async {
      await Api.post('preferences', {'theme': choice.name});
      posThemeMode.value = choice;
    });
  }
}
