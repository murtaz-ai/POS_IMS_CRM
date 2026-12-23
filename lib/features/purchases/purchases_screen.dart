import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/errors/app_exception.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/money.dart';
import '../../core/widgets/app_widgets.dart';
import '../../domain/services/auth_service.dart';
import '../../domain/services/product_service.dart';
import '../../domain/services/purchase_service.dart';
import '../../domain/services/settings_service.dart';
import '../../domain/services/supplier_service.dart';

class PurchasesScreen extends ConsumerStatefulWidget {
  const PurchasesScreen({super.key});

  @override
  ConsumerState<PurchasesScreen> createState() => _PurchasesScreenState();
}

class _PurchasesScreenState extends ConsumerState<PurchasesScreen> {
  Future<void> _openReceiveOrPoDialog({required bool isDirectReceive}) async {
    final suppliers = ref.read(supplierServiceProvider).searchSuppliers();
    final products = ref.read(productServiceProvider).searchProducts();
    if (suppliers.isEmpty || products.isEmpty) {
      showAppSnack(
        context,
        'Ensure at least one supplier and one product exist first.',
        isError: true,
      );
      return;
    }

    var supplierId = suppliers.first.id;
    var productId = products.first.id;
    final qtyCtrl = TextEditingController(text: '10');
    final costCtrl = TextEditingController(
      text: products.first.purchasePrice.toDecimalString(),
    );
    final paidCtrl = TextEditingController(text: '0.00');
    final batchCtrl = TextEditingController();
    final invNoCtrl = TextEditingController();
    String? error;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: Text(isDirectReceive ? 'Receive Purchase Stock' : 'Create Purchase Order'),
          content: SizedBox(
            width: 480,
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
                      .map((s) => DropdownMenuItem(value: s.id, child: Text(s.name)))
                      .toList(),
                  onChanged: (v) => setDlg(() => supplierId = v ?? supplierId),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<int>(
                  initialValue: productId,
                  decoration: const InputDecoration(labelText: 'Product'),
                  items: products
                      .map((p) => DropdownMenuItem(value: p.id, child: Text('${p.name} (${p.sku})')))
                      .toList(),
                  onChanged: (v) {
                    if (v == null) return;
                    final prod = products.firstWhere((p) => p.id == v);
                    setDlg(() {
                      productId = v;
                      costCtrl.text = prod.purchasePrice.toDecimalString();
                    });
                  },
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: qtyCtrl,
                        decoration: const InputDecoration(labelText: 'Quantity'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: costCtrl,
                        decoration: const InputDecoration(labelText: 'Unit Cost'),
                      ),
                    ),
                  ],
                ),
                if (isDirectReceive) ...[
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: paidCtrl,
                          decoration: const InputDecoration(labelText: 'Paid Now'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: invNoCtrl,
                          decoration: const InputDecoration(labelText: 'Supplier Invoice #'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: batchCtrl,
                    decoration: const InputDecoration(labelText: 'Batch # (optional)'),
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
                  final qty = int.tryParse(qtyCtrl.text.trim()) ?? 0;
                  final cost = Money.parse(costCtrl.text);
                  final user = ref.read(authControllerProvider);
                  final line = PurchaseOrderLineInput(
                    productId: productId,
                    quantity: qty,
                    unitCost: cost,
                    batchNumber: batchCtrl.text.trim().isEmpty ? null : batchCtrl.text.trim(),
                  );
                  final svc = ref.read(purchaseServiceProvider);
                  if (isDirectReceive) {
                    svc.receivePurchase(
                      supplierId: supplierId,
                      supplierInvoiceNo: invNoCtrl.text,
                      lines: [line],
                      paidNow: Money.parse(paidCtrl.text),
                      userId: user?.id,
                    );
                  } else {
                    svc.createPurchaseOrder(
                      supplierId: supplierId,
                      lines: [line],
                      userId: user?.id,
                    );
                  }
                  Navigator.of(ctx).pop();
                  setState(() {});
                } on AppException catch (e) {
                  setDlg(() => error = e.message);
                } on FormatException catch (e) {
                  setDlg(() => error = e.message);
                }
              },
              child: Text(isDirectReceive ? 'Receive Goods' : 'Create PO'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final svc = ref.watch(purchaseServiceProvider);
    final sym = ref.watch(settingsServiceProvider).currencySymbol;
    final pos = svc.listPurchaseOrders();
    final purchases = svc.listPurchases();

    return DefaultTabController(
      length: 2,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PageHeader(
            title: 'Purchases & Supplier Orders',
            subtitle: 'Track Purchase Orders and Receive Inventory with WAC Costing',
            actions: [
              OutlinedButton.icon(
                onPressed: () => _openReceiveOrPoDialog(isDirectReceive: false),
                icon: const Icon(Icons.assignment_outlined, size: 17),
                label: const Text('New Purchase Order'),
              ),
              ElevatedButton.icon(
                onPressed: () => _openReceiveOrPoDialog(isDirectReceive: true),
                icon: const Icon(Icons.inventory_rounded, size: 17),
                label: const Text('Receive Purchase'),
              ),
            ],
          ),
          const SizedBox(height: 12),
          const TabBar(
            isScrollable: true,
            tabs: [
              Tab(text: 'Received Purchases'),
              Tab(text: 'Purchase Orders'),
            ],
          ),
          const SizedBox(height: 12),
          Expanded(
            child: TabBarView(
              children: [
                Card(
                  child: purchases.isEmpty
                      ? const EmptyStateCard(
                          icon: Icons.shopping_bag_outlined,
                          title: 'No Received Purchases',
                          message: 'Receive goods to update stock, product costs, and supplier payables.',
                        )
                      : SingleChildScrollView(
                          child: DataTable(
                            columns: const [
                              DataColumn(label: Text('Purchase #')),
                              DataColumn(label: Text('Supplier')),
                              DataColumn(label: Text('Date')),
                              DataColumn(label: Text('Total')),
                              DataColumn(label: Text('Paid')),
                              DataColumn(label: Text('Due')),
                              DataColumn(label: Text('Status')),
                            ],
                            rows: purchases
                                .map(
                                  (p) => DataRow(
                                    cells: [
                                      DataCell(Text(p.purchaseNumber)),
                                      DataCell(Text(p.supplierName)),
                                      DataCell(Text(p.purchaseDate.substring(0, 10))),
                                      DataCell(Text(p.grandTotal.format(symbol: sym))),
                                      DataCell(Text(p.paid.format(symbol: sym))),
                                      DataCell(Text(p.due.format(symbol: sym))),
                                      DataCell(StatusPill.fromStatus(p.paymentStatus)),
                                    ],
                                  ),
                                )
                                .toList(),
                          ),
                        ),
                ),
                Card(
                  child: pos.isEmpty
                      ? const EmptyStateCard(
                          icon: Icons.assignment_outlined,
                          title: 'No Purchase Orders',
                          message: 'Create a Purchase Order to track pending supplier deliveries.',
                        )
                      : SingleChildScrollView(
                          child: DataTable(
                            columns: const [
                              DataColumn(label: Text('PO #')),
                              DataColumn(label: Text('Supplier')),
                              DataColumn(label: Text('Order Date')),
                              DataColumn(label: Text('Total')),
                              DataColumn(label: Text('Status')),
                            ],
                            rows: pos
                                .map(
                                  (po) => DataRow(
                                    cells: [
                                      DataCell(Text(po.poNumber)),
                                      DataCell(Text(po.supplierName)),
                                      DataCell(Text(po.orderDate.substring(0, 10))),
                                      DataCell(Text(po.grandTotal.format(symbol: sym))),
                                      DataCell(StatusPill.fromStatus(po.status)),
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
