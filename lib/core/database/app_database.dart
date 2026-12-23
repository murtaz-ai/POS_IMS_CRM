import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqlite3/sqlite3.dart';

import '../security/password_hasher.dart';
import 'schema_v1.dart';

/// Centralized SQLite database manager with ACID transaction support,
/// foreign key enforcement, schema migrations, and initial seeding.
class AppDatabase {
  AppDatabase._(this.db, {this.dbPath});

  final Database db;
  final String? dbPath;

  /// Opens (or creates) the production SQLite database in the user's application
  /// support directory.
  static Future<AppDatabase> openDefault({String? customPath}) async {
    final String path;
    if (customPath != null) {
      path = customPath;
    } else {
      final dir = await getApplicationSupportDirectory();
      await dir.create(recursive: true);
      path = p.join(dir.path, 'pos_ims_crm.db');
    }

    final file = File(path);
    await file.parent.create(recursive: true);

    final db = sqlite3.open(path);
    final instance = AppDatabase._(db, dbPath: path);
    instance._configure(walMode: true);
    instance._migrate();
    return instance;
  }

  /// Opens an isolated in-memory SQLite database for automated testing.
  factory AppDatabase.inMemory() {
    final db = sqlite3.openInMemory();
    final instance = AppDatabase._(db);
    instance._configure(walMode: false);
    instance._migrate();
    return instance;
  }

  void _configure({required bool walMode}) {
    db.execute('PRAGMA foreign_keys = ON;');
    db.execute('PRAGMA busy_timeout = 5000;');
    if (walMode) {
      db.execute('PRAGMA journal_mode = WAL;');
      db.execute('PRAGMA synchronous = NORMAL;');
    }
  }

  void _migrate() {
    final versionRow = db.select('PRAGMA user_version;').first;
    final currentVersion = versionRow.values.first as int;

    if (currentVersion == 0) {
      runInTransaction(() {
        for (final sql in SchemaV1.statements) {
          db.execute(sql);
        }
        _seedInitialData();
        db.execute('PRAGMA user_version = ${SchemaV1.version};');
      });
    }
  }

  void _seedInitialData() {
    final now = DateTime.now().toUtc().toIso8601String();

    // 1. Default Administrator account (username: admin, password: admin123)
    final salt = PasswordHasher.generateSalt();
    final hash = PasswordHasher.hashPassword('admin123', salt);
    db.execute(
      '''
      INSERT INTO users (username, full_name, email, password_hash, password_salt, is_active, created_at, updated_at)
      VALUES (?, ?, ?, ?, ?, 1, ?, ?)
      ''',
      ['admin', 'System Administrator', 'admin@business.local', hash, salt, now, now],
    );

    // 2. Default Walk-in Customer (id = 1)
    db.execute(
      '''
      INSERT INTO customers (customer_code, name, category, is_walk_in, created_at, updated_at)
      VALUES ('WALK-IN', 'Walk-in Customer', 'Walk-in', 1, ?, ?)
      ''',
      [now, now],
    );

    // 3. Default Location
    db.execute(
      '''
      INSERT INTO locations (name, address, is_default, created_at)
      VALUES ('Main Store', 'Primary Business Location', 1, ?)
      ''',
      [now],
    );

    // 4. Default Units
    final units = [
      ('Piece', 'pcs'),
      ('Box', 'box'),
      ('Kilogram', 'kg'),
      ('Liter', 'L'),
      ('Pack', 'pack'),
    ];
    for (final (name, shortName) in units) {
      db.execute(
        'INSERT INTO units (name, short_name, created_at) VALUES (?, ?, ?)',
        [name, shortName, now],
      );
    }

    // 5. Default Categories
    for (final cat in ['General', 'Groceries', 'Beverages', 'Electronics', 'Stationery']) {
      db.execute(
        'INSERT INTO categories (name, created_at) VALUES (?, ?)',
        [cat, now],
      );
    }

    // 6. Default Expense Categories
    for (final expCat in ['Rent', 'Utilities', 'Salaries', 'Supplies', 'Maintenance', 'Marketing', 'Other']) {
      db.execute(
        'INSERT INTO expense_categories (name, created_at) VALUES (?, ?)',
        [expCat, now],
      );
    }

    // 7. Default System Settings
    const defaultSettings = <String, String>{
      'business_name': 'Apex Retail & Trading Co.',
      'business_address': 'Main Commercial Boulevard, Lahore',
      'business_phone': '+92 300 0000000',
      'business_email': 'info@apextrading.pk',
      'business_tax_id': '',
      'business_logo_path': '',
      'currency_code': 'PKR',
      'currency_symbol': 'Rs.',
      'date_format': 'dd MMM yyyy',
      'invoice_prefix': 'INV-',
      'po_prefix': 'PO-',
      'purchase_prefix': 'PUR-',
      'receipt_prefix': 'RCP-',
      'voucher_prefix': 'VCH-',
      'return_prefix': 'RET-',
      'expense_prefix': 'EXP-',
      'default_tax_rate_bps': '0',
      'tax_inclusive': 'false',
      'costing_method': 'wac',
      'allow_negative_stock': 'false',
      'credit_limit_mode': 'warn',
      'low_stock_default': '5',
      'session_timeout_minutes': '30',
      'receipt_footer': 'Thank you for your business!',
      'receipt_paper_size': '80mm',
    };
    for (final entry in defaultSettings.entries) {
      db.execute(
        'INSERT INTO settings (key, value, updated_at) VALUES (?, ?, ?)',
        [entry.key, entry.value, now],
      );
    }
  }

  /// Executes [action] inside an immediate SQLite transaction, rolling back
  /// automatically if an exception is thrown.
  T runInTransaction<T>(T Function() action) {
    db.execute('BEGIN IMMEDIATE;');
    try {
      final result = action();
      db.execute('COMMIT;');
      return result;
    } catch (_) {
      db.execute('ROLLBACK;');
      rethrow;
    }
  }

  /// Closes the underlying SQLite connection.
  void close() {
    db.close();
  }
}
