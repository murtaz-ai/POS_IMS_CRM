import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/database/app_database.dart';
import '../../core/database/database_provider.dart';
import '../../core/errors/app_exception.dart';
import '../../core/utils/money.dart';
import 'audit_service.dart';
import 'product_service.dart';
import 'settings_service.dart';

class ExpenseRecord {
  const ExpenseRecord({
    required this.id,
    required this.expenseNumber,
    required this.categoryId,
    required this.categoryName,
    required this.description,
    required this.amount,
    required this.expenseDate,
    required this.paymentMethod,
    this.referenceNo,
    this.attachmentPath,
  });

  final int id;
  final String expenseNumber;
  final int categoryId;
  final String categoryName;
  final String description;
  final Money amount;
  final String expenseDate;
  final String paymentMethod;
  final String? referenceNo;
  final String? attachmentPath;
}

class ExpenseService {
  ExpenseService(this._db, this._settings, this._audit);

  final AppDatabase _db;
  final SettingsService _settings;
  final AuditService _audit;

  List<LookupItem> listCategories() {
    final rows = _db.db.select(
      'SELECT id, name FROM expense_categories WHERE is_archived = 0 ORDER BY name ASC;',
    );
    return rows
        .map((r) => LookupItem(id: r['id'] as int, name: r['name'] as String))
        .toList();
  }

  int addExpense({
    required int categoryId,
    required String description,
    required Money amount,
    required DateTime expenseDate,
    required String paymentMethod,
    String? referenceNo,
    String? attachmentPath,
    int? userId,
  }) {
    if (description.trim().isEmpty) {
      throw const ValidationException('Expense description is required.');
    }
    if (!amount.isPositive) {
      throw const ValidationException('Expense amount must be greater than zero.');
    }

    final expNo = _settings.nextSequenceNumber(
      'expense_prefix',
      'expenses',
      'expense_number',
    );
    final now = DateTime.now().toUtc().toIso8601String();

    return _db.runInTransaction(() {
      _db.db.execute(
        '''
        INSERT INTO expenses (
          expense_number, category_id, description, amount_minor,
          expense_date, payment_method, reference_no, attachment_path,
          created_by, created_at
        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
        ''',
        [
          expNo,
          categoryId,
          description.trim(),
          amount.minorUnits,
          expenseDate.toUtc().toIso8601String(),
          paymentMethod,
          referenceNo?.trim(),
          attachmentPath,
          userId,
          now,
        ],
      );
      final id = _db.db.lastInsertRowId;

      _audit.log(
        userId: userId,
        action: 'EXPENSE_CREATED',
        entityType: 'expense',
        entityId: id,
        summary: 'Recorded expense $expNo (${amount.format()}): ${description.trim()}',
      );
      return id;
    });
  }

  void archiveExpense(int id, {int? userId}) {
    _db.db.execute('UPDATE expenses SET is_archived = 1 WHERE id = ?;', [id]);
    _audit.log(
      userId: userId,
      action: 'EXPENSE_ARCHIVED',
      entityType: 'expense',
      entityId: id,
      summary: 'Archived expense #$id',
    );
  }

  List<ExpenseRecord> listExpenses({
    DateTime? fromDate,
    DateTime? toDate,
    int? categoryId,
  }) {
    final where = <String>['e.is_archived = 0'];
    final args = <Object?>[];

    if (fromDate != null) {
      where.add('e.expense_date >= ?');
      args.add(fromDate.toUtc().toIso8601String());
    }
    if (toDate != null) {
      where.add('e.expense_date <= ?');
      args.add(toDate.toUtc().toIso8601String());
    }
    if (categoryId != null) {
      where.add('e.category_id = ?');
      args.add(categoryId);
    }

    final rows = _db.db.select('''
      SELECT e.*, ec.name AS category_name
      FROM expenses e
      JOIN expense_categories ec ON ec.id = e.category_id
      WHERE ${where.join(' AND ')}
      ORDER BY e.expense_date DESC, e.id DESC;
      ''', args);

    return rows
        .map(
          (r) => ExpenseRecord(
            id: r['id'] as int,
            expenseNumber: r['expense_number'] as String,
            categoryId: r['category_id'] as int,
            categoryName: r['category_name'] as String,
            description: r['description'] as String,
            amount: Money(r['amount_minor'] as int),
            expenseDate: r['expense_date'] as String,
            paymentMethod: r['payment_method'] as String,
            referenceNo: r['reference_no'] as String?,
            attachmentPath: r['attachment_path'] as String?,
          ),
        )
        .toList();
  }
}

final expenseServiceProvider = Provider<ExpenseService>((ref) {
  return ExpenseService(
    ref.watch(appDatabaseProvider),
    ref.watch(settingsServiceProvider),
    ref.watch(auditServiceProvider),
  );
});
