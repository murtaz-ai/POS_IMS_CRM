import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../core/database/app_database.dart';
import '../../core/database/database_provider.dart';
import '../../core/errors/app_exception.dart';
import '../../core/utils/money.dart';
import 'audit_service.dart';
import 'inventory_service.dart';
import 'settings_service.dart';

class PurchaseOrderLineInput {
  const PurchaseOrderLineInput({
    required this.productId,
    required this.quantity,
    required this.unitCost,
    this.discount = Money.zero,
    this.tax = Money.zero,
    this.batchNumber,
    this.expiryDate,
  });

  final int productId;
  final int quantity;
  final Money unitCost;
  final Money discount;
  final Money tax;
  final String? batchNumber;
  final String? expiryDate;

  Money get lineTotal => (unitCost * quantity) - discount + tax;
}

class PurchaseOrderSummary {
  const PurchaseOrderSummary({
    required this.id,
    required this.poNumber,
    required this.supplierId,
    required this.supplierName,
    required this.orderDate,
    this.expectedDate,
    required this.status,
    required this.grandTotal,
  });

  final int id;
  final String poNumber;
  final int supplierId;
  final String supplierName;
  final String orderDate;
  final String? expectedDate;
  final String status;
  final Money grandTotal;
}

class PurchaseRecord {
  const PurchaseRecord({
    required this.id,
    required this.purchaseNumber,
    required this.supplierId,
    required this.supplierName,
    this.supplierInvoiceNo,
    required this.purchaseDate,
    required this.grandTotal,
    required this.paid,
    required this.due,
    required this.paymentStatus,
  });

  final int id;
  final String purchaseNumber;
  final int supplierId;
  final String supplierName;
  final String? supplierInvoiceNo;
  final String purchaseDate;
  final Money grandTotal;
  final Money paid;
  final Money due;
  final String paymentStatus;
}

class PurchaseService {
  PurchaseService(this._db, this._inventory, this._settings, this._audit);

  final AppDatabase _db;
  final InventoryService _inventory;
  final SettingsService _settings;
  final AuditService _audit;

  int createPurchaseOrder({
    required int supplierId,
    required List<PurchaseOrderLineInput> lines,
    String? expectedDate,
    String? notes,
    int? userId,
  }) {
    if (lines.isEmpty) {
      throw const ValidationException('Purchase order must have at least one item.');
    }
    var subtotal = Money.zero;
    var discountTotal = Money.zero;
    var taxTotal = Money.zero;
    for (final l in lines) {
      if (l.quantity <= 0) {
        throw const ValidationException('Order quantity must be positive.');
      }
      subtotal += l.unitCost * l.quantity;
      discountTotal += l.discount;
      taxTotal += l.tax;
    }
    final grandTotal = subtotal - discountTotal + taxTotal;
    final poNumber = _settings.nextSequenceNumber('po_prefix', 'purchase_orders', 'po_number');
    final now = DateTime.now().toUtc().toIso8601String();

    return _db.runInTransaction(() {
      _db.db.execute(
        '''
        INSERT INTO purchase_orders (
          po_number, supplier_id, order_date, expected_date, status,
          subtotal_minor, discount_minor, tax_minor, grand_total_minor, notes,
          created_by, created_at, updated_at
        ) VALUES (?, ?, ?, ?, 'pending', ?, ?, ?, ?, ?, ?, ?, ?);
        ''',
        [
          poNumber,
          supplierId,
          now,
          expectedDate,
          subtotal.minorUnits,
          discountTotal.minorUnits,
          taxTotal.minorUnits,
          grandTotal.minorUnits,
          notes?.trim(),
          userId,
          now,
          now,
        ],
      );
      final poId = _db.db.lastInsertRowId;

      for (final l in lines) {
        _db.db.execute(
          '''
          INSERT INTO purchase_order_items (
            purchase_order_id, product_id, quantity_ordered, unit_cost_minor,
            discount_minor, tax_minor, line_total_minor
          ) VALUES (?, ?, ?, ?, ?, ?, ?);
          ''',
          [
            poId,
            l.productId,
            l.quantity,
            l.unitCost.minorUnits,
            l.discount.minorUnits,
            l.tax.minorUnits,
            l.lineTotal.minorUnits,
          ],
        );
      }

      _audit.log(
        userId: userId,
        action: 'PO_CREATED',
        entityType: 'purchase_order',
        entityId: poId,
        summary: 'Created Purchase Order $poNumber (${grandTotal.format()})',
      );
      return poId;
    });
  }

  /// Receives purchased goods (either directly or against a Purchase Order),
  /// updates stock, computes Weighted Average Cost (WAC), and updates supplier ledger.
  int receivePurchase({
    required int supplierId,
    int? purchaseOrderId,
    String? supplierInvoiceNo,
    required List<PurchaseOrderLineInput> lines,
    Money paidNow = Money.zero,
    String paymentMethod = 'cash',
    String? notes,
    int? userId,
  }) {
    if (lines.isEmpty) {
      throw const ValidationException('Cannot receive an empty purchase.');
    }

    var subtotal = Money.zero;
    var discountTotal = Money.zero;
    var taxTotal = Money.zero;
    for (final l in lines) {
      if (l.quantity <= 0) {
        throw const ValidationException('Received quantity must be positive.');
      }
      subtotal += l.unitCost * l.quantity;
      discountTotal += l.discount;
      taxTotal += l.tax;
    }
    final grandTotal = subtotal - discountTotal + taxTotal;
    if (paidNow > grandTotal || paidNow.isNegative) {
      throw const ValidationException('Paid amount must be between 0 and grand total.');
    }

    final due = grandTotal - paidNow;
    final paymentStatus = due.isZero
        ? 'paid'
        : (paidNow.isZero ? 'unpaid' : 'partial');
    final purchaseNo = _settings.nextSequenceNumber(
      'purchase_prefix',
      'purchases',
      'purchase_number',
    );
    final now = DateTime.now().toUtc().toIso8601String();
    final costingMethod = _settings.costingMethod;

    return _db.runInTransaction(() {
      _db.db.execute(
        '''
        INSERT INTO purchases (
          purchase_number, purchase_order_id, supplier_id, supplier_invoice_no,
          purchase_date, subtotal_minor, discount_minor, tax_minor, grand_total_minor,
          paid_minor, due_minor, payment_status, status, notes, created_by, created_at
        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 'received', ?, ?, ?);
        ''',
        [
          purchaseNo,
          purchaseOrderId,
          supplierId,
          supplierInvoiceNo?.trim(),
          now,
          subtotal.minorUnits,
          discountTotal.minorUnits,
          taxTotal.minorUnits,
          grandTotal.minorUnits,
          paidNow.minorUnits,
          due.minorUnits,
          paymentStatus,
          notes?.trim(),
          userId,
          now,
        ],
      );
      final purchaseId = _db.db.lastInsertRowId;

      for (final l in lines) {
        final prodRow = _db.db.select(
          'SELECT current_stock, avg_cost_minor, purchase_price_minor FROM products WHERE id = ?;',
          [l.productId],
        ).first;
        final currentStock = prodRow['current_stock'] as int;
        final currentAvgMinor = prodRow['avg_cost_minor'] as int;

        int newAvgCostMinor = l.unitCost.minorUnits;
        if (costingMethod == 'wac' && currentStock > 0) {
          final totalQty = currentStock + l.quantity;
          final totalVal =
              (currentStock * currentAvgMinor) + (l.quantity * l.unitCost.minorUnits);
          newAvgCostMinor = (totalVal + (totalQty ~/ 2)) ~/ totalQty;
        }

        int? batchId;
        if (l.batchNumber != null && l.batchNumber!.trim().isNotEmpty) {
          _db.db.execute(
            '''
            INSERT INTO batches (product_id, location_id, batch_number, expiry_date, quantity_remaining, cost_minor, created_at)
            VALUES (?, 1, ?, ?, ?, ?, ?)
            ON CONFLICT(product_id, location_id, batch_number) DO UPDATE SET
              quantity_remaining = quantity_remaining + excluded.quantity_remaining,
              cost_minor = excluded.cost_minor;
            ''',
            [
              l.productId,
              l.batchNumber!.trim(),
              l.expiryDate,
              l.quantity,
              l.unitCost.minorUnits,
              now,
            ],
          );
          final bRow = _db.db.select(
            'SELECT id FROM batches WHERE product_id = ? AND location_id = 1 AND batch_number = ?;',
            [l.productId, l.batchNumber!.trim()],
          );
          batchId = bRow.first['id'] as int;
        }

        _db.db.execute(
          '''
          INSERT INTO purchase_items (
            purchase_id, product_id, batch_id, quantity, unit_cost_minor,
            discount_minor, tax_minor, line_total_minor
          ) VALUES (?, ?, ?, ?, ?, ?, ?, ?);
          ''',
          [
            purchaseId,
            l.productId,
            batchId,
            l.quantity,
            l.unitCost.minorUnits,
            l.discount.minorUnits,
            l.tax.minorUnits,
            l.lineTotal.minorUnits,
          ],
        );

        _db.db.execute(
          '''
          UPDATE products
          SET purchase_price_minor = ?, avg_cost_minor = ?, updated_at = ?
          WHERE id = ?;
          ''',
          [l.unitCost.minorUnits, newAvgCostMinor, now, l.productId],
        );

        _inventory.recordStockChange(
          productId: l.productId,
          quantityDelta: l.quantity,
          movementType: 'purchase',
          reason: 'Purchase $purchaseNo',
          unitCost: l.unitCost,
          referenceType: 'purchase',
          referenceId: purchaseId,
          batchId: batchId,
          userId: userId,
        );

        if (purchaseOrderId != null) {
          _db.db.execute(
            '''
            UPDATE purchase_order_items
            SET quantity_received = quantity_received + ?
            WHERE purchase_order_id = ? AND product_id = ?;
            ''',
            [l.quantity, purchaseOrderId, l.productId],
          );
        }
      }

      if (purchaseOrderId != null) {
        final poItems = _db.db.select(
          'SELECT quantity_ordered, quantity_received FROM purchase_order_items WHERE purchase_order_id = ?;',
          [purchaseOrderId],
        );
        final allReceived = poItems.every(
          (r) => (r['quantity_received'] as int) >= (r['quantity_ordered'] as int),
        );
        _db.db.execute(
          'UPDATE purchase_orders SET status = ?, updated_at = ? WHERE id = ?;',
          [allReceived ? 'received' : 'partially_received', now, purchaseOrderId],
        );
      }

      // Update supplier ledger
      final sup = _db.db.select(
        'SELECT current_balance_minor FROM suppliers WHERE id = ?;',
        [supplierId],
      ).first;
      final prevBal = sup['current_balance_minor'] as int;
      final afterPurchaseBal = prevBal + grandTotal.minorUnits;

      _db.db.execute(
        '''
        INSERT INTO supplier_ledger (
          supplier_id, entry_type, reference_type, reference_id,
          debit_minor, credit_minor, running_balance_minor, notes,
          entry_date, created_by, created_at
        ) VALUES (?, 'purchase', 'purchase', ?, ?, 0, ?, ?, ?, ?, ?);
        ''',
        [
          supplierId,
          purchaseId,
          grandTotal.minorUnits,
          afterPurchaseBal,
          'Purchase $purchaseNo',
          now,
          userId,
          now,
        ],
      );

      var finalBal = afterPurchaseBal;
      if (!paidNow.isZero) {
        finalBal = afterPurchaseBal - paidNow.minorUnits;
        final voucherNo = _settings.nextSequenceNumber(
          'voucher_prefix',
          'supplier_payments',
          'voucher_number',
        );
        _db.db.execute(
          '''
          INSERT INTO supplier_payments (
            voucher_number, supplier_id, purchase_id, payment_method,
            amount_minor, payment_date, idempotency_key, created_by, created_at
          ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?);
          ''',
          [
            voucherNo,
            supplierId,
            purchaseId,
            paymentMethod,
            paidNow.minorUnits,
            now,
            const Uuid().v4(),
            userId,
            now,
          ],
        );
        _db.db.execute(
          '''
          INSERT INTO supplier_ledger (
            supplier_id, entry_type, reference_type, reference_id,
            debit_minor, credit_minor, running_balance_minor, notes,
            entry_date, created_by, created_at
          ) VALUES (?, 'payment', 'purchase', ?, 0, ?, ?, ?, ?, ?, ?);
          ''',
          [
            supplierId,
            purchaseId,
            paidNow.minorUnits,
            finalBal,
            'Payment $voucherNo on $purchaseNo',
            now,
            userId,
            now,
          ],
        );
      }

      _db.db.execute(
        'UPDATE suppliers SET current_balance_minor = ?, updated_at = ? WHERE id = ?;',
        [finalBal, now, supplierId],
      );

      _audit.log(
        userId: userId,
        action: 'PURCHASE_RECEIVED',
        entityType: 'purchase',
        entityId: purchaseId,
        summary: 'Received purchase $purchaseNo (${grandTotal.format()})',
      );
      return purchaseId;
    });
  }

  List<PurchaseOrderSummary> listPurchaseOrders({String? status}) {
    final where = status != null && status.isNotEmpty ? 'WHERE po.status = ?' : '';
    final args = status != null && status.isNotEmpty ? [status] : <Object?>[];
    final rows = _db.db.select('''
      SELECT po.*, s.name AS supplier_name
      FROM purchase_orders po
      JOIN suppliers s ON s.id = po.supplier_id
      $where
      ORDER BY po.id DESC;
      ''', args);
    return rows
        .map(
          (r) => PurchaseOrderSummary(
            id: r['id'] as int,
            poNumber: r['po_number'] as String,
            supplierId: r['supplier_id'] as int,
            supplierName: r['supplier_name'] as String,
            orderDate: r['order_date'] as String,
            expectedDate: r['expected_date'] as String?,
            status: r['status'] as String,
            grandTotal: Money(r['grand_total_minor'] as int),
          ),
        )
        .toList();
  }

  List<PurchaseRecord> listPurchases({int? supplierId}) {
    final where = supplierId != null ? 'WHERE p.supplier_id = ?' : '';
    final args = supplierId != null ? [supplierId] : <Object?>[];
    final rows = _db.db.select('''
      SELECT p.*, s.name AS supplier_name
      FROM purchases p
      JOIN suppliers s ON s.id = p.supplier_id
      $where
      ORDER BY p.id DESC;
      ''', args);
    return rows
        .map(
          (r) => PurchaseRecord(
            id: r['id'] as int,
            purchaseNumber: r['purchase_number'] as String,
            supplierId: r['supplier_id'] as int,
            supplierName: r['supplier_name'] as String,
            supplierInvoiceNo: r['supplier_invoice_no'] as String?,
            purchaseDate: r['purchase_date'] as String,
            grandTotal: Money(r['grand_total_minor'] as int),
            paid: Money(r['paid_minor'] as int),
            due: Money(r['due_minor'] as int),
            paymentStatus: r['payment_status'] as String,
          ),
        )
        .toList();
  }
}

final purchaseServiceProvider = Provider<PurchaseService>((ref) {
  return PurchaseService(
    ref.watch(appDatabaseProvider),
    ref.watch(inventoryServiceProvider),
    ref.watch(settingsServiceProvider),
    ref.watch(auditServiceProvider),
  );
});
