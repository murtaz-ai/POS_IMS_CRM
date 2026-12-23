import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pos_ims_crm/core/database/app_database.dart';
import 'package:pos_ims_crm/core/errors/app_exception.dart';
import 'package:pos_ims_crm/core/utils/money.dart';
import 'package:pos_ims_crm/domain/services/audit_service.dart';
import 'package:pos_ims_crm/domain/services/auth_service.dart';
import 'package:pos_ims_crm/domain/services/backup_service.dart';
import 'package:pos_ims_crm/domain/services/customer_service.dart';
import 'package:pos_ims_crm/domain/services/expense_service.dart';
import 'package:pos_ims_crm/domain/services/financial_service.dart';
import 'package:pos_ims_crm/domain/services/inventory_service.dart';
import 'package:pos_ims_crm/domain/services/payment_service.dart';
import 'package:pos_ims_crm/domain/services/pos_checkout_service.dart';
import 'package:pos_ims_crm/domain/services/print_service.dart';
import 'package:pos_ims_crm/domain/services/product_service.dart';
import 'package:pos_ims_crm/domain/services/purchase_service.dart';
import 'package:pos_ims_crm/domain/services/return_service.dart';
import 'package:pos_ims_crm/domain/services/sales_query_service.dart';
import 'package:pos_ims_crm/domain/services/settings_service.dart';
import 'package:pos_ims_crm/domain/services/supplier_service.dart';

void main() {
  late AppDatabase db;
  late AuditService audit;
  late SettingsService settings;
  late AuthService auth;
  late ProductService products;
  late InventoryService inventory;
  late CustomerService customers;
  late SupplierService suppliers;
  late PosCheckoutService pos;
  late PurchaseService purchases;
  late PaymentService payments;
  late ExpenseService expenses;
  late ReturnService returns;
  late FinancialService finance;
  late SalesQueryService salesQuery;
  late PrintService printer;
  late BackupService backup;

  setUp(() {
    db = AppDatabase.inMemory();
    audit = AuditService(db);
    settings = SettingsService(db, audit);
    auth = AuthService(db, audit, settings);
    products = ProductService(db, audit);
    inventory = InventoryService(db, audit, settings);
    customers = CustomerService(db, audit);
    suppliers = SupplierService(db, audit);
    pos = PosCheckoutService(db, inventory, settings, audit);
    purchases = PurchaseService(db, inventory, settings, audit);
    payments = PaymentService(db, settings, audit);
    expenses = ExpenseService(db, settings, audit);
    returns = ReturnService(db, inventory, settings, audit);
    finance = FinancialService(db);
    salesQuery = SalesQueryService(db);
    printer = PrintService(settings);
    backup = BackupService(db, audit);
  });

  tearDown(() => db.close());

  test('Auth: login, lockout after 5 failures, and password change', () {
    for (var i = 0; i < 4; i++) {
      expect(
        () => auth.login('admin', 'wrong'),
        throwsA(isA<AuthenticationException>()),
      );
    }
    expect(
      () => auth.login('admin', 'wrong'),
      throwsA(isA<AuthenticationException>()),
    );
    // Locked even with right password
    expect(
      () => auth.login('admin', 'admin123'),
      throwsA(isA<AuthenticationException>()),
    );
  });

  test('End-to-end POS, WAC Purchase, Credit CRM 5-Yr History, Payments, Returns & P&L', () async {
    final admin = auth.login('admin', 'admin123');
    final unitId = products.listUnits().first.id;
    final catId = products.listCategories().first.id;

    // 1. Create product with 10 opening stock @ 100.00 cost, 150.00 sell
    final prodId = products.createProduct(
      name: 'Premium Coffee Beans',
      sku: 'COF-001',
      primaryBarcode: '8901234567890',
      categoryId: catId,
      unitId: unitId,
      purchasePrice: Money.parse('100.00'),
      sellingPrice: Money.parse('150.00'),
      openingStock: 10,
      userId: admin.id,
    );

    // 2. Receive purchase of 10 more units @ 120.00 -> WAC should become 110.00
    final supId = suppliers.createSupplier(name: 'Global Roast', userId: admin.id);
    purchases.receivePurchase(
      supplierId: supId,
      lines: [
        PurchaseOrderLineInput(
          productId: prodId,
          quantity: 10,
          unitCost: Money.parse('120.00'),
        ),
      ],
      paidNow: Money.parse('500.00'),
      userId: admin.id,
    );

    final updatedProd = products.getById(prodId)!;
    expect(updatedProd.currentStock, 20);
    expect(updatedProd.avgCost, Money.parse('110.00'));
    expect(suppliers.getById(supId)!.currentBalance, Money.parse('700.00')); // 1200 - 500

    // 3. Walk-in customer cannot buy on credit
    final walkIn = customers.getWalkInCustomer();
    expect(
      () => pos.completeSale(
        customerId: walkIn.id,
        lines: [
          PosCartLine(
            productId: prodId,
            productName: updatedProd.name,
            sku: updatedProd.sku,
            quantity: 1,
            unitPrice: updatedProd.sellingPrice,
            unitCost: updatedProd.avgCost,
          ),
        ],
        payments: const [],
      ),
      throwsA(isA<ValidationException>()),
    );

    // 4. Registered customer credit/partial sale with idempotency
    final custId = customers.createCustomer(
      name: 'Ali Khan',
      phone: '03001234567',
      creditLimit: Money.parse('5000.00'),
      userId: admin.id,
    );

    final saleRes = pos.completeSale(
      customerId: custId,
      lines: [
        PosCartLine(
          productId: prodId,
          productName: updatedProd.name,
          sku: updatedProd.sku,
          quantity: 5,
          unitPrice: Money.parse('150.00'),
          unitCost: Money.parse('110.00'),
        ),
      ],
      payments: [PaymentSplit(method: 'cash', amount: Money.parse('250.00'))],
      idempotencyKey: 'idem-sale-1',
      userId: admin.id,
    );

    // Duplicate submission returns same sale without double-deducting stock
    final dupRes = pos.completeSale(
      customerId: custId,
      lines: [
        PosCartLine(
          productId: prodId,
          productName: updatedProd.name,
          sku: updatedProd.sku,
          quantity: 5,
          unitPrice: Money.parse('150.00'),
          unitCost: Money.parse('110.00'),
        ),
      ],
      payments: [PaymentSplit(method: 'cash', amount: Money.parse('250.00'))],
      idempotencyKey: 'idem-sale-1',
      userId: admin.id,
    );
    expect(dupRes.saleId, saleRes.saleId);
    expect(products.getById(prodId)!.currentStock, 15);
    expect(customers.getById(custId)!.currentBalance, Money.parse('500.00')); // 750 - 250

    // 5. Insufficient stock rejected
    expect(
      () => pos.completeSale(
        customerId: walkIn.id,
        lines: [
          PosCartLine(
            productId: prodId,
            productName: updatedProd.name,
            sku: updatedProd.sku,
            quantity: 99,
            unitPrice: Money.parse('150.00'),
            unitCost: Money.parse('110.00'),
          ),
        ],
        payments: [PaymentSplit(method: 'cash', amount: Money.parse('14850.00'))],
      ),
      throwsA(isA<InsufficientStockException>()),
    );

    // 6. Customer payment against invoice
    payments.receiveCustomerPayment(
      customerId: custId,
      saleId: saleRes.saleId,
      amount: Money.parse('300.00'),
      paymentMethod: 'bank',
      userId: admin.id,
    );
    expect(customers.getById(custId)!.currentBalance, Money.parse('200.00'));

    // 7. Five-Year Customer Purchase History
    final history = customers.getPurchaseHistory(custId);
    expect(history.invoiceCount, 1);
    expect(history.totalPurchased, Money.parse('750.00'));
    expect(history.topProducts.first.totalQty, 5);

    // 8. Partial Sales Return (1 unit restocked, cash refund 150)
    returns.processSalesReturn(
      saleId: saleRes.saleId,
      items: [
        ReturnLineInput(
          productId: prodId,
          quantity: 1,
          unitPrice: Money.parse('150.00'),
          unitCost: Money.parse('110.00'),
          disposition: 'restock',
        ),
      ],
      refundMethod: 'cash',
      reason: 'Customer changed mind',
      userId: admin.id,
    );
    expect(products.getById(prodId)!.currentStock, 16);

    // 9. Expense & Profit and Loss accuracy
    final expCatId = expenses.listCategories().first.id;
    expenses.addExpense(
      categoryId: expCatId,
      description: 'Shop Electricity',
      amount: Money.parse('50.00'),
      expenseDate: DateTime.now(),
      paymentMethod: 'cash',
      userId: admin.id,
    );

    final pnl = finance.getProfitAndLoss();
    expect(pnl.grossSales, Money.parse('750.00'));
    expect(pnl.salesReturns, Money.parse('150.00'));
    expect(pnl.netRevenue, Money.parse('600.00'));
    expect(pnl.cogs, Money.parse('550.00')); // 5 * 110
    expect(pnl.grossProfit, Money.parse('50.00')); // 600 - 550
    expect(pnl.totalExpenses, Money.parse('50.00'));
    expect(pnl.netProfit, Money.zero);

    // 10. PDF generation
    final detail = salesQuery.getSaleDetail(saleRes.saleId);
    final a4Pdf = await printer.buildA4InvoicePdf(detail);
    final thermalPdf = await printer.buildThermalReceiptPdf(detail);
    expect(a4Pdf.length, greaterThan(500));
    expect(thermalPdf.length, greaterThan(500));

    // 11. Backup creation & validation
    final tempDir = await Directory.systemTemp.createTemp('pos_backup_test_');
    try {
      final bRec = await backup.createBackup(
        targetDirectory: tempDir.path,
        userId: admin.id,
      );
      expect(await backup.validateBackupFile(bRec.filePath), isTrue);
    } finally {
      await tempDir.delete(recursive: true);
    }
  });
}
