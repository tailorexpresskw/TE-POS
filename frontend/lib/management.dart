part of 'app.dart';

extension Management on AppState {
  Widget management() {
    if (!isAdmin) {
      return empty('Administrator access required.', icon: Icons.lock_outline);
    }
    final content = FutureBuilder<dynamic>(
      future: Api.get('admin?from=$from&to=$to'),
      builder: (context, snapshot) {
        if (snapshot.hasError) return empty(snapshot.error.toString());
        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final data = Json.from(snapshot.data);
        final members = AppState.maps(data['members']);
        final membersById = {for (final staff in members) staff['id']: staff};
        final audit = AppState.maps(data['audit']);
        final summary = AppState.maps(data['summary']);
        return SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              panel(
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Administration',
                      style: TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Manage staff access, catalogue prices and branch performance.',
                      style: TextStyle(color: muted),
                    ),
                    const SizedBox(height: 20),
                    Wrap(
                      spacing: 12,
                      runSpacing: 12,
                      children: [
                        FilledButton.icon(
                          onPressed: () => inviteStaff(),
                          icon: const Icon(Icons.person_add_outlined, size: 18),
                          label: const Text('Add staff access'),
                        ),
                        FilledButton.icon(
                          onPressed: createBranch,
                          icon: const Icon(
                            Icons.add_business_outlined,
                            size: 18,
                          ),
                          label: const Text('Add branch'),
                        ),
                        OutlinedButton.icon(
                          onPressed: catalogueManager,
                          icon: const Icon(Icons.sell_outlined, size: 18),
                          label: const Text('Manage catalogue'),
                        ),
                        OutlinedButton.icon(
                          onPressed: manageDiscountCodes,
                          icon: const Icon(Icons.discount_outlined, size: 18),
                          label: const Text('Discount codes'),
                        ),
                        OutlinedButton.icon(
                          onPressed: inventoryConnection,
                          icon: const Icon(Icons.link, size: 18),
                          label: const Text('Inventory delivery connection'),
                        ),
                        rangeButton(),
                      ],
                    ),
                    const SizedBox(height: 15),
                    const Text(
                      'Only Admin can create branches and staff accounts. Assign a Supervisor to one or more branches to oversee their invoices and tailor work.',
                      style: TextStyle(color: muted, fontSize: 11),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              panel(
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Branch performance',
                      style: TextStyle(fontSize: 18),
                    ),
                    const SizedBox(height: 15),
                    ...branches.map((b) {
                      final row = summary
                          .where((s) => s['branch'] == b['id'])
                          .firstOrNull;
                      return ListTile(
                        leading: const Icon(Icons.storefront_outlined),
                        title: Text(b['name']),
                        subtitle: Text(
                          '${row?['count'] ?? 0} sales · Due ${money(row?['due'] ?? 0)} KWD',
                        ),
                        trailing: Text('${money(row?['total'] ?? 0)} KWD'),
                      );
                    }),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              panel(
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Staff', style: TextStyle(fontSize: 18)),
                    const SizedBox(height: 15),
                    ...members.map(
                      (m) => ListTile(
                        leading: Icon(
                          m['active'] == 1
                              ? Icons.person_outline
                              : Icons.person_off_outlined,
                        ),
                        title: Text(m['name']),
                        subtitle: Text(
                          '${m['username'] ?? m['email']} · ${m['role']}\n${m['role'] == 'admin' ? 'All branches' : (jsonDecode(m['branches']) as List).map((id) => branches.where((b) => b['id'] == id).firstOrNull?['name'] ?? id).join(', ')}',
                        ),
                        isThreeLine: true,
                        trailing: m['id'] == 'owner'
                            ? badge('Owner')
                            : Wrap(
                                spacing: 0,
                                children: [
                                  if (m['role'] != 'admin')
                                    IconButton(
                                      tooltip: 'Working hours for ${m['name']}',
                                      onPressed: () => editWorkingHours(m),
                                      icon: const Icon(
                                        Icons.schedule,
                                        size: 18,
                                      ),
                                    ),
                                  IconButton(
                                    tooltip: 'Edit staff access',
                                    onPressed: () => inviteStaff(existing: m),
                                    icon: const Icon(
                                      Icons.edit_outlined,
                                      size: 18,
                                    ),
                                  ),
                                ],
                              ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              panel(
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Audit trail', style: TextStyle(fontSize: 18)),
                    const SizedBox(height: 15),
                    ...audit.map((entry) => auditTile(entry, membersById)),
                    if (audit.isEmpty) empty('No activity yet'),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
            child: FilledButton.icon(
              onPressed: () => inviteStaff(initialRole: 'tailor'),
              icon: const Icon(Icons.person_add_outlined, size: 18),
              label: const Text('Add tailor'),
            ),
          ),
        ),
        Expanded(child: content),
      ],
    );
  }

  Widget auditTile(Json entry, Map<dynamic, Json> membersById) {
    final action = entry['action'];
    final date = displayDate(entry['created_at']);
    final staff = membersById[entry['entity']];
    final staffName = staff?['name'] ?? 'Staff account';
    final rawDetail = entry['detail'];
    Json detail = {};
    if (rawDetail is String &&
        rawDetail.isNotEmpty &&
        (action == 'security.off_shift' ||
            action == 'staff.shift_updated' ||
            action == 'staff.updated')) {
      try {
        final decoded = jsonDecode(rawDetail);
        if (decoded is Map) detail = Json.from(decoded);
      } on FormatException {
        // Older audit records can contain plain text.
      }
    }

    if (action == 'security.off_shift') {
      final source = detail['source'];
      final title = switch (source) {
        'login' => 'Sign-in blocked by working hours',
        'branch' => 'Branch access blocked by working hours',
        _ => 'Access blocked by working hours',
      };
      final attemptedBranch = detail['attemptedBranch'];
      final branchName = branches
          .where((branch) => branch['id'] == attemptedBranch)
          .firstOrNull?['name'];
      return ListTile(
        dense: true,
        title: Text(title),
        subtitle: Text([date, staffName, ?branchName].join(' · ')),
        trailing: staff != null && staff['role'] != 'admin'
            ? IconButton(
                tooltip: 'Working hours for $staffName',
                icon: const Icon(Icons.schedule),
                onPressed: () => editWorkingHours(staff),
              )
            : null,
      );
    }
    final summary = switch (action) {
      'staff.shift_updated' when detail['enabled'] is bool => (
        detail['enabled'] == true
            ? 'Working hours saved'
            : 'Working hours restriction turned off',
        staffName,
      ),
      'staff.updated' when detail['role'] is String => (
        'Staff access saved',
        '${detail['username'] ?? staffName} · ${roleLabel(detail['role'])}',
      ),
      _ => null,
    };
    if (summary != null) {
      final actor = membersById[entry['actor']]?['name'] ?? entry['actor'];
      return ExpansionTile(
        dense: true,
        title: Text(summary.$1),
        subtitle: Text('$date · ${summary.$2} · Saved by $actor'),
        expandedAlignment: Alignment.centerLeft,
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        children: [SelectableText(rawDetail)],
      );
    }
    return ListTile(
      dense: true,
      title: Text(action),
      subtitle: Text(
        '$date · ${entry['branch']} · ${entry['actor']}\n$rawDetail',
      ),
      isThreeLine: true,
    );
  }

  Future<void> createBranch() async {
    final result = await form('Add branch', [
      const Field('name', 'Branch name', required: true),
      const Field(
        'code',
        'Invoice code (2–8 letters or numbers)',
        required: true,
      ),
    ]);
    if (result == null) return;
    await run(() async {
      await Api.post('branches', result);
      final data = Json.from(await Api.get('boot'));
      update(() => boot = data);
      await loadData();
      notice('Branch created. You can now assign staff to it.');
    });
  }

  Future<void> inviteStaff({
    Json? existing,
    String initialRole = 'reception',
  }) async {
    final addingTailor = existing == null && initialRole == 'tailor';
    final selected = existing != null
        ? List<String>.from(
            jsonDecode(existing['branches']),
          ).where((id) => branches.any((b) => b['id'] == id)).toList()
        : <String>[];
    final name = TextEditingController(text: existing?['name'] ?? '');
    final username = TextEditingController(text: existing?['username'] ?? '');
    final password = TextEditingController();
    String role = existing?['role'] ?? initialRole;
    bool active = existing?['active'] != 0;
    final storedPermissions = existing?['permissions'];
    final permissions = Json.from(
      storedPermissions is String
          ? jsonDecode(storedPermissions)
          : storedPermissions ?? {},
    );
    bool saving = false;
    String? error;
    final result = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) {
          final minimumUsernameLength = role == 'admin' ? 3 : 1;
          final minimumPasswordLength = role == 'admin' ? 12 : 4;
          final requiresPassword =
              existing == null ||
              (role == 'admin' && existing['role'] != 'admin');

          Future<void> submit() async {
            final enteredName = name.text.trim();
            final enteredUsername = username.text.trim();
            final legacyEmail =
                existing != null &&
                existing['username'] == null &&
                (existing['email'] ?? '').toString().contains('@') &&
                !existing['email'].toString().endsWith('@users.invalid');
            String? validation;
            if (enteredName.isEmpty) {
              validation = 'Enter the staff member’s name.';
            } else if (!(legacyEmail && enteredUsername.isEmpty) &&
                (enteredUsername.length < minimumUsernameLength ||
                    enteredUsername.length > 50 ||
                    !RegExp(
                      r'^[A-Za-z0-9][A-Za-z0-9._-]*$',
                    ).hasMatch(enteredUsername))) {
              validation =
                  'Enter a username with $minimumUsernameLength–50 characters. Start with a letter or number and use no spaces.';
            } else if ((requiresPassword || password.text.isNotEmpty) &&
                (password.text.length < minimumPasswordLength ||
                    password.text.length > 256)) {
              validation =
                  'Enter a password with $minimumPasswordLength–256 characters.';
            } else if (role != 'admin' && selected.isEmpty) {
              validation = 'Select at least one branch for this account.';
            }
            if (validation != null) {
              set(() => error = validation);
              return;
            }

            set(() {
              saving = true;
              error = null;
            });
            try {
              await Api.post('members', {
                'name': enteredName,
                'username': enteredUsername,
                'role': role,
                'branches': List<String>.of(selected),
                'active': active ? 1 : 0,
                'password': password.text,
                'permissions': ['tailor', 'accounting'].contains(role)
                    ? <String, dynamic>{}
                    : Json.from(permissions),
                if (existing != null) 'id': existing['id'],
              });
              if (ctx.mounted) Navigator.pop(ctx, true);
            } catch (e) {
              if (ctx.mounted) {
                set(() {
                  saving = false;
                  error = e.toString();
                });
              }
            }
          }

          return PopScope(
            canPop: !saving,
            child: Dialog(
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  maxWidth: 540,
                  maxHeight: 700,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    modalHeader(
                      addingTailor
                          ? 'Add tailor account'
                          : existing == null
                          ? 'Add staff access'
                          : 'Edit staff access',
                      ctx,
                      close: !saving,
                    ),
                    Flexible(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          children: [
                            TextField(
                              controller: name,
                              decoration: const InputDecoration(
                                labelText: 'Name',
                              ),
                            ),
                            const SizedBox(height: 18),
                            TextField(
                              controller: username,
                              autocorrect: false,
                              enableSuggestions: false,
                              decoration: InputDecoration(
                                labelText: 'Username',
                                helperText:
                                    existing?['username'] == null &&
                                        existing != null
                                    ? 'Add a username, or keep using the existing email login.'
                                    : '$minimumUsernameLength–50 letters, numbers, dots, hyphens or underscores',
                              ),
                            ),
                            const SizedBox(height: 18),
                            TextField(
                              controller: password,
                              obscureText: true,
                              decoration: InputDecoration(
                                labelText: existing == null
                                    ? 'Initial password'
                                    : 'New password',
                                helperText: requiresPassword
                                    ? 'At least $minimumPasswordLength characters'
                                    : 'At least $minimumPasswordLength characters, or leave blank',
                              ),
                            ),
                            const SizedBox(height: 18),
                            DropdownButtonFormField<String>(
                              isExpanded: true,
                              initialValue: role,
                              decoration: const InputDecoration(
                                labelText: 'Role',
                              ),
                              items:
                                  [
                                        'reception',
                                        'tailor',
                                        'manager',
                                        'supervisor',
                                        'accounting',
                                        'admin',
                                      ]
                                      .map(
                                        (r) => DropdownMenuItem(
                                          value: r,
                                          child: Text(roleLabel(r)),
                                        ),
                                      )
                                      .toList(),
                              onChanged: addingTailor
                                  ? null
                                  : (v) => set(() {
                                      role = v!;
                                      error = null;
                                    }),
                            ),
                            const SizedBox(height: 12),
                            if (role != 'admin')
                              const Text(
                                'Select at least one branch.',
                                style: TextStyle(color: muted),
                              ),
                            if (role != 'admin')
                              ...branches.map(
                                (b) => CheckboxListTile(
                                  contentPadding: EdgeInsets.zero,
                                  title: Text(b['name']),
                                  value: selected.contains(b['id']),
                                  onChanged: (v) => set(() {
                                    if (v == true) {
                                      selected.add(b['id']);
                                    } else {
                                      selected.remove(b['id']);
                                    }
                                  }),
                                ),
                              ),
                            if (![
                              'admin',
                              'tailor',
                              'accounting',
                            ].contains(role)) ...[
                              const Divider(),
                              const Text('Permissions granted by Admin'),
                              SwitchListTile(
                                contentPadding: EdgeInsets.zero,
                                title: const Text('Allow refunds'),
                                value: permissions['refund'] == true,
                                onChanged: (value) =>
                                    set(() => permissions['refund'] = value),
                              ),
                              SwitchListTile(
                                contentPadding: EdgeInsets.zero,
                                title: const Text('Allow cancellations'),
                                value: permissions['cancel'] == true,
                                onChanged: (value) =>
                                    set(() => permissions['cancel'] = value),
                              ),
                            ],
                            if (existing != null)
                              SwitchListTile(
                                contentPadding: EdgeInsets.zero,
                                title: const Text('Active access'),
                                value: active,
                                onChanged: (v) => set(() => active = v),
                              ),
                          ],
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (error != null)
                            Semantics(
                              liveRegion: true,
                              child: Padding(
                                padding: const EdgeInsets.only(bottom: 12),
                                child: Text(
                                  error!,
                                  style: const TextStyle(color: Colors.red),
                                ),
                              ),
                            ),
                          FilledButton(
                            onPressed: saving ? null : submit,
                            child: Text(
                              saving ? 'Saving…' : 'Save staff access',
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
    if (result == true && mounted) {
      notice(
        existing != null
            ? 'Staff access saved.'
            : role == 'tailor'
            ? 'Tailor account created.'
            : 'Staff account created.',
      );
      await run(() async {
        final data = Json.from(await Api.get('boot'));
        update(() => boot = data);
      });
    }
    Future<void>.delayed(const Duration(seconds: 1), () {
      name.dispose();
      username.dispose();
      password.dispose();
    });
  }

  Future<void> catalogueManager() async {
    var query = '';
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) {
          final items = catalogue
              .where(
                (p) => '${p['name']} ${p['id']} ${p['category']}'
                    .toLowerCase()
                    .contains(query.toLowerCase()),
              )
              .toList();
          return Dialog(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 760, maxHeight: 700),
              child: Column(
                children: [
                  modalHeader(
                    'Catalogue · ${catalogue.length} imported items',
                    ctx,
                  ),
                  Padding(
                    padding: const EdgeInsets.all(20),
                    child: TextField(
                      decoration: const InputDecoration(
                        labelText: 'Search by item, category or code',
                        prefixIcon: Icon(Icons.search),
                      ),
                      onChanged: (v) => set(() => query = v),
                    ),
                  ),
                  Expanded(
                    child: ListView.builder(
                      itemCount: items.length,
                      itemBuilder: (ctx, i) {
                        final p = items[i];
                        return ListTile(
                          title: Text(p['name']),
                          subtitle: Text(
                            '${p['id']} · ${p['category']}${p['active'] == 0 ? ' · Inactive' : ''}',
                          ),
                          trailing: TextButton(
                            onPressed: () async {
                              final result = await form(
                                'Edit catalogue item',
                                [
                                  Field(
                                    'price',
                                    'Price (KWD)',
                                    initial: money(p['price']),
                                    number: true,
                                    required: true,
                                  ),
                                  Field(
                                    'active',
                                    'Availability',
                                    options: ['Active', 'Inactive'],
                                    initial: p['active'] == 0
                                        ? 'Inactive'
                                        : 'Active',
                                  ),
                                ],
                                help:
                                    'Excel was used for the initial prices. Changes apply to future sales; old receipts keep their original prices.',
                              );
                              if (result != null) {
                                await run(() async {
                                  await Api.post('prices', {
                                    'id': p['id'],
                                    'price': parseMoney(result['price']),
                                    'active': result['active'] == 'Active'
                                        ? 1
                                        : 0,
                                  });
                                  final data = Json.from(await Api.get('boot'));
                                  update(() => boot = data);
                                  set(() {});
                                });
                              }
                            },
                            child: Text('${money(p['price'])} KWD'),
                          ),
                        );
                      },
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.all(18),
                    child: Text(
                      'Initial catalogue: Item_Price_List_ Tailor Express.xlsx · 446 items',
                      style: const TextStyle(color: muted, fontSize: 11),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
