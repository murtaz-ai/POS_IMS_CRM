import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_theme.dart';
import '../../core/widgets/app_widgets.dart';
import '../../domain/services/financial_service.dart';
import '../../domain/services/settings_service.dart';

class FinanceScreen extends ConsumerStatefulWidget {
  const FinanceScreen({super.key});

  @override
  ConsumerState<FinanceScreen> createState() => _FinanceScreenState();
}

class _FinanceScreenState extends ConsumerState<FinanceScreen> {
  DateTime? _from;
  DateTime? _to;

  @override
  Widget build(BuildContext context) {
    final fin = ref.watch(financialServiceProvider);
    final sym = ref.watch(settingsServiceProvider).currencySymbol;
    final pnl = fin.getProfitAndLoss(fromDate: _from, toDate: _to);
    final snap = fin.getDashboardSnapshot();

    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PageHeader(
            title: 'Financial Management & P&L',
            subtitle: 'Accurate decimal-safe Profit & Loss, COGS, Cashbook, Receivables & Payables',
            actions: [
              OutlinedButton.icon(
                onPressed: () async {
                  final range = await showDateRangePicker(
                    context: context,
                    firstDate: DateTime(2020),
                    lastDate: DateTime.now().add(const Duration(days: 1)),
                  );
                  if (range != null) {
                    setState(() {
                      _from = range.start;
                      _to = range.end;
                    });
                  }
                },
                icon: const Icon(Icons.date_range_rounded, size: 17),
                label: Text(_from == null ? 'All Time' : '${_from!.toString().substring(0, 10)} - ${_to!.toString().substring(0, 10)}'),
              ),
              if (_from != null)
                TextButton(
                  onPressed: () => setState(() {
                    _from = null;
                    _to = null;
                  }),
                  child: const Text('Clear'),
                ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                flex: 2,
                child: Card(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Profit & Loss Statement',
                          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                        ),
                        const Divider(height: 24),
                        _pnlRow('Gross Completed Sales', pnl.grossSales.format(symbol: sym)),
                        _pnlRow('Less: Sales Returns', '- ${pnl.salesReturns.format(symbol: sym)}', color: AppTheme.danger),
                        const Divider(),
                        _pnlRow('Net Sales Revenue', pnl.netRevenue.format(symbol: sym), bold: true),
                        _pnlRow('Less: Cost of Goods Sold (COGS)', '- ${pnl.cogs.format(symbol: sym)}', color: AppTheme.warning),
                        const Divider(),
                        _pnlRow('Gross Profit', pnl.grossProfit.format(symbol: sym), bold: true, color: AppTheme.primary),
                        _pnlRow('Less: Operating Expenses', '- ${pnl.totalExpenses.format(symbol: sym)}', color: AppTheme.warning),
                        const Divider(thickness: 1.5),
                        _pnlRow(
                          'Net Profit / (Loss)',
                          pnl.netProfit.format(symbol: sym),
                          bold: true,
                          fontSize: 17,
                          color: pnl.netProfit.isNegative ? AppTheme.danger : AppTheme.success,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  children: [
                    KpiCard(
                      title: 'Cash Balance (Cashbook)',
                      value: pnl.cashBalance.format(symbol: sym),
                      icon: Icons.payments_rounded,
                      accentColor: AppTheme.success,
                    ),
                    const SizedBox(height: 12),
                    KpiCard(
                      title: 'Bank / Card / Wallet Balance',
                      value: pnl.bankBalance.format(symbol: sym),
                      icon: Icons.account_balance_rounded,
                      accentColor: AppTheme.accent,
                    ),
                    const SizedBox(height: 12),
                    KpiCard(
                      title: 'Customer Receivables',
                      value: snap.outstandingReceivables.format(symbol: sym),
                      icon: Icons.arrow_downward_rounded,
                      accentColor: AppTheme.info,
                    ),
                    const SizedBox(height: 12),
                    KpiCard(
                      title: 'Supplier Payables',
                      value: snap.outstandingPayables.format(symbol: sym),
                      icon: Icons.arrow_upward_rounded,
                      accentColor: AppTheme.warning,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _pnlRow(
    String label,
    String value, {
    bool bold = false,
    Color? color,
    double fontSize = 14,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: fontSize,
              fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
              color: AppTheme.textPrimary,
            ),
          ),
          Text(
            value,
            style: TextStyle(
              fontSize: fontSize,
              fontWeight: bold ? FontWeight.w700 : FontWeight.w600,
              color: color ?? AppTheme.textPrimary,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}
