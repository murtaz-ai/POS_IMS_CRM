import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_theme.dart';
import '../../core/widgets/app_shell.dart';
import '../../core/widgets/app_widgets.dart';
import '../../domain/services/financial_service.dart';
import '../../domain/services/inventory_service.dart';
import '../../domain/services/product_service.dart';
import '../../domain/services/sales_query_service.dart';
import '../../domain/services/settings_service.dart';

class DashboardScreen extends ConsumerStatefulWidget {
  const DashboardScreen({super.key, required this.onNavigate});

  final ValueChanged<AppSection> onNavigate;

  @override
  ConsumerState<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends ConsumerState<DashboardScreen> {
  @override
  Widget build(BuildContext context) {
    final fin = ref.watch(financialServiceProvider);
    final sym = ref.watch(settingsServiceProvider).currencySymbol;
    final snap = fin.getDashboardSnapshot();
    final chartPoints = fin.getLast7DaysSalesVsPurchases();
    final topCats = fin.getTopSellingCategories();
    final payMethods = fin.getPaymentMethodBreakdown();
    final recentSales = ref.watch(salesQueryServiceProvider).listSales(limit: 6);
    final lowStockProducts = ref
        .watch(productServiceProvider)
        .searchProducts(lowStockOnly: true)
        .take(5)
        .toList();
    final expiringBatches =
        ref.watch(inventoryServiceProvider).listExpiringBatches(daysAhead: 30);

    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          PageHeader(
            title: 'Business Dashboard',
            subtitle: 'Live operational overview computed from database records',
            actions: [
              OutlinedButton.icon(
                onPressed: () => setState(() {}),
                icon: const Icon(Icons.refresh_rounded, size: 17),
                label: const Text('Refresh'),
              ),
              ElevatedButton.icon(
                onPressed: () => widget.onNavigate(AppSection.pos),
                icon: const Icon(Icons.point_of_sale_rounded, size: 17),
                label: const Text('Open POS'),
              ),
            ],
          ),
          const SizedBox(height: 18),

          // KPI Grid (14 live metrics)
          LayoutBuilder(
            builder: (context, constraints) {
              final cols = constraints.maxWidth > 1200
                  ? 5
                  : constraints.maxWidth > 850
                      ? 3
                      : 2;
              return GridView.count(
                crossAxisCount: cols,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                crossAxisSpacing: 12,
                mainAxisSpacing: 12,
                childAspectRatio: 1.75,
                children: [
                  KpiCard(
                    title: "Today's Sales",
                    value: snap.todaySales.format(symbol: sym),
                    icon: Icons.trending_up_rounded,
                    accentColor: AppTheme.primary,
                    onTap: () => widget.onNavigate(AppSection.sales),
                  ),
                  KpiCard(
                    title: "Today's Purchases",
                    value: snap.todayPurchases.format(symbol: sym),
                    icon: Icons.shopping_cart_rounded,
                    accentColor: AppTheme.accent,
                    onTap: () => widget.onNavigate(AppSection.purchases),
                  ),
                  KpiCard(
                    title: "Today's Net Profit",
                    value: snap.todayProfit.format(symbol: sym),
                    icon: Icons.savings_rounded,
                    accentColor: snap.todayProfit.isNegative
                        ? AppTheme.danger
                        : AppTheme.success,
                  ),
                  KpiCard(
                    title: 'Net Revenue (All-Time)',
                    value: snap.totalRevenue.format(symbol: sym),
                    icon: Icons.account_balance_rounded,
                    accentColor: AppTheme.primary,
                  ),
                  KpiCard(
                    title: 'Total Expenses',
                    value: snap.totalExpenses.format(symbol: sym),
                    icon: Icons.receipt_rounded,
                    accentColor: AppTheme.warning,
                    onTap: () => widget.onNavigate(AppSection.expenses),
                  ),
                  KpiCard(
                    title: 'Net Profit (All-Time)',
                    value: snap.netProfit.format(symbol: sym),
                    icon: Icons.analytics_rounded,
                    accentColor: snap.netProfit.isNegative
                        ? AppTheme.danger
                        : AppTheme.success,
                    onTap: () => widget.onNavigate(AppSection.finance),
                  ),
                  KpiCard(
                    title: 'Products & Stock Value',
                    value: snap.totalStockValue.format(symbol: sym),
                    subtitle: '${snap.totalProducts} active products',
                    icon: Icons.inventory_2_rounded,
                    accentColor: AppTheme.accent,
                    onTap: () => widget.onNavigate(AppSection.inventory),
                  ),
                  KpiCard(
                    title: 'Low / Out of Stock',
                    value: '${snap.lowStockCount} / ${snap.outOfStockCount}',
                    subtitle: 'Low stock / Out of stock',
                    icon: Icons.warning_amber_rounded,
                    accentColor: (snap.lowStockCount + snap.outOfStockCount) > 0
                        ? AppTheme.danger
                        : AppTheme.success,
                    onTap: () => widget.onNavigate(AppSection.products),
                  ),
                  KpiCard(
                    title: 'Customer Receivables',
                    value: snap.outstandingReceivables.format(symbol: sym),
                    subtitle: '${snap.totalCustomers} registered customers',
                    icon: Icons.people_alt_rounded,
                    accentColor: AppTheme.info,
                    onTap: () => widget.onNavigate(AppSection.customers),
                  ),
                  KpiCard(
                    title: 'Supplier Payables',
                    value: snap.outstandingPayables.format(symbol: sym),
                    subtitle: '${snap.totalSuppliers} active suppliers',
                    icon: Icons.local_shipping_rounded,
                    accentColor: AppTheme.warning,
                    onTap: () => widget.onNavigate(AppSection.suppliers),
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: 18),

          // Charts Row
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                flex: 2,
                child: Card(
                  child: Padding(
                    padding: const EdgeInsets.all(18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Last 7 Days: Sales vs. Purchases',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 16),
                        SizedBox(
                          height: 230,
                          child: BarChart(
                            BarChartData(
                              borderData: FlBorderData(show: false),
                              gridData: const FlGridData(show: true, drawVerticalLine: false),
                              titlesData: FlTitlesData(
                                topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                                rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                                bottomTitles: AxisTitles(
                                  sideTitles: SideTitles(
                                    showTitles: true,
                                    getTitlesWidget: (val, _) {
                                      final idx = val.toInt();
                                      if (idx < 0 || idx >= chartPoints.length) {
                                        return const SizedBox.shrink();
                                      }
                                      return Text(
                                        chartPoints[idx].label,
                                        style: const TextStyle(fontSize: 11),
                                      );
                                    },
                                  ),
                                ),
                              ),
                              barGroups: [
                                for (var i = 0; i < chartPoints.length; i++)
                                  BarChartGroupData(
                                    x: i,
                                    barRods: [
                                      BarChartRodData(
                                        toY: chartPoints[i].sales,
                                        color: AppTheme.primary,
                                        width: 12,
                                        borderRadius: BorderRadius.circular(4),
                                      ),
                                      BarChartRodData(
                                        toY: chartPoints[i].purchases,
                                        color: AppTheme.accent,
                                        width: 12,
                                        borderRadius: BorderRadius.circular(4),
                                      ),
                                    ],
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Card(
                  child: Padding(
                    padding: const EdgeInsets.all(18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Top Categories & Payment Mix',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 12),
                        if (topCats.isEmpty)
                          const Text(
                            'No completed sales yet.',
                            style: TextStyle(color: AppTheme.textMuted),
                          )
                        else
                          ...topCats.map(
                            (c) => Padding(
                              padding: const EdgeInsets.symmetric(vertical: 4),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(c.name, style: const TextStyle(fontSize: 13)),
                                  Text(
                                    c.amount.format(symbol: sym),
                                    style: const TextStyle(fontWeight: FontWeight.w600),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        const Divider(height: 24),
                        const Text(
                          'Collections by Method',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: AppTheme.textSecondary,
                          ),
                        ),
                        const SizedBox(height: 8),
                        if (payMethods.isEmpty)
                          const Text(
                            'No payments recorded yet.',
                            style: TextStyle(color: AppTheme.textMuted),
                          )
                        else
                          ...payMethods.map(
                            (p) => Padding(
                              padding: const EdgeInsets.symmetric(vertical: 3),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(p.name, style: const TextStyle(fontSize: 12)),
                                  Text(
                                    p.amount.format(symbol: sym),
                                    style: const TextStyle(fontWeight: FontWeight.w600),
                                  ),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),

          // Recent Activity & Alerts Row
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Card(
                  child: Padding(
                    padding: const EdgeInsets.all(18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Recent Sales',
                          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                        ),
                        const SizedBox(height: 10),
                        if (recentSales.isEmpty)
                          const Text('No sales recorded yet.',
                              style: TextStyle(color: AppTheme.textMuted))
                        else
                          ...recentSales.map(
                            (s) => ListTile(
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              title: Text('${s.invoiceNumber} • ${s.customerName}'),
                              subtitle: Text(s.saleDate.substring(0, 10)),
                              trailing: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    s.grandTotal.format(symbol: sym),
                                    style: const TextStyle(fontWeight: FontWeight.w700),
                                  ),
                                  const SizedBox(width: 8),
                                  StatusPill.fromStatus(s.paymentStatus),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Card(
                  child: Padding(
                    padding: const EdgeInsets.all(18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Stock & Expiry Alerts',
                          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                        ),
                        const SizedBox(height: 10),
                        if (lowStockProducts.isEmpty && expiringBatches.isEmpty)
                          const Text(
                            'All inventory levels and batches are healthy.',
                            style: TextStyle(color: AppTheme.success),
                          )
                        else ...[
                          ...lowStockProducts.map(
                            (p) => ListTile(
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              leading: const Icon(
                                Icons.warning_amber_rounded,
                                color: AppTheme.warning,
                              ),
                              title: Text(p.name),
                              subtitle: Text('SKU: ${p.sku}'),
                              trailing: Text(
                                '${p.currentStock} / min ${p.minStockLevel}',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: AppTheme.warning,
                                ),
                              ),
                            ),
                          ),
                          ...expiringBatches.take(4).map(
                            (b) => ListTile(
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              leading: const Icon(
                                Icons.event_busy_rounded,
                                color: AppTheme.danger,
                              ),
                              title: Text('${b.productName} (Batch ${b.batchNumber})'),
                              subtitle: Text('Expires: ${b.expiryDate?.substring(0, 10) ?? ''}'),
                              trailing: Text('${b.quantityRemaining} left'),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
