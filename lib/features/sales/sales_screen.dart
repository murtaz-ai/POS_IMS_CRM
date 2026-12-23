import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/errors/app_exception.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/app_widgets.dart';
import '../../domain/services/auth_service.dart';
import '../../domain/services/pos_checkout_service.dart';
import '../../domain/services/print_service.dart';
import '../../domain/services/sales_query_service.dart';
import '../../domain/services/settings_service.dart';

class SalesScreen extends ConsumerStatefulWidget {
  const SalesScreen({super.key});

  @override
  ConsumerState<SalesScreen> createState() => _SalesScreenState();
}

class _SalesScreenState extends ConsumerState<SalesScreen> {
  final _searchCtrl = TextEditingController();

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _voidSale(SaleDetail sale) async {
    final reasonCtrl = TextEditingController();
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Void Invoice ${sale.invoiceNumber}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('Voiding will restore sold stock and reverse any unpaid balance.'),
            const SizedBox(height: 10),
            TextField(
              controller: reasonCtrl,
              decoration: const InputDecoration(labelText: 'Void Reason *'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: AppTheme.danger),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Void Invoice'),
          ),
        ],
      ),
    );
    if (confirm != true) return;
    try {
      ref.read(posCheckoutServiceProvider).voidSale(
            sale.id,
            reason: reasonCtrl.text,
            userId: ref.read(authControllerProvider)?.id,
          );
      setState(() {});
      if (mounted) showAppSnack(context, 'Invoice ${sale.invoiceNumber} voided.');
    } on AppException catch (e) {
      if (mounted) showAppSnack(context, e.message, isError: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final sales = ref
        .watch(salesQueryServiceProvider)
        .listSales(query: _searchCtrl.text);
    final sym = ref.watch(settingsServiceProvider).currencySymbol;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const PageHeader(
          title: 'Sales & Invoice Management',
          subtitle: 'View, reprint, export PDF, or void historical invoices',
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _searchCtrl,
          decoration: const InputDecoration(
            hintText: 'Search by invoice # or customer name...',
            prefixIcon: Icon(Icons.search_rounded, size: 18),
          ),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 14),
        Expanded(
          child: Card(
            child: sales.isEmpty
                ? const EmptyStateCard(
                    icon: Icons.receipt_long_outlined,
                    title: 'No Sales Yet',
                    message: 'Completed POS sales will appear here.',
                  )
                : SingleChildScrollView(
                    child: DataTable(
                      columns: const [
                        DataColumn(label: Text('Invoice #')),
                        DataColumn(label: Text('Customer')),
                        DataColumn(label: Text('Date')),
                        DataColumn(label: Text('Total')),
                        DataColumn(label: Text('Paid')),
                        DataColumn(label: Text('Due')),
                        DataColumn(label: Text('Payment')),
                        DataColumn(label: Text('Status')),
                        DataColumn(label: Text('Actions')),
                      ],
                      rows: sales.map((s) {
                        return DataRow(
                          cells: [
                            DataCell(Text(s.invoiceNumber, style: const TextStyle(fontWeight: FontWeight.w600))),
                            DataCell(Text(s.customerName)),
                            DataCell(Text(s.saleDate.substring(0, 10))),
                            DataCell(Text(s.grandTotal.format(symbol: sym))),
                            DataCell(Text(s.paid.format(symbol: sym))),
                            DataCell(Text(s.due.format(symbol: sym))),
                            DataCell(StatusPill.fromStatus(s.paymentStatus)),
                            DataCell(StatusPill.fromStatus(s.status)),
                            DataCell(
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  IconButton(
                                    tooltip: 'Thermal Receipt',
                                    icon: const Icon(Icons.receipt_outlined, size: 18),
                                    onPressed: () async {
                                      final detail = ref
                                          .read(salesQueryServiceProvider)
                                          .getSaleDetail(s.id);
                                      final bytes = await ref
                                          .read(printServiceProvider)
                                          .buildThermalReceiptPdf(detail);
                                      await ref
                                          .read(printServiceProvider)
                                          .printPdf(bytes, s.invoiceNumber);
                                    },
                                  ),
                                  IconButton(
                                    tooltip: 'Print / Save A4 PDF',
                                    icon: const Icon(Icons.picture_as_pdf_outlined, size: 18),
                                    onPressed: () async {
                                      final detail = ref
                                          .read(salesQueryServiceProvider)
                                          .getSaleDetail(s.id);
                                      final bytes = await ref
                                          .read(printServiceProvider)
                                          .buildA4InvoicePdf(detail);
                                      final saveUri = await FilePicker.saveFile(
                                        dialogTitle: 'Save Invoice PDF',
                                        fileName: '${s.invoiceNumber}.pdf',
                                        bytes: bytes,
                                      );
                                      if (saveUri != null && context.mounted) {
                                        showAppSnack(context, 'Saved PDF to ${saveUri.toFilePath()}');
                                      }
                                    },
                                  ),
                                  if (s.status == 'completed')
                                    IconButton(
                                      tooltip: 'Void Invoice',
                                      icon: const Icon(Icons.cancel_outlined, size: 18, color: AppTheme.danger),
                                      onPressed: () => _voidSale(s),
                                    ),
                                ],
                              ),
                            ),
                          ],
                        );
                      }).toList(),
                    ),
                  ),
          ),
        ),
      ],
    );
  }
}
