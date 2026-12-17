part of 'app.dart';

extension Customers on AppState {
  Future<void> selectCustomer({bool directory = false}) async {
    final result = await showDialog<Json>(
      context: context,
      builder: (_) => CustomerPicker(
        app: this,
        initial: directory ? null : customer,
        directory: directory,
      ),
    );
    if (result != null && !directory) {
      update(() => customer = result['id'] == null ? null : result);
    }
  }

  Future<Json?> customerForm({Json? existing, String query = ''}) async {
    final phoneQuery = RegExp(r'^[+\d\s()-]+$').hasMatch(query);
    final result =
        await form(existing == null ? 'New customer' : 'Edit customer', [
          Field(
            'name',
            'Customer name',
            required: true,
            initial: existing?['name'] ?? (phoneQuery ? '' : query),
          ),
          Field(
            'phone',
            'Phone number',
            keyboardType: TextInputType.phone,
            initial: existing?['phone'] ?? (phoneQuery ? query : ''),
          ),
          Field(
            'address',
            'Address',
            initial: existing?['address'] ?? '',
            multiline: true,
          ),
        ], submit: 'Save customer');
    if (result == null) return null;
    return Json.from(
      await Api.post(
        existing == null ? 'customers' : 'customers/${existing['id']}',
        {...result, 'branch': branch!['id']},
      ),
    );
  }
}

class CustomerPicker extends StatefulWidget {
  final AppState app;
  final Json? initial;
  final bool directory;
  const CustomerPicker({
    super.key,
    required this.app,
    this.initial,
    this.directory = false,
  });
  @override
  State<CustomerPicker> createState() => _CustomerPickerState();
}

class _CustomerPickerState extends State<CustomerPicker> {
  final query = TextEditingController();
  List<Json> results = [], history = [];
  Json? selected, portal;
  Json summary = {};
  Timer? debounce;
  int request = 0, tab = 0;
  bool loading = false, searched = false;
  String? error;
  AppState get app => widget.app;

  @override
  void initState() {
    super.initState();
    if (widget.initial != null) {
      selected = widget.initial;
      tab = 1;
      loadCustomer(widget.initial!);
    }
  }

  @override
  void dispose() {
    debounce?.cancel();
    query.dispose();
    super.dispose();
  }

  Future<void> search() async {
    debounce?.cancel();
    final token = ++request;
    setState(() {
      loading = true;
      error = null;
      searched = true;
      tab = 0;
    });
    try {
      final data = AppState.maps(
        await Api.get('customers?q=${Uri.encodeComponent(query.text.trim())}'),
      );
      if (mounted && token == request) setState(() => results = data);
    } catch (e) {
      if (mounted && token == request) setState(() => error = e.toString());
    } finally {
      if (mounted && token == request) setState(() => loading = false);
    }
  }

  Future<void> loadCustomer(Json customer) async {
    debounce?.cancel();
    final token = ++request;
    setState(() {
      selected = customer;
      loading = true;
      error = null;
      tab = 1;
      summary = {};
      portal = null;
      history = [];
    });
    try {
      final data = Json.from(
        await Api.get(
          'customers/${customer['id']}?branch=${app.branch!['id']}',
        ),
      );
      if (mounted && token == request) {
        setState(() {
          selected = Json.from(data['customer']);
          summary = Json.from(data['summary']);
          portal = data['portal'] is Map ? Json.from(data['portal']) : null;
          history = AppState.maps(data['history']);
        });
      }
    } catch (e) {
      if (mounted && token == request) setState(() => error = e.toString());
    } finally {
      if (mounted && token == request) setState(() => loading = false);
    }
  }

  Future<void> save({bool edit = false}) async {
    try {
      final saved = await app.customerForm(
        existing: edit ? selected : null,
        query: query.text.trim(),
      );
      if (saved != null && mounted) await loadCustomer(saved);
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    }
  }

  Future<void> editAddress({Json? address, bool remove = false}) async {
    final current = selected;
    if (current == null) return;
    try {
      Json? fields;
      if (remove) {
        if (!await app.confirm(
          'Remove address?',
          'Remove ${address?['label']} from this customer?',
        )) {
          return;
        }
      } else {
        fields = await app
            .form(address == null ? 'Add address' : 'Edit address', [
              Field(
                'label',
                'Address label',
                initial: address?['label'] ?? '',
                required: true,
              ),
              Field(
                'address',
                'Full address',
                initial: address?['address'] ?? '',
                required: true,
                multiline: true,
              ),
            ]);
        if (fields == null) return;
      }
      await Api.post('customers/${current['id']}/addresses', {
        ...?fields,
        'branch': app.branch!['id'],
        'action': remove ? 'remove' : 'save',
        if (address != null) 'id': address['id'],
      });
      if (mounted) await loadCustomer(current);
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    }
  }

  Future<void> customerLink({bool revoke = false}) async {
    final current = selected;
    if (current == null) return;
    if ((revoke || portal != null) &&
        !await app.confirm(
          revoke ? 'Revoke customer link?' : 'Replace customer link?',
          'The previous link will stop opening this account.',
        )) {
      return;
    }
    if (!mounted) return;
    setState(() => loading = true);
    try {
      final response = Json.from(
        await Api.post('customers/${current['id']}/portal', {
          'branch': app.branch!['id'],
          'action': revoke ? 'revoke' : 'issue',
        }),
      );
      if (!mounted) return;
      await loadCustomer(current);
      if (!mounted || revoke) return;
      final link = Uri.base
          .replace(
            queryParameters: {'view': 'customer'},
            fragment: response['token'],
          )
          .toString();
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Customer tracking link'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Share this private link with the customer. It expires in 90 days.',
              ),
              const SizedBox(height: 12),
              SelectableText(link),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Close'),
            ),
            FilledButton.icon(
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: link));
                if (ctx.mounted) Navigator.pop(ctx);
              },
              icon: const Icon(Icons.copy_outlined),
              label: const Text('Copy link'),
            ),
          ],
        ),
      );
    } catch (e) {
      if (mounted) {
        setState(() {
          loading = false;
          error = e.toString();
        });
      }
    }
  }

  Widget detail(String title, dynamic value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: const TextStyle(fontSize: 11, color: muted)),
        const SizedBox(height: 4),
        SelectableText((value ?? '').toString().isEmpty ? '—' : '$value'),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) => Dialog(
    child: ConstrainedBox(
      constraints: BoxConstraints(
        maxWidth: 580,
        maxHeight: MediaQuery.sizeOf(context).height - 60,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          modalHeader(
            widget.directory ? 'Customers' : 'Choose a customer',
            context,
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 8, 8),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: query,
                    decoration: const InputDecoration(
                      labelText: 'Find customer by name or phone',
                    ),
                    onChanged: (_) {
                      debounce?.cancel();
                      debounce = Timer(
                        const Duration(milliseconds: 350),
                        search,
                      );
                    },
                    onSubmitted: (_) => search(),
                  ),
                ),
                IconButton(
                  tooltip: 'Find customer',
                  onPressed: search,
                  icon: const Icon(Icons.search),
                ),
              ],
            ),
          ),
          Wrap(
            spacing: 4,
            children: [
              TextButton(
                onPressed: () => setState(() => tab = 0),
                child: const Text('Search'),
              ),
              TextButton(
                onPressed: selected == null
                    ? null
                    : () => setState(() => tab = 1),
                child: const Text('Details'),
              ),
              TextButton(
                onPressed: selected == null
                    ? null
                    : () => setState(() => tab = 2),
                child: const Text('History'),
              ),
            ],
          ),
          if (loading) const LinearProgressIndicator(),
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (error != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Text(
                        error!,
                        style: const TextStyle(color: Colors.red),
                      ),
                    ),
                  if (tab == 0) ...[
                    if (!widget.directory)
                      ListTile(
                        leading: const Icon(Icons.person_outline),
                        title: const Text('Walk-in customer'),
                        subtitle: const Text(
                          'Continue without saved customer details',
                        ),
                        onTap: () =>
                            Navigator.pop(context, <String, dynamic>{}),
                      ),
                    if (searched && results.isEmpty && !loading)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 16),
                        child: Text(
                          'No customers found. Add a new customer below.',
                        ),
                      ),
                    ...results.map(
                      (c) => ListTile(
                        title: Text(c['name']),
                        subtitle: Text('${c['phone']}\n${c['address']}'),
                        isThreeLine: true,
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => loadCustomer(c),
                      ),
                    ),
                  ] else if (selected != null) ...[
                    if (tab == 1) ...[
                      detail('Customer name', selected!['name']),
                      detail('Phone number', selected!['phone']),
                      detail('Primary address', selected!['address']),
                      for (final address in AppState.maps(
                        selected!['addresses'],
                      ))
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: const Icon(Icons.place_outlined),
                          title: Text(address['label']),
                          subtitle: Text(address['address']),
                          onTap: loading
                              ? null
                              : () => editAddress(address: address),
                          trailing: IconButton(
                            tooltip: 'Remove address',
                            onPressed: loading
                                ? null
                                : () => editAddress(
                                    address: address,
                                    remove: true,
                                  ),
                            icon: const Icon(Icons.delete_outline),
                          ),
                        ),
                      TextButton.icon(
                        onPressed: loading ? null : () => editAddress(),
                        icon: const Icon(Icons.add_location_alt_outlined),
                        label: const Text('Add address'),
                      ),
                      const Divider(),
                      detail('Loyalty points', money(summary['points'] ?? 0)),
                      if (app.isAdmin)
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            OutlinedButton.icon(
                              onPressed: loading ? null : () => customerLink(),
                              icon: const Icon(Icons.link),
                              label: Text(
                                portal == null
                                    ? 'Create tracking link'
                                    : 'Replace tracking link',
                              ),
                            ),
                            if (portal != null)
                              TextButton(
                                onPressed: loading
                                    ? null
                                    : () => customerLink(revoke: true),
                                child: const Text('Revoke link'),
                              ),
                          ],
                        ),
                      const Divider(),
                      Text(
                        '${app.branchName} invoices',
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      detail('Total bills', summary['bills'] ?? 0),
                      detail(
                        'Total / balance due',
                        '${money(summary['total'] ?? 0)} / ${money(summary['due'] ?? 0)} KWD',
                      ),
                      if (summary['last_bill'] != null)
                        detail(
                          'Last bill date',
                          displayDate(summary['last_bill']),
                        ),
                    ] else ...[
                      Text(
                        'Invoice history · ${app.branchName}',
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      if (history.isEmpty && !loading)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 20),
                          child: Text('No invoices in this branch yet.'),
                        ),
                      ...history
                          .where(
                            (o) =>
                                o['charge_kind'] != 'delivery' ||
                                !history.any(
                                  (candidate) =>
                                      candidate['id'] == o['parent_order_id'],
                                ),
                          )
                          .map(
                            (o) => ListTile(
                              contentPadding: EdgeInsets.zero,
                              title: Text(o['bill']),
                              subtitle: Text(
                                '${displayDate(o['created_at'])}\n${o['status']} · ${money(o['total'])} KWD',
                              ),
                              isThreeLine: true,
                              trailing: const Icon(Icons.receipt_long_outlined),
                              onTap: () => app.receipt(o),
                            ),
                          ),
                    ],
                  ],
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              alignment: WrapAlignment.end,
              children: [
                OutlinedButton.icon(
                  onPressed: loading ? null : () => save(),
                  icon: const Icon(Icons.person_add_outlined, size: 17),
                  label: const Text('Add customer'),
                ),
                if (selected != null)
                  OutlinedButton(
                    onPressed: loading ? null : () => save(edit: true),
                    child: const Text('Edit details'),
                  ),
                if (selected != null && !widget.directory)
                  FilledButton(
                    onPressed: loading || error != null
                        ? null
                        : () => Navigator.pop(context, selected),
                    child: const Text('Select customer'),
                  ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}
