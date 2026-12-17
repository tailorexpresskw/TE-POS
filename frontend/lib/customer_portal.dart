part of 'app.dart';

class CustomerPortal extends StatefulWidget {
  final String token;
  const CustomerPortal({super.key, required this.token});
  @override
  State<CustomerPortal> createState() => _CustomerPortalState();
}

class _CustomerPortalState extends State<CustomerPortal> {
  late Future<dynamic> orders;
  @override
  void initState() {
    super.initState();
    orders = load();
  }

  Future<dynamic> load() =>
      Api.post('customer-portal', {'token': widget.token});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Tailor Express · My orders'),
      actions: [
        IconButton(
          tooltip: 'Refresh orders',
          icon: const Icon(Icons.refresh),
          onPressed: () => setState(() => orders = load()),
        ),
      ],
    ),
    body: SafeArea(
      child: FutureBuilder<dynamic>(
        future: orders,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return empty(snapshot.error.toString(), icon: Icons.lock_outline);
          }
          final data = Json.from(snapshot.data);
          final orders = AppState.maps(data['orders']);
          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 700),
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  Text(
                    data['customer'],
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  Text('${money(data['points'] ?? 0)} loyalty points'),
                  const SizedBox(height: 14),
                  if (orders.isEmpty)
                    const ListTile(title: Text('No invoices yet')),
                  for (final order in orders)
                    Card(
                      child: ExpansionTile(
                        leading: const Icon(Icons.receipt_long_outlined),
                        title: Text(order['bill']),
                        subtitle: Text(
                          '${order['branch']} · ${order['status'] == 'Prepared' ? 'Ready' : order['status']}',
                        ),
                        children: [
                          if (order['status'] == 'Ongoing')
                            ListTile(
                              title: const Text('Tailoring'),
                              trailing: Text(order['job_status'] ?? 'Pending'),
                            ),
                          ListTile(
                            title: const Text('Invoice balance'),
                            trailing: Text('${money(order['due'])} KWD'),
                          ),
                          if ((order['due_date'] ?? '') != '')
                            ListTile(
                              title: const Text('Collection date'),
                              trailing: Text(order['due_date']),
                            ),
                          if ((order['delivery_status'] ?? '') != '')
                            ListTile(
                              title: const Text('Delivery'),
                              subtitle: Text(
                                '${order['delivery_status']}${(order['eta'] ?? '').toString().isEmpty ? '' : ' · ${order['eta']}'}',
                              ),
                            ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    ),
  );
}
