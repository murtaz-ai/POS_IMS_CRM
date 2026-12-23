import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/errors/app_exception.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/money.dart';
import '../../core/widgets/app_widgets.dart';
import '../../domain/services/auth_service.dart';
import '../../domain/services/product_service.dart';
import '../../domain/services/settings_service.dart';

class ProductsScreen extends ConsumerStatefulWidget {
  const ProductsScreen({super.key});

  @override
  ConsumerState<ProductsScreen> createState() => _ProductsScreenState();
}

class _ProductsScreenState extends ConsumerState<ProductsScreen> {
  final _searchCtrl = TextEditingController();
  bool _lowStockOnly = false;

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _openProductDialog([ProductRecord? existing]) async {
    final prodSvc = ref.read(productServiceProvider);
    final categories = prodSvc.listCategories();
    final units = prodSvc.listUnits();
    final user = ref.read(authControllerProvider);

    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final skuCtrl = TextEditingController(text: existing?.sku ?? '');
    final barcodeCtrl = TextEditingController(text: existing?.primaryBarcode ?? '');
    final purchaseCtrl = TextEditingController(
      text: existing?.purchasePrice.toDecimalString() ?? '0.00',
    );
    final sellingCtrl = TextEditingController(
      text: existing?.sellingPrice.toDecimalString() ?? '0.00',
    );
    final stockCtrl = TextEditingController(
      text: (existing?.openingStock ?? 0).toString(),
    );
    final minStockCtrl = TextEditingController(
      text: (existing?.minStockLevel ?? 5).toString(),
    );
    var catId = existing?.categoryId ?? (categories.isNotEmpty ? categories.first.id : null);
    var unitId = existing?.unitId ?? units.first.id;
    String? error;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          title: Text(existing == null ? 'Add Product' : 'Edit Product'),
          content: SizedBox(
            width: 500,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (error != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Text(error!, style: const TextStyle(color: AppTheme.danger)),
                    ),
                  TextField(
                    controller: nameCtrl,
                    decoration: const InputDecoration(labelText: 'Product Name *'),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: skuCtrl,
                          decoration: const InputDecoration(labelText: 'SKU / Code *'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: barcodeCtrl,
                          decoration: const InputDecoration(labelText: 'Barcode'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<int>(
                          initialValue: catId,
                          decoration: const InputDecoration(labelText: 'Category'),
                          items: categories
                              .map((c) => DropdownMenuItem(value: c.id, child: Text(c.name)))
                              .toList(),
                          onChanged: (v) => setDlgState(() => catId = v),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: DropdownButtonFormField<int>(
                          initialValue: unitId,
                          decoration: const InputDecoration(labelText: 'Unit'),
                          items: units
                              .map((u) => DropdownMenuItem(value: u.id, child: Text(u.name)))
                              .toList(),
                          onChanged: (v) => setDlgState(() => unitId = v ?? unitId),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: purchaseCtrl,
                          decoration: const InputDecoration(labelText: 'Purchase Price'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: sellingCtrl,
                          decoration: const InputDecoration(labelText: 'Selling Price'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      if (existing == null)
                        Expanded(
                          child: TextField(
                            controller: stockCtrl,
                            decoration: const InputDecoration(labelText: 'Opening Stock'),
                          ),
                        ),
                      if (existing == null) const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: minStockCtrl,
                          decoration: const InputDecoration(labelText: 'Min Stock Level'),
                        ),
                      ),
                    ],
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
                  final purchase = Money.parse(purchaseCtrl.text);
                  final selling = Money.parse(sellingCtrl.text);
                  final minStock = int.tryParse(minStockCtrl.text) ?? 5;
                  if (existing == null) {
                    final openStock = int.tryParse(stockCtrl.text) ?? 0;
                    prodSvc.createProduct(
                      name: nameCtrl.text,
                      sku: skuCtrl.text,
                      primaryBarcode: barcodeCtrl.text,
                      categoryId: catId,
                      unitId: unitId,
                      purchasePrice: purchase,
                      sellingPrice: selling,
                      openingStock: openStock,
                      minStockLevel: minStock,
                      userId: user?.id,
                    );
                  } else {
                    prodSvc.updateProduct(
                      id: existing.id,
                      name: nameCtrl.text,
                      sku: skuCtrl.text,
                      primaryBarcode: barcodeCtrl.text,
                      categoryId: catId,
                      unitId: unitId,
                      purchasePrice: purchase,
                      sellingPrice: selling,
                      minStockLevel: minStock,
                      userId: user?.id,
                    );
                  }
                  Navigator.of(ctx).pop();
                  setState(() {});
                } on AppException catch (e) {
                  setDlgState(() => error = e.message);
                } on FormatException catch (e) {
                  setDlgState(() => error = e.message);
                }
              },
              child: const Text('Save Product'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _exportCsv() async {
    final csv = ref.read(productServiceProvider).exportProductsCsv();
    final uri = await FilePicker.saveFile(
      dialogTitle: 'Export Products CSV',
      fileName: 'products_export.csv',
      bytes: utf8.encode(csv),
    );
    if (uri == null) return;
    if (mounted) showAppSnack(context, 'Exported products to ${uri.toFilePath()}');
  }

  Future<void> _importCsv() async {
    final files = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['csv'],
    );
    if (files.isEmpty || files.first.path == null) return;
    final content = await File(files.first.path!).readAsString();
    final user = ref.read(authControllerProvider);
    final count = ref
        .read(productServiceProvider)
        .importProductsCsv(content, userId: user?.id);
    if (mounted) {
      setState(() {});
      showAppSnack(context, 'Imported $count product(s) from CSV.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final products = ref.watch(productServiceProvider).searchProducts(
          query: _searchCtrl.text,
          lowStockOnly: _lowStockOnly,
        );
    final sym = ref.watch(settingsServiceProvider).currencySymbol;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PageHeader(
          title: 'Product Management',
          subtitle: '${products.length} product(s) listed',
          actions: [
            OutlinedButton.icon(
              onPressed: _importCsv,
              icon: const Icon(Icons.upload_file_rounded, size: 17),
              label: const Text('Import CSV'),
            ),
            OutlinedButton.icon(
              onPressed: _exportCsv,
              icon: const Icon(Icons.download_rounded, size: 17),
              label: const Text('Export CSV'),
            ),
            ElevatedButton.icon(
              onPressed: () => _openProductDialog(),
              icon: const Icon(Icons.add_rounded, size: 18),
              label: const Text('Add Product'),
            ),
          ],
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _searchCtrl,
                decoration: const InputDecoration(
                  hintText: 'Search by product name, SKU, or barcode...',
                  prefixIcon: Icon(Icons.search_rounded, size: 18),
                ),
                onChanged: (_) => setState(() {}),
              ),
            ),
            const SizedBox(width: 12),
            FilterChip(
              label: const Text('Low Stock Only'),
              selected: _lowStockOnly,
              onSelected: (v) => setState(() => _lowStockOnly = v),
            ),
          ],
        ),
        const SizedBox(height: 14),
        Expanded(
          child: Card(
            child: products.isEmpty
                ? const EmptyStateCard(
                    icon: Icons.inventory_2_outlined,
                    title: 'No Products',
                    message: 'Click "Add Product" or import a CSV to populate your catalog.',
                  )
                : SingleChildScrollView(
                    scrollDirection: Axis.vertical,
                    child: DataTable(
                      columns: const [
                        DataColumn(label: Text('SKU')),
                        DataColumn(label: Text('Name')),
                        DataColumn(label: Text('Category')),
                        DataColumn(label: Text('Cost')),
                        DataColumn(label: Text('Selling')),
                        DataColumn(label: Text('Stock')),
                        DataColumn(label: Text('Status')),
                        DataColumn(label: Text('Actions')),
                      ],
                      rows: products.map((p) {
                        return DataRow(
                          cells: [
                            DataCell(Text(p.sku)),
                            DataCell(Text(p.name, style: const TextStyle(fontWeight: FontWeight.w600))),
                            DataCell(Text(p.categoryName ?? '-')),
                            DataCell(Text(p.avgCost.format(symbol: sym))),
                            DataCell(Text(p.sellingPrice.format(symbol: sym))),
                            DataCell(Text('${p.currentStock} ${p.unitName}')),
                            DataCell(
                              StatusPill.fromStatus(
                                p.isOutOfStock
                                    ? 'out'
                                    : (p.isLowStock ? 'low' : 'active'),
                              ),
                            ),
                            DataCell(
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  IconButton(
                                    icon: const Icon(Icons.edit_outlined, size: 18),
                                    onPressed: () => _openProductDialog(p),
                                  ),
                                  IconButton(
                                    icon: const Icon(Icons.archive_outlined, size: 18, color: AppTheme.danger),
                                    onPressed: () async {
                                      final ok = await showConfirmDialog(
                                        context,
                                        title: 'Archive Product',
                                        message: 'Archive "${p.name}"? Historical invoices will be preserved.',
                                        confirmLabel: 'Archive',
                                        destructive: true,
                                      );
                                      if (ok) {
                                        ref.read(productServiceProvider).archiveProduct(
                                              p.id,
                                              userId: ref.read(authControllerProvider)?.id,
                                            );
                                        setState(() {});
                                      }
                                    },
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
