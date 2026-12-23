import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/database/app_database.dart';
import '../../core/database/database_provider.dart';
import '../../core/errors/app_exception.dart';
import '../../core/utils/money.dart';
import 'audit_service.dart';

class SupplierRecord {
  const SupplierRecord({
    required this.id,
    required this.supplierCode,
    required this.name,
    this.companyName,
    this.phone,
    this.email,
    this.address,
    this.taxNumber,
    required this.openingBalance,
    required this.currentBalance,
    this.notes,
    required this.isArchived,
    required this.createdAt,
  });

  final int id;
  final String supplierCode;
  final String name;
  final String? companyName;
  final String? phone;
  final String? email;
  final String? address;
  final String? taxNumber;
  final Money openingBalance;
  final Money currentBalance;
  final String? notes;
  final bool isArchived;
  final String createdAt;
}

class SupplierLedgerEntry {
  const SupplierLedgerEntry({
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

class SupplierService {
  SupplierService(this._db, this._audit);

  final AppDatabase _db;
  final AuditService _audit;

  List<SupplierRecord> searchSuppliers({
    String? query,
    bool includeArchived = false,
  }) {
    final where = <String>[];
    final args = <Object?>[];

    if (!includeArchived) where.add('is_archived = 0');
    if (query != null && query.trim().isNotEmpty) {
      final q = '%${query.trim()}%';
      where.add('(name LIKE ? OR company_name LIKE ? OR supplier_code LIKE ? OR phone LIKE ?)');
      args.addAll([q, q, q, q]);
    }

    final whereSql = where.isEmpty ? '' : 'WHERE ${where.join(' AND ')}';
    final rows = _db.db.select(
      'SELECT * FROM suppliers $whereSql ORDER BY name ASC;',
      args,
    );
    return rows.map(_mapRow).toList();
  }

  SupplierRecord? getById(int id) {
    final rows = _db.db.select('SELECT * FROM suppliers WHERE id = ? LIMIT 1;', [id]);
    if (rows.isEmpty) return null;
    return _mapRow(rows.first);
  }

  int createSupplier({
    required String name,
    String? companyName,
    String? phone,
    String? email,
    String? address,
    String? taxNumber,
    Money openingBalance = Money.zero,
    String? notes,
    int? userId,
  }) {
    if (name.trim().isEmpty) {
      throw const ValidationException('Supplier name is required.');
    }
    final now = DateTime.now().toUtc().toIso8601String();
    final nextIdRows = _db.db.select('SELECT COALESCE(MAX(id), 0) + 1 AS nid FROM suppliers;');
    final code = 'SUP-${(nextIdRows.first['nid'] as int).toString().padLeft(4, '0')}';

    return _db.runInTransaction(() {
      _db.db.execute(
        '''
        INSERT INTO suppliers (
          supplier_code, name, company_name, phone, email, address, tax_number,
          opening_balance_minor, current_balance_minor, notes, created_at, updated_at
        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
        ''',
        [
          code,
          name.trim(),
          companyName?.trim(),
          phone?.trim(),
          email?.trim(),
          address?.trim(),
          taxNumber?.trim(),
          openingBalance.minorUnits,
          openingBalance.minorUnits,
          notes?.trim(),
          now,
          now,
        ],
      );
      final supplierId = _db.db.lastInsertRowId;

      if (!openingBalance.isZero) {
        _db.db.execute(
          '''
          INSERT INTO supplier_ledger (
            supplier_id, entry_type, debit_minor, credit_minor,
            running_balance_minor, notes, entry_date, created_by, created_at
          ) VALUES (?, 'opening', ?, 0, ?, 'Opening payable balance', ?, ?, ?);
          ''',
          [
            supplierId,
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
        action: 'SUPPLIER_CREATED',
        entityType: 'supplier',
        entityId: supplierId,
        summary: 'Created supplier "${name.trim()}" ($code)',
      );
      return supplierId;
    });
  }

  void updateSupplier({
    required int id,
    required String name,
    String? companyName,
    String? phone,
    String? email,
    String? address,
    String? taxNumber,
    String? notes,
    int? userId,
  }) {
    final existing = getById(id);
    if (existing == null) throw const NotFoundException('Supplier not found.');
    if (name.trim().isEmpty) {
      throw const ValidationException('Supplier name is required.');
    }
    final now = DateTime.now().toUtc().toIso8601String();
    _db.db.execute(
      '''
      UPDATE suppliers SET
        name = ?, company_name = ?, phone = ?, email = ?, address = ?,
        tax_number = ?, notes = ?, updated_at = ?
      WHERE id = ?;
      ''',
      [
        name.trim(),
        companyName?.trim(),
        phone?.trim(),
        email?.trim(),
        address?.trim(),
        taxNumber?.trim(),
        notes?.trim(),
        now,
        id,
      ],
    );
    _audit.log(
      userId: userId,
      action: 'SUPPLIER_UPDATED',
      entityType: 'supplier',
      entityId: id,
      summary: 'Updated supplier "${name.trim()}"',
    );
  }

  void archiveSupplier(int id, {int? userId}) {
    final existing = getById(id);
    if (existing == null) throw const NotFoundException('Supplier not found.');
    if (!existing.currentBalance.isZero) {
      throw const ValidationException(
        'Cannot archive supplier with a non-zero payable balance.',
      );
    }
    final now = DateTime.now().toUtc().toIso8601String();
    _db.db.execute(
      'UPDATE suppliers SET is_archived = 1, updated_at = ? WHERE id = ?;',
      [now, id],
    );
    _audit.log(
      userId: userId,
      action: 'SUPPLIER_ARCHIVED',
      entityType: 'supplier',
      entityId: id,
      summary: 'Archived supplier "${existing.name}"',
    );
  }

  List<SupplierLedgerEntry> getLedger(int supplierId) {
    final rows = _db.db.select(
      'SELECT * FROM supplier_ledger WHERE supplier_id = ? ORDER BY id DESC;',
      [supplierId],
    );
    return rows
        .map(
          (r) => SupplierLedgerEntry(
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

  SupplierRecord _mapRow(Map<String, Object?> r) {
    return SupplierRecord(
      id: r['id'] as int,
      supplierCode: r['supplier_code'] as String,
      name: r['name'] as String,
      companyName: r['company_name'] as String?,
      phone: r['phone'] as String?,
      email: r['email'] as String?,
      address: r['address'] as String?,
      taxNumber: r['tax_number'] as String?,
      openingBalance: Money(r['opening_balance_minor'] as int),
      currentBalance: Money(r['current_balance_minor'] as int),
      notes: r['notes'] as String?,
      isArchived: (r['is_archived'] as int) == 1,
      createdAt: r['created_at'] as String,
    );
  }
}

final supplierServiceProvider = Provider<SupplierService>((ref) {
  return SupplierService(
    ref.watch(appDatabaseProvider),
    ref.watch(auditServiceProvider),
  );
});
