part of 'app.dart';

const jobStatuses = [
  'Pending',
  'In Progress',
  'On Hold',
  'Awaiting Review',
  'Completed',
];
String roleLabel(dynamic value) => switch (value) {
  'admin' => 'Admin',
  'reception' || 'cashier' => 'Reception',
  'tailor' => 'Tailor',
  'manager' => 'Branch Manager',
  'supervisor' => 'Supervisor',
  'accounting' => 'Accounting',
  _ => '$value',
};

extension Workflow on AppState {
  Future<void> goScreen(int target) async {
    update(() => screen = target);
    if ((target == 0 || target == 7) && branch != null) await run(loadData);
  }

  Future<void> selectJobFilter(String filter) async {
    update(() {
      jobFilter = filter;
      jobOffset = 0;
      screen = 7;
    });
    await run(loadData);
  }

  Future<void> searchJobs() async {
    update(() => jobOffset = 0);
    await run(loadData);
  }

  String branchLabel(dynamic id) =>
      branches.where((b) => b['id'] == id).firstOrNull?['name'] ??
      AppState.maps(
        adminSummary['branches'],
      ).where((b) => b['id'] == id).firstOrNull?['name'] ??
      '$id';
  String tailorLabel(dynamic id, {String fallback = 'Assign later'}) =>
      AppState.maps(
        boot?['staff'],
      ).where((s) => s['id'] == id).firstOrNull?['name'] ??
      fallback;
  Widget jobMetrics({bool compact = false}) => LayoutBuilder(
    builder: (ctx, box) {
      final metrics = [
        (
          'Unassigned',
          jobSummary['unassigned'] ?? 0,
          Icons.person_add_alt_outlined,
        ),
        ('Pending', jobSummary['pending'] ?? 0, Icons.schedule),
        ('In Progress', jobSummary['in_progress'] ?? 0, Icons.content_cut),
        ('On Hold', jobSummary['on_hold'] ?? 0, Icons.pause_circle_outline),
        (
          'Awaiting Review',
          jobSummary['awaiting_review'] ?? 0,
          Icons.fact_check_outlined,
        ),
        ('Completed', jobSummary['completed'] ?? 0, Icons.task_alt),
      ];
      final visible = isTailor ? metrics.skip(1).toList() : metrics;
      final count = box.maxWidth > 950
          ? visible.length
          : box.maxWidth > 550
          ? 3
          : 2;
      return Wrap(
        spacing: 12,
        runSpacing: 12,
        children: visible
            .map(
              (m) => SizedBox(
                width: (box.maxWidth - 12 * (count - 1)) / count,
                child: InkWell(
                  onTap: () => selectJobFilter(m.$1),
                  child: statCard(
                    m.$1,
                    '${m.$2}',
                    m.$3,
                    m.$1 == 'Completed' ? green : ink,
                  ),
                ),
              ),
            )
            .toList(),
      );
    },
  );
  Widget receptionActions() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Wrap(
        spacing: 12,
        runSpacing: 10,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(
            '${roleLabel(member['role'])} Dashboard',
            style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w600),
          ),
          Text(branchName, style: const TextStyle(color: muted)),
          FilledButton.icon(
            onPressed: () => update(() => screen = 2),
            icon: const Icon(Icons.add, size: 17),
            label: const Text('New invoice'),
          ),
          OutlinedButton.icon(
            onPressed: () => goScreen(7),
            icon: const Icon(Icons.content_cut, size: 17),
            label: const Text('Tracking & assignment'),
          ),
          if (isManager)
            OutlinedButton.icon(
              onPressed: () => goScreen(5),
              icon: const Icon(Icons.assessment_outlined, size: 17),
              label: const Text('Branch reports'),
            ),
        ],
      ),
      const SizedBox(height: 14),
      jobMetrics(),
      const SizedBox(height: 18),
      if ((jobSummary['unassigned'] ?? 0) > 0) ...[
        panel(
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Awaiting tailor assignment',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
              ),
              ...jobs
                  .where(
                    (j) =>
                        (j['unassigned_count'] ??
                            (j['tailor_id'] == null ? 1 : 0)) >
                        0,
                  )
                  .take(3)
                  .map(
                    (j) => Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                invoiceLink(j),
                                Text(
                                  j['customer_name'],
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            tooltip: 'Assign tailor',
                            onPressed: () =>
                                assignInvoice(j).catchError((Object e) {
                                  notice(e, error: true);
                                  return null;
                                }),
                            icon: const Icon(Icons.person_add_alt_outlined),
                          ),
                          IconButton(
                            tooltip: 'Invoice / WhatsApp',
                            onPressed: () => receipt(j),
                            icon: const Icon(Icons.receipt_long_outlined),
                          ),
                        ],
                      ),
                    ),
                  ),
              TextButton(
                onPressed: () => selectJobFilter('Unassigned'),
                child: const Text('View all unassigned invoices'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
      ],
    ],
  );
  Widget adminDashboard() {
    final totals = adminSummary['totals'] as Map? ?? {};
    final rows = AppState.maps(adminSummary['branches']);
    return SingleChildScrollView(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 12,
            runSpacing: 12,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                isAdmin ? 'Admin Dashboard' : 'Supervisor Dashboard',
                style: const TextStyle(
                  fontSize: 23,
                  fontWeight: FontWeight.w700,
                ),
              ),
              Text(
                isAdmin ? 'All branches' : 'Assigned branches',
                style: const TextStyle(color: muted),
              ),
              rangeButton(),
              if (isAdmin)
                FilledButton.icon(
                  onPressed: () => update(() => screen = 6),
                  icon: const Icon(Icons.manage_accounts_outlined, size: 18),
                  label: const Text('Manage users'),
                ),
              OutlinedButton.icon(
                onPressed: () => goScreen(7),
                icon: const Icon(Icons.content_cut, size: 18),
                label: const Text('Tailor tracking'),
              ),
            ],
          ),
          const SizedBox(height: 18),
          todaySales(),
          const SizedBox(height: 18),
          LayoutBuilder(
            builder: (ctx, box) {
              final c = box.maxWidth > 1000 ? 4 : 2;
              final values = [
                (
                  'Invoices',
                  '${totals['invoices'] ?? 0}',
                  Icons.receipt_long_outlined,
                ),
                (
                  'Sales (KWD)',
                  money(totals['total'] ?? 0),
                  Icons.shopping_bag_outlined,
                ),
                (
                  'Balance due (KWD)',
                  money(totals['due'] ?? 0),
                  Icons.payments_outlined,
                ),
                (
                  'Open tailor jobs',
                  '${totals['open_jobs'] ?? 0}',
                  Icons.content_cut,
                ),
              ];
              return Wrap(
                spacing: 14,
                runSpacing: 14,
                children: values
                    .map(
                      (v) => SizedBox(
                        width: (box.maxWidth - 14 * (c - 1)) / c,
                        child: statCard(v.$1, v.$2, v.$3, green),
                      ),
                    )
                    .toList(),
              );
            },
          ),
          const SizedBox(height: 20),
          operationsOverview(),
          panel(
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Branch overview',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 14),
                if (MediaQuery.sizeOf(context).width < 650)
                  ...rows.map(
                    (row) => Padding(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            row['name'],
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          Text(
                            '${row['invoices']} invoices · Sales ${money(row['total'])} KWD',
                          ),
                          Text(
                            'Due ${money(row['due'])} KWD · ${row['open_jobs']} open jobs',
                          ),
                          TextButton(
                            onPressed: () async {
                              update(() {
                                trackingBranch = row['id'];
                                screen = 7;
                                jobOffset = 0;
                              });
                              await run(loadData);
                            },
                            child: const Text('View branch work'),
                          ),
                        ],
                      ),
                    ),
                  ),
                if (MediaQuery.sizeOf(context).width >= 650)
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: DataTable(
                      columns: const [
                        DataColumn(label: Text('BRANCH')),
                        DataColumn(label: Text('INVOICES')),
                        DataColumn(label: Text('SALES KWD')),
                        DataColumn(label: Text('DUE KWD')),
                        DataColumn(label: Text('UNASSIGNED')),
                        DataColumn(label: Text('OPEN JOBS')),
                        DataColumn(label: Text('')),
                      ],
                      rows: rows
                          .map(
                            (b) => DataRow(
                              cells: [
                                DataCell(Text(b['name'])),
                                DataCell(Text('${b['invoices']}')),
                                DataCell(Text(money(b['total']))),
                                DataCell(Text(money(b['due']))),
                                DataCell(Text('${b['unassigned']}')),
                                DataCell(Text('${b['open_jobs']}')),
                                DataCell(
                                  TextButton(
                                    onPressed: () async {
                                      update(() {
                                        trackingBranch = b['id'];
                                        jobOffset = 0;
                                        screen = 7;
                                      });
                                      await run(loadData);
                                    },
                                    child: const Text('View jobs'),
                                  ),
                                ),
                              ],
                            ),
                          )
                          .toList(),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          jobMetrics(),
          const SizedBox(height: 18),
          jobPreview(
            'Invoices needing assignment',
            jobs
                .where(
                  (j) =>
                      (j['unassigned_count'] ??
                          (j['tailor_id'] == null ? 1 : 0)) >
                      0,
                )
                .take(8)
                .toList(),
          ),
        ],
      ),
    );
  }

  Widget tailorQueue() {
    final scope = Theme.of(context).colorScheme;
    final pending = jobs.where(
      (job) =>
          ['Pending', 'In Progress', 'On Hold'].contains(job['job_status']),
    );
    final waiting = jobs.where((job) => job['job_status'] == 'Awaiting Review');
    final finished = jobs.where((job) => job['job_status'] == 'Completed');
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'My Tailor Tracking',
                          style: TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          branchName,
                          style: TextStyle(color: scope.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Refresh jobs',
                    onPressed: busy ? null : () => run(loadData),
                    icon: const Icon(Icons.refresh),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 10,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  SizedBox(
                    width: MediaQuery.sizeOf(context).width < 560
                        ? double.infinity
                        : 315,
                    child: SearchInput(
                      value: jobSearch,
                      label: 'Find invoice or customer',
                      onSubmitted: (_) => searchJobs(),
                      onChanged: (value) => jobSearch = value,
                    ),
                  ),
                  SizedBox(
                    width: 190,
                    child: DropdownButtonFormField<String>(
                      isExpanded: true,
                      initialValue: jobFilter,
                      decoration: const InputDecoration(
                        labelText: 'Job status',
                      ),
                      items: [
                        for (final status in ['All', ...jobStatuses])
                          DropdownMenuItem(
                            value: status,
                            child: Text(
                              status == 'All'
                                  ? 'All jobs'
                                  : workStatusLabel(status),
                            ),
                          ),
                      ],
                      onChanged: busy
                          ? null
                          : (status) {
                              if (status != null) selectJobFilter(status);
                            },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              if (jobs.isEmpty)
                empty(
                  jobFilter == 'All' && jobSearch.isEmpty
                      ? 'No jobs assigned to you at this branch yet.'
                      : 'No jobs match this search or status.',
                )
              else ...[
                ...pending
                    .followedBy(waiting)
                    .followedBy(finished)
                    .map(jobCard),
                if (jobOffset > 0 || jobOffset + jobs.length < jobMatched)
                  Wrap(
                    spacing: 10,
                    children: [
                      if (jobOffset > 0)
                        TextButton(
                          onPressed: () {
                            update(() => jobOffset -= 500);
                            run(loadData);
                          },
                          child: const Text('Previous'),
                        ),
                      if (jobOffset + jobs.length < jobMatched)
                        TextButton(
                          onPressed: () {
                            update(() => jobOffset += 500);
                            run(loadData);
                          },
                          child: const Text('Next'),
                        ),
                    ],
                  ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget jobPreview(String title, List<Json> rows) => panel(
    Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          title,
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 12),
        if (rows.isEmpty)
          empty(
            isTailor
                ? 'No assigned work in this queue.'
                : 'No invoices waiting in this queue.',
          )
        else
          ...rows.map(jobCard),
      ],
    ),
  );
  Widget jobCard(Json job) => Container(
    margin: const EdgeInsets.only(bottom: 10),
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      border: Border.all(color: line),
      borderRadius: BorderRadius.circular(6),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 12,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            invoiceLink(job),
            badge(
              workStatusLabel(job['job_status']),
              color: job['job_status'] == 'Completed'
                  ? green
                  : job['job_status'] == 'On Hold'
                  ? Colors.orange
                  : Colors.cyan,
            ),
            if (isMultiBranch)
              Text(
                branchLabel(job['branch']),
                style: const TextStyle(color: muted),
              ),
            if ((job['due_date'] ?? '') != '')
              Text(
                'Collection: ${job['due_date']}',
                style: TextStyle(
                  color:
                      job['due_date'].toString().compareTo(today()) < 0 &&
                          job['job_status'] != 'Completed'
                      ? Colors.orange
                      : muted,
                ),
              ),
          ],
        ),
        const SizedBox(height: 8),
        Text(job['customer_name'] ?? ''),
        Text(
          AppState.maps(
            job['lines'],
          ).map((l) => '${l['qty']} x ${l['name']}').join(' / '),
          maxLines: 3,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 12, color: muted),
        ),
        if (!isTailor)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              'Tailor: ${(job['tailor_name'] ?? '').toString().isEmpty ? 'Unassigned' : job['tailor_name']}${job['tailor_active'] == 0 ? ' (inactive)' : ''}',
            ),
          ),
        const SizedBox(height: 9),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            if (isTailor)
              ...tailorWorkButtons(
                job,
                AppState.maps(job['tasks']),
                nextOnly: true,
              ),
            OutlinedButton.icon(
              onPressed: () => jobDetail(job),
              icon: const Icon(Icons.history, size: 15),
              label: Text(isTailor ? 'Work details' : 'Job details'),
            ),
            if (isTailor &&
                job['order_status'] == 'Ongoing' &&
                job['ready_eligible'] == true)
              readyAction(job),
            if (!isTailor)
              OutlinedButton.icon(
                onPressed: () => run(() async {
                  await assignInvoice(job);
                }),
                icon: const Icon(Icons.person_add_alt_outlined, size: 15),
                label: const Text('Assign tailor'),
              ),
            if (!isTailor)
              TextButton(
                onPressed: () => receipt(job),
                child: const Text('Invoice / WhatsApp'),
              ),
          ],
        ),
      ],
    ),
  );
  Widget trackingScreen() => SingleChildScrollView(
    padding: const EdgeInsets.all(18),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 12,
          runSpacing: 12,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              isTailor ? 'My Tailor Tracking' : 'Tailor Tracking & Assignment',
              style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w600),
            ),
            if (isMultiBranch)
              SizedBox(
                width: 230,
                child: DropdownButtonFormField<String>(
                  isExpanded: true,
                  initialValue: trackingBranch,
                  decoration: const InputDecoration(labelText: 'Branch'),
                  items: [
                    DropdownMenuItem(
                      value: 'all',
                      child: Text(
                        isAdmin ? 'All branches' : 'Assigned branches',
                      ),
                    ),
                    ...[
                      ...branches,
                      ...AppState.maps(adminSummary['branches']).where(
                        (b) =>
                            !branches.any((active) => active['id'] == b['id']),
                      ),
                    ].map(
                      (b) => DropdownMenuItem<String>(
                        value: b['id'],
                        child: Text(b['name']),
                      ),
                    ),
                  ],
                  onChanged: (v) async {
                    update(() {
                      trackingBranch = v!;
                      jobOffset = 0;
                    });
                    await run(loadData);
                  },
                ),
              ),
            if (!isMultiBranch) Text(branchName),
            OutlinedButton.icon(
              onPressed: () => run(loadData),
              icon: const Icon(Icons.refresh, size: 16),
              label: const Text('Refresh'),
            ),
          ],
        ),
        const SizedBox(height: 18),
        jobMetrics(),
        const SizedBox(height: 16),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final filter in [
              'All',
              if (!isTailor) 'Unassigned',
              'Backjobs',
              ...jobStatuses,
            ])
              ChoiceChip(
                label: Text(filter),
                selected: jobFilter == filter,
                onSelected: (_) => selectJobFilter(filter),
              ),
          ],
        ),
        const SizedBox(height: 16),
        SearchInput(
          value: jobSearch,
          label: 'Find invoice or customer',
          onSubmitted: (_) => searchJobs(),
          onChanged: (v) => update(() => jobSearch = v),
        ),
        const SizedBox(height: 16),
        ...jobs
            .where(
              (j) =>
                  (jobFilter == 'All' ||
                      (jobFilter == 'Backjobs'
                          ? AppState.maps(j['tasks']).any(
                              (t) =>
                                  t['kind'] == 'backjob' &&
                                  t['status'] != 'Cancelled',
                            )
                          : jobFilter == 'Unassigned'
                          ? (j['unassigned_count'] ??
                                    (j['tailor_id'] == null ? 1 : 0)) >
                                0
                          : j['job_status'] == jobFilter)) &&
                  '${j['bill']} ${j['customer_name']} ${j['tailor_name']}'
                      .toLowerCase()
                      .contains(jobSearch.toLowerCase()),
            )
            .map(jobCard),
        if (jobs.isEmpty)
          empty(
            isTailor
                ? 'No invoices have been assigned to you.'
                : 'No jobs found.',
          ),
        Wrap(
          spacing: 12,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              'Showing ${jobs.isEmpty ? 0 : jobOffset + 1}-${jobOffset + jobs.length} of $jobMatched jobs',
              style: const TextStyle(color: muted, fontSize: 11),
            ),
            TextButton(
              onPressed: jobOffset > 0
                  ? () async {
                      update(() => jobOffset -= 500);
                      await run(loadData);
                    }
                  : null,
              child: const Text('Previous'),
            ),
            TextButton(
              onPressed: jobOffset + jobs.length < jobMatched
                  ? () async {
                      update(() => jobOffset += 500);
                      await run(loadData);
                    }
                  : null,
              child: const Text('Next'),
            ),
          ],
        ),
      ],
    ),
  );
  Future<String?> chooseTailor(String invoiceBranch, String current) async {
    final roster = Api.get(
      'tailors?branch=${Uri.encodeQueryComponent(invoiceBranch)}',
    ).then(AppState.maps);
    final chosen = await showDialog<String>(
      context: context,
      builder: (ctx) => Dialog(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 500, maxHeight: 600),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              modalHeader('Assign tailor - ${branchLabel(invoiceBranch)}', ctx),
              Flexible(
                child: FutureBuilder<List<Json>>(
                  future: roster,
                  builder: (context, snapshot) {
                    if (snapshot.hasError) {
                      return Padding(
                        padding: const EdgeInsets.all(16),
                        child: Text(snapshot.error.toString()),
                      );
                    }
                    if (!snapshot.hasData) {
                      return const LinearProgressIndicator();
                    }
                    final tailors = snapshot.data!;
                    return ListView(
                      shrinkWrap: true,
                      padding: const EdgeInsets.all(16),
                      children: [
                        ListTile(
                          title: const Text('Assign later / Unassigned'),
                          leading: const Icon(Icons.person_outline),
                          trailing: current.isEmpty
                              ? const Icon(Icons.check, color: green)
                              : null,
                          onTap: () => Navigator.pop(ctx, ''),
                        ),
                        if (tailors.isEmpty)
                          const Padding(
                            padding: EdgeInsets.all(16),
                            child: Text(
                              'No active tailors are configured for this branch. An Admin can add them under Administration.',
                            ),
                          ),
                        ...tailors.map(
                          (t) => ListTile(
                            title: Text(t['name']),
                            subtitle: Text(branchLabel(invoiceBranch)),
                            leading: const Icon(Icons.content_cut),
                            trailing: t['id'] == current
                                ? const Icon(Icons.check, color: green)
                                : null,
                            onTap: () => Navigator.pop(ctx, t['id']),
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (chosen == null || chosen.isEmpty || !mounted || boot == null) {
      return chosen;
    }
    final tailors = await roster;
    if (!mounted || boot == null) return null;
    final staff = {
      for (final person in AppState.maps(boot?['staff'])) person['id']: person,
      for (final tailor in tailors) tailor['id']: tailor,
    };
    update(() => boot!['staff'] = staff.values.toList());
    return chosen;
  }

  Future<Json?> assignInvoice(Json invoice) async {
    final detail = Json.from(await Api.get('orders/${invoice['id']}'));
    final current = Json.from(detail['order']);
    final tasks = AppState.maps(
      detail['tasks'],
    ).where((t) => !['Completed', 'Cancelled'].contains(t['status'])).toList();
    final taskIds = await chooseServiceTasks(
      tasks,
      title: 'Assign services / whole invoice',
    );
    if (taskIds == null) return null;
    final selectedTasks = tasks
        .where((t) => taskIds.contains(t['id']))
        .toList();
    final chosen = await chooseTailor(
      current['branch'],
      current['tailor_id'] ?? '',
    );
    if (chosen == null) return null;
    var reason = '';
    if (selectedTasks.any(
      (t) =>
          t['tailor_id'] != null &&
          t['tailor_id'] != chosen &&
          t['status'] != 'Pending',
    )) {
      final answer = await form('Reassign work', [
        const Field(
          'reason',
          'Reason for reassignment',
          required: true,
          multiline: true,
        ),
      ]);
      if (answer == null) return null;
      reason = answer['reason'];
    }
    final updated = Json.from(
      await Api.post('orders/${current['id']}', {
        'action': 'assign',
        'tailorId': chosen,
        'version': current['version'],
        'reason': reason,
        'taskIds': taskIds,
      }),
    );
    updated['tailor_name'] = chosen.isEmpty
        ? 'Unassigned'
        : tailorLabel(chosen);
    await loadData();
    notice(chosen.isEmpty ? 'Invoice left unassigned.' : 'Tailor assigned.');
    return updated;
  }

  String workStatusLabel(dynamic status) => status == 'Awaiting Review'
      ? 'Ready for review'
      : status as String? ?? 'Pending';

  List<Widget> tailorWorkButtons(
    Json job,
    List<Json> tasks, {
    Future<void> Function()? onSaved,
    bool nextOnly = false,
  }) {
    if (['Closed', 'Delivered'].contains(job['order_status'])) return [];
    final unfinished = tasks
        .where(
          (task) =>
              ['Pending', 'In Progress', 'On Hold'].contains(task['status']),
        )
        .toList();
    final startable = unfinished
        .where((task) => task['status'] != 'In Progress')
        .toList();
    final working = unfinished
        .where((task) => task['status'] == 'In Progress')
        .toList();
    final readyTasks = nextOnly ? working : unfinished;
    return [
      if (startable.isNotEmpty && (!nextOnly || working.isEmpty))
        FilledButton.tonalIcon(
          onPressed: busy
              ? null
              : () => setTailorWork(
                  job,
                  startable,
                  ready: false,
                  onSaved: onSaved,
                ),
          icon: const Icon(Icons.play_arrow_outlined, size: 18),
          label: Text(
            startable.every((task) => task['status'] == 'On Hold')
                ? 'Resume work'
                : 'Start work',
          ),
        ),
      if (readyTasks.isNotEmpty)
        FilledButton.icon(
          onPressed: busy
              ? null
              : () => setTailorWork(
                  job,
                  readyTasks,
                  ready: true,
                  onSaved: onSaved,
                ),
          icon: const Icon(Icons.check_circle_outline, size: 18),
          label: const Text('Mark ready'),
        ),
    ];
  }

  Future<void> setTailorWork(
    Json job,
    List<Json> tasks, {
    required bool ready,
    Future<void> Function()? onSaved,
  }) async {
    final ids = await chooseServiceTasks(
      tasks,
      title: ready ? 'Send finished services for review' : 'Start services',
    );
    if (ids == null || !mounted) return;
    final status = ready ? 'Awaiting Review' : 'In Progress';
    var saved = false;
    await run(() async {
      await Api.post('tracking/${job['id']}', {
        'action': 'progress',
        'status': status,
        'version': job['version'],
        'taskIds': ids,
      });
      saved = true;
      if (screen == 7 && jobStatuses.contains(jobFilter)) {
        update(() {
          jobFilter = 'All';
          jobOffset = 0;
        });
      }
      await loadData();
      notice(ready ? 'Ready for reception review.' : 'Work started.');
    });
    if (saved && mounted && onSaved != null) await onSaved();
  }

  Future<void> updateJob(Json job, {bool noteOnly = false, Json? task}) async {
    try {
      final current = Json.from(
        (await Api.get('tracking/${job['id']}'))['job'],
      );
      final transitions = {
        'Pending': ['In Progress', 'On Hold'],
        'In Progress': ['On Hold', 'Awaiting Review'],
        'On Hold': ['In Progress'],
        'Awaiting Review': <String>[],
        'Completed': <String>[],
      };
      final tasks = AppState.maps(current['tasks'])
          .where(
            (t) =>
                t['tailor_id'] != null &&
                t['status'] != 'Cancelled' &&
                (noteOnly ||
                    !['Completed', 'Awaiting Review'].contains(t['status'])),
          )
          .toList();
      final ids = task != null
          ? ['${task['id']}']
          : tasks.isEmpty
          ? null
          : await chooseServiceTasks(tasks, title: 'Update selected services');
      if (tasks.isNotEmpty && ids == null) return;
      final selectedTasks = tasks
          .where((t) => ids?.contains(t['id']) ?? false)
          .toList();
      final states = selectedTasks.isEmpty
          ? [current['job_status']]
          : selectedTasks.map((t) => t['status']).toList();
      final options = (transitions[states.first] ?? <String>[])
          .where(
            (option) => states.every(
              (status) => (transitions[status] ?? <String>[]).contains(option),
            ),
          )
          .toList();
      if (!noteOnly && options.isEmpty) {
        notice(
          'Select services with the same work status. Finished services require reception review.',
        );
        return;
      }
      final result =
          await form(noteOnly ? 'Progress note' : 'Update tailor progress', [
            if (!noteOnly)
              Field(
                'status',
                'Work status',
                options: options,
                initial: options.first,
              ),
            Field(
              'note',
              noteOnly ? 'Note' : 'Note / reason (required for corrections)',
              required: noteOnly,
              multiline: true,
            ),
          ]);
      if (result == null) return;
      await run(() async {
        await Api.post('tracking/${job['id']}', {
          ...result,
          'action': noteOnly ? 'note' : 'progress',
          'version': current['version'],
          'taskIds': ?ids,
        });
        await loadData();
        notice('Tracking updated.');
      });
    } catch (e) {
      notice(e, error: true);
    }
  }

  Future<void> jobDetail(Json job) async {
    try {
      final detail = Json.from(await Api.get('tracking/${job['id']}'));
      if (AppState.maps(detail['job']?['tasks']).isNotEmpty) {
        await serviceTrackingDetails(detail);
        return;
      }
      final row = Json.from(detail['job']);
      await modal(
        'Job ${row['bill']}',
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(row['customer_name'], style: const TextStyle(fontSize: 20)),
            Text('${branchLabel(row['branch'])} - ${row['job_status']}'),
            if ((row['due_date'] ?? '') != '')
              Text('Collection: ${row['due_date']}'),
            const Divider(height: 26),
            ...AppState.maps(row['lines']).map(
              (l) => ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text('${l['qty']} x ${l['name']}'),
                subtitle: (l['note'] ?? '') != '' ? Text(l['note']) : null,
              ),
            ),
            if ((row['notes'] ?? '') != '') Text(row['notes']),
            ...AppState.maps(detail['attachments']).map(
              (f) => TextButton.icon(
                onPressed: () => browser.openExternal(
                  Api.uri('documents/${f['id']}').toString(),
                ),
                icon: const Icon(Icons.attach_file, size: 16),
                label: Text(f['name']),
              ),
            ),
            const SizedBox(height: 14),
            if ((isTailor || isManager) && row['tailor_id'] != null)
              Wrap(
                spacing: 12,
                children: [
                  FilledButton(
                    onPressed: () async {
                      Navigator.pop(context);
                      await updateJob(row);
                    },
                    child: const Text('Update progress'),
                  ),
                  OutlinedButton(
                    onPressed: () async {
                      Navigator.pop(context);
                      await updateJob(row, noteOnly: true);
                    },
                    child: const Text('Add note'),
                  ),
                ],
              ),
            const SizedBox(height: 20),
            const Text(
              'Work history',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
            ),
            ...AppState.maps(detail['events']).map((e) {
              final entry = Json.from(jsonDecode(e['detail']));
              return ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text('${e['actor_name']} - ${e['action']}'),
                subtitle: Text(
                  '${displayDate(e['created_at'])}\n${entry['from'] ?? ''} → ${entry['to'] ?? ''}\n${entry['note'] ?? ''}',
                ),
              );
            }),
          ],
        ),
      );
    } catch (e) {
      notice(e, error: true);
    }
  }

  Future<void> shareInvoice(Json invoice) async {
    final phone = TextEditingController(
      text: (invoice['phone'] ?? '').toString(),
    );
    try {
      final detail = Json.from(await Api.get('orders/${invoice['id']}'));
      final order = Json.from(detail['order']);
      final payments = AppState.maps(detail['payments']);
      if (phone.text.isEmpty) phone.text = order['phone'] ?? '';
      final message = whatsappInvoice(order, branchLabel(order['branch']));
      await modal(
        'WhatsApp invoice',
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Customer invoice',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 10),
            const Text(
              'Save the compact PDF and attach it manually in WhatsApp. You review the message and press Send.',
            ),
            const SizedBox(height: 18),
            TextField(
              controller: phone,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(
                labelText: 'Customer WhatsApp number',
              ),
            ),
            const SizedBox(height: 18),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: const Color(0xffedf7ef),
                borderRadius: BorderRadius.circular(8),
              ),
              child: SelectableText(message),
            ),
            const SizedBox(height: 18),
            OutlinedButton.icon(
              onPressed: () => browser.printHtml(
                invoiceHtml(
                  {
                    ...order,
                    'lines': invoicePrintLines(AppState.maps(order['lines'])),
                  },
                  branchLabel(order['branch']),
                  payments: payments,
                  mobile: true,
                  customerSignature: detail['signature'] is Map
                      ? Json.from(detail['signature'])
                      : null,
                  fontBase: Api.uri(
                    'boot',
                  ).resolve('/pos/assets/assets/fonts').toString(),
                ),
              ),
              icon: const Icon(Icons.picture_as_pdf_outlined),
              label: const Text('Save WhatsApp PDF'),
            ),
            const SizedBox(height: 10),
            FilledButton.icon(
              onPressed: () {
                try {
                  browser.openExternal(
                    whatsappDraft(phone.text, message).toString(),
                  );
                  notice(
                    'WhatsApp draft opened. Attach the PDF if needed, then press Send yourself.',
                  );
                } catch (e) {
                  notice(e, error: true);
                }
              },
              icon: const Icon(Icons.chat_outlined),
              label: const Text('Open WhatsApp'),
            ),
          ],
        ),
        width: 540,
      );
    } catch (e) {
      notice(e, error: true);
    } finally {
      Future<void>.delayed(const Duration(seconds: 1), phone.dispose);
    }
  }
}
