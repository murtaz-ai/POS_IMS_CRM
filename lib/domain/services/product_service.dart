import 'package:csv/csv.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/database/app_database.dart';
import '../../core/database/database_provider.dart';
import '../../core/errors/app_exception.dart';
import '../../core/utils/money.dart';
import 'audit_service.dart';

class ProductRecord {
  const ProductRecord({
    required this.id,
    required this.name,
    required this.sku,
    this.primaryBarcode,
    this.categoryId,
    this.categoryName,
    this.brandId,
    this.brandName,
    required this.unitId,
    required this.unitName,
    this.description,
    required this.purchasePrice,
    required this.sellingPrice,
    required this.wholesalePrice,
    required this.avgCost,
    required this.taxRateBps,
    required this.openingStock,
    required this.currentStock,
    required this.minStockLevel,
    required this.trackBatches,
    required this.trackSerials,
    this.imagePath,
    required this.status,
    required this.isArchived,
    required this.createdAt,
  });

  final int id;
  final String name;
  final String sku;
  final String? primaryBarcode;
  final int? categoryId;
  final String? categoryName;
  final int? brandId;
  final String? brandName;
  final int unitId;
  final String unitName;
  final String? description;
  final Money purchasePrice;
  final Money sellingPrice;
  final Money wholesalePrice;
  final Money avgCost;
  final int taxRateBps;
  final int openingStock;
  final int currentStock;
  final int minStockLevel;
  final bool trackBatches;
  final bool trackSerials;
  final String? imagePath;
  final String status;
  final bool isArchived;
  final String createdAt;

  bool get isOutOfStock => currentStock <= 0;
  bool get isLowStock => currentStock > 0 && currentStock <= minStockLevel;
}

class LookupItem {
  const LookupItem({required this.id, required this.name, this.extra});
  final int id;
  final String name;
  final String? extra;
}

class ProductService {
  ProductService(this._db, this._audit);

  final AppDatabase _db;
  final AuditService _audit;

  List<LookupItem> listCategories() {
    final rows = _db.db.select(
      'SELECT id, name FROM categories WHERE is_archived = 0 ORDER BY name ASC;',
    );
    return rows
        .map((r) => LookupItem(id: r['id'] as int, name: r['name'] as String))
        .toList();
  }

  int createCategory(String name) {
    final clean = name.trim();
    if (clean.isEmpty) throw const ValidationException('Category name is required.');
    final now = DateTime.now().toUtc().toIso8601String();
    _db.db.execute(
      'INSERT INTO categories (name, created_at) VALUES (?, ?);',
      [clean, now],
    );
    return _db.db.lastInsertRowId;
  }

  List<LookupItem> listBrands() {
    final rows = _db.db.select(
      'SELECT id, name FROM brands WHERE is_archived = 0 ORDER BY name ASC;',
    );
    return rows
        .map((r) => LookupItem(id: r['id'] as int, name: r['name'] as String))
        .toList();
  }

  int createBrand(String name) {
    final clean = name.trim();
    if (clean.isEmpty) throw const ValidationException('Brand name is required.');
    final now = DateTime.now().toUtc().toIso8601String();
    _db.db.execute(
      'INSERT INTO brands (name, created_at) VALUES (?, ?);',
      [clean, now],
    );
    return _db.db.lastInsertRowId;
  }

  List<LookupItem> listUnits() {
    final rows = _db.db.select(
      'SELECT id, name, short_name FROM units WHERE is_archived = 0 ORDER BY name ASC;',
    );
    return rows
        .map(
          (r) => LookupItem(
            id: r['id'] as int,
            name: r['name'] as String,
            extra: r['short_name'] as String,
          ),
        )
        .toList();
  }

  List<ProductRecord> searchProducts({
    String? query,
    int? categoryId,
    bool includeArchived = false,
    bool lowStockOnly = false,
    bool outOfStockOnly = false,
  }) {
    final where = <String>[];
    final args = <Object?>[];

    if (!includeArchived) {
      where.add('p.is_archived = 0');
    }
    if (query != null && query.trim().isNotEmpty) {
      final q = '%${query.trim()}%';
      where.add(
        '(p.name LIKE ? OR p.sku LIKE ? OR p.primary_barcode LIKE ? OR EXISTS (SELECT 1 FROM product_barcodes pb WHERE pb.product_id = p.id AND pb.barcode LIKE ?))',
      );
      args.addAll([q, q, q, q]);
    }
    if (categoryId != null) {
      where.add('p.category_id = ?');
      args.add(categoryId);
    }
    if (lowStockOnly) {
      where.add('p.current_stock > 0 AND p.current_stock <= p.min_stock_level');
    }
    if (outOfStockOnly) {
      where.add('p.current_stock <= 0');
    }

    final whereSql = where.isEmpty ? '' : 'WHERE ${where.join(' AND ')}';
    final rows = _db.db.select('''
      SELECT p.*, c.name AS category_name, b.name AS brand_name, u.short_name AS unit_short
      FROM products p
      LEFT JOIN categories c ON c.id = p.category_id
      LEFT JOIN brands b ON b.id = p.brand_id
      JOIN units u ON u.id = p.unit_id
      $whereSql
      ORDER BY p.name ASC;
      ''', args);

    return rows.map(_mapRow).toList();
  }

  ProductRecord? findByBarcodeOrSku(String code) {
    final clean = code.trim();
    if (clean.isEmpty) return null;
    final rows = _db.db.select('''
      SELECT p.*, c.name AS category_name, b.name AS brand_name, u.short_name AS unit_short
      FROM products p
      LEFT JOIN categories c ON c.id = p.category_id
      LEFT JOIN brands b ON b.id = p.brand_id
      JOIN units u ON u.id = p.unit_id
      WHERE p.is_archived = 0 AND p.status = 'active'
        AND (p.primary_barcode = ? OR p.sku = ? OR EXISTS (
          SELECT 1 FROM product_barcodes pb WHERE pb.product_id = p.id AND pb.barcode = ?
        ))
      LIMIT 1;
      ''', [clean, clean, clean]);
    if (rows.isEmpty) return null;
    return _mapRow(rows.first);
  }

  ProductRecord? getById(int id) {
    final rows = _db.db.select('''
      SELECT p.*, c.name AS category_name, b.name AS brand_name, u.short_name AS unit_short
      FROM products p
      LEFT JOIN categories c ON c.id = p.category_id
      LEFT JOIN brands b ON b.id = p.brand_id
      JOIN units u ON u.id = p.unit_id
      WHERE p.id = ? LIMIT 1;
      ''', [id]);
    if (rows.isEmpty) return null;
    return _mapRow(rows.first);
  }

  int createProduct({
    required String name,
    required String sku,
    String? primaryBarcode,
    int? categoryId,
    int? brandId,
    required int unitId,
    String? description,
    required Money purchasePrice,
    required Money sellingPrice,
    Money? wholesalePrice,
    int taxRateBps = 0,
    int openingStock = 0,
    int minStockLevel = 5,
    bool trackBatches = false,
    bool trackSerials = false,
    String? imagePath,
    List<String> extraBarcodes = const [],
    int? userId,
  }) {
    if (name.trim().isEmpty) {
      throw const ValidationException('Product name is required.');
    }
    if (sku.trim().isEmpty) {
      throw const ValidationException('Product SKU is required.');
    }
    if (openingStock < 0) {
      throw const ValidationException('Opening stock cannot be negative.');
    }
    if (purchasePrice.isNegative || sellingPrice.isNegative) {
      throw const ValidationException('Prices cannot be negative.');
    }

    final now = DateTime.now().toUtc().toIso8601String();
    return _db.runInTransaction(() {
      try {
        _db.db.execute(
          '''
          INSERT INTO products (
            name, sku, primary_barcode, category_id, brand_id, unit_id, description,
            purchase_price_minor, selling_price_minor, wholesale_price_minor, avg_cost_minor,
            tax_rate_bps, opening_stock, current_stock, min_stock_level,
            track_batches, track_serials, image_path, status, created_at, updated_at
          ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 'active', ?, ?);
          ''',
          [
            name.trim(),
            sku.trim(),
            primaryBarcode?.trim().isEmpty == true ? null : primaryBarcode?.trim(),
            categoryId,
            brandId,
            unitId,
            description?.trim(),
            purchasePrice.minorUnits,
            sellingPrice.minorUnits,
            (wholesalePrice ?? sellingPrice).minorUnits,
            purchasePrice.minorUnits,
            taxRateBps,
            openingStock,
            openingStock,
            minStockLevel,
            trackBatches ? 1 : 0,
            trackSerials ? 1 : 0,
            imagePath,
            now,
            now,
          ],
        );
      } catch (e) {
        if (e.toString().contains('UNIQUE')) {
          throw DuplicateEntryException('SKU "${sku.trim()}" already exists.');
        }
        rethrow;
      }

      final productId = _db.db.lastInsertRowId;

      for (final bc in extraBarcodes.where((e) => e.trim().isNotEmpty)) {
        _db.db.execute(
          'INSERT INTO product_barcodes (product_id, barcode, unit_id, conversion_factor, created_at) VALUES (?, ?, ?, 1, ?);',
          [productId, bc.trim(), unitId, now],
        );
      }

      if (openingStock > 0) {
        _db.db.execute(
          '''
          INSERT INTO stock_movements (
            product_id, location_id, movement_type, quantity_delta, previous_qty,
            new_qty, unit_cost_minor, reference_type, reference_id, reason, created_by, created_at
          ) VALUES (?, 1, 'opening', ?, 0, ?, ?, 'product', ?, 'Opening stock on creation', ?, ?);
          ''',
          [
            productId,
            openingStock,
            openingStock,
            purchasePrice.minorUnits,
            productId,
            userId,
            now,
          ],
        );
      }

      _audit.log(
        userId: userId,
        action: 'PRODUCT_CREATED',
        entityType: 'product',
        entityId: productId,
        summary: 'Created product "${name.trim()}" (SKU: ${sku.trim()})',
      );

      return productId;
    });
  }

  void updateProduct({
    required int id,
    required String name,
    required String sku,
    String? primaryBarcode,
    int? categoryId,
    int? brandId,
    required int unitId,
    String? description,
    required Money purchasePrice,
    required Money sellingPrice,
    Money? wholesalePrice,
    int taxRateBps = 0,
    int minStockLevel = 5,
    String status = 'active',
    int? userId,
  }) {
    final existing = getById(id);
    if (existing == null) {
      throw const NotFoundException('Product not found.');
    }
    if (name.trim().isEmpty || sku.trim().isEmpty) {
      throw const ValidationException('Product name and SKU are required.');
    }
    final now = DateTime.now().toUtc().toIso8601String();

    _db.runInTransaction(() {
      _db.db.execute(
        '''
        UPDATE products SET
          name = ?, sku = ?, primary_barcode = ?, category_id = ?, brand_id = ?,
          unit_id = ?, description = ?, purchase_price_minor = ?, selling_price_minor = ?,
          wholesale_price_minor = ?, tax_rate_bps = ?, min_stock_level = ?,
          status = ?, updated_at = ?
        WHERE id = ?;
        ''',
        [
          name.trim(),
          sku.trim(),
          primaryBarcode?.trim().isEmpty == true ? null : primaryBarcode?.trim(),
          categoryId,
          brandId,
          unitId,
          description?.trim(),
          purchasePrice.minorUnits,
          sellingPrice.minorUnits,
          (wholesalePrice ?? sellingPrice).minorUnits,
          taxRateBps,
          minStockLevel,
          status,
          now,
          id,
        ],
      );

      if (existing.purchasePrice != purchasePrice ||
          existing.sellingPrice != sellingPrice) {
        _db.db.execute(
          '''
          INSERT INTO product_price_history (
            product_id, old_purchase_minor, new_purchase_minor,
            old_selling_minor, new_selling_minor, reason, changed_by, changed_at
          ) VALUES (?, ?, ?, ?, ?, 'Product edit', ?, ?);
          ''',
          [
            id,
            existing.purchasePrice.minorUnits,
            purchasePrice.minorUnits,
            existing.sellingPrice.minorUnits,
            sellingPrice.minorUnits,
            userId,
            now,
          ],
        );
        _audit.log(
          userId: userId,
          action: 'PRODUCT_PRICE_CHANGED',
          entityType: 'product',
          entityId: id,
          summary: 'Updated price for "${name.trim()}"',
          oldValues: {
            'purchase_price': existing.purchasePrice.toDecimalString(),
            'selling_price': existing.sellingPrice.toDecimalString(),
          },
          newValues: {
            'purchase_price': purchasePrice.toDecimalString(),
            'selling_price': sellingPrice.toDecimalString(),
          },
        );
      }
    });
  }

  void archiveProduct(int id, {int? userId}) {
    final now = DateTime.now().toUtc().toIso8601String();
    _db.db.execute(
      "UPDATE products SET is_archived = 1, status = 'inactive', updated_at = ? WHERE id = ?;",
      [now, id],
    );
    _audit.log(
      userId: userId,
      action: 'PRODUCT_ARCHIVED',
      entityType: 'product',
      entityId: id,
      summary: 'Archived product #$id',
    );
  }

  /// Exports all active products to CSV string.
  String exportProductsCsv() {
    final products = searchProducts();
    final rows = <List<dynamic>>[
      [
        'SKU',
        'Name',
        'Barcode',
        'Category',
        'Unit',
        'Purchase Price',
        'Selling Price',
        'Wholesale Price',
        'Current Stock',
        'Min Stock',
        'Status',
      ],
      ...products.map(
        (p) => [
          p.sku,
          p.name,
          p.primaryBarcode ?? '',
          p.categoryName ?? '',
          p.unitName,
          p.purchasePrice.toDecimalString(),
          p.sellingPrice.toDecimalString(),
          p.wholesalePrice.toDecimalString(),
          p.currentStock,
          p.minStockLevel,
          p.status,
        ],
      ),
    ];
    return const CsvEncoder().convert(rows);
  }

  /// Imports products from a CSV string with columns:
  /// `SKU, Name, Barcode, PurchasePrice, SellingPrice, OpeningStock, MinStock`
  int importProductsCsv(String csvContent, {int? userId}) {
    final rows = const CsvDecoder().convert(csvContent);
    if (rows.length <= 1) return 0;

    final units = listUnits();
    final defaultUnitId = units.first.id;
    var imported = 0;

    for (var i = 1; i < rows.length; i++) {
      final row = rows[i];
      if (row.length < 5) continue;
      final sku = row[0].toString().trim();
      final name = row[1].toString().trim();
      if (sku.isEmpty || name.isEmpty) continue;
      final barcode = row[2].toString().trim();
      final purchase = Money.tryParse(row[3].toString()) ?? Money.zero;
      final selling = Money.tryParse(row[4].toString()) ?? Money.zero;
      final stock = row.length > 5 ? (int.tryParse(row[5].toString()) ?? 0) : 0;
      final minStock = row.length > 6 ? (int.tryParse(row[6].toString()) ?? 5) : 5;

      createProduct(
        name: name,
        sku: sku,
        primaryBarcode: barcode.isEmpty ? null : barcode,
        unitId: defaultUnitId,
        purchasePrice: purchase,
        sellingPrice: selling,
        openingStock: stock,
        minStockLevel: minStock,
        userId: userId,
      );
      imported++;
    }
    return imported;
  }

  ProductRecord _mapRow(Map<String, Object?> r) {
    return ProductRecord(
      id: r['id'] as int,
      name: r['name'] as String,
      sku: r['sku'] as String,
      primaryBarcode: r['primary_barcode'] as String?,
      categoryId: r['category_id'] as int?,
      categoryName: r['category_name'] as String?,
      brandId: r['brand_id'] as int?,
      brandName: r['brand_name'] as String?,
      unitId: r['unit_id'] as int,
      unitName: r['unit_short'] as String,
      description: r['description'] as String?,
      purchasePrice: Money(r['purchase_price_minor'] as int),
      sellingPrice: Money(r['selling_price_minor'] as int),
      wholesalePrice: Money(r['wholesale_price_minor'] as int),
      avgCost: Money(r['avg_cost_minor'] as int),
      taxRateBps: r['tax_rate_bps'] as int,
      openingStock: r['opening_stock'] as int,
      currentStock: r['current_stock'] as int,
      minStockLevel: r['min_stock_level'] as int,
      trackBatches: (r['track_batches'] as int) == 1,
      trackSerials: (r['track_serials'] as int) == 1,
      imagePath: r['image_path'] as String?,
      status: r['status'] as String,
      isArchived: (r['is_archived'] as int) == 1,
      createdAt: r['created_at'] as String,
    );
  }
}

final productServiceProvider = Provider<ProductService>((ref) {
  return ProductService(
    ref.watch(appDatabaseProvider),
    ref.watch(auditServiceProvider),
  );
});
