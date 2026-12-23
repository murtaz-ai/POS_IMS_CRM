import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/database/app_database.dart';
import '../../core/database/database_provider.dart';
import '../../core/errors/app_exception.dart';
import '../../core/utils/money.dart';
import 'audit_service.dart';
import 'inventory_service.dart';
import 'settings_service.dart';

class ReturnLineInput {
  const ReturnLineInput({
    required this.productId,
    required this.quantity,
    required this.unitPrice,
    required this.unitCost,
    required this.disposition, // restock, damaged, expired
  });

  final int productId;
  final int quantity;
  final Money unitPrice;
  final Money unitCost;
  final String disposition;
}

class ReturnSummary {
  const ReturnSummary({
    required this.id,
    required this.returnNumber,
    required this.returnType,
    this.documentNumber,
    this.partyName,
    required this.returnDate,
    required this.totalAmount,
    required this.refundMethod,
    required this.reason,
  });

  final int id;
  final String returnNumber;
  final String returnType;
  final String? documentNumber;
  final String? partyName;
  final String returnDate;
  final Money totalAmount;
  final String refundMethod;
  final String reason;
}

class ReturnService {
  ReturnService(this._db, this._inventory, this._settings, this._audit);

  final AppDatabase _db;
  final InventoryService _inventory;
  final SettingsService _settings;
  final AuditService _audit;

  /// Processes a sales return (full or partial), restocking or quarantining
  /// items and updating customer balance / store credit.
  int processSalesReturn({
    required int saleId,
    required List<ReturnLineInput> items,
    required String refundMethod, // cash, bank, store_credit, balance_adjustment
    required String reason,
    int? userId,
  }) {
    if (items.isEmpty) {
      throw const ValidationException('Select at least one item to return.');
    }
    if (reason.trim().isEmpty) {
      throw const ValidationException('Return reason is required.');
    }

    final saleRows = _db.db.select(
      'SELECT id, invoice_number, customer_id, status FROM sales WHERE id = ? LIMIT 1;',
      [saleId],
    );
    if (saleRows.isEmpty) throw const NotFoundException('Original sale not found.');
    final sale = saleRows.first;
    if (sale['status'] == 'voided') {
      throw const ValidationException('Cannot return items from a voided invoice.');
    }

    final customerId = sale['customer_id'] as int;
    final invoiceNo = sale['invoice_number'] as String;

    var totalRefund = Money.zero;
    for (final item in items) {
      if (item.quantity <= 0) {
        throw const ValidationException('Return quantity must be greater than zero.');
      }
      final soldRow = _db.db.select(
        'SELECT COALESCE(SUM(quantity), 0) AS qty FROM sale_items WHERE sale_id = ? AND product_id = ?;',
        [saleId, item.productId],
      ).first;
      final soldQty = soldRow['qty'] as int;

      final prevReturnedRow = _db.db.select(
        '''
        SELECT COALESCE(SUM(ri.quantity), 0) AS qty
        FROM return_items ri
        JOIN returns r ON r.id = ri.return_id
        WHERE r.sale_id = ? AND r.return_type = 'sales_return' AND r.status = 'completed' AND ri.product_id = ?;
        ''',
        [saleId, item.productId],
      ).first;
      final alreadyReturned = prevReturnedRow['qty'] as int;

      if (item.quantity > (soldQty - alreadyReturned)) {
        throw ValidationException(
          'Return quantity (${item.quantity}) exceeds returnable quantity (${soldQty - alreadyReturned}).',
        );
      }

      totalRefund += item.unitPrice * item.quantity;
    }

    final returnNo = _settings.nextSequenceNumber('return_prefix', 'returns', 'return_number');
    final now = DateTime.now().toUtc().toIso8601String();

    return _db.runInTransaction(() {
      _db.db.execute(
        '''
        INSERT INTO returns (
          return_number, return_type, sale_id, customer_id, return_date,
          total_amount_minor, refund_method, reason, status, created_by, created_at
        ) VALUES (?, 'sales_return', ?, ?, ?, ?, ?, ?, 'completed', ?, ?);
        ''',
        [
          returnNo,
          saleId,
          customerId,
          now,
          totalRefund.minorUnits,
          refundMethod,
          reason.trim(),
          userId,
          now,
        ],
      );
      final returnId = _db.db.lastInsertRowId;

      for (final item in items) {
        final lineTotal = item.unitPrice * item.quantity;
        _db.db.execute(
          '''
          INSERT INTO return_items (
            return_id, product_id, quantity, unit_price_minor,
            unit_cost_minor, line_total_minor, disposition
          ) VALUES (?, ?, ?, ?, ?, ?, ?);
          ''',
          [
            returnId,
            item.productId,
            item.quantity,
            item.unitPrice.minorUnits,
            item.unitCost.minorUnits,
            lineTotal.minorUnits,
            item.disposition,
          ],
        );

        if (item.disposition == 'restock') {
          _inventory.recordStockChange(
            productId: item.productId,
            quantityDelta: item.quantity,
            movementType: 'return_in',
            reason: 'Sales Return $returnNo ($invoiceNo)',
            unitCost: item.unitCost,
            referenceType: 'return',
            referenceId: returnId,
            userId: userId,
          );
        }
      }

      final cust = _db.db.select(
        'SELECT is_walk_in, current_balance_minor, store_credit_minor FROM customers WHERE id = ?;',
        [customerId],
      ).first;

      if ((cust['is_walk_in'] as int) == 0) {
        if (refundMethod == 'store_credit') {
          final newCredit = (cust['store_credit_minor'] as int) + totalRefund.minorUnits;
          _db.db.execute(
            'UPDATE customers SET store_credit_minor = ?, updated_at = ? WHERE id = ?;',
            [newCredit, now, customerId],
          );
        } else if (refundMethod == 'balance_adjustment') {
          final prevBal = cust['current_balance_minor'] as int;
          final newBal = prevBal - totalRefund.minorUnits;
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
            ) VALUES (?, 'return', 'return', ?, 0, ?, ?, ?, ?, ?, ?);
            ''',
            [
              customerId,
              returnId,
              totalRefund.minorUnits,
              newBal,
              'Sales Return $returnNo ($invoiceNo)',
              now,
              userId,
              now,
            ],
          );
        }
      }

      _audit.log(
        userId: userId,
        action: 'SALES_RETURN_PROCESSED',
        entityType: 'return',
        entityId: returnId,
        summary: 'Processed sales return $returnNo for $invoiceNo (${totalRefund.format()}, $refundMethod)',
      );
      return returnId;
    });
  }

  List<ReturnSummary> listReturns() {
    final rows = _db.db.select('''
      SELECT r.*, s.invoice_number, p.purchase_number,
             COALESCE(c.name, sup.name) AS party_name
      FROM returns r
      LEFT JOIN sales s ON s.id = r.sale_id
      LEFT JOIN purchases p ON p.id = r.purchase_id
      LEFT JOIN customers c ON c.id = r.customer_id
      LEFT JOIN suppliers sup ON sup.id = r.supplier_id
      ORDER BY r.id DESC;
      ''');

    return rows
        .map(
          (r) => ReturnSummary(
            id: r['id'] as int,
            returnNumber: r['return_number'] as String,
            returnType: r['return_type'] as String,
            documentNumber:
                (r['invoice_number'] ?? r['purchase_number']) as String?,
            partyName: r['party_name'] as String?,
            returnDate: r['return_date'] as String,
            totalAmount: Money(r['total_amount_minor'] as int),
            refundMethod: r['refund_method'] as String,
            reason: r['reason'] as String,
          ),
        )
        .toList();
  }
}

final returnServiceProvider = Provider<ReturnService>((ref) {
  return ReturnService(
    ref.watch(appDatabaseProvider),
    ref.watch(inventoryServiceProvider),
    ref.watch(settingsServiceProvider),
    ref.watch(auditServiceProvider),
  );
});
