import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/errors/app_exception.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/app_widgets.dart';
import '../../domain/services/auth_service.dart';
import '../../domain/services/return_service.dart';
import '../../domain/services/sales_query_service.dart';
import '../../domain/services/settings_service.dart';

class ReturnsScreen extends ConsumerStatefulWidget {
  const ReturnsScreen({super.key});

  @override
  ConsumerState<ReturnsScreen> createState() => _ReturnsScreenState();
}

class _ReturnsScreenState extends ConsumerState<ReturnsScreen> {
  Future<void> _openSalesReturnDialog() async {
    final sales = ref
        .read(salesQueryServiceProvider)
        .listSales(limit: 50)
        .where((s) => s.status == 'completed')
        .toList();
    if (sales.isEmpty) {
      showAppSnack(context, 'No completed sales available to return.', isError: true);
      return;
    }

    var selectedSaleId = sales.first.id;
    var detail = ref.read(salesQueryServiceProvider).getSaleDetail(selectedSaleId);
    final qtyCtrls = <int, TextEditingController>{
      for (final i in detail.items) i.productId: TextEditingController(text: '0'),
    };
    var disposition = 'restock';
    var refundMethod = 'cash';
    final reasonCtrl = TextEditingController();
    String? error;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: const Text('Process Sales Return'),
          content: SizedBox(
            width: 520,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (error != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(error!, style: const TextStyle(color: AppTheme.danger)),
                    ),
                  DropdownButtonFormField<int>(
                    initialValue: selectedSaleId,
                    decoration: const InputDecoration(labelText: 'Original Invoice'),
                    items: sales
                        .map((s) => DropdownMenuItem(
                              value: s.id,
                              child: Text('${s.invoiceNumber} • ${s.customerName}'),
                            ))
                        .toList(),
                    onChanged: (v) {
                      if (v == null) return;
                      detail = ref.read(salesQueryServiceProvider).getSaleDetail(v);
                      qtyCtrls.clear();
                      for (final i in detail.items) {
                        qtyCtrls[i.productId] = TextEditingController(text: '0');
                      }
                      setDlg(() => selectedSaleId = v);
                    },
                  ),
                  const SizedBox(height: 12),
                  ...detail.items.map(
                    (i) => Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Row(
                        children: [
                          Expanded(child: Text('${i.productName} (Sold: ${i.quantity})')),
                          SizedBox(
                            width: 90,
                            child: TextField(
                              controller: qtyCtrls[i.productId],
                              decoration: const InputDecoration(labelText: 'Return Qty'),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          initialValue: disposition,
                          decoration: const InputDecoration(labelText: 'Item Condition'),
                          items: const [
                            DropdownMenuItem(value: 'restock', child: Text('Restockable')),
                            DropdownMenuItem(value: 'damaged', child: Text('Damaged (Quarantine)')),
                            DropdownMenuItem(value: 'expired', child: Text('Expired (Quarantine)')),
                          ],
                          onChanged: (v) => setDlg(() => disposition = v ?? 'restock'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          initialValue: refundMethod,
                          decoration: const InputDecoration(labelText: 'Refund Method'),
                          items: const [
                            DropdownMenuItem(value: 'cash', child: Text('Cash Refund')),
                            DropdownMenuItem(value: 'bank', child: Text('Bank Refund')),
                            DropdownMenuItem(value: 'store_credit', child: Text('Store Credit')),
                            DropdownMenuItem(value: 'balance_adjustment', child: Text('Reduce Due Balance')),
                          ],
                          onChanged: (v) => setDlg(() => refundMethod = v ?? 'cash'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: reasonCtrl,
                    decoration: const InputDecoration(labelText: 'Return Reason *'),
                  ),
                ],
              ),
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
                  final items = <ReturnLineInput>[];
                  for (final i in detail.items) {
                    final q = int.tryParse(qtyCtrls[i.productId]?.text ?? '0') ?? 0;
                    if (q > 0) {
                      items.add(
                        ReturnLineInput(
                          productId: i.productId,
                          quantity: q,
                          unitPrice: i.unitPrice,
                          unitCost: i.unitCost,
                          disposition: disposition,
                        ),
                      );
                    }
                  }
                  ref.read(returnServiceProvider).processSalesReturn(
                        saleId: selectedSaleId,
                        items: items,
                        refundMethod: refundMethod,
                        reason: reasonCtrl.text,
                        userId: ref.read(authControllerProvider)?.id,
                      );
                  Navigator.of(ctx).pop();
                  setState(() {});
                } on AppException catch (e) {
                  setDlg(() => error = e.message);
                }
              },
              child: const Text('Complete Return'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final returns = ref.watch(returnServiceProvider).listReturns();
    final sym = ref.watch(settingsServiceProvider).currencySymbol;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PageHeader(
          title: 'Returns & Refunds',
          subtitle: 'Process full/partial returns, restock or quarantine items',
          actions: [
            ElevatedButton.icon(
              onPressed: _openSalesReturnDialog,
              icon: const Icon(Icons.assignment_return_rounded, size: 17),
              label: const Text('New Sales Return'),
            ),
          ],
        ),
        const SizedBox(height: 14),
        Expanded(
          child: Card(
            child: returns.isEmpty
                ? const EmptyStateCard(
                    icon: Icons.assignment_return_outlined,
                    title: 'No Returns Recorded',
                    message: 'Processed sales and purchase returns will appear here.',
                  )
                : SingleChildScrollView(
                    child: DataTable(
                      columns: const [
                        DataColumn(label: Text('Return #')),
                        DataColumn(label: Text('Type')),
                        DataColumn(label: Text('Document #')),
                        DataColumn(label: Text('Party')),
                        DataColumn(label: Text('Date')),
                        DataColumn(label: Text('Amount')),
                        DataColumn(label: Text('Method')),
                        DataColumn(label: Text('Reason')),
                      ],
                      rows: returns
                          .map(
                            (r) => DataRow(
                              cells: [
                                DataCell(Text(r.returnNumber)),
                                DataCell(Text(r.returnType.replaceAll('_', ' ').toUpperCase())),
                                DataCell(Text(r.documentNumber ?? '-')),
                                DataCell(Text(r.partyName ?? '-')),
                                DataCell(Text(r.returnDate.substring(0, 10))),
                                DataCell(Text(r.totalAmount.format(symbol: sym))),
                                DataCell(Text(r.refundMethod.toUpperCase())),
                                DataCell(Text(r.reason)),
                              ],
                            ),
                          )
                          .toList(),
                    ),
                  ),
          ),
        ),
      ],
    );
  }
}
