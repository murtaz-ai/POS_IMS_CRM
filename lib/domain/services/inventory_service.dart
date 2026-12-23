import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/database/app_database.dart';
import '../../core/database/database_provider.dart';
import '../../core/errors/app_exception.dart';
import '../../core/utils/money.dart';
import 'audit_service.dart';
import 'settings_service.dart';

class StockMovementEntry {
  const StockMovementEntry({
    required this.id,
    required this.productId,
    required this.productName,
    required this.sku,
    required this.movementType,
    required this.quantityDelta,
    required this.previousQty,
    required this.newQty,
    required this.unitCost,
    this.referenceType,
    this.referenceId,
    required this.reason,
    required this.createdAt,
  });

  final int id;
  final int productId;
  final String productName;
  final String sku;
  final String movementType;
  final int quantityDelta;
  final int previousQty;
  final int newQty;
  final Money unitCost;
  final String? referenceType;
  final int? referenceId;
  final String reason;
  final String createdAt;
}

class BatchRecord {
  const BatchRecord({
    required this.id,
    required this.productId,
    required this.productName,
    required this.batchNumber,
    this.expiryDate,
    required this.quantityRemaining,
    required this.cost,
  });

  final int id;
  final int productId;
  final String productName;
  final String batchNumber;
  final String? expiryDate;
  final int quantityRemaining;
  final Money cost;
}

class InventoryService {
  InventoryService(this._db, this._audit, this._settings);

  final AppDatabase _db;
  final AuditService _audit;
  final SettingsService _settings;

  /// Adjusts stock inside an active or new transaction, always recording
  /// an immutable `stock_movements` entry. Never allows silent stock changes.
  void recordStockChange({
    required int productId,
    required int quantityDelta,
    required String movementType,
    required String reason,
    Money? unitCost,
    String? referenceType,
    int? referenceId,
    int locationId = 1,
    int? batchId,
    int? userId,
    bool allowNegativeOverride = false,
  }) {
    if (quantityDelta == 0) {
      throw const ValidationException('Quantity change cannot be zero.');
    }
    final rows = _db.db.select(
      'SELECT id, name, current_stock, avg_cost_minor FROM products WHERE id = ? LIMIT 1;',
      [productId],
    );
    if (rows.isEmpty) {
      throw NotFoundException('Product #$productId not found.');
    }

    final prod = rows.first;
    final prevQty = prod['current_stock'] as int;
    final newQty = prevQty + quantityDelta;
    final allowNeg = allowNegativeOverride || _settings.allowNegativeStock;

    if (newQty < 0 && !allowNeg) {
      throw InsufficientStockException(
        'Insufficient stock for "${prod['name']}": available $prevQty, requested ${quantityDelta.abs()}.',
        productId: productId,
        availableQty: prevQty,
        requestedQty: quantityDelta.abs(),
      );
    }

    final now = DateTime.now().toUtc().toIso8601String();
    final costMinor = unitCost?.minorUnits ?? (prod['avg_cost_minor'] as int);

    _db.db.execute(
      'UPDATE products SET current_stock = ?, updated_at = ? WHERE id = ?;',
      [newQty, now, productId],
    );

    _db.db.execute(
      '''
      INSERT INTO stock_movements (
        product_id, batch_id, location_id, movement_type, quantity_delta,
        previous_qty, new_qty, unit_cost_minor, reference_type, reference_id,
        reason, created_by, created_at
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
      ''',
      [
        productId,
        batchId,
        locationId,
        movementType,
        quantityDelta,
        prevQty,
        newQty,
        costMinor,
        referenceType,
        referenceId,
        reason,
        userId,
        now,
      ],
    );
  }

  /// Manual stock adjustment (increase, decrease, damaged, expired, reconciliation).
  void adjustStock({
    required int productId,
    required String adjustmentType,
    required int quantityDelta,
    required String reason,
    String? notes,
    int? userId,
  }) {
    if (reason.trim().isEmpty) {
      throw const ValidationException('Adjustment reason is required.');
    }
    if (quantityDelta == 0) {
      throw const ValidationException('Adjustment quantity cannot be zero.');
    }

    final adjNo = _settings.nextSequenceNumber(
      'adj_prefix',
      'stock_adjustments',
      'adjustment_number',
    );
    final now = DateTime.now().toUtc().toIso8601String();

    _db.runInTransaction(() {
      _db.db.execute(
        '''
        INSERT INTO stock_adjustments (
          adjustment_number, product_id, location_id, adjustment_type,
          quantity_delta, reason, notes, created_by, created_at
        ) VALUES (?, ?, 1, ?, ?, ?, ?, ?, ?);
        ''',
        [adjNo, productId, adjustmentType, quantityDelta, reason.trim(), notes?.trim(), userId, now],
      );
      final adjId = _db.db.lastInsertRowId;

      recordStockChange(
        productId: productId,
        quantityDelta: quantityDelta,
        movementType: 'adjustment',
        reason: '$adjustmentType: ${reason.trim()}',
        referenceType: 'stock_adjustment',
        referenceId: adjId,
        userId: userId,
      );

      _audit.log(
        userId: userId,
        action: 'STOCK_ADJUSTMENT',
        entityType: 'product',
        entityId: productId,
        summary: 'Stock adjustment $adjNo ($adjustmentType, delta: $quantityDelta): ${reason.trim()}',
      );
    });
  }

  List<StockMovementEntry> listMovements({
    int? productId,
    String? movementType,
    int limit = 200,
  }) {
    final where = <String>[];
    final args = <Object?>[];

    if (productId != null) {
      where.add('m.product_id = ?');
      args.add(productId);
    }
    if (movementType != null && movementType.isNotEmpty) {
      where.add('m.movement_type = ?');
      args.add(movementType);
    }
    final whereSql = where.isEmpty ? '' : 'WHERE ${where.join(' AND ')}';
    args.add(limit);

    final rows = _db.db.select('''
      SELECT m.*, p.name AS product_name, p.sku
      FROM stock_movements m
      JOIN products p ON p.id = m.product_id
      $whereSql
      ORDER BY m.id DESC
      LIMIT ?;
      ''', args);

    return rows
        .map(
          (r) => StockMovementEntry(
            id: r['id'] as int,
            productId: r['product_id'] as int,
            productName: r['product_name'] as String,
            sku: r['sku'] as String,
            movementType: r['movement_type'] as String,
            quantityDelta: r['quantity_delta'] as int,
            previousQty: r['previous_qty'] as int,
            newQty: r['new_qty'] as int,
            unitCost: Money(r['unit_cost_minor'] as int),
            referenceType: r['reference_type'] as String?,
            referenceId: r['reference_id'] as int?,
            reason: r['reason'] as String,
            createdAt: r['created_at'] as String,
          ),
        )
        .toList();
  }

  List<BatchRecord> listExpiringBatches({int daysAhead = 30}) {
    final cutoff = DateTime.now()
        .toUtc()
        .add(Duration(days: daysAhead))
        .toIso8601String();
    final rows = _db.db.select('''
      SELECT b.*, p.name AS product_name
      FROM batches b
      JOIN products p ON p.id = b.product_id
      WHERE b.quantity_remaining > 0 AND b.expiry_date IS NOT NULL AND b.expiry_date <= ?
      ORDER BY b.expiry_date ASC;
      ''', [cutoff]);

    return rows
        .map(
          (r) => BatchRecord(
            id: r['id'] as int,
            productId: r['product_id'] as int,
            productName: r['product_name'] as String,
            batchNumber: r['batch_number'] as String,
            expiryDate: r['expiry_date'] as String?,
            quantityRemaining: r['quantity_remaining'] as int,
            cost: Money(r['cost_minor'] as int),
          ),
        )
        .toList();
  }

  Money totalStockValuation() {
    final rows = _db.db.select('''
      SELECT COALESCE(SUM(current_stock * avg_cost_minor), 0) AS total_val
      FROM products
      WHERE is_archived = 0 AND current_stock > 0;
      ''');
    return Money(rows.first['total_val'] as int);
  }
}

final inventoryServiceProvider = Provider<InventoryService>((ref) {
  return InventoryService(
    ref.watch(appDatabaseProvider),
    ref.watch(auditServiceProvider),
    ref.watch(settingsServiceProvider),
  );
});
