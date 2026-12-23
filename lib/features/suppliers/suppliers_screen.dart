import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/errors/app_exception.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/money.dart';
import '../../core/widgets/app_widgets.dart';
import '../../domain/services/auth_service.dart';
import '../../domain/services/settings_service.dart';
import '../../domain/services/supplier_service.dart';

class SuppliersScreen extends ConsumerStatefulWidget {
  const SuppliersScreen({super.key});

  @override
  ConsumerState<SuppliersScreen> createState() => _SuppliersScreenState();
}

class _SuppliersScreenState extends ConsumerState<SuppliersScreen> {
  final _searchCtrl = TextEditingController();
  SupplierRecord? _selected;

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _openSupplierDialog([SupplierRecord? existing]) async {
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final companyCtrl = TextEditingController(text: existing?.companyName ?? '');
    final phoneCtrl = TextEditingController(text: existing?.phone ?? '');
    final emailCtrl = TextEditingController(text: existing?.email ?? '');
    final addressCtrl = TextEditingController(text: existing?.address ?? '');
    final openBalCtrl = TextEditingController(text: '0.00');
    String? error;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: Text(existing == null ? 'Add Supplier' : 'Edit Supplier'),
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
                  decoration: const InputDecoration(labelText: 'Supplier Name *'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: companyCtrl,
                  decoration: const InputDecoration(labelText: 'Company Name'),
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
                if (existing == null) ...[
                  const SizedBox(height: 10),
                  TextField(
                    controller: openBalCtrl,
                    decoration: const InputDecoration(labelText: 'Opening Payable Balance'),
                  ),
                ],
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
                  final svc = ref.read(supplierServiceProvider);
                  final user = ref.read(authControllerProvider);
                  if (existing == null) {
                    final id = svc.createSupplier(
                      name: nameCtrl.text,
                      companyName: companyCtrl.text,
                      phone: phoneCtrl.text,
                      email: emailCtrl.text,
                      address: addressCtrl.text,
                      openingBalance: Money.parse(openBalCtrl.text),
                      userId: user?.id,
                    );
                    _selected = svc.getById(id);
                  } else {
                    svc.updateSupplier(
                      id: existing.id,
                      name: nameCtrl.text,
                      companyName: companyCtrl.text,
                      phone: phoneCtrl.text,
                      email: emailCtrl.text,
                      address: addressCtrl.text,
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
    final supSvc = ref.watch(supplierServiceProvider);
    final sym = ref.watch(settingsServiceProvider).currencySymbol;
    final suppliers = supSvc.searchSuppliers(query: _searchCtrl.text);
    if (_selected != null) {
      _selected = supSvc.getById(_selected!.id);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PageHeader(
          title: 'Supplier Management',
          subtitle: 'Suppliers, Payable Balances & Ledgers',
          actions: [
            ElevatedButton.icon(
              onPressed: () => _openSupplierDialog(),
              icon: const Icon(Icons.add_rounded, size: 18),
              label: const Text('Add Supplier'),
            ),
          ],
        ),
        const SizedBox(height: 14),
        Expanded(
          child: Row(
            children: [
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
                            hintText: 'Search suppliers...',
                            prefixIcon: Icon(Icons.search_rounded, size: 18),
                          ),
                          onChanged: (_) => setState(() {}),
                        ),
                        const SizedBox(height: 10),
                        Expanded(
                          child: suppliers.isEmpty
                              ? const Center(child: Text('No suppliers yet.'))
                              : ListView.separated(
                                  itemCount: suppliers.length,
                                  separatorBuilder: (_, __) => const Divider(height: 1),
                                  itemBuilder: (_, i) {
                                    final s = suppliers[i];
                                    return ListTile(
                                      selected: _selected?.id == s.id,
                                      selectedTileColor:
                                          AppTheme.primaryLight.withValues(alpha: 0.4),
                                      title: Text(s.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                                      subtitle: Text('${s.supplierCode} • ${s.companyName ?? ''}'),
                                      trailing: Text(
                                        s.currentBalance.format(symbol: sym),
                                        style: const TextStyle(fontWeight: FontWeight.w700),
                                      ),
                                      onTap: () => setState(() => _selected = s),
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
              Expanded(
                child: _selected == null
                    ? const EmptyStateCard(
                        icon: Icons.local_shipping_outlined,
                        title: 'Select a Supplier',
                        message: 'Choose a supplier to view their ledger and payable balance.',
                      )
                    : Card(
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          '${_selected!.name} (${_selected!.supplierCode})',
                                          style: const TextStyle(
                                            fontSize: 18,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                        Text(
                                          'Payable Balance: ${_selected!.currentBalance.format(symbol: sym)}',
                                          style: const TextStyle(
                                            color: AppTheme.warning,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  OutlinedButton.icon(
                                    onPressed: () => _openSupplierDialog(_selected),
                                    icon: const Icon(Icons.edit_outlined, size: 16),
                                    label: const Text('Edit'),
                                  ),
                                ],
                              ),
                              const Divider(height: 24),
                              const Text('Supplier Ledger', style: TextStyle(fontWeight: FontWeight.w700)),
                              const SizedBox(height: 8),
                              Expanded(
                                child: SingleChildScrollView(
                                  child: DataTable(
                                    columns: const [
                                      DataColumn(label: Text('Date')),
                                      DataColumn(label: Text('Type')),
                                      DataColumn(label: Text('Debit')),
                                      DataColumn(label: Text('Credit')),
                                      DataColumn(label: Text('Balance')),
                                      DataColumn(label: Text('Notes')),
                                    ],
                                    rows: supSvc
                                        .getLedger(_selected!.id)
                                        .map(
                                          (e) => DataRow(
                                            cells: [
                                              DataCell(Text(e.entryDate.substring(0, 10))),
                                              DataCell(StatusPill.fromStatus(e.entryType)),
                                              DataCell(Text(e.debit.format(symbol: sym))),
                                              DataCell(Text(e.credit.format(symbol: sym))),
                                              DataCell(Text(e.runningBalance.format(symbol: sym))),
                                              DataCell(Text(e.notes ?? '')),
                                            ],
                                          ),
                                        )
                                        .toList(),
                                  ),
                                ),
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
    );
  }
}
