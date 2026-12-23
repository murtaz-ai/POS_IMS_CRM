import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../core/database/app_database.dart';
import '../../core/database/database_provider.dart';
import '../../core/errors/app_exception.dart';
import '../../core/utils/money.dart';
import 'audit_service.dart';
import 'inventory_service.dart';
import 'settings_service.dart';

class PosCartLine {
  const PosCartLine({
    required this.productId,
    required this.productName,
    required this.sku,
    required this.quantity,
    required this.unitPrice,
    required this.unitCost,
    this.discount = Money.zero,
    this.taxRateBps = 0,
  });

  final int productId;
  final String productName;
  final String sku;
  final int quantity;
  final Money unitPrice;
  final Money unitCost;
  final Money discount;
  final int taxRateBps;

  Money get grossAmount => unitPrice * quantity;

  Money get netBeforeTax {
    final v = grossAmount - discount;
    return v.isNegative ? Money.zero : v;
  }

  Money get taxAmount => netBeforeTax.percentBps(taxRateBps);

  Money get lineTotal => netBeforeTax + taxAmount;

  Map<String, dynamic> toJson() => {
        'productId': productId,
        'productName': productName,
        'sku': sku,
        'quantity': quantity,
        'unitPriceMinor': unitPrice.minorUnits,
        'unitCostMinor': unitCost.minorUnits,
        'discountMinor': discount.minorUnits,
        'taxRateBps': taxRateBps,
      };

  factory PosCartLine.fromJson(Map<String, dynamic> j) => PosCartLine(
        productId: j['productId'] as int,
        productName: j['productName'] as String,
        sku: j['sku'] as String,
        quantity: j['quantity'] as int,
        unitPrice: Money(j['unitPriceMinor'] as int),
        unitCost: Money(j['unitCostMinor'] as int),
        discount: Money(j['discountMinor'] as int),
        taxRateBps: j['taxRateBps'] as int,
      );
}

class PaymentSplit {
  const PaymentSplit({
    required this.method,
    required this.amount,
    this.referenceNo,
  });

  final String method; // cash, bank, card, wallet, store_credit
  final Money amount;
  final String? referenceNo;
}

class CompletedSaleResult {
  const CompletedSaleResult({
    required this.saleId,
    required this.invoiceNumber,
    required this.grandTotal,
    required this.paid,
    required this.due,
    required this.cogs,
    required this.paymentStatus,
  });

  final int saleId;
  final String invoiceNumber;
  final Money grandTotal;
  final Money paid;
  final Money due;
  final Money cogs;
  final String paymentStatus;
}

class HeldSaleRecord {
  const HeldSaleRecord({
    required this.id,
    required this.holdCode,
    this.customerId,
    required this.lines,
    this.notes,
    required this.createdAt,
  });

  final int id;
  final String holdCode;
  final int? customerId;
  final List<PosCartLine> lines;
  final String? notes;
  final String createdAt;
}

class PosCheckoutService {
  PosCheckoutService(
    this._db,
    this._inventory,
    this._settings,
    this._audit,
  );

  final AppDatabase _db;
  final InventoryService _inventory;
  final SettingsService _settings;
  final AuditService _audit;

  /// Atomically completes a POS sale:
  /// 1. Validates cart, quantities, and customer credit rules.
  /// 2. Enforces idempotency to prevent duplicate transaction processing.
  /// 3. Deducts stock and writes `stock_movements`.
  /// 4. Inserts `sales`, `sale_items`, and `sales_payments`.
  /// 5. Updates `customers.current_balance_minor` and `customer_ledger` for credit/due sales.
  CompletedSaleResult completeSale({
    required int customerId,
    required List<PosCartLine> lines,
    Money invoiceDiscount = Money.zero,
    List<PaymentSplit> payments = const [],
    bool allowCreditOverride = false,
    String? notes,
    String? idempotencyKey,
    int? userId,
  }) {
    if (lines.isEmpty) {
      throw const ValidationException('Cart cannot be empty.');
    }
    if (invoiceDiscount.isNegative) {
      throw const ValidationException('Invoice discount cannot be negative.');
    }

    final idemKey = idempotencyKey ?? const Uuid().v4();

    // Check idempotency before starting
    final existingSale = _db.db.select(
      'SELECT id, invoice_number, grand_total_minor, paid_minor, due_minor, cogs_minor, payment_status FROM sales WHERE idempotency_key = ? LIMIT 1;',
      [idemKey],
    );
    if (existingSale.isNotEmpty) {
      final r = existingSale.first;
      return CompletedSaleResult(
        saleId: r['id'] as int,
        invoiceNumber: r['invoice_number'] as String,
        grandTotal: Money(r['grand_total_minor'] as int),
        paid: Money(r['paid_minor'] as int),
        due: Money(r['due_minor'] as int),
        cogs: Money(r['cogs_minor'] as int),
        paymentStatus: r['payment_status'] as String,
      );
    }

    var subtotal = Money.zero;
    var itemDiscountTotal = Money.zero;
    var taxTotal = Money.zero;
    var cogsTotal = Money.zero;

    for (final line in lines) {
      if (line.quantity <= 0) {
        throw ValidationException(
          'Quantity for "${line.productName}" must be greater than zero.',
        );
      }
      if (line.discount.isNegative || line.discount > line.grossAmount) {
        throw ValidationException(
          'Invalid discount on "${line.productName}".',
        );
      }
      subtotal += line.grossAmount;
      itemDiscountTotal += line.discount;
      taxTotal += line.taxAmount;
      cogsTotal += line.unitCost * line.quantity;
    }

    final afterItemDiscounts = subtotal - itemDiscountTotal + taxTotal;
    if (invoiceDiscount > afterItemDiscounts) {
      throw const ValidationException(
        'Invoice discount cannot exceed the sale total.',
      );
    }
    final grandTotal = afterItemDiscounts - invoiceDiscount;

    var paidTotal = Money.zero;
    for (final p in payments) {
      if (p.amount.isNegative) {
        throw const ValidationException('Payment amount cannot be negative.');
      }
      paidTotal += p.amount;
    }

    // Cap applied payment at grandTotal (cash change is returned to customer)
    final appliedPaid = paidTotal > grandTotal ? grandTotal : paidTotal;
    final due = grandTotal - appliedPaid;

    final String paymentStatus;
    if (due.isZero) {
      paymentStatus = 'paid';
    } else if (appliedPaid.isZero) {
      paymentStatus = 'credit';
    } else {
      paymentStatus = 'partial';
    }

    final custRows = _db.db.select(
      'SELECT id, name, is_walk_in, credit_limit_minor, current_balance_minor FROM customers WHERE id = ? LIMIT 1;',
      [customerId],
    );
    if (custRows.isEmpty) {
      throw const NotFoundException('Selected customer does not exist.');
    }
    final cust = custRows.first;
    final isWalkIn = (cust['is_walk_in'] as int) == 1;

    if (isWalkIn && !due.isZero) {
      throw const ValidationException(
        'Walk-in customers must pay in full. Select a registered customer for credit sales.',
      );
    }

    if (!due.isZero) {
      final creditLimit = Money(cust['credit_limit_minor'] as int);
      final currentBal = Money(cust['current_balance_minor'] as int);
      if (!creditLimit.isZero && (currentBal + due) > creditLimit) {
        final mode = _settings.creditLimitMode;
        if (mode == 'block' || !allowCreditOverride) {
          throw CreditLimitExceededException(
            'Credit limit (${creditLimit.format()}) exceeded for "${cust['name']}".',
          );
        }
      }
    }

    final invoiceNumber = _settings.nextSequenceNumber(
      'invoice_prefix',
      'sales',
      'invoice_number',
    );
    final now = DateTime.now().toUtc().toIso8601String();

    return _db.runInTransaction(() {
      _db.db.execute(
        '''
        INSERT INTO sales (
          invoice_number, customer_id, sale_date, subtotal_minor,
          item_discount_minor, invoice_discount_minor, tax_minor,
          grand_total_minor, paid_minor, due_minor, cogs_minor,
          payment_status, status, notes, idempotency_key, created_by, created_at
        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 'completed', ?, ?, ?, ?);
        ''',
        [
          invoiceNumber,
          customerId,
          now,
          subtotal.minorUnits,
          itemDiscountTotal.minorUnits,
          invoiceDiscount.minorUnits,
          taxTotal.minorUnits,
          grandTotal.minorUnits,
          appliedPaid.minorUnits,
          due.minorUnits,
          cogsTotal.minorUnits,
          paymentStatus,
          notes?.trim(),
          idemKey,
          userId,
          now,
        ],
      );
      final saleId = _db.db.lastInsertRowId;

      for (final line in lines) {
        _db.db.execute(
          '''
          INSERT INTO sale_items (
            sale_id, product_id, quantity, unit_price_minor,
            unit_cost_minor, discount_minor, tax_minor, line_total_minor
          ) VALUES (?, ?, ?, ?, ?, ?, ?, ?);
          ''',
          [
            saleId,
            line.productId,
            line.quantity,
            line.unitPrice.minorUnits,
            line.unitCost.minorUnits,
            line.discount.minorUnits,
            line.taxAmount.minorUnits,
            line.lineTotal.minorUnits,
          ],
        );

        _inventory.recordStockChange(
          productId: line.productId,
          quantityDelta: -line.quantity,
          movementType: 'sale',
          reason: 'Sale $invoiceNumber',
          unitCost: line.unitCost,
          referenceType: 'sale',
          referenceId: saleId,
          userId: userId,
        );
      }

      var remainingToApply = appliedPaid.minorUnits;
      for (final split in payments) {
        if (split.amount.isZero || remainingToApply <= 0) continue;
        final applyMinor = split.amount.minorUnits > remainingToApply
            ? remainingToApply
            : split.amount.minorUnits;
        remainingToApply -= applyMinor;

        final receiptNo = _settings.nextSequenceNumber(
          'receipt_prefix',
          'sales_payments',
          'receipt_number',
        );
        _db.db.execute(
          '''
          INSERT INTO sales_payments (
            receipt_number, sale_id, customer_id, payment_method,
            amount_minor, reference_no, payment_date, idempotency_key, created_by, created_at
          ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
          ''',
          [
            receiptNo,
            saleId,
            customerId,
            split.method,
            applyMinor,
            split.referenceNo,
            now,
            const Uuid().v4(),
            userId,
            now,
          ],
        );
      }

      // Update customer ledger if registered customer has credit/due
      if (!isWalkIn) {
        final prevBal = cust['current_balance_minor'] as int;
        final afterSaleBal = prevBal + grandTotal.minorUnits;
        _db.db.execute(
          '''
          INSERT INTO customer_ledger (
            customer_id, entry_type, reference_type, reference_id,
            debit_minor, credit_minor, running_balance_minor, notes,
            entry_date, created_by, created_at
          ) VALUES (?, 'sale', 'sale', ?, ?, 0, ?, ?, ?, ?, ?);
          ''',
          [
            customerId,
            saleId,
            grandTotal.minorUnits,
            afterSaleBal,
            'Invoice $invoiceNumber',
            now,
            userId,
            now,
          ],
        );

        var finalBal = afterSaleBal;
        if (!appliedPaid.isZero) {
          finalBal = afterSaleBal - appliedPaid.minorUnits;
          _db.db.execute(
            '''
            INSERT INTO customer_ledger (
              customer_id, entry_type, reference_type, reference_id,
              debit_minor, credit_minor, running_balance_minor, notes,
              entry_date, created_by, created_at
            ) VALUES (?, 'payment', 'sale', ?, 0, ?, ?, ?, ?, ?, ?);
            ''',
            [
              customerId,
              saleId,
              appliedPaid.minorUnits,
              finalBal,
              'Payment on $invoiceNumber',
              now,
              userId,
              now,
            ],
          );
        }

        _db.db.execute(
          'UPDATE customers SET current_balance_minor = ?, updated_at = ? WHERE id = ?;',
          [finalBal, now, customerId],
        );
      }

      _audit.log(
        userId: userId,
        action: 'SALE_COMPLETED',
        entityType: 'sale',
        entityId: saleId,
        summary: 'Completed sale $invoiceNumber (Total: ${grandTotal.format()}, Paid: ${appliedPaid.format()})',
      );

      return CompletedSaleResult(
        saleId: saleId,
        invoiceNumber: invoiceNumber,
        grandTotal: grandTotal,
        paid: appliedPaid,
        due: due,
        cogs: cogsTotal,
        paymentStatus: paymentStatus,
      );
    });
  }

  /// Parks the current cart as a held sale.
  int holdSale({
    int? customerId,
    required List<PosCartLine> lines,
    String? notes,
    int? userId,
  }) {
    if (lines.isEmpty) {
      throw const ValidationException('Cannot hold an empty cart.');
    }
    final now = DateTime.now().toUtc().toIso8601String();
    final holdCode = 'HOLD-${DateTime.now().millisecondsSinceEpoch % 100000}';
    _db.db.execute(
      '''
      INSERT INTO held_sales (hold_code, customer_id, cart_json, notes, created_by, created_at)
      VALUES (?, ?, ?, ?, ?, ?);
      ''',
      [
        holdCode,
        customerId,
        jsonEncode(lines.map((l) => l.toJson()).toList()),
        notes?.trim(),
        userId,
        now,
      ],
    );
    return _db.db.lastInsertRowId;
  }

  List<HeldSaleRecord> listHeldSales() {
    final rows = _db.db.select('SELECT * FROM held_sales ORDER BY id DESC;');
    return rows.map((r) {
      final decoded = jsonDecode(r['cart_json'] as String) as List<dynamic>;
      return HeldSaleRecord(
        id: r['id'] as int,
        holdCode: r['hold_code'] as String,
        customerId: r['customer_id'] as int?,
        lines: decoded
            .map((e) => PosCartLine.fromJson(e as Map<String, dynamic>))
            .toList(),
        notes: r['notes'] as String?,
        createdAt: r['created_at'] as String,
      );
    }).toList();
  }

  void deleteHeldSale(int id) {
    _db.db.execute('DELETE FROM held_sales WHERE id = ?;', [id]);
  }

  /// Voids a completed sale, restoring inventory and reversing customer due balance.
  void voidSale(int saleId, {required String reason, int? userId}) {
    if (reason.trim().isEmpty) {
      throw const ValidationException('Void reason is required.');
    }
    final rows = _db.db.select('SELECT * FROM sales WHERE id = ? LIMIT 1;', [saleId]);
    if (rows.isEmpty) throw const NotFoundException('Sale not found.');
    final sale = rows.first;
    if (sale['status'] == 'voided') {
      throw const ValidationException('Sale is already voided.');
    }

    final now = DateTime.now().toUtc().toIso8601String();
    final invoiceNo = sale['invoice_number'] as String;
    final customerId = sale['customer_id'] as int;
    final dueMinor = sale['due_minor'] as int;

    _db.runInTransaction(() {
      _db.db.execute(
        "UPDATE sales SET status = 'voided' WHERE id = ?;",
        [saleId],
      );

      final items = _db.db.select(
        'SELECT product_id, quantity, unit_cost_minor FROM sale_items WHERE sale_id = ?;',
        [saleId],
      );
      for (final item in items) {
        _inventory.recordStockChange(
          productId: item['product_id'] as int,
          quantityDelta: item['quantity'] as int,
          movementType: 'void_reversal',
          reason: 'Voided $invoiceNo: ${reason.trim()}',
          unitCost: Money(item['unit_cost_minor'] as int),
          referenceType: 'sale',
          referenceId: saleId,
          userId: userId,
        );
      }

      if (dueMinor > 0) {
        final cust = _db.db.select(
          'SELECT current_balance_minor, is_walk_in FROM customers WHERE id = ?;',
          [customerId],
        ).first;
        if ((cust['is_walk_in'] as int) == 0) {
          final prevBal = cust['current_balance_minor'] as int;
          final newBal = prevBal - dueMinor;
          _db.db.execute(
            'UPDATE customers SET current_balance_minor = ?, updated_at = ? WHERE id = ?;',
            [newBal, now, customerId],
          );
          _db.db.execute(
            '''
            INSERT INTO customer_ledger (
              customer_id, entry_type, reference_type, reference_id,
              debit_minor, credit_minor, running_balance_minor, notes,
              entry_date, created_by, created_at
            ) VALUES (?, 'adjustment', 'sale', ?, 0, ?, ?, ?, ?, ?, ?);
            ''',
            [
              customerId,
              saleId,
              dueMinor,
              newBal,
              'Void reversal for $invoiceNo',
              now,
              userId,
              now,
            ],
          );
        }
      }

      _audit.log(
        userId: userId,
        action: 'SALE_VOIDED',
        entityType: 'sale',
        entityId: saleId,
        summary: 'Voided invoice $invoiceNo: ${reason.trim()}',
      );
    });
  }
}

final posCheckoutServiceProvider = Provider<PosCheckoutService>((ref) {
  return PosCheckoutService(
    ref.watch(appDatabaseProvider),
    ref.watch(inventoryServiceProvider),
    ref.watch(settingsServiceProvider),
    ref.watch(auditServiceProvider),
  );
});
