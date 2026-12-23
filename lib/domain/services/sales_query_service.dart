import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/database/app_database.dart';
import '../../core/database/database_provider.dart';
import '../../core/errors/app_exception.dart';
import '../../core/utils/money.dart';

class SaleDetailItem {
  const SaleDetailItem({
    required this.productId,
    required this.productName,
    required this.sku,
    required this.quantity,
    required this.unitPrice,
    required this.unitCost,
    required this.discount,
    required this.tax,
    required this.lineTotal,
  });

  final int productId;
  final String productName;
  final String sku;
  final int quantity;
  final Money unitPrice;
  final Money unitCost;
  final Money discount;
  final Money tax;
  final Money lineTotal;
}

class SalePaymentDetail {
  const SalePaymentDetail({
    required this.receiptNumber,
    required this.method,
    required this.amount,
    required this.paymentDate,
  });

  final String receiptNumber;
  final String method;
  final Money amount;
  final String paymentDate;
}

class SaleDetail {
  const SaleDetail({
    required this.id,
    required this.invoiceNumber,
    required this.customerId,
    required this.customerName,
    this.customerPhone,
    required this.saleDate,
    required this.subtotal,
    required this.itemDiscount,
    required this.invoiceDiscount,
    required this.tax,
    required this.grandTotal,
    required this.paid,
    required this.due,
    required this.cogs,
    required this.paymentStatus,
    required this.status,
    required this.items,
    required this.payments,
  });

  final int id;
  final String invoiceNumber;
  final int customerId;
  final String customerName;
  final String? customerPhone;
  final String saleDate;
  final Money subtotal;
  final Money itemDiscount;
  final Money invoiceDiscount;
  final Money tax;
  final Money grandTotal;
  final Money paid;
  final Money due;
  final Money cogs;
  final String paymentStatus;
  final String status;
  final List<SaleDetailItem> items;
  final List<SalePaymentDetail> payments;
}

class SalesQueryService {
  SalesQueryService(this._db);

  final AppDatabase _db;

  List<SaleDetail> listSales({
    String? query,
    DateTime? fromDate,
    DateTime? toDate,
    String? paymentStatus,
    int limit = 150,
  }) {
    final where = <String>[];
    final args = <Object?>[];

    if (query != null && query.trim().isNotEmpty) {
      final q = '%${query.trim()}%';
      where.add('(s.invoice_number LIKE ? OR c.name LIKE ? OR c.phone LIKE ?)');
      args.addAll([q, q, q]);
    }
    if (fromDate != null) {
      where.add('s.sale_date >= ?');
      args.add(fromDate.toUtc().toIso8601String());
    }
    if (toDate != null) {
      where.add('s.sale_date <= ?');
      args.add(toDate.toUtc().toIso8601String());
    }
    if (paymentStatus != null && paymentStatus.isNotEmpty) {
      where.add('s.payment_status = ?');
      args.add(paymentStatus);
    }

    final whereSql = where.isEmpty ? '' : 'WHERE ${where.join(' AND ')}';
    args.add(limit);

    final rows = _db.db.select('''
      SELECT s.*, c.name AS customer_name, c.phone AS customer_phone
      FROM sales s
      JOIN customers c ON c.id = s.customer_id
      $whereSql
      ORDER BY s.id DESC
      LIMIT ?;
      ''', args);

    return rows
        .map(
          (r) => SaleDetail(
            id: r['id'] as int,
            invoiceNumber: r['invoice_number'] as String,
            customerId: r['customer_id'] as int,
            customerName: r['customer_name'] as String,
            customerPhone: r['customer_phone'] as String?,
            saleDate: r['sale_date'] as String,
            subtotal: Money(r['subtotal_minor'] as int),
            itemDiscount: Money(r['item_discount_minor'] as int),
            invoiceDiscount: Money(r['invoice_discount_minor'] as int),
            tax: Money(r['tax_minor'] as int),
            grandTotal: Money(r['grand_total_minor'] as int),
            paid: Money(r['paid_minor'] as int),
            due: Money(r['due_minor'] as int),
            cogs: Money(r['cogs_minor'] as int),
            paymentStatus: r['payment_status'] as String,
            status: r['status'] as String,
            items: const [],
            payments: const [],
          ),
        )
        .toList();
  }

  SaleDetail getSaleDetail(int saleId) {
    final rows = _db.db.select('''
      SELECT s.*, c.name AS customer_name, c.phone AS customer_phone
      FROM sales s
      JOIN customers c ON c.id = s.customer_id
      WHERE s.id = ? LIMIT 1;
      ''', [saleId]);
    if (rows.isEmpty) throw const NotFoundException('Invoice not found.');
    final r = rows.first;

    final itemRows = _db.db.select('''
      SELECT si.*, p.name AS product_name, p.sku
      FROM sale_items si
      JOIN products p ON p.id = si.product_id
      WHERE si.sale_id = ?;
      ''', [saleId]);

    final payRows = _db.db.select('''
      SELECT receipt_number, payment_method, amount_minor, payment_date
      FROM sales_payments
      WHERE sale_id = ?
      ORDER BY id ASC;
      ''', [saleId]);

    return SaleDetail(
      id: r['id'] as int,
      invoiceNumber: r['invoice_number'] as String,
      customerId: r['customer_id'] as int,
      customerName: r['customer_name'] as String,
      customerPhone: r['customer_phone'] as String?,
      saleDate: r['sale_date'] as String,
      subtotal: Money(r['subtotal_minor'] as int),
      itemDiscount: Money(r['item_discount_minor'] as int),
      invoiceDiscount: Money(r['invoice_discount_minor'] as int),
      tax: Money(r['tax_minor'] as int),
      grandTotal: Money(r['grand_total_minor'] as int),
      paid: Money(r['paid_minor'] as int),
      due: Money(r['due_minor'] as int),
      cogs: Money(r['cogs_minor'] as int),
      paymentStatus: r['payment_status'] as String,
      status: r['status'] as String,
      items: itemRows
          .map(
            (i) => SaleDetailItem(
              productId: i['product_id'] as int,
              productName: i['product_name'] as String,
              sku: i['sku'] as String,
              quantity: i['quantity'] as int,
              unitPrice: Money(i['unit_price_minor'] as int),
              unitCost: Money(i['unit_cost_minor'] as int),
              discount: Money(i['discount_minor'] as int),
              tax: Money(i['tax_minor'] as int),
              lineTotal: Money(i['line_total_minor'] as int),
            ),
          )
          .toList(),
      payments: payRows
          .map(
            (p) => SalePaymentDetail(
              receiptNumber: p['receipt_number'] as String,
              method: p['payment_method'] as String,
              amount: Money(p['amount_minor'] as int),
              paymentDate: p['payment_date'] as String,
            ),
          )
          .toList(),
    );
  }
}

final salesQueryServiceProvider = Provider<SalesQueryService>((ref) {
  return SalesQueryService(ref.watch(appDatabaseProvider));
});
