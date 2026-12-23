import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/errors/app_exception.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/money.dart';
import '../../core/widgets/app_widgets.dart';
import '../../domain/services/auth_service.dart';
import '../../domain/services/customer_service.dart';
import '../../domain/services/print_service.dart';
import '../../domain/services/sales_query_service.dart';
import '../../domain/services/settings_service.dart';

class CustomersScreen extends ConsumerStatefulWidget {
  const CustomersScreen({super.key});

  @override
  ConsumerState<CustomersScreen> createState() => _CustomersScreenState();
}

class _CustomersScreenState extends ConsumerState<CustomersScreen> {
  final _searchCtrl = TextEditingController();
  CustomerRecord? _selected;
  String _historyFilter = '5_years';
  DateTime? _customFrom;
  DateTime? _customTo;

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  (DateTime, DateTime) _resolveDateRange() {
    final now = DateTime.now().toUtc();
    final end = DateTime.utc(now.year, now.month, now.day, 23, 59, 59);
    return switch (_historyFilter) {
      'today' => (DateTime.utc(now.year, now.month, now.day), end),
      'week' => (now.subtract(const Duration(days: 7)), end),
      'month' => (DateTime.utc(now.year, now.month, 1), end),
      'year' => (DateTime.utc(now.year, 1, 1), end),
      'last_year' => (
          DateTime.utc(now.year - 1, 1, 1),
          DateTime.utc(now.year - 1, 12, 31, 23, 59, 59),
        ),
      'custom' => (
          _customFrom ?? now.subtract(const Duration(days: 365 * 5)),
          _customTo ?? end,
        ),
      _ => (now.subtract(const Duration(days: 365 * 5)), end),
    };
  }

  Future<void> _openCustomerDialog([CustomerRecord? existing]) async {
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final phoneCtrl = TextEditingController(text: existing?.phone ?? '');
    final emailCtrl = TextEditingController(text: existing?.email ?? '');
    final addressCtrl = TextEditingController(text: existing?.address ?? '');
    final creditCtrl = TextEditingController(
      text: existing?.creditLimit.toDecimalString() ?? '0.00',
    );
    final openBalCtrl = TextEditingController(text: '0.00');
    String? error;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: Text(existing == null ? 'Add Registered Customer' : 'Edit Customer'),
          content: SizedBox(
            width: 440,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (error != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(error!, style: const TextStyle(color: AppTheme.danger)),
                  ),
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(labelText: 'Customer Name *'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: phoneCtrl,
                  decoration: const InputDecoration(labelText: 'Phone Number'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: emailCtrl,
                  decoration: const InputDecoration(labelText: 'Email'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: addressCtrl,
                  decoration: const InputDecoration(labelText: 'Address'),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: creditCtrl,
                        decoration: const InputDecoration(labelText: 'Credit Limit'),
                      ),
                    ),
                    if (existing == null) ...[
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: openBalCtrl,
                          decoration: const InputDecoration(labelText: 'Opening Balance'),
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () {
                try {
                  final svc = ref.read(customerServiceProvider);
                  final user = ref.read(authControllerProvider);
                  if (existing == null) {
                    final id = svc.createCustomer(
                      name: nameCtrl.text,
                      phone: phoneCtrl.text,
                      email: emailCtrl.text,
                      address: addressCtrl.text,
                      creditLimit: Money.parse(creditCtrl.text),
                      openingBalance: Money.parse(openBalCtrl.text),
                      userId: user?.id,
                    );
                    _selected = svc.getById(id);
                  } else {
                    svc.updateCustomer(
                      id: existing.id,
                      name: nameCtrl.text,
                      phone: phoneCtrl.text,
                      email: emailCtrl.text,
                      address: addressCtrl.text,
                      creditLimit: Money.parse(creditCtrl.text),
                      userId: user?.id,
                    );
                    _selected = svc.getById(existing.id);
                  }
                  Navigator.of(ctx).pop();
                  setState(() {});
                } on AppException catch (e) {
                  setDlg(() => error = e.message);
                } on FormatException catch (e) {
                  setDlg(() => error = e.message);
                }
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final custSvc = ref.watch(customerServiceProvider);
    final sym = ref.watch(settingsServiceProvider).currencySymbol;
    final customers = custSvc.searchCustomers(query: _searchCtrl.text);

    if (_selected != null) {
      _selected = custSvc.getById(_selected!.id);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PageHeader(
          title: 'Customer Management (CRM)',
          subtitle: 'Walk-in & Registered Customers, Ledgers, and 5-Year Purchase History',
          actions: [
            ElevatedButton.icon(
              onPressed: () => _openCustomerDialog(),
              icon: const Icon(Icons.person_add_rounded, size: 17),
              label: const Text('Add Customer'),
            ),
          ],
        ),
        const SizedBox(height: 14),
        Expanded(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Left: Customer List
              SizedBox(
                width: 340,
                child: Card(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      children: [
                        TextField(
                          controller: _searchCtrl,
                          decoration: const InputDecoration(
                            hintText: 'Search name, code, or phone...',
                            prefixIcon: Icon(Icons.search_rounded, size: 18),
                          ),
                          onChanged: (_) => setState(() {}),
                        ),
                        const SizedBox(height: 10),
                        Expanded(
                          child: ListView.separated(
                            itemCount: customers.length,
                            separatorBuilder: (_, __) => const Divider(height: 1),
                            itemBuilder: (_, i) {
                              final c = customers[i];
                              final active = _selected?.id == c.id;
                              return ListTile(
                                selected: active,
                                selectedTileColor:
                                    AppTheme.primaryLight.withValues(alpha: 0.4),
                                title: Text(
                                  c.name,
                                  style: const TextStyle(fontWeight: FontWeight.w600),
                                ),
                                subtitle: Text(
                                  c.isWalkIn
                                      ? 'Default Walk-in'
                                      : '${c.customerCode} • ${c.phone ?? 'No phone'}',
                                ),
                                trailing: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  crossAxisAlignment: CrossAxisAlignment.end,
                                  children: [
                                    Text(
                                      c.currentBalance.isNegative
                                          ? 'Adv: ${(-c.currentBalance).format(symbol: sym)}'
                                          : c.currentBalance.format(symbol: sym),
                                      style: TextStyle(
                                        fontWeight: FontWeight.w700,
                                        color: c.currentBalance.isNegative
                                            ? AppTheme.success
                                            : (c.currentBalance.isPositive
                                                ? AppTheme.warning
                                                : AppTheme.textPrimary),
                                      ),
                                    ),
                                    if (!c.isWalkIn)
                                      Text(
                                        c.currentBalance.isNegative
                                            ? 'Advance'
                                            : (c.currentBalance.isPositive ? 'Due' : 'Settled'),
                                        style: const TextStyle(fontSize: 10, color: AppTheme.textMuted),
                                      ),
                                  ],
                                ),
                                onTap: () => setState(() => _selected = c),
                              );
                            },
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 14),

              // Right: Customer Account, Ledger & 5-Year Purchase History
              Expanded(
                child: _selected == null
                    ? const EmptyStateCard(
                        icon: Icons.people_outline_rounded,
                        title: 'Select a Customer',
                        message:
                            'Choose a customer from the list to inspect their ledger and 5-year purchase history.',
                      )
                    : _buildCustomerDetail(_selected!, custSvc, sym),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildCustomerDetail(
    CustomerRecord c,
    CustomerService custSvc,
    String sym,
  ) {
    final (fromDate, toDate) = _resolveDateRange();
    final history = custSvc.getPurchaseHistory(
      c.id,
      fromDate: fromDate,
      toDate: toDate,
    );
    final ledger = custSvc.getLedger(c.id);

    return DefaultTabController(
      length: 2,
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${c.name} (${c.customerCode})',
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          '${c.phone ?? 'No phone'}'
                          '${c.address != null && c.address!.isNotEmpty ? ' • ${c.address}' : ''}'
                          '${c.email != null && c.email!.isNotEmpty ? ' • ${c.email}' : ''}',
                          style: const TextStyle(color: AppTheme.textSecondary),
                        ),
                      ],
                    ),
                  ),
                  if (!c.isWalkIn)
                    OutlinedButton.icon(
                      onPressed: () => _openCustomerDialog(c),
                      icon: const Icon(Icons.edit_outlined, size: 16),
                      label: const Text('Edit'),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              const TabBar(
                tabs: [
                  Tab(text: '5-Year Purchase History'),
                  Tab(text: 'Account Ledger'),
                ],
              ),
              const SizedBox(height: 12),
              Expanded(
                child: TabBarView(
                  children: [
                    // Tab 1: 5-Year Purchase History
                    SingleChildScrollView(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              for (final entry in {
                                'today': 'Today',
                                'week': 'This Week',
                                'month': 'This Month',
                                'year': 'This Year',
                                'last_year': 'Last Year',
                                '5_years': 'Last 5 Years',
                              }.entries)
                                ChoiceChip(
                                  label: Text(entry.value),
                                  selected: _historyFilter == entry.key,
                                  onSelected: (_) =>
                                      setState(() => _historyFilter = entry.key),
                                ),
                              OutlinedButton.icon(
                                onPressed: () async {
                                  final range = await showDateRangePicker(
                                    context: context,
                                    firstDate: DateTime(2015),
                                    lastDate: DateTime.now().add(const Duration(days: 1)),
                                  );
                                  if (range != null) {
                                    setState(() {
                                      _historyFilter = 'custom';
                                      _customFrom = range.start;
                                      _customTo = range.end;
                                    });
                                  }
                                },
                                icon: const Icon(Icons.date_range_rounded, size: 16),
                                label: const Text('Custom Range'),
                              ),
                            ],
                          ),
                          const SizedBox(height: 14),
                          Wrap(
                            spacing: 12,
                            runSpacing: 12,
                            children: [
                              _miniStat('Total Purchased', history.totalPurchased.format(symbol: sym)),
                              _miniStat('Total Paid', history.totalPaid.format(symbol: sym)),
                              _miniStat(
                                history.outstandingBalance.isNegative ? 'Advance Credit' : 'Outstanding Due',
                                (history.outstandingBalance.isNegative
                                        ? -history.outstandingBalance
                                        : history.outstandingBalance)
                                    .format(symbol: sym),
                              ),
                              _miniStat('Invoices', '${history.invoiceCount}'),
                              _miniStat('Avg Purchase', history.averagePurchaseValue.format(symbol: sym)),
                              _miniStat(
                                'Last Purchase',
                                history.lastPurchaseDate?.substring(0, 10) ?? 'Never',
                              ),
                            ],
                          ),
                          const SizedBox(height: 16),
                          if (history.topProducts.isNotEmpty) ...[
                            const Text(
                              'Most Frequently Purchased Products',
                              style: TextStyle(fontWeight: FontWeight.w700),
                            ),
                            const SizedBox(height: 6),
                            Wrap(
                              spacing: 8,
                              runSpacing: 6,
                              children: history.topProducts
                                  .map(
                                    (p) => Chip(
                                      label: Text(
                                        '${p.productName} (${p.totalQty} qty • ${p.totalSpent.format(symbol: sym)})',
                                      ),
                                    ),
                                  )
                                  .toList(),
                            ),
                            const SizedBox(height: 16),
                          ],
                          const Text(
                            'Invoice History',
                            style: TextStyle(fontWeight: FontWeight.w700),
                          ),
                          const SizedBox(height: 6),
                          if (history.invoices.isEmpty)
                            const Text(
                              'No invoices found in this period.',
                              style: TextStyle(color: AppTheme.textMuted),
                            )
                          else
                            DataTable(
                              columns: const [
                                DataColumn(label: Text('Invoice #')),
                                DataColumn(label: Text('Date')),
                                DataColumn(label: Text('Total')),
                                DataColumn(label: Text('Paid')),
                                DataColumn(label: Text('Due')),
                                DataColumn(label: Text('Status')),
                                DataColumn(label: Text('Print')),
                              ],
                              rows: history.invoices.map((inv) {
                                return DataRow(
                                  cells: [
                                    DataCell(Text(inv.invoiceNumber)),
                                    DataCell(Text(inv.saleDate.substring(0, 10))),
                                    DataCell(Text(inv.grandTotal.format(symbol: sym))),
                                    DataCell(Text(inv.paid.format(symbol: sym))),
                                    DataCell(Text(inv.due.format(symbol: sym))),
                                    DataCell(StatusPill.fromStatus(inv.paymentStatus)),
                                    DataCell(
                                      IconButton(
                                        icon: const Icon(Icons.print_outlined, size: 18),
                                        onPressed: () async {
                                          final detail = ref
                                              .read(salesQueryServiceProvider)
                                              .getSaleDetail(inv.saleId);
                                          final bytes = await ref
                                              .read(printServiceProvider)
                                              .buildA4InvoicePdf(detail);
                                          await ref
                                              .read(printServiceProvider)
                                              .printPdf(bytes, inv.invoiceNumber);
                                        },
                                      ),
                                    ),
                                  ],
                                );
                              }).toList(),
                            ),
                        ],
                      ),
                    ),

                    // Tab 2: Account Ledger
                    ledger.isEmpty
                        ? const Center(
                            child: Text(
                              'No ledger entries yet.',
                              style: TextStyle(color: AppTheme.textMuted),
                            ),
                          )
                        : SingleChildScrollView(
                            child: DataTable(
                              columns: const [
                                DataColumn(label: Text('Date')),
                                DataColumn(label: Text('Type')),
                                DataColumn(label: Text('Debit')),
                                DataColumn(label: Text('Credit')),
                                DataColumn(label: Text('Balance')),
                                DataColumn(label: Text('Notes')),
                              ],
                              rows: ledger
                                  .map(
                                    (e) => DataRow(
                                      cells: [
                                        DataCell(Text(e.entryDate.substring(0, 10))),
                                        DataCell(StatusPill.fromStatus(e.entryType)),
                                        DataCell(Text(e.debit.format(symbol: sym))),
                                        DataCell(Text(e.credit.format(symbol: sym))),
                                        DataCell(
                                          Text(
                                            e.runningBalance.format(symbol: sym),
                                            style: const TextStyle(fontWeight: FontWeight.w700),
                                          ),
                                        ),
                                        DataCell(Text(e.notes ?? '')),
                                      ],
                                    ),
                                  )
                                  .toList(),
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
  }

  Widget _miniStat(String label, String value) {
    return Container(
      width: 165,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppTheme.scaffoldBg,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppTheme.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(fontSize: 11, color: AppTheme.textSecondary)),
          const SizedBox(height: 4),
          Text(
            value,
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
          ),
        ],
      ),
    );
  }
}
