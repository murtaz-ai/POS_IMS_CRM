import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/database/app_database.dart';
import '../../core/database/database_provider.dart';
import '../../core/errors/app_exception.dart';
import '../../core/utils/money.dart';
import 'audit_service.dart';

class CustomerRecord {
  const CustomerRecord({
    required this.id,
    required this.customerCode,
    required this.name,
    this.phone,
    this.email,
    this.address,
    this.category,
    this.notes,
    required this.openingBalance,
    required this.creditLimit,
    required this.currentBalance,
    required this.storeCredit,
    required this.isWalkIn,
    required this.isArchived,
    required this.createdAt,
  });

  final int id;
  final String customerCode;
  final String name;
  final String? phone;
  final String? email;
  final String? address;
  final String? category;
  final String? notes;
  final Money openingBalance;
  final Money creditLimit;
  final Money currentBalance;
  final Money storeCredit;
  final bool isWalkIn;
  final bool isArchived;
  final String createdAt;
}

class CustomerLedgerEntry {
  const CustomerLedgerEntry({
    required this.id,
    required this.entryType,
    this.referenceType,
    this.referenceId,
    required this.debit,
    required this.credit,
    required this.runningBalance,
    this.notes,
    required this.entryDate,
  });

  final int id;
  final String entryType;
  final String? referenceType;
  final int? referenceId;
  final Money debit;
  final Money credit;
  final Money runningBalance;
  final String? notes;
  final String entryDate;
}

class CustomerInvoiceSummary {
  const CustomerInvoiceSummary({
    required this.saleId,
    required this.invoiceNumber,
    required this.saleDate,
    required this.grandTotal,
    required this.paid,
    required this.due,
    required this.paymentStatus,
    required this.status,
  });

  final int saleId;
  final String invoiceNumber;
  final String saleDate;
  final Money grandTotal;
  final Money paid;
  final Money due;
  final String paymentStatus;
  final String status;
}

class FrequentProductSummary {
  const FrequentProductSummary({
    required this.productId,
    required this.productName,
    required this.sku,
    required this.totalQty,
    required this.totalSpent,
  });

  final int productId;
  final String productName;
  final String sku;
  final int totalQty;
  final Money totalSpent;
}

class CustomerFiveYearHistory {
  const CustomerFiveYearHistory({
    required this.customer,
    required this.totalPurchased,
    required this.totalPaid,
    required this.outstandingBalance,
    required this.invoiceCount,
    required this.averagePurchaseValue,
    this.lastPurchaseDate,
    required this.topProducts,
    required this.invoices,
  });

  final CustomerRecord customer;
  final Money totalPurchased;
  final Money totalPaid;
  final Money outstandingBalance;
  final int invoiceCount;
  final Money averagePurchaseValue;
  final String? lastPurchaseDate;
  final List<FrequentProductSummary> topProducts;
  final List<CustomerInvoiceSummary> invoices;
}

class CustomerService {
  CustomerService(this._db, this._audit);

  final AppDatabase _db;
  final AuditService _audit;

  CustomerRecord getWalkInCustomer() {
    final rows = _db.db.select(
      'SELECT * FROM customers WHERE is_walk_in = 1 LIMIT 1;',
    );
    if (rows.isEmpty) {
      throw const NotFoundException('Default Walk-in Customer record is missing.');
    }
    return _mapRow(rows.first);
  }

  List<CustomerRecord> searchCustomers({
    String? query,
    bool includeWalkIn = true,
    bool includeArchived = false,
  }) {
    final where = <String>[];
    final args = <Object?>[];

    if (!includeArchived) where.add('is_archived = 0');
    if (!includeWalkIn) where.add('is_walk_in = 0');
    if (query != null && query.trim().isNotEmpty) {
      final q = '%${query.trim()}%';
      where.add('(name LIKE ? OR customer_code LIKE ? OR phone LIKE ? OR email LIKE ?)');
      args.addAll([q, q, q, q]);
    }

    final whereSql = where.isEmpty ? '' : 'WHERE ${where.join(' AND ')}';
    final rows = _db.db.select(
      'SELECT * FROM customers $whereSql ORDER BY is_walk_in DESC, name ASC;',
      args,
    );
    return rows.map(_mapRow).toList();
  }

  CustomerRecord? getById(int id) {
    final rows = _db.db.select('SELECT * FROM customers WHERE id = ? LIMIT 1;', [id]);
    if (rows.isEmpty) return null;
    return _mapRow(rows.first);
  }

  int createCustomer({
    required String name,
    String? phone,
    String? email,
    String? address,
    String category = 'Regular',
    String? notes,
    Money openingBalance = Money.zero,
    Money creditLimit = Money.zero,
    int? userId,
  }) {
    if (name.trim().isEmpty) {
      throw const ValidationException('Customer name is required.');
    }
    final now = DateTime.now().toUtc().toIso8601String();
    final nextIdRows = _db.db.select('SELECT COALESCE(MAX(id), 0) + 1 AS nid FROM customers;');
    final code = 'CUST-${(nextIdRows.first['nid'] as int).toString().padLeft(4, '0')}';

    return _db.runInTransaction(() {
      _db.db.execute(
        '''
        INSERT INTO customers (
          customer_code, name, phone, email, address, category, notes,
          opening_balance_minor, credit_limit_minor, current_balance_minor,
          is_walk_in, created_at, updated_at
        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 0, ?, ?);
        ''',
        [
          code,
          name.trim(),
          phone?.trim(),
          email?.trim(),
          address?.trim(),
          category,
          notes?.trim(),
          openingBalance.minorUnits,
          creditLimit.minorUnits,
          openingBalance.minorUnits,
          now,
          now,
        ],
      );
      final customerId = _db.db.lastInsertRowId;

      if (!openingBalance.isZero) {
        _db.db.execute(
          '''
          INSERT INTO customer_ledger (
            customer_id, entry_type, debit_minor, credit_minor,
            running_balance_minor, notes, entry_date, created_by, created_at
          ) VALUES (?, 'opening', ?, 0, ?, 'Opening balance', ?, ?, ?);
          ''',
          [
            customerId,
            openingBalance.minorUnits,
            openingBalance.minorUnits,
            now,
            userId,
            now,
          ],
        );
      }

      _audit.log(
        userId: userId,
        action: 'CUSTOMER_CREATED',
        entityType: 'customer',
        entityId: customerId,
        summary: 'Created customer "${name.trim()}" ($code)',
      );
      return customerId;
    });
  }

  void updateCustomer({
    required int id,
    required String name,
    String? phone,
    String? email,
    String? address,
    String? category,
    String? notes,
    Money? creditLimit,
    int? userId,
  }) {
    final existing = getById(id);
    if (existing == null) throw const NotFoundException('Customer not found.');
    if (existing.isWalkIn) {
      throw const ValidationException('Walk-in Customer cannot be modified.');
    }
    if (name.trim().isEmpty) {
      throw const ValidationException('Customer name is required.');
    }
    final now = DateTime.now().toUtc().toIso8601String();
    _db.db.execute(
      '''
      UPDATE customers SET
        name = ?, phone = ?, email = ?, address = ?, category = ?,
        notes = ?, credit_limit_minor = ?, updated_at = ?
      WHERE id = ?;
      ''',
      [
        name.trim(),
        phone?.trim(),
        email?.trim(),
        address?.trim(),
        category ?? existing.category,
        notes?.trim(),
        (creditLimit ?? existing.creditLimit).minorUnits,
        now,
        id,
      ],
    );
    _audit.log(
      userId: userId,
      action: 'CUSTOMER_UPDATED',
      entityType: 'customer',
      entityId: id,
      summary: 'Updated customer "${name.trim()}"',
    );
  }

  void archiveCustomer(int id, {int? userId}) {
    final existing = getById(id);
    if (existing == null) throw const NotFoundException('Customer not found.');
    if (existing.isWalkIn) {
      throw const ValidationException('Walk-in Customer cannot be archived.');
    }
    if (!existing.currentBalance.isZero) {
      throw const ValidationException(
        'Cannot archive a customer with a non-zero outstanding balance.',
      );
    }
    final now = DateTime.now().toUtc().toIso8601String();
    _db.db.execute(
      'UPDATE customers SET is_archived = 1, updated_at = ? WHERE id = ?;',
      [now, id],
    );
    _audit.log(
      userId: userId,
      action: 'CUSTOMER_ARCHIVED',
      entityType: 'customer',
      entityId: id,
      summary: 'Archived customer "${existing.name}"',
    );
  }

  List<CustomerLedgerEntry> getLedger(int customerId) {
    final rows = _db.db.select(
      '''
      SELECT * FROM customer_ledger
      WHERE customer_id = ?
      ORDER BY id DESC;
      ''',
      [customerId],
    );
    return rows
        .map(
          (r) => CustomerLedgerEntry(
            id: r['id'] as int,
            entryType: r['entry_type'] as String,
            referenceType: r['reference_type'] as String?,
            referenceId: r['reference_id'] as int?,
            debit: Money(r['debit_minor'] as int),
            credit: Money(r['credit_minor'] as int),
            runningBalance: Money(r['running_balance_minor'] as int),
            notes: r['notes'] as String?,
            entryDate: r['entry_date'] as String,
          ),
        )
        .toList();
  }

  /// Queries complete customer purchase history for up to 5 years (or custom
  /// date range) directly from indexed `sales` and `sale_items`.
  CustomerFiveYearHistory getPurchaseHistory(
    int customerId, {
    DateTime? fromDate,
    DateTime? toDate,
  }) {
    final customer = getById(customerId);
    if (customer == null) throw const NotFoundException('Customer not found.');

    final effectiveFrom =
        (fromDate ?? DateTime.now().toUtc().subtract(const Duration(days: 365 * 5)))
            .toUtc()
            .toIso8601String();
    final effectiveTo =
        (toDate ?? DateTime.now().toUtc().add(const Duration(days: 1)))
            .toUtc()
            .toIso8601String();

    final aggRows = _db.db.select(
      '''
      SELECT
        COUNT(*) AS inv_count,
        COALESCE(SUM(grand_total_minor), 0) AS total_purchased,
        COALESCE(SUM(paid_minor), 0) AS total_paid,
        MAX(sale_date) AS last_purchase_date
      FROM sales
      WHERE customer_id = ?
        AND status = 'completed'
        AND sale_date >= ?
        AND sale_date <= ?;
      ''',
      [customerId, effectiveFrom, effectiveTo],
    );

    final agg = aggRows.first;
    final count = agg['inv_count'] as int;
    final totalPurchased = Money(agg['total_purchased'] as int);
    final totalPaid = Money(agg['total_paid'] as int);
    final avgMinor = count > 0 ? totalPurchased.minorUnits ~/ count : 0;

    final invRows = _db.db.select(
      '''
      SELECT id, invoice_number, sale_date, grand_total_minor, paid_minor, due_minor, payment_status, status
      FROM sales
      WHERE customer_id = ?
        AND sale_date >= ?
        AND sale_date <= ?
      ORDER BY sale_date DESC, id DESC;
      ''',
      [customerId, effectiveFrom, effectiveTo],
    );

    final invoices = invRows
        .map(
          (r) => CustomerInvoiceSummary(
            saleId: r['id'] as int,
            invoiceNumber: r['invoice_number'] as String,
            saleDate: r['sale_date'] as String,
            grandTotal: Money(r['grand_total_minor'] as int),
            paid: Money(r['paid_minor'] as int),
            due: Money(r['due_minor'] as int),
            paymentStatus: r['payment_status'] as String,
            status: r['status'] as String,
          ),
        )
        .toList();

    final topProdRows = _db.db.select(
      '''
      SELECT p.id AS product_id, p.name AS product_name, p.sku,
             SUM(si.quantity) AS total_qty,
             SUM(si.line_total_minor) AS total_spent
      FROM sale_items si
      JOIN sales s ON s.id = si.sale_id
      JOIN products p ON p.id = si.product_id
      WHERE s.customer_id = ?
        AND s.status = 'completed'
        AND s.sale_date >= ?
        AND s.sale_date <= ?
      GROUP BY p.id, p.name, p.sku
      ORDER BY total_qty DESC
      LIMIT 10;
      ''',
      [customerId, effectiveFrom, effectiveTo],
    );

    final topProducts = topProdRows
        .map(
          (r) => FrequentProductSummary(
            productId: r['product_id'] as int,
            productName: r['product_name'] as String,
            sku: r['sku'] as String,
            totalQty: r['total_qty'] as int,
            totalSpent: Money(r['total_spent'] as int),
          ),
        )
        .toList();

    return CustomerFiveYearHistory(
      customer: customer,
      totalPurchased: totalPurchased,
      totalPaid: totalPaid,
      outstandingBalance: customer.currentBalance,
      invoiceCount: count,
      averagePurchaseValue: Money(avgMinor),
      lastPurchaseDate: agg['last_purchase_date'] as String?,
      topProducts: topProducts,
      invoices: invoices,
    );
  }

  CustomerRecord _mapRow(Map<String, Object?> r) {
    return CustomerRecord(
      id: r['id'] as int,
      customerCode: r['customer_code'] as String,
      name: r['name'] as String,
      phone: r['phone'] as String?,
      email: r['email'] as String?,
      address: r['address'] as String?,
      category: r['category'] as String?,
      notes: r['notes'] as String?,
      openingBalance: Money(r['opening_balance_minor'] as int),
      creditLimit: Money(r['credit_limit_minor'] as int),
      currentBalance: Money(r['current_balance_minor'] as int),
      storeCredit: Money(r['store_credit_minor'] as int),
      isWalkIn: (r['is_walk_in'] as int) == 1,
      isArchived: (r['is_archived'] as int) == 1,
      createdAt: r['created_at'] as String,
    );
  }
}

final customerServiceProvider = Provider<CustomerService>((ref) {
  return CustomerService(
    ref.watch(appDatabaseProvider),
    ref.watch(auditServiceProvider),
  );
});
