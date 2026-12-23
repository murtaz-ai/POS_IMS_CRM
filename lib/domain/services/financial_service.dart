import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/database/app_database.dart';
import '../../core/database/database_provider.dart';
import '../../core/utils/money.dart';

class DashboardSnapshot {
  const DashboardSnapshot({
    required this.todaySales,
    required this.todayPurchases,
    required this.todayProfit,
    required this.totalRevenue,
    required this.totalExpenses,
    required this.netProfit,
    required this.totalProducts,
    required this.totalStockValue,
    required this.lowStockCount,
    required this.outOfStockCount,
    required this.totalCustomers,
    required this.totalSuppliers,
    required this.outstandingReceivables,
    required this.outstandingPayables,
  });

  final Money todaySales;
  final Money todayPurchases;
  final Money todayProfit;
  final Money totalRevenue;
  final Money totalExpenses;
  final Money netProfit;
  final int totalProducts;
  final Money totalStockValue;
  final int lowStockCount;
  final int outOfStockCount;
  final int totalCustomers;
  final int totalSuppliers;
  final Money outstandingReceivables;
  final Money outstandingPayables;
}

class ProfitAndLossReport {
  const ProfitAndLossReport({
    required this.grossSales,
    required this.salesReturns,
    required this.netRevenue,
    required this.cogs,
    required this.grossProfit,
    required this.totalExpenses,
    required this.netProfit,
    required this.cashBalance,
    required this.bankBalance,
  });

  final Money grossSales;
  final Money salesReturns;
  final Money netRevenue;
  final Money cogs;
  final Money grossProfit;
  final Money totalExpenses;
  final Money netProfit;
  final Money cashBalance;
  final Money bankBalance;
}

class ChartPoint {
  const ChartPoint({required this.label, required this.sales, required this.purchases});
  final String label;
  final double sales;
  final double purchases;
}

class CategoryShare {
  const CategoryShare({required this.name, required this.amount});
  final String name;
  final Money amount;
}

class FinancialService {
  FinancialService(this._db);

  final AppDatabase _db;

  DashboardSnapshot getDashboardSnapshot() {
    final now = DateTime.now().toUtc();
    final todayStart = DateTime.utc(now.year, now.month, now.day).toIso8601String();
    final todayEnd = DateTime.utc(now.year, now.month, now.day, 23, 59, 59).toIso8601String();

    final todaySalesRow = _db.db.select('''
      SELECT
        COALESCE(SUM(grand_total_minor), 0) AS sales_total,
        COALESCE(SUM(cogs_minor), 0) AS cogs_total
      FROM sales
      WHERE status = 'completed' AND sale_date >= ? AND sale_date <= ?;
      ''', [todayStart, todayEnd]).first;

    final todaySales = Money(todaySalesRow['sales_total'] as int);
    final todayCogs = Money(todaySalesRow['cogs_total'] as int);

    final todayExpMinor = _db.db.select('''
      SELECT COALESCE(SUM(amount_minor), 0) AS exp_total
      FROM expenses
      WHERE is_archived = 0 AND expense_date >= ? AND expense_date <= ?;
      ''', [todayStart, todayEnd]).first['exp_total'] as int;

    final todayRetMinor = _db.db.select('''
      SELECT COALESCE(SUM(total_amount_minor), 0) AS ret_total
      FROM returns
      WHERE return_type = 'sales_return' AND status = 'completed'
        AND return_date >= ? AND return_date <= ?;
      ''', [todayStart, todayEnd]).first['ret_total'] as int;

    final todayProfit = todaySales - Money(todayRetMinor) - todayCogs - Money(todayExpMinor);

    final todayPurchMinor = _db.db.select('''
      SELECT COALESCE(SUM(grand_total_minor), 0) AS purch_total
      FROM purchases
      WHERE status = 'received' AND purchase_date >= ? AND purchase_date <= ?;
      ''', [todayStart, todayEnd]).first['purch_total'] as int;

    final pnl = getProfitAndLoss();

    final prodStats = _db.db.select('''
      SELECT
        COUNT(*) AS total_products,
        COALESCE(SUM(CASE WHEN current_stock > 0 THEN current_stock * avg_cost_minor ELSE 0 END), 0) AS stock_val,
        COALESCE(SUM(CASE WHEN current_stock > 0 AND current_stock <= min_stock_level THEN 1 ELSE 0 END), 0) AS low_stock,
        COALESCE(SUM(CASE WHEN current_stock <= 0 THEN 1 ELSE 0 END), 0) AS out_of_stock
      FROM products
      WHERE is_archived = 0;
      ''').first;

    final custStats = _db.db.select('''
      SELECT
        COUNT(*) AS total_customers,
        COALESCE(SUM(current_balance_minor), 0) AS receivables
      FROM customers
      WHERE is_archived = 0 AND is_walk_in = 0;
      ''').first;

    final supStats = _db.db.select('''
      SELECT
        COUNT(*) AS total_suppliers,
        COALESCE(SUM(current_balance_minor), 0) AS payables
      FROM suppliers
      WHERE is_archived = 0;
      ''').first;

    return DashboardSnapshot(
      todaySales: todaySales,
      todayPurchases: Money(todayPurchMinor),
      todayProfit: todayProfit,
      totalRevenue: pnl.netRevenue,
      totalExpenses: pnl.totalExpenses,
      netProfit: pnl.netProfit,
      totalProducts: prodStats['total_products'] as int,
      totalStockValue: Money(prodStats['stock_val'] as int),
      lowStockCount: prodStats['low_stock'] as int,
      outOfStockCount: prodStats['out_of_stock'] as int,
      totalCustomers: custStats['total_customers'] as int,
      totalSuppliers: supStats['total_suppliers'] as int,
      outstandingReceivables: Money(custStats['receivables'] as int),
      outstandingPayables: Money(supStats['payables'] as int),
    );
  }

  /// Calculates accurate Profit & Loss:
  /// Net Revenue = Completed Sales - Sales Returns
  /// Gross Profit = Net Revenue - COGS (net of returned restocked cost)
  /// Net Profit = Gross Profit - Operating Expenses
  ProfitAndLossReport getProfitAndLoss({DateTime? fromDate, DateTime? toDate}) {
    final saleWhere = <String>["status = 'completed'"];
    final retWhere = <String>["return_type = 'sales_return'", "status = 'completed'"];
    final expWhere = <String>['is_archived = 0'];
    final saleArgs = <Object?>[];
    final retArgs = <Object?>[];
    final expArgs = <Object?>[];

    if (fromDate != null) {
      final f = fromDate.toUtc().toIso8601String();
      saleWhere.add('sale_date >= ?');
      saleArgs.add(f);
      retWhere.add('return_date >= ?');
      retArgs.add(f);
      expWhere.add('expense_date >= ?');
      expArgs.add(f);
    }
    if (toDate != null) {
      final t = toDate.toUtc().toIso8601String();
      saleWhere.add('sale_date <= ?');
      saleArgs.add(t);
      retWhere.add('return_date <= ?');
      retArgs.add(t);
      expWhere.add('expense_date <= ?');
      expArgs.add(t);
    }

    final salesRow = _db.db.select('''
      SELECT
        COALESCE(SUM(grand_total_minor), 0) AS gross_sales,
        COALESCE(SUM(cogs_minor), 0) AS cogs
      FROM sales
      WHERE ${saleWhere.join(' AND ')};
      ''', saleArgs).first;

    final retRow = _db.db.select('''
      SELECT COALESCE(SUM(total_amount_minor), 0) AS ret_total
      FROM returns
      WHERE ${retWhere.join(' AND ')};
      ''', retArgs).first;

    final expRow = _db.db.select('''
      SELECT COALESCE(SUM(amount_minor), 0) AS exp_total
      FROM expenses
      WHERE ${expWhere.join(' AND ')};
      ''', expArgs).first;

    final grossSales = Money(salesRow['gross_sales'] as int);
    final salesReturns = Money(retRow['ret_total'] as int);
    final netRevenue = grossSales - salesReturns;
    final cogs = Money(salesRow['cogs'] as int);
    final grossProfit = netRevenue - cogs;
    final totalExpenses = Money(expRow['exp_total'] as int);
    final netProfit = grossProfit - totalExpenses;

    // Cash & Bank balances derived from inflows minus outflows
    final cashIn = _sumPayments('sales_payments', 'cash');
    final cashOut = _sumPayments('supplier_payments', 'cash') +
        _sumExpenses('cash');
    final bankIn = _sumPayments('sales_payments', 'bank') +
        _sumPayments('sales_payments', 'card') +
        _sumPayments('sales_payments', 'wallet');
    final bankOut = _sumPayments('supplier_payments', 'bank') +
        _sumPayments('supplier_payments', 'card') +
        _sumPayments('supplier_payments', 'wallet') +
        _sumExpenses('bank') +
        _sumExpenses('card') +
        _sumExpenses('wallet');

    return ProfitAndLossReport(
      grossSales: grossSales,
      salesReturns: salesReturns,
      netRevenue: netRevenue,
      cogs: cogs,
      grossProfit: grossProfit,
      totalExpenses: totalExpenses,
      netProfit: netProfit,
      cashBalance: cashIn - cashOut,
      bankBalance: bankIn - bankOut,
    );
  }

  Money _sumPayments(String table, String method) {
    final row = _db.db.select(
      'SELECT COALESCE(SUM(amount_minor), 0) AS amt FROM $table WHERE payment_method = ?;',
      [method],
    ).first;
    return Money(row['amt'] as int);
  }

  Money _sumExpenses(String method) {
    final row = _db.db.select(
      'SELECT COALESCE(SUM(amount_minor), 0) AS amt FROM expenses WHERE is_archived = 0 AND payment_method = ?;',
      [method],
    ).first;
    return Money(row['amt'] as int);
  }

  /// Last 7 days daily sales vs purchases for interactive dashboard chart.
  List<ChartPoint> getLast7DaysSalesVsPurchases() {
    final now = DateTime.now().toUtc();
    final points = <ChartPoint>[];
    for (var i = 6; i >= 0; i--) {
      final d = now.subtract(Duration(days: i));
      final start = DateTime.utc(d.year, d.month, d.day).toIso8601String();
      final end = DateTime.utc(d.year, d.month, d.day, 23, 59, 59).toIso8601String();
      final sMinor = _db.db.select(
        "SELECT COALESCE(SUM(grand_total_minor), 0) AS v FROM sales WHERE status = 'completed' AND sale_date >= ? AND sale_date <= ?;",
        [start, end],
      ).first['v'] as int;
      final pMinor = _db.db.select(
        "SELECT COALESCE(SUM(grand_total_minor), 0) AS v FROM purchases WHERE status = 'received' AND purchase_date >= ? AND purchase_date <= ?;",
        [start, end],
      ).first['v'] as int;

      points.add(
        ChartPoint(
          label: '${d.day}/${d.month}',
          sales: sMinor / 100.0,
          purchases: pMinor / 100.0,
        ),
      );
    }
    return points;
  }

  List<CategoryShare> getTopSellingCategories({int limit = 5}) {
    final rows = _db.db.select('''
      SELECT COALESCE(c.name, 'Uncategorized') AS cat_name,
             COALESCE(SUM(si.line_total_minor), 0) AS total_amt
      FROM sale_items si
      JOIN sales s ON s.id = si.sale_id
      JOIN products p ON p.id = si.product_id
      LEFT JOIN categories c ON c.id = p.category_id
      WHERE s.status = 'completed'
      GROUP BY cat_name
      ORDER BY total_amt DESC
      LIMIT ?;
      ''', [limit]);
    return rows
        .map(
          (r) => CategoryShare(
            name: r['cat_name'] as String,
            amount: Money(r['total_amt'] as int),
          ),
        )
        .toList();
  }

  List<CategoryShare> getPaymentMethodBreakdown() {
    final rows = _db.db.select('''
      SELECT payment_method, COALESCE(SUM(amount_minor), 0) AS total_amt
      FROM sales_payments
      GROUP BY payment_method
      ORDER BY total_amt DESC;
      ''');
    return rows
        .map(
          (r) => CategoryShare(
            name: (r['payment_method'] as String).toUpperCase(),
            amount: Money(r['total_amt'] as int),
          ),
        )
        .toList();
  }
}

final financialServiceProvider = Provider<FinancialService>((ref) {
  return FinancialService(ref.watch(appDatabaseProvider));
});
