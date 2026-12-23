import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/theme/app_theme.dart';
import 'core/widgets/app_shell.dart';
import 'domain/services/auth_service.dart';
import 'features/audit/audit_screen.dart';
import 'features/auth/login_screen.dart';
import 'features/backup/backup_screen.dart';
import 'features/customers/customers_screen.dart';
import 'features/dashboard/dashboard_screen.dart';
import 'features/expenses/expenses_screen.dart';
import 'features/finance/finance_screen.dart';
import 'features/inventory/inventory_screen.dart';
import 'features/payments/payments_screen.dart';
import 'features/pos/pos_screen.dart';
import 'features/products/products_screen.dart';
import 'features/purchases/purchases_screen.dart';
import 'features/reports/reports_screen.dart';
import 'features/returns/returns_screen.dart';
import 'features/sales/sales_screen.dart';
import 'features/settings/settings_screen.dart';
import 'features/suppliers/suppliers_screen.dart';

class PosImsCrmApp extends ConsumerStatefulWidget {
  const PosImsCrmApp({super.key});

  @override
  ConsumerState<PosImsCrmApp> createState() => _PosImsCrmAppState();
}

class _PosImsCrmAppState extends ConsumerState<PosImsCrmApp> {
  AppSection _section = AppSection.dashboard;

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(authControllerProvider);

    return MaterialApp(
      title: 'POS, Inventory & Business Management',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      home: user == null
          ? const LoginScreen()
          : AppShell(
              currentSection: _section,
              onSelectSection: (s) => setState(() => _section = s),
              child: switch (_section) {
                AppSection.dashboard => DashboardScreen(
                    onNavigate: (s) => setState(() => _section = s),
                  ),
                AppSection.pos => const PosScreen(),
                AppSection.products => const ProductsScreen(),
                AppSection.inventory => const InventoryScreen(),
                AppSection.customers => const CustomersScreen(),
                AppSection.suppliers => const SuppliersScreen(),
                AppSection.purchases => const PurchasesScreen(),
                AppSection.sales => const SalesScreen(),
                AppSection.returns => const ReturnsScreen(),
                AppSection.payments => const PaymentsScreen(),
                AppSection.expenses => const ExpensesScreen(),
                AppSection.finance => const FinanceScreen(),
                AppSection.reports => const ReportsScreen(),
                AppSection.audit => const AuditScreen(),
                AppSection.backup => const BackupScreen(),
                AppSection.settings => const SettingsScreen(),
              },
            ),
    );
  }
}
