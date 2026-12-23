import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../core/database/app_database.dart';
import '../../core/database/database_provider.dart';
import '../../core/errors/app_exception.dart';
import '../../core/utils/money.dart';
import 'audit_service.dart';
import 'settings_service.dart';

class PaymentHistoryItem {
  const PaymentHistoryItem({
    required this.id,
    required this.number,
    required this.partyName,
    this.documentNumber,
    required this.method,
    required this.amount,
    this.referenceNo,
    this.notes,
    required this.paymentDate,
  });

  final int id;
  final String number;
  final String partyName;
  final String? documentNumber;
  final String method;
  final Money amount;
  final String? referenceNo;
  final String? notes;
  final String paymentDate;
}

class PaymentService {
  PaymentService(this._db, this._settings, this._audit);

  final AppDatabase _db;
  final SettingsService _settings;
  final AuditService _audit;

  /// Records a customer payment (against a specific invoice or general account)
  /// with idempotency protection, updating invoice due & customer ledger.
  String receiveCustomerPayment({
    required int customerId,
    int? saleId,
    required Money amount,
    required String paymentMethod,
    String? referenceNo,
    String? notes,
    String? idempotencyKey,
    int? userId,
  }) {
    if (!amount.isPositive) {
      throw const ValidationException('Payment amount must be greater than zero.');
    }

    final idemKey = idempotencyKey ?? const Uuid().v4();
    final existing = _db.db.select(
      'SELECT receipt_number FROM sales_payments WHERE idempotency_key = ? LIMIT 1;',
      [idemKey],
    );
    if (existing.isNotEmpty) {
      return existing.first['receipt_number'] as String;
    }

    final custRows = _db.db.select(
      'SELECT id, name, is_walk_in, current_balance_minor FROM customers WHERE id = ? LIMIT 1;',
      [customerId],
    );
    if (custRows.isEmpty) throw const NotFoundException('Customer not found.');
    final cust = custRows.first;
    if ((cust['is_walk_in'] as int) == 1) {
      throw const ValidationException(
        'Cannot record standalone account payment for Walk-in Customer.',
      );
    }

    final receiptNo = _settings.nextSequenceNumber(
      'receipt_prefix',
      'sales_payments',
      'receipt_number',
    );
    final now = DateTime.now().toUtc().toIso8601String();

    _db.runInTransaction(() {
      if (saleId != null) {
        final sRows = _db.db.select(
          'SELECT id, invoice_number, paid_minor, due_minor, grand_total_minor FROM sales WHERE id = ? AND customer_id = ?;',
          [saleId, customerId],
        );
        if (sRows.isEmpty) {
          throw const NotFoundException('Invoice not found for this customer.');
        }
        final s = sRows.first;
        final due = s['due_minor'] as int;
        if (amount.minorUnits > due) {
          throw ValidationException(
            'Payment (${amount.format()}) exceeds invoice remaining due (${Money(due).format()}).',
          );
        }
        final newPaid = (s['paid_minor'] as int) + amount.minorUnits;
        final newDue = due - amount.minorUnits;
        final newStatus = newDue == 0 ? 'paid' : 'partial';
        _db.db.execute(
          'UPDATE sales SET paid_minor = ?, due_minor = ?, payment_status = ? WHERE id = ?;',
          [newPaid, newDue, newStatus, saleId],
        );
      }

      _db.db.execute(
        '''
        INSERT INTO sales_payments (
          receipt_number, sale_id, customer_id, payment_method, amount_minor,
          reference_no, notes, payment_date, idempotency_key, created_by, created_at
        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
        ''',
        [
          receiptNo,
          saleId,
          customerId,
          paymentMethod,
          amount.minorUnits,
          referenceNo?.trim(),
          notes?.trim(),
          now,
          idemKey,
          userId,
          now,
        ],
      );

      final prevBal = cust['current_balance_minor'] as int;
      final newBal = prevBal - amount.minorUnits;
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
        ) VALUES (?, 'payment', ?, ?, 0, ?, ?, ?, ?, ?, ?);
        ''',
        [
          customerId,
          saleId != null ? 'sale' : 'payment',
          saleId,
          amount.minorUnits,
          newBal,
          notes?.trim().isNotEmpty == true ? notes!.trim() : 'Receipt $receiptNo',
          now,
          userId,
          now,
        ],
      );

      _audit.log(
        userId: userId,
        action: 'CUSTOMER_PAYMENT_RECEIVED',
        entityType: 'customer',
        entityId: customerId,
        summary: 'Received ${amount.format()} from "${cust['name']}" ($receiptNo)',
      );
    });

    return receiptNo;
  }

  /// Records a supplier payment (against a purchase or general payable).
  String recordSupplierPayment({
    required int supplierId,
    int? purchaseId,
    required Money amount,
    required String paymentMethod,
    String? referenceNo,
    String? notes,
    String? idempotencyKey,
    int? userId,
  }) {
    if (!amount.isPositive) {
      throw const ValidationException('Payment amount must be greater than zero.');
    }

    final idemKey = idempotencyKey ?? const Uuid().v4();
    final existing = _db.db.select(
      'SELECT voucher_number FROM supplier_payments WHERE idempotency_key = ? LIMIT 1;',
      [idemKey],
    );
    if (existing.isNotEmpty) {
      return existing.first['voucher_number'] as String;
    }

    final supRows = _db.db.select(
      'SELECT id, name, current_balance_minor FROM suppliers WHERE id = ? LIMIT 1;',
      [supplierId],
    );
    if (supRows.isEmpty) throw const NotFoundException('Supplier not found.');
    final sup = supRows.first;

    final voucherNo = _settings.nextSequenceNumber(
      'voucher_prefix',
      'supplier_payments',
      'voucher_number',
    );
    final now = DateTime.now().toUtc().toIso8601String();

    _db.runInTransaction(() {
      if (purchaseId != null) {
        final pRows = _db.db.select(
          'SELECT id, paid_minor, due_minor FROM purchases WHERE id = ? AND supplier_id = ?;',
          [purchaseId, supplierId],
        );
        if (pRows.isEmpty) {
          throw const NotFoundException('Purchase not found for this supplier.');
        }
        final p = pRows.first;
        final due = p['due_minor'] as int;
        if (amount.minorUnits > due) {
          throw ValidationException(
            'Payment (${amount.format()}) exceeds purchase remaining due (${Money(due).format()}).',
          );
        }
        final newPaid = (p['paid_minor'] as int) + amount.minorUnits;
        final newDue = due - amount.minorUnits;
        final newStatus = newDue == 0 ? 'paid' : 'partial';
        _db.db.execute(
          'UPDATE purchases SET paid_minor = ?, due_minor = ?, payment_status = ? WHERE id = ?;',
          [newPaid, newDue, newStatus, purchaseId],
        );
      }

      _db.db.execute(
        '''
        INSERT INTO supplier_payments (
          voucher_number, supplier_id, purchase_id, payment_method, amount_minor,
          reference_no, notes, payment_date, idempotency_key, created_by, created_at
        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
        ''',
        [
          voucherNo,
          supplierId,
          purchaseId,
          paymentMethod,
          amount.minorUnits,
          referenceNo?.trim(),
          notes?.trim(),
          now,
          idemKey,
          userId,
          now,
        ],
      );

      final prevBal = sup['current_balance_minor'] as int;
      final newBal = prevBal - amount.minorUnits;
      _db.db.execute(
        'UPDATE suppliers SET current_balance_minor = ?, updated_at = ? WHERE id = ?;',
        [newBal, now, supplierId],
      );

      _db.db.execute(
        '''
        INSERT INTO supplier_ledger (
          supplier_id, entry_type, reference_type, reference_id,
          debit_minor, credit_minor, running_balance_minor, notes,
          entry_date, created_by, created_at
        ) VALUES (?, 'payment', ?, ?, 0, ?, ?, ?, ?, ?, ?);
        ''',
        [
          supplierId,
          purchaseId != null ? 'purchase' : 'payment',
          purchaseId,
          amount.minorUnits,
          newBal,
          notes?.trim().isNotEmpty == true ? notes!.trim() : 'Voucher $voucherNo',
          now,
          userId,
          now,
        ],
      );

      _audit.log(
        userId: userId,
        action: 'SUPPLIER_PAYMENT_MADE',
        entityType: 'supplier',
        entityId: supplierId,
        summary: 'Paid ${amount.format()} to "${sup['name']}" ($voucherNo)',
      );
    });

    return voucherNo;
  }

  List<PaymentHistoryItem> listCustomerPayments({int limit = 200}) {
    final rows = _db.db.select('''
      SELECT sp.*, c.name AS party_name, s.invoice_number AS doc_no
      FROM sales_payments sp
      JOIN customers c ON c.id = sp.customer_id
      LEFT JOIN sales s ON s.id = sp.sale_id
      ORDER BY sp.id DESC
      LIMIT ?;
      ''', [limit]);
    return rows
        .map(
          (r) => PaymentHistoryItem(
            id: r['id'] as int,
            number: r['receipt_number'] as String,
            partyName: r['party_name'] as String,
            documentNumber: r['doc_no'] as String?,
            method: r['payment_method'] as String,
            amount: Money(r['amount_minor'] as int),
            referenceNo: r['reference_no'] as String?,
            notes: r['notes'] as String?,
            paymentDate: r['payment_date'] as String,
          ),
        )
        .toList();
  }

  List<PaymentHistoryItem> listSupplierPayments({int limit = 200}) {
    final rows = _db.db.select('''
      SELECT sp.*, s.name AS party_name, p.purchase_number AS doc_no
      FROM supplier_payments sp
      JOIN suppliers s ON s.id = sp.supplier_id
      LEFT JOIN purchases p ON p.id = sp.purchase_id
      ORDER BY sp.id DESC
      LIMIT ?;
      ''', [limit]);
    return rows
        .map(
          (r) => PaymentHistoryItem(
            id: r['id'] as int,
            number: r['voucher_number'] as String,
            partyName: r['party_name'] as String,
            documentNumber: r['doc_no'] as String?,
            method: r['payment_method'] as String,
            amount: Money(r['amount_minor'] as int),
            referenceNo: r['reference_no'] as String?,
            notes: r['notes'] as String?,
            paymentDate: r['payment_date'] as String,
          ),
        )
        .toList();
  }
}

final paymentServiceProvider = Provider<PaymentService>((ref) {
  return PaymentService(
    ref.watch(appDatabaseProvider),
    ref.watch(settingsServiceProvider),
    ref.watch(auditServiceProvider),
  );
});
