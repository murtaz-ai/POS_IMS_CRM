import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/services/auth_service.dart';
import '../../domain/services/customer_service.dart';
import '../../domain/services/product_service.dart';
import '../../domain/services/sales_query_service.dart';
import '../../domain/services/settings_service.dart';
import '../../domain/services/supplier_service.dart';
import '../theme/app_theme.dart';

enum AppSection {
  dashboard('Dashboard', Icons.dashboard_rounded),
  pos('Point of Sale', Icons.point_of_sale_rounded),
  products('Products', Icons.inventory_2_rounded),
  inventory('Inventory & Stock', Icons.warehouse_rounded),
  customers('Customers (CRM)', Icons.people_alt_rounded),
  suppliers('Suppliers', Icons.local_shipping_rounded),
  purchases('Purchases & Orders', Icons.shopping_bag_rounded),
  sales('Sales & Invoices', Icons.receipt_long_rounded),
  returns('Returns & Refunds', Icons.assignment_return_rounded),
  payments('Payments & Collections', Icons.payments_rounded),
  expenses('Expenses', Icons.account_balance_wallet_rounded),
  finance('Financial Reports', Icons.analytics_rounded),
  reports('Reports & Analytics', Icons.bar_chart_rounded),
  audit('Audit Logs', Icons.security_rounded),
  backup('Backup & Restore', Icons.backup_rounded),
  settings('Settings & Profile', Icons.settings_rounded);

  const AppSection(this.label, this.icon);
  final String label;
  final IconData icon;
}

class AppShell extends ConsumerStatefulWidget {
  const AppShell({
    super.key,
    required this.currentSection,
    required this.onSelectSection,
    required this.child,
  });

  final AppSection currentSection;
  final ValueChanged<AppSection> onSelectSection;
  final Widget child;

  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<AppShell> {
  final _searchController = TextEditingController();
  bool _sidebarExpanded = true;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _openGlobalSearchDialog(BuildContext context, String initialQuery) {
    showDialog<void>(
      context: context,
      builder: (ctx) => _GlobalSearchDialog(
        initialQuery: initialQuery,
        onNavigate: (section) {
          Navigator.of(ctx).pop();
          widget.onSelectSection(section);
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(authControllerProvider);
    final settings = ref.watch(settingsServiceProvider);
    final bizName = settings.getString('business_name', fallback: 'POS & Business');

    return Listener(
      onPointerDown: (_) => ref.read(authControllerProvider.notifier).recordActivity(),
      child: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.f2): () =>
              widget.onSelectSection(AppSection.pos),
          const SingleActivator(LogicalKeyboardKey.keyK, control: true): () =>
              _openGlobalSearchDialog(context, ''),
        },
        child: Focus(
          autofocus: true,
          child: Scaffold(
            body: Row(
              children: [
                // Fixed Left Sidebar
                AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  width: _sidebarExpanded ? 248 : 74,
                  decoration: const BoxDecoration(
                    color: AppTheme.sidebarBg,
                    border: Border(right: BorderSide(color: AppTheme.border)),
                  ),
                  child: Column(
                    children: [
                      Container(
                        height: 64,
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        decoration: const BoxDecoration(
                          border: Border(bottom: BorderSide(color: AppTheme.divider)),
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 36,
                              height: 36,
                              decoration: BoxDecoration(
                                color: AppTheme.primary,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: const Icon(
                                Icons.storefront_rounded,
                                color: Colors.white,
                                size: 20,
                              ),
                            ),
                            if (_sidebarExpanded) ...[
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  bizName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 14,
                                    color: AppTheme.textPrimary,
                                  ),
                                ),
                              ),
                            ],
                            IconButton(
                              icon: Icon(
                                _sidebarExpanded
                                    ? Icons.menu_open_rounded
                                    : Icons.menu_rounded,
                                size: 18,
                                color: AppTheme.textSecondary,
                              ),
                              onPressed: () =>
                                  setState(() => _sidebarExpanded = !_sidebarExpanded),
                              tooltip: 'Toggle sidebar',
                            ),
                          ],
                        ),
                      ),
                      Expanded(
                        child: ListView(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 12,
                          ),
                          children: AppSection.values.map((section) {
                            final selected = widget.currentSection == section;
                            return Padding(
                              padding: const EdgeInsets.only(bottom: 3),
                              child: Material(
                                color: selected
                                    ? AppTheme.primaryLight.withValues(alpha: 0.65)
                                    : Colors.transparent,
                                borderRadius: BorderRadius.circular(10),
                                child: InkWell(
                                  borderRadius: BorderRadius.circular(10),
                                  onTap: () => widget.onSelectSection(section),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                      vertical: 10,
                                    ),
                                    child: Row(
                                      children: [
                                        Icon(
                                          section.icon,
                                          size: 19,
                                          color: selected
                                              ? AppTheme.primary
                                              : AppTheme.textSecondary,
                                        ),
                                        if (_sidebarExpanded) ...[
                                          const SizedBox(width: 12),
                                          Expanded(
                                            child: Text(
                                              section.label,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontSize: 13,
                                                fontWeight: selected
                                                    ? FontWeight.w700
                                                    : FontWeight.w500,
                                                color: selected
                                                    ? AppTheme.primary
                                                    : AppTheme.textPrimary,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            );
                          }).toList(),
                        ),
                      ),
                    ],
                  ),
                ),

                // Main Content Column
                Expanded(
                  child: Column(
                    children: [
                      // Top Header
                      Container(
                        height: 64,
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        decoration: const BoxDecoration(
                          color: AppTheme.surface,
                          border: Border(bottom: BorderSide(color: AppTheme.border)),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(maxWidth: 360),
                                child: TextField(
                                  controller: _searchController,
                                  readOnly: true,
                                  onTap: () => _openGlobalSearchDialog(
                                    context,
                                    _searchController.text,
                                  ),
                                  decoration: const InputDecoration(
                                    hintText: 'Global Search (Ctrl+K)...',
                                    prefixIcon: Icon(Icons.search_rounded, size: 18),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            ElevatedButton.icon(
                              onPressed: () =>
                                  widget.onSelectSection(AppSection.pos),
                              icon: const Icon(Icons.point_of_sale_rounded, size: 17),
                              label: const Text('New Sale (F2)'),
                            ),
                            const SizedBox(width: 10),
                            OutlinedButton.icon(
                              onPressed: () =>
                                  widget.onSelectSection(AppSection.expenses),
                              icon: const Icon(Icons.add_rounded, size: 17),
                              label: const Text('Expense'),
                            ),
                            const SizedBox(width: 8),
                            IconButton(
                              tooltip: 'How It Works (Quick Guide)',
                              icon: const Icon(Icons.help_outline_rounded, color: AppTheme.primary),
                              onPressed: () => showDialog<void>(
                                context: context,
                                builder: (ctx) => AlertDialog(
                                  title: const Text('Quick User Guide'),
                                  content: const SizedBox(
                                    width: 520,
                                    child: SingleChildScrollView(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Text('1. Products & Opening Stock', style: TextStyle(fontWeight: FontWeight.w700)),
                                          Text('Add your products in Products (with SKU, Barcode, Cost Price, Selling Price, and Opening Stock).'),
                                          SizedBox(height: 10),
                                          Text('2. Point of Sale (F2)', style: TextStyle(fontWeight: FontWeight.w700)),
                                          Text('Scan barcode or click items. Use "Walk-in Customer" for cash/quick sales, or select/add a Registered Customer for Credit (Udhaar) or Partial payments.'),
                                          SizedBox(height: 10),
                                          Text('3. Customers (CRM & 5-Year History)', style: TextStyle(fontWeight: FontWeight.w700)),
                                          Text('Every registered customer stores Name, Phone, Address, Due/Advance balance, Account Ledger, Top Purchased Items, and 5-Year Invoice History.'),
                                          SizedBox(height: 10),
                                          Text('4. Payments & Advances', style: TextStyle(fontWeight: FontWeight.w700)),
                                          Text('Record customer payments or advance deposits in Payments & Collections. Paying more than due automatically shows as Advance Credit.'),
                                          SizedBox(height: 10),
                                          Text('5. Backup & Restore', style: TextStyle(fontWeight: FontWeight.w700)),
                                          Text('Use Backup & Restore -> Quick Backup Now to save a verified SQLite copy to Documents\\POS_IMS_CRM_Backups.'),
                                        ],
                                      ),
                                    ),
                                  ),
                                  actions: [
                                    ElevatedButton(
                                      onPressed: () => Navigator.of(ctx).pop(),
                                      child: const Text('Got It'),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(width: 16),
                            if (user != null) ...[
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 6,
                                ),
                                decoration: BoxDecoration(
                                  color: AppTheme.scaffoldBg,
                                  borderRadius: BorderRadius.circular(20),
                                  border: Border.all(color: AppTheme.border),
                                ),
                                child: Row(
                                  children: [
                                    const Icon(
                                      Icons.admin_panel_settings_rounded,
                                      size: 16,
                                      color: AppTheme.primary,
                                    ),
                                    const SizedBox(width: 6),
                                    Text(
                                      user.fullName,
                                      style: const TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              IconButton(
                                tooltip: 'Sign Out',
                                icon: const Icon(
                                  Icons.logout_rounded,
                                  color: AppTheme.danger,
                                ),
                                onPressed: () => ref
                                    .read(authControllerProvider.notifier)
                                    .signOut(),
                              ),
                            ],
                          ],
                        ),
                      ),
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.all(20),
                          child: widget.child,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _GlobalSearchDialog extends ConsumerStatefulWidget {
  const _GlobalSearchDialog({
    required this.initialQuery,
    required this.onNavigate,
  });

  final String initialQuery;
  final ValueChanged<AppSection> onNavigate;

  @override
  ConsumerState<_GlobalSearchDialog> createState() => _GlobalSearchDialogState();
}

class _GlobalSearchDialogState extends ConsumerState<_GlobalSearchDialog> {
  late final TextEditingController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(text: widget.initialQuery);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final q = _ctrl.text.trim();
    final products = q.isEmpty
        ? const []
        : ref.read(productServiceProvider).searchProducts(query: q).take(5).toList();
    final customers = q.isEmpty
        ? const []
        : ref.read(customerServiceProvider).searchCustomers(query: q).take(5).toList();
    final suppliers = q.isEmpty
        ? const []
        : ref.read(supplierServiceProvider).searchSuppliers(query: q).take(5).toList();
    final sales = q.isEmpty
        ? const []
        : ref.read(salesQueryServiceProvider).listSales(query: q, limit: 5);

    return AlertDialog(
      title: const Text('Global Search'),
      content: SizedBox(
        width: 580,
        height: 420,
        child: Column(
          children: [
            TextField(
              controller: _ctrl,
              autofocus: true,
              decoration: const InputDecoration(
                hintText: 'Type product name, SKU, barcode, customer, supplier, or invoice #...',
                prefixIcon: Icon(Icons.search_rounded),
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 12),
            Expanded(
              child: q.isEmpty
                  ? const Center(
                      child: Text(
                        'Start typing to search across all modules.',
                        style: TextStyle(color: AppTheme.textSecondary),
                      ),
                    )
                  : ListView(
                      children: [
                        ...products.map(
                          (p) => ListTile(
                            leading: const Icon(Icons.inventory_2_outlined),
                            title: Text(p.name),
                            subtitle: Text('Product • SKU: ${p.sku} • Stock: ${p.currentStock}'),
                            onTap: () => widget.onNavigate(AppSection.products),
                          ),
                        ),
                        ...customers.map(
                          (c) => ListTile(
                            leading: const Icon(Icons.person_outline),
                            title: Text(c.name),
                            subtitle: Text('Customer • ${c.customerCode} • ${c.phone ?? ''}'),
                            onTap: () => widget.onNavigate(AppSection.customers),
                          ),
                        ),
                        ...suppliers.map(
                          (s) => ListTile(
                            leading: const Icon(Icons.local_shipping_outlined),
                            title: Text(s.name),
                            subtitle: Text('Supplier • ${s.supplierCode}'),
                            onTap: () => widget.onNavigate(AppSection.suppliers),
                          ),
                        ),
                        ...sales.map(
                          (s) => ListTile(
                            leading: const Icon(Icons.receipt_long_outlined),
                            title: Text(s.invoiceNumber),
                            subtitle: Text('Invoice • ${s.customerName} • ${s.grandTotal.format()}'),
                            onTap: () => widget.onNavigate(AppSection.sales),
                          ),
                        ),
                      ],
                    ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Close'),
        ),
      ],
    );
  }
}
