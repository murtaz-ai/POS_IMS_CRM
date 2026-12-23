import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/errors/app_exception.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/money.dart';
import '../../core/widgets/app_widgets.dart';
import '../../domain/services/auth_service.dart';
import '../../domain/services/customer_service.dart';
import '../../domain/services/payment_service.dart';
import '../../domain/services/settings_service.dart';
import '../../domain/services/supplier_service.dart';

class PaymentsScreen extends ConsumerStatefulWidget {
  const PaymentsScreen({super.key});

  @override
  ConsumerState<PaymentsScreen> createState() => _PaymentsScreenState();
}

class _PaymentsScreenState extends ConsumerState<PaymentsScreen> {
  Future<void> _openCustomerPaymentDialog() async {
    final customers = ref
        .read(customerServiceProvider)
        .searchCustomers(includeWalkIn: false);
    if (customers.isEmpty) {
      showAppSnack(context, 'Add a registered customer first.', isError: true);
      return;
    }

    var customerId = customers.first.id;
    var method = 'cash';
    final amountCtrl = TextEditingController();
    final refCtrl = TextEditingController();
    final notesCtrl = TextEditingController();
    String? error;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: const Text('Receive Customer Payment'),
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
                DropdownButtonFormField<int>(
                  initialValue: customerId,
                  decoration: const InputDecoration(labelText: 'Customer'),
                  items: customers
                      .map((c) => DropdownMenuItem(
                            value: c.id,
                            child: Text('${c.name} (Due: ${c.currentBalance.format()})'),
                          ))
                      .toList(),
                  onChanged: (v) => setDlg(() => customerId = v ?? customerId),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  initialValue: method,
                  decoration: const InputDecoration(labelText: 'Payment Method'),
                  items: const [
                    DropdownMenuItem(value: 'cash', child: Text('Cash')),
                    DropdownMenuItem(value: 'bank', child: Text('Bank Transfer')),
                    DropdownMenuItem(value: 'card', child: Text('Card')),
                    DropdownMenuItem(value: 'wallet', child: Text('Digital Wallet')),
                  ],
                  onChanged: (v) => setDlg(() => method = v ?? 'cash'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: amountCtrl,
                  decoration: const InputDecoration(labelText: 'Amount *'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: refCtrl,
                  decoration: const InputDecoration(labelText: 'Reference #'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: notesCtrl,
                  decoration: const InputDecoration(labelText: 'Notes'),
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
                  final amt = Money.parse(amountCtrl.text);
                  ref.read(paymentServiceProvider).receiveCustomerPayment(
                        customerId: customerId,
                        amount: amt,
                        paymentMethod: method,
                        referenceNo: refCtrl.text,
                        notes: notesCtrl.text,
                        userId: ref.read(authControllerProvider)?.id,
                      );
                  Navigator.of(ctx).pop();
                  setState(() {});
                } on AppException catch (e) {
                  setDlg(() => error = e.message);
                } on FormatException catch (e) {
                  setDlg(() => error = e.message);
                }
              },
              child: const Text('Record Payment'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _openSupplierPaymentDialog() async {
    final suppliers = ref.read(supplierServiceProvider).searchSuppliers();
    if (suppliers.isEmpty) {
      showAppSnack(context, 'Add a supplier first.', isError: true);
      return;
    }

    var supplierId = suppliers.first.id;
    var method = 'cash';
    final amountCtrl = TextEditingController();
    final refCtrl = TextEditingController();
    final notesCtrl = TextEditingController();
    String? error;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: const Text('Record Supplier Payment'),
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
                DropdownButtonFormField<int>(
                  initialValue: supplierId,
                  decoration: const InputDecoration(labelText: 'Supplier'),
                  items: suppliers
                      .map((s) => DropdownMenuItem(
                            value: s.id,
                            child: Text('${s.name} (Payable: ${s.currentBalance.format()})'),
                          ))
                      .toList(),
                  onChanged: (v) => setDlg(() => supplierId = v ?? supplierId),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  initialValue: method,
                  decoration: const InputDecoration(labelText: 'Payment Method'),
                  items: const [
                    DropdownMenuItem(value: 'cash', child: Text('Cash')),
                    DropdownMenuItem(value: 'bank', child: Text('Bank Transfer')),
                    DropdownMenuItem(value: 'card', child: Text('Card')),
                    DropdownMenuItem(value: 'cheque', child: Text('Cheque')),
                  ],
                  onChanged: (v) => setDlg(() => method = v ?? 'cash'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: amountCtrl,
                  decoration: const InputDecoration(labelText: 'Amount *'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: refCtrl,
                  decoration: const InputDecoration(labelText: 'Reference #'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: notesCtrl,
                  decoration: const InputDecoration(labelText: 'Notes'),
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
                  final amt = Money.parse(amountCtrl.text);
                  ref.read(paymentServiceProvider).recordSupplierPayment(
                        supplierId: supplierId,
                        amount: amt,
                        paymentMethod: method,
                        referenceNo: refCtrl.text,
                        notes: notesCtrl.text,
                        userId: ref.read(authControllerProvider)?.id,
                      );
                  Navigator.of(ctx).pop();
                  setState(() {});
                } on AppException catch (e) {
                  setDlg(() => error = e.message);
                } on FormatException catch (e) {
                  setDlg(() => error = e.message);
                }
              },
              child: const Text('Record Payment'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final paySvc = ref.watch(paymentServiceProvider);
    final sym = ref.watch(settingsServiceProvider).currencySymbol;
    final custPayments = paySvc.listCustomerPayments();
    final supPayments = paySvc.listSupplierPayments();

    return DefaultTabController(
      length: 2,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PageHeader(
            title: 'Payments & Collections',
            subtitle: 'Customer Collections and Supplier Payable Settlements',
            actions: [
              OutlinedButton.icon(
                onPressed: _openSupplierPaymentDialog,
                icon: const Icon(Icons.outbound_rounded, size: 17),
                label: const Text('Pay Supplier'),
              ),
              ElevatedButton.icon(
                onPressed: _openCustomerPaymentDialog,
                icon: const Icon(Icons.payments_rounded, size: 17),
                label: const Text('Receive Customer Payment'),
              ),
            ],
          ),
          const SizedBox(height: 12),
          const TabBar(
            isScrollable: true,
            tabs: [
              Tab(text: 'Customer Collections'),
              Tab(text: 'Supplier Payments'),
            ],
          ),
          const SizedBox(height: 12),
          Expanded(
            child: TabBarView(
              children: [
                _buildTable(custPayments, sym),
                _buildTable(supPayments, sym),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTable(List<PaymentHistoryItem> items, String sym) {
    if (items.isEmpty) {
      return const EmptyStateCard(
        icon: Icons.payments_outlined,
        title: 'No Payments Recorded',
        message: 'Payments and receipts will appear here.',
      );
    }
    return Card(
      child: SingleChildScrollView(
        child: DataTable(
          columns: const [
            DataColumn(label: Text('Receipt / Voucher #')),
            DataColumn(label: Text('Party')),
            DataColumn(label: Text('Document #')),
            DataColumn(label: Text('Method')),
            DataColumn(label: Text('Amount')),
            DataColumn(label: Text('Date')),
            DataColumn(label: Text('Notes')),
          ],
          rows: items
              .map(
                (p) => DataRow(
                  cells: [
                    DataCell(Text(p.number)),
                    DataCell(Text(p.partyName)),
                    DataCell(Text(p.documentNumber ?? '-')),
                    DataCell(Text(p.method.toUpperCase())),
                    DataCell(Text(p.amount.format(symbol: sym))),
                    DataCell(Text(p.paymentDate.substring(0, 10))),
                    DataCell(Text(p.notes ?? '')),
                  ],
                ),
              )
              .toList(),
        ),
      ),
    );
  }
}
