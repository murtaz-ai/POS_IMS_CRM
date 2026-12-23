import 'dart:convert';

import 'package:csv/csv.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/widgets/app_widgets.dart';
import '../../domain/services/customer_service.dart';
import '../../domain/services/product_service.dart';
import '../../domain/services/sales_query_service.dart';
import '../../domain/services/settings_service.dart';
import '../../domain/services/supplier_service.dart';

class ReportsScreen extends ConsumerStatefulWidget {
  const ReportsScreen({super.key});

  @override
  ConsumerState<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends ConsumerState<ReportsScreen> {
  String _reportType = 'sales';

  Future<void> _exportCurrentReportCsv() async {
    final sym = ref.read(settingsServiceProvider).currencySymbol;
    final rows = <List<dynamic>>[];

    switch (_reportType) {
      case 'sales':
        rows.add(['Invoice #', 'Customer', 'Date', 'Total ($sym)', 'Paid', 'Due', 'Status']);
        for (final s in ref.read(salesQueryServiceProvider).listSales(limit: 500)) {
          rows.add([
            s.invoiceNumber,
            s.customerName,
            s.saleDate.substring(0, 10),
            s.grandTotal.toDecimalString(),
            s.paid.toDecimalString(),
            s.due.toDecimalString(),
            s.paymentStatus,
          ]);
        }
      case 'stock':
        rows.add(['SKU', 'Product', 'Stock', 'Min Stock', 'Avg Cost', 'Stock Value']);
        for (final p in ref.read(productServiceProvider).searchProducts()) {
          rows.add([
            p.sku,
            p.name,
            p.currentStock,
            p.minStockLevel,
            p.avgCost.toDecimalString(),
            (p.avgCost * p.currentStock).toDecimalString(),
          ]);
        }
      case 'receivables':
        rows.add(['Code', 'Customer', 'Phone', 'Credit Limit', 'Outstanding Balance']);
        for (final c in ref.read(customerServiceProvider).searchCustomers(includeWalkIn: false)) {
          rows.add([
            c.customerCode,
            c.name,
            c.phone ?? '',
            c.creditLimit.toDecimalString(),
            c.currentBalance.toDecimalString(),
          ]);
        }
      case 'payables':
        rows.add(['Code', 'Supplier', 'Company', 'Phone', 'Payable Balance']);
        for (final s in ref.read(supplierServiceProvider).searchSuppliers()) {
          rows.add([
            s.supplierCode,
            s.name,
            s.companyName ?? '',
            s.phone ?? '',
            s.currentBalance.toDecimalString(),
          ]);
        }
    }

    final csv = const CsvEncoder().convert(rows);
    final uri = await FilePicker.saveFile(
      dialogTitle: 'Export Report CSV',
      fileName: '${_reportType}_report.csv',
      bytes: utf8.encode(csv),
    );
    if (uri != null && mounted) {
      showAppSnack(context, 'Exported report to ${uri.toFilePath()}');
    }
  }

  @override
  Widget build(BuildContext context) {
    final sym = ref.watch(settingsServiceProvider).currencySymbol;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PageHeader(
          title: 'Reports & Analytics',
          subtitle: 'Filterable business reports with CSV/Excel-compatible export',
          actions: [
            ElevatedButton.icon(
              onPressed: _exportCurrentReportCsv,
              icon: const Icon(Icons.download_rounded, size: 17),
              label: const Text('Export CSV'),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          children: [
            for (final entry in {
              'sales': 'Sales Report',
              'stock': 'Stock Valuation',
              'receivables': 'Customer Receivables',
              'payables': 'Supplier Payables',
            }.entries)
              ChoiceChip(
                label: Text(entry.value),
                selected: _reportType == entry.key,
                onSelected: (_) => setState(() => _reportType = entry.key),
              ),
          ],
        ),
        const SizedBox(height: 14),
        Expanded(
          child: Card(
            child: SingleChildScrollView(
              child: switch (_reportType) {
                'stock' => DataTable(
                    columns: const [
                      DataColumn(label: Text('SKU')),
                      DataColumn(label: Text('Product')),
                      DataColumn(label: Text('Stock')),
                      DataColumn(label: Text('Avg Cost')),
                      DataColumn(label: Text('Valuation')),
                    ],
                    rows: ref
                        .watch(productServiceProvider)
                        .searchProducts()
                        .map(
                          (p) => DataRow(
                            cells: [
                              DataCell(Text(p.sku)),
                              DataCell(Text(p.name)),
                              DataCell(Text('${p.currentStock} ${p.unitName}')),
                              DataCell(Text(p.avgCost.format(symbol: sym))),
                              DataCell(Text((p.avgCost * p.currentStock).format(symbol: sym))),
                            ],
                          ),
                        )
                        .toList(),
                  ),
                'receivables' => DataTable(
                    columns: const [
                      DataColumn(label: Text('Code')),
                      DataColumn(label: Text('Customer')),
                      DataColumn(label: Text('Phone')),
                      DataColumn(label: Text('Outstanding')),
                    ],
                    rows: ref
                        .watch(customerServiceProvider)
                        .searchCustomers(includeWalkIn: false)
                        .map(
                          (c) => DataRow(
                            cells: [
                              DataCell(Text(c.customerCode)),
                              DataCell(Text(c.name)),
                              DataCell(Text(c.phone ?? '-')),
                              DataCell(Text(c.currentBalance.format(symbol: sym))),
                            ],
                          ),
                        )
                        .toList(),
                  ),
                'payables' => DataTable(
                    columns: const [
                      DataColumn(label: Text('Code')),
                      DataColumn(label: Text('Supplier')),
                      DataColumn(label: Text('Company')),
                      DataColumn(label: Text('Payable')),
                    ],
                    rows: ref
                        .watch(supplierServiceProvider)
                        .searchSuppliers()
                        .map(
                          (s) => DataRow(
                            cells: [
                              DataCell(Text(s.supplierCode)),
                              DataCell(Text(s.name)),
                              DataCell(Text(s.companyName ?? '-')),
                              DataCell(Text(s.currentBalance.format(symbol: sym))),
                            ],
                          ),
                        )
                        .toList(),
                  ),
                _ => DataTable(
                    columns: const [
                      DataColumn(label: Text('Invoice #')),
                      DataColumn(label: Text('Customer')),
                      DataColumn(label: Text('Date')),
                      DataColumn(label: Text('Total')),
                      DataColumn(label: Text('Paid')),
                      DataColumn(label: Text('Due')),
                    ],
                    rows: ref
                        .watch(salesQueryServiceProvider)
                        .listSales(limit: 200)
                        .map(
                          (s) => DataRow(
                            cells: [
                              DataCell(Text(s.invoiceNumber)),
                              DataCell(Text(s.customerName)),
                              DataCell(Text(s.saleDate.substring(0, 10))),
                              DataCell(Text(s.grandTotal.format(symbol: sym))),
                              DataCell(Text(s.paid.format(symbol: sym))),
                              DataCell(Text(s.due.format(symbol: sym))),
                            ],
                          ),
                        )
                        .toList(),
                  ),
              },
            ),
          ),
        ),
      ],
    );
  }
}
