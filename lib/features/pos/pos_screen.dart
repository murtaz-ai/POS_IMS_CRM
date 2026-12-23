import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/errors/app_exception.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/money.dart';
import '../../core/widgets/app_widgets.dart';
import '../../domain/services/auth_service.dart';
import '../../domain/services/customer_service.dart';
import '../../domain/services/pos_checkout_service.dart';
import '../../domain/services/print_service.dart';
import '../../domain/services/product_service.dart';
import '../../domain/services/sales_query_service.dart';
import '../../domain/services/settings_service.dart';

class PosScreen extends ConsumerStatefulWidget {
  const PosScreen({super.key});

  @override
  ConsumerState<PosScreen> createState() => _PosScreenState();
}

class _PosScreenState extends ConsumerState<PosScreen> {
  final _searchCtrl = TextEditingController();
  final _invoiceDiscountCtrl = TextEditingController(text: '0');

  final List<PosCartLine> _cart = [];
  CustomerRecord? _selectedCustomer;
  Money _invoiceDiscount = Money.zero;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        setState(() {
          _selectedCustomer =
              ref.read(customerServiceProvider).getWalkInCustomer();
        });
      }
    });
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _invoiceDiscountCtrl.dispose();
    super.dispose();
  }

  Money get _subtotal =>
      _cart.fold(Money.zero, (sum, l) => sum + l.grossAmount);
  Money get _itemDiscounts =>
      _cart.fold(Money.zero, (sum, l) => sum + l.discount);
  Money get _taxTotal =>
      _cart.fold(Money.zero, (sum, l) => sum + l.taxAmount);
  Money get _grandTotal {
    final t = _subtotal - _itemDiscounts + _taxTotal - _invoiceDiscount;
    return t.isNegative ? Money.zero : t;
  }

  void _addProductToCart(ProductRecord product) {
    final allowNeg = ref.read(settingsServiceProvider).allowNegativeStock;
    final idx = _cart.indexWhere((l) => l.productId == product.id);
    final currentInCart = idx >= 0 ? _cart[idx].quantity : 0;

    if (!allowNeg && currentInCart + 1 > product.currentStock) {
      showAppSnack(
        context,
        'Insufficient stock for "${product.name}" (available: ${product.currentStock}).',
        isError: true,
      );
      return;
    }

    setState(() {
      if (idx >= 0) {
        final existing = _cart[idx];
        _cart[idx] = PosCartLine(
          productId: existing.productId,
          productName: existing.productName,
          sku: existing.sku,
          quantity: existing.quantity + 1,
          unitPrice: existing.unitPrice,
          unitCost: existing.unitCost,
          discount: existing.discount,
          taxRateBps: existing.taxRateBps,
        );
      } else {
        _cart.add(
          PosCartLine(
            productId: product.id,
            productName: product.name,
            sku: product.sku,
            quantity: 1,
            unitPrice: product.sellingPrice,
            unitCost: product.avgCost,
            taxRateBps: product.taxRateBps,
          ),
        );
      }
    });
  }

  void _onBarcodeSubmit(String code) {
    final prod = ref.read(productServiceProvider).findByBarcodeOrSku(code);
    if (prod != null) {
      _addProductToCart(prod);
      _searchCtrl.clear();
      setState(() {});
    } else {
      showAppSnack(context, 'No active product matches "$code".', isError: true);
    }
  }

  void _updateQty(int index, int delta) {
    final line = _cart[index];
    final nextQty = line.quantity + delta;
    if (nextQty <= 0) {
      setState(() => _cart.removeAt(index));
      return;
    }
    final prod = ref.read(productServiceProvider).getById(line.productId);
    final allowNeg = ref.read(settingsServiceProvider).allowNegativeStock;
    if (!allowNeg && prod != null && nextQty > prod.currentStock) {
      showAppSnack(
        context,
        'Only ${prod.currentStock} available for "${prod.name}".',
        isError: true,
      );
      return;
    }
    setState(() {
      _cart[index] = PosCartLine(
        productId: line.productId,
        productName: line.productName,
        sku: line.sku,
        quantity: nextQty,
        unitPrice: line.unitPrice,
        unitCost: line.unitCost,
        discount: line.discount,
        taxRateBps: line.taxRateBps,
      );
    });
  }

  Future<void> _holdCurrentSale() async {
    if (_cart.isEmpty) return;
    final user = ref.read(authControllerProvider);
    ref.read(posCheckoutServiceProvider).holdSale(
          customerId: _selectedCustomer?.id,
          lines: _cart,
          userId: user?.id,
        );
    setState(() {
      _cart.clear();
      _invoiceDiscount = Money.zero;
      _invoiceDiscountCtrl.text = '0';
    });
    showAppSnack(context, 'Sale parked to Held Sales.');
  }

  Future<void> _resumeHeldSale() async {
    final held = ref.read(posCheckoutServiceProvider).listHeldSales();
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Resume Held Sale'),
        content: SizedBox(
          width: 460,
          height: 320,
          child: held.isEmpty
              ? const Center(child: Text('No held sales.'))
              : ListView.builder(
                  itemCount: held.length,
                  itemBuilder: (_, i) {
                    final h = held[i];
                    return ListTile(
                      title: Text('${h.holdCode} (${h.lines.length} items)'),
                      subtitle: Text(h.createdAt.substring(0, 16)),
                      trailing: ElevatedButton(
                        onPressed: () {
                          ref
                              .read(posCheckoutServiceProvider)
                              .deleteHeldSale(h.id);
                          setState(() {
                            _cart
                              ..clear()
                              ..addAll(h.lines);
                            if (h.customerId != null) {
                              _selectedCustomer = ref
                                  .read(customerServiceProvider)
                                  .getById(h.customerId!);
                            }
                          });
                          Navigator.of(ctx).pop();
                        },
                        child: const Text('Resume'),
                      ),
                    );
                  },
                ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Future<void> _quickAddCustomer() async {
    final nameCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    final addressCtrl = TextEditingController();
    final creditCtrl = TextEditingController(text: '0');
    String? error;

    final createdId = await showDialog<int>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: const Text('Quick Add Regular / Credit Customer'),
          content: SizedBox(
            width: 400,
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
                  decoration: const InputDecoration(labelText: 'Mobile Number'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: addressCtrl,
                  decoration: const InputDecoration(labelText: 'Address'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: creditCtrl,
                  decoration: const InputDecoration(labelText: 'Credit Limit (0 = unlimited)'),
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
                  final id = ref.read(customerServiceProvider).createCustomer(
                        name: nameCtrl.text,
                        phone: phoneCtrl.text,
                        address: addressCtrl.text,
                        creditLimit: Money.tryParse(creditCtrl.text) ?? Money.zero,
                        userId: ref.read(authControllerProvider)?.id,
                      );
                  Navigator.of(ctx).pop(id);
                } on AppException catch (e) {
                  setDlg(() => error = e.message);
                }
              },
              child: const Text('Save & Select'),
            ),
          ],
        ),
      ),
    );

    if (createdId != null && mounted) {
      setState(() {
        _selectedCustomer =
            ref.read(customerServiceProvider).getById(createdId);
      });
    }
  }

  Future<void> _openCheckoutDialog() async {
    if (_cart.isEmpty) {
      showAppSnack(context, 'Add at least one product to checkout.', isError: true);
      return;
    }
    final customer = _selectedCustomer ??
        ref.read(customerServiceProvider).getWalkInCustomer();
    final sym = ref.read(settingsServiceProvider).currencySymbol;

    final result = await showDialog<CompletedSaleResult>(
      context: context,
      builder: (ctx) => _CheckoutDialog(
        customer: customer,
        grandTotal: _grandTotal,
        symbol: sym,
        onConfirm: (payments, allowCreditOverride) {
          final user = ref.read(authControllerProvider);
          return ref.read(posCheckoutServiceProvider).completeSale(
                customerId: customer.id,
                lines: List.of(_cart),
                invoiceDiscount: _invoiceDiscount,
                payments: payments,
                allowCreditOverride: allowCreditOverride,
                userId: user?.id,
              );
        },
      ),
    );

    if (result != null && mounted) {
      setState(() {
        _cart.clear();
        _invoiceDiscount = Money.zero;
        _invoiceDiscountCtrl.text = '0';
        _selectedCustomer =
            ref.read(customerServiceProvider).getWalkInCustomer();
      });
      await _showPostSaleDialog(result);
    }
  }

  Future<void> _showPostSaleDialog(CompletedSaleResult result) async {
    final sym = ref.read(settingsServiceProvider).currencySymbol;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Row(
          children: [
            const Icon(Icons.check_circle_rounded, color: AppTheme.success),
            const SizedBox(width: 8),
            Text('Sale Completed • ${result.invoiceNumber}'),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Grand Total: ${result.grandTotal.format(symbol: sym)}'),
            Text('Paid: ${result.paid.format(symbol: sym)}'),
            Text('Balance Due: ${result.due.format(symbol: sym)}'),
          ],
        ),
        actions: [
          OutlinedButton.icon(
            onPressed: () async {
              final detail = ref
                  .read(salesQueryServiceProvider)
                  .getSaleDetail(result.saleId);
              final bytes = await ref
                  .read(printServiceProvider)
                  .buildThermalReceiptPdf(detail);
              await ref
                  .read(printServiceProvider)
                  .printPdf(bytes, result.invoiceNumber);
            },
            icon: const Icon(Icons.receipt_rounded, size: 17),
            label: const Text('Thermal Receipt'),
          ),
          OutlinedButton.icon(
            onPressed: () async {
              final detail = ref
                  .read(salesQueryServiceProvider)
                  .getSaleDetail(result.saleId);
              final bytes =
                  await ref.read(printServiceProvider).buildA4InvoicePdf(detail);
              await ref
                  .read(printServiceProvider)
                  .printPdf(bytes, result.invoiceNumber);
            },
            icon: const Icon(Icons.picture_as_pdf_rounded, size: 17),
            label: const Text('A4 Invoice / PDF'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Done'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final products = ref
        .watch(productServiceProvider)
        .searchProducts(query: _searchCtrl.text);
    final customers = ref.watch(customerServiceProvider).searchCustomers();
    final sym = ref.watch(settingsServiceProvider).currencySymbol;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Left: Search + Product Catalog
        Expanded(
          flex: 3,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              PageHeader(
                title: 'Point of Sale',
                subtitle: 'Scan barcode or click products to add to cart',
                actions: [
                  OutlinedButton.icon(
                    onPressed: _resumeHeldSale,
                    icon: const Icon(Icons.pause_circle_outline_rounded, size: 17),
                    label: const Text('Held Sales'),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              TextField(
                controller: _searchCtrl,
                autofocus: true,
                decoration: const InputDecoration(
                  hintText: 'Scan barcode or search product by name / SKU...',
                  prefixIcon: Icon(Icons.qr_code_scanner_rounded, size: 19),
                ),
                onChanged: (_) => setState(() {}),
                onSubmitted: _onBarcodeSubmit,
              ),
              const SizedBox(height: 14),
              Expanded(
                child: products.isEmpty
                    ? const EmptyStateCard(
                        icon: Icons.inventory_2_outlined,
                        title: 'No Products Found',
                        message: 'Add products in Product Management or adjust your search.',
                      )
                    : GridView.builder(
                        gridDelegate:
                            const SliverGridDelegateWithMaxCrossAxisExtent(
                          maxCrossAxisExtent: 210,
                          childAspectRatio: 1.15,
                          crossAxisSpacing: 10,
                          mainAxisSpacing: 10,
                        ),
                        itemCount: products.length,
                        itemBuilder: (_, i) {
                          final p = products[i];
                          return Card(
                            child: InkWell(
                              borderRadius: BorderRadius.circular(AppTheme.radiusLg),
                              onTap: () => _addProductToCart(p),
                              child: Padding(
                                padding: const EdgeInsets.all(12),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.spaceBetween,
                                      children: [
                                        Text(
                                          p.sku,
                                          style: const TextStyle(
                                            fontSize: 11,
                                            color: AppTheme.textMuted,
                                          ),
                                        ),
                                        StatusPill.fromStatus(
                                          p.isOutOfStock
                                              ? 'out'
                                              : (p.isLowStock ? 'low' : 'active'),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 8),
                                    Expanded(
                                      child: Text(
                                        p.name,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w600,
                                          fontSize: 13,
                                        ),
                                      ),
                                    ),
                                    Text(
                                      p.sellingPrice.format(symbol: sym),
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w700,
                                        fontSize: 15,
                                        color: AppTheme.primary,
                                      ),
                                    ),
                                    Text(
                                      'Stock: ${p.currentStock} ${p.unitName}',
                                      style: const TextStyle(
                                        fontSize: 11,
                                        color: AppTheme.textSecondary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 16),

        // Right: Cart & Checkout Panel
        Expanded(
          flex: 2,
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<int>(
                          initialValue: _selectedCustomer?.id ??
                              (customers.isNotEmpty ? customers.first.id : null),
                          decoration: const InputDecoration(
                            labelText: 'Customer',
                            prefixIcon: Icon(Icons.person_outline_rounded, size: 18),
                          ),
                          items: customers
                              .map(
                                (c) => DropdownMenuItem(
                                  value: c.id,
                                  child: Text(
                                    c.isWalkIn
                                        ? c.name
                                        : '${c.name} (${c.customerCode})',
                                  ),
                                ),
                              )
                              .toList(),
                          onChanged: (id) {
                            if (id == null) return;
                            setState(() {
                              _selectedCustomer =
                                  customers.firstWhere((c) => c.id == id);
                            });
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                      IconButton.outlined(
                        tooltip: 'Quick Add Regular / Credit Customer',
                        onPressed: _quickAddCustomer,
                        icon: const Icon(Icons.person_add_alt_1_rounded, size: 18),
                      ),
                    ],
                  ),
                  if (_selectedCustomer != null && !_selectedCustomer!.isWalkIn)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        _selectedCustomer!.currentBalance.isNegative
                            ? 'Advance Credit: ${(-_selectedCustomer!.currentBalance).format(symbol: sym)}'
                            : 'Previous Due: ${_selectedCustomer!.currentBalance.format(symbol: sym)}',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: _selectedCustomer!.currentBalance.isNegative
                              ? AppTheme.success
                              : AppTheme.warning,
                        ),
                      ),
                    ),
                  const SizedBox(height: 12),
                  const Divider(height: 1),
                  Expanded(
                    child: _cart.isEmpty
                        ? const Center(
                            child: Text(
                              'Cart is empty. Scan or click a product.',
                              style: TextStyle(color: AppTheme.textMuted),
                            ),
                          )
                        : ListView.separated(
                            itemCount: _cart.length,
                            separatorBuilder: (_, __) => const Divider(height: 1),
                            itemBuilder: (_, i) {
                              final line = _cart[i];
                              return Padding(
                                padding: const EdgeInsets.symmetric(vertical: 8),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            line.productName,
                                            style: const TextStyle(
                                              fontWeight: FontWeight.w600,
                                              fontSize: 13,
                                            ),
                                          ),
                                          Text(
                                            '${line.unitPrice.format(symbol: sym)} x ${line.quantity}',
                                            style: const TextStyle(
                                              fontSize: 11,
                                              color: AppTheme.textSecondary,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    IconButton(
                                      icon: const Icon(Icons.remove_circle_outline, size: 18),
                                      onPressed: () => _updateQty(i, -1),
                                    ),
                                    Text(
                                      '${line.quantity}',
                                      style: const TextStyle(fontWeight: FontWeight.w700),
                                    ),
                                    IconButton(
                                      icon: const Icon(Icons.add_circle_outline, size: 18),
                                      onPressed: () => _updateQty(i, 1),
                                    ),
                                    SizedBox(
                                      width: 82,
                                      child: Text(
                                        line.lineTotal.format(symbol: sym),
                                        textAlign: TextAlign.right,
                                        style: const TextStyle(fontWeight: FontWeight.w700),
                                      ),
                                    ),
                                  ],
                                ),
                              );
                            },
                          ),
                  ),
                  const Divider(),
                  Row(
                    children: [
                      const Expanded(child: Text('Invoice Discount')),
                      SizedBox(
                        width: 120,
                        child: TextField(
                          controller: _invoiceDiscountCtrl,
                          textAlign: TextAlign.right,
                          decoration: InputDecoration(prefixText: '$sym '),
                          onChanged: (v) {
                            setState(() {
                              _invoiceDiscount =
                                  Money.tryParse(v) ?? Money.zero;
                            });
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  _summaryRow('Subtotal', _subtotal.format(symbol: sym)),
                  _summaryRow('Tax', _taxTotal.format(symbol: sym)),
                  const SizedBox(height: 6),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'Grand Total',
                        style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
                      ),
                      Text(
                        _grandTotal.format(symbol: sym),
                        style: const TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                          color: AppTheme.primary,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: _cart.isEmpty ? null : _holdCurrentSale,
                          child: const Text('Hold Sale'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        flex: 2,
                        child: ElevatedButton(
                          onPressed: _cart.isEmpty ? null : _openCheckoutDialog,
                          child: const Text('Complete Checkout'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _summaryRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: const TextStyle(color: AppTheme.textSecondary)),
          Text(value, style: const TextStyle(fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }
}

class _CheckoutDialog extends StatefulWidget {
  const _CheckoutDialog({
    required this.customer,
    required this.grandTotal,
    required this.symbol,
    required this.onConfirm,
  });

  final CustomerRecord customer;
  final Money grandTotal;
  final String symbol;
  final CompletedSaleResult Function(
    List<PaymentSplit> payments,
    bool allowCreditOverride,
  ) onConfirm;

  @override
  State<_CheckoutDialog> createState() => _CheckoutDialogState();
}

class _CheckoutDialogState extends State<_CheckoutDialog> {
  String _method = 'cash';
  late final TextEditingController _amountCtrl;
  final _refCtrl = TextEditingController();
  bool _isCreditSale = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _amountCtrl = TextEditingController(
      text: widget.grandTotal.toDecimalString(),
    );
  }

  @override
  void dispose() {
    _amountCtrl.dispose();
    _refCtrl.dispose();
    super.dispose();
  }

  void _submit({bool overrideCredit = false}) {
    setState(() => _error = null);
    try {
      final payments = <PaymentSplit>[];
      if (!_isCreditSale) {
        final amt = Money.parse(_amountCtrl.text);
        if (amt.isPositive) {
          payments.add(
            PaymentSplit(
              method: _method,
              amount: amt,
              referenceNo: _refCtrl.text.trim(),
            ),
          );
        }
      }
      final res = widget.onConfirm(payments, overrideCredit);
      Navigator.of(context).pop(res);
    } on CreditLimitExceededException catch (e) {
      setState(() => _error = '${e.message} Click "Override & Complete" to proceed.');
    } on AppException catch (e) {
      setState(() => _error = e.message);
    } on FormatException catch (e) {
      setState(() => _error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final paid = _isCreditSale
        ? Money.zero
        : (Money.tryParse(_amountCtrl.text) ?? Money.zero);
    final change = paid > widget.grandTotal ? paid - widget.grandTotal : Money.zero;
    final due = widget.grandTotal > paid ? widget.grandTotal - paid : Money.zero;

    return AlertDialog(
      title: const Text('Checkout & Payment'),
      content: SizedBox(
        width: 440,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Customer: ${widget.customer.name}',
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 6),
            Text(
              'Grand Total: ${widget.grandTotal.format(symbol: widget.symbol)}',
              style: const TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w800,
                color: AppTheme.primary,
              ),
            ),
            const SizedBox(height: 14),
            if (!widget.customer.isWalkIn)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Full Credit Sale (Pay Later)'),
                value: _isCreditSale,
                onChanged: (v) => setState(() => _isCreditSale = v),
              ),
            if (!_isCreditSale) ...[
              DropdownButtonFormField<String>(
                initialValue: _method,
                decoration: const InputDecoration(labelText: 'Payment Method'),
                items: const [
                  DropdownMenuItem(value: 'cash', child: Text('Cash')),
                  DropdownMenuItem(value: 'bank', child: Text('Bank Transfer')),
                  DropdownMenuItem(value: 'card', child: Text('Card')),
                  DropdownMenuItem(value: 'wallet', child: Text('Digital Wallet')),
                ],
                onChanged: (v) => setState(() => _method = v ?? 'cash'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _amountCtrl,
                decoration: InputDecoration(
                  labelText: 'Amount Received (${widget.symbol})',
                ),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _refCtrl,
                decoration: const InputDecoration(
                  labelText: 'Reference / Slip # (optional)',
                ),
              ),
            ],
            const SizedBox(height: 12),
            if (change.isPositive)
              Text(
                'Change to Return: ${change.format(symbol: widget.symbol)}',
                style: const TextStyle(
                  color: AppTheme.success,
                  fontWeight: FontWeight.w700,
                ),
              ),
            if (due.isPositive)
              Text(
                'Remaining Due (Credit): ${due.format(symbol: widget.symbol)}',
                style: const TextStyle(
                  color: AppTheme.warning,
                  fontWeight: FontWeight.w700,
                ),
              ),
            if (_error != null) ...[
              const SizedBox(height: 10),
              Text(
                _error!,
                style: const TextStyle(color: AppTheme.danger, fontSize: 12),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        if (_error != null && _error!.contains('Override'))
          OutlinedButton(
            onPressed: () => _submit(overrideCredit: true),
            child: const Text('Override & Complete'),
          ),
        ElevatedButton(
          onPressed: () => _submit(),
          child: const Text('Confirm & Save'),
        ),
      ],
    );
  }
}
