import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/errors/app_exception.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/app_widgets.dart';
import '../../domain/services/auth_service.dart';
import '../../domain/services/inventory_service.dart';
import '../../domain/services/product_service.dart';
import '../../domain/services/settings_service.dart';

class InventoryScreen extends ConsumerStatefulWidget {
  const InventoryScreen({super.key});

  @override
  ConsumerState<InventoryScreen> createState() => _InventoryScreenState();
}

class _InventoryScreenState extends ConsumerState<InventoryScreen> {
  Future<void> _openAdjustmentDialog() async {
    final products = ref.read(productServiceProvider).searchProducts();
    if (products.isEmpty) {
      showAppSnack(context, 'Add products first before adjusting stock.', isError: true);
      return;
    }

    var selectedProdId = products.first.id;
    var adjType = 'increase';
    final qtyCtrl = TextEditingController(text: '1');
    final reasonCtrl = TextEditingController();
    String? error;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: const Text('Manual Stock Adjustment'),
          content: SizedBox(
            width: 440,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (error != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Text(error!, style: const TextStyle(color: AppTheme.danger)),
                  ),
                DropdownButtonFormField<int>(
                  initialValue: selectedProdId,
                  decoration: const InputDecoration(labelText: 'Product'),
                  items: products
                      .map((p) => DropdownMenuItem(
                            value: p.id,
                            child: Text('${p.name} (Stock: ${p.currentStock})'),
                          ))
                      .toList(),
                  onChanged: (v) => setDlg(() => selectedProdId = v ?? selectedProdId),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  initialValue: adjType,
                  decoration: const InputDecoration(labelText: 'Adjustment Type'),
                  items: const [
                    DropdownMenuItem(value: 'increase', child: Text('Stock Increase (+)')),
                    DropdownMenuItem(value: 'decrease', child: Text('Stock Decrease (-)')),
                    DropdownMenuItem(value: 'damaged', child: Text('Damaged Stock (-)')),
                    DropdownMenuItem(value: 'expired', child: Text('Expired Stock (-)')),
                    DropdownMenuItem(value: 'reconciliation', child: Text('Reconciliation (+)')),
                  ],
                  onChanged: (v) => setDlg(() => adjType = v ?? 'increase'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: qtyCtrl,
                  decoration: const InputDecoration(labelText: 'Quantity (positive integer)'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: reasonCtrl,
                  decoration: const InputDecoration(labelText: 'Reason (mandatory) *'),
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
                  final qty = int.tryParse(qtyCtrl.text.trim()) ?? 0;
                  if (qty <= 0) {
                    throw const ValidationException('Quantity must be a positive integer.');
                  }
                  final isNegative = adjType == 'decrease' ||
                      adjType == 'damaged' ||
                      adjType == 'expired';
                  ref.read(inventoryServiceProvider).adjustStock(
                        productId: selectedProdId,
                        adjustmentType: adjType,
                        quantityDelta: isNegative ? -qty : qty,
                        reason: reasonCtrl.text,
                        userId: ref.read(authControllerProvider)?.id,
                      );
                  Navigator.of(ctx).pop();
                  setState(() {});
                } on AppException catch (e) {
                  setDlg(() => error = e.message);
                }
              },
              child: const Text('Apply Adjustment'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final inv = ref.watch(inventoryServiceProvider);
    final sym = ref.watch(settingsServiceProvider).currencySymbol;
    final movements = inv.listMovements();
    final totalValuation = inv.totalStockValuation();
    final expiring = inv.listExpiringBatches(daysAhead: 60);

    return DefaultTabController(
      length: 2,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PageHeader(
            title: 'Inventory & Stock Control',
            subtitle: 'Total Stock Valuation: ${totalValuation.format(symbol: sym)}',
            actions: [
              ElevatedButton.icon(
                onPressed: _openAdjustmentDialog,
                icon: const Icon(Icons.tune_rounded, size: 17),
                label: const Text('Stock Adjustment'),
              ),
            ],
          ),
          const SizedBox(height: 12),
          const TabBar(
            isScrollable: true,
            tabs: [
              Tab(text: 'Stock Movement Ledger'),
              Tab(text: 'Batches & Expiry Alerts'),
            ],
          ),
          const SizedBox(height: 12),
          Expanded(
            child: TabBarView(
              children: [
                Card(
                  child: movements.isEmpty
                      ? const EmptyStateCard(
                          icon: Icons.swap_vert_rounded,
                          title: 'No Stock Movements',
                          message: 'Every sale, purchase, return, and adjustment is logged here.',
                        )
                      : SingleChildScrollView(
                          child: DataTable(
                            columns: const [
                              DataColumn(label: Text('Date')),
                              DataColumn(label: Text('Product')),
                              DataColumn(label: Text('Type')),
                              DataColumn(label: Text('Prev')),
                              DataColumn(label: Text('Delta')),
                              DataColumn(label: Text('New')),
                              DataColumn(label: Text('Reason')),
                            ],
                            rows: movements.map((m) {
                              final deltaStr = m.quantityDelta > 0
                                  ? '+${m.quantityDelta}'
                                  : '${m.quantityDelta}';
                              return DataRow(
                                cells: [
                                  DataCell(Text(m.createdAt.substring(0, 16))),
                                  DataCell(Text('${m.productName} (${m.sku})')),
                                  DataCell(StatusPill.fromStatus(m.movementType)),
                                  DataCell(Text('${m.previousQty}')),
                                  DataCell(
                                    Text(
                                      deltaStr,
                                      style: TextStyle(
                                        fontWeight: FontWeight.w700,
                                        color: m.quantityDelta > 0
                                            ? AppTheme.success
                                            : AppTheme.danger,
                                      ),
                                    ),
                                  ),
                                  DataCell(Text('${m.newQty}', style: const TextStyle(fontWeight: FontWeight.w700))),
                                  DataCell(Text(m.reason)),
                                ],
                              );
                            }).toList(),
                          ),
                        ),
                ),
                Card(
                  child: expiring.isEmpty
                      ? const EmptyStateCard(
                          icon: Icons.event_available_rounded,
                          title: 'No Expiring Batches',
                          message: 'Batches expiring within 60 days will appear here.',
                        )
                      : SingleChildScrollView(
                          child: DataTable(
                            columns: const [
                              DataColumn(label: Text('Product')),
                              DataColumn(label: Text('Batch #')),
                              DataColumn(label: Text('Expiry Date')),
                              DataColumn(label: Text('Qty Remaining')),
                              DataColumn(label: Text('Unit Cost')),
                            ],
                            rows: expiring
                                .map(
                                  (b) => DataRow(
                                    cells: [
                                      DataCell(Text(b.productName)),
                                      DataCell(Text(b.batchNumber)),
                                      DataCell(Text(b.expiryDate?.substring(0, 10) ?? '-')),
                                      DataCell(Text('${b.quantityRemaining}')),
                                      DataCell(Text(b.cost.format(symbol: sym))),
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
        ],
      ),
    );
  }
}
