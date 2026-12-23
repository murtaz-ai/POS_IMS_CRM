/// Normalized SQLite DDL for version 1 of the POS, Inventory & Business
/// Management database.
///
/// All monetary columns use `_minor` integer minor units (e.g. 100 = 1.00 PKR).
/// Quantities are integers (or milli-units where fractional units apply).
class SchemaV1 {
  SchemaV1._();

  static const int version = 1;

  static const List<String> statements = [
    // -------------------------------------------------------------------------
    // 1. Auth & System Configuration
    // -------------------------------------------------------------------------
    '''
    CREATE TABLE users (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      username TEXT NOT NULL UNIQUE,
      full_name TEXT NOT NULL,
      email TEXT,
      password_hash TEXT NOT NULL,
      password_salt TEXT NOT NULL,
      failed_attempts INTEGER NOT NULL DEFAULT 0,
      locked_until TEXT,
      is_active INTEGER NOT NULL DEFAULT 1,
      last_login_at TEXT,
      created_at TEXT NOT NULL,
      updated_at TEXT NOT NULL
    );
    ''',
    '''
    CREATE TABLE user_sessions (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE RESTRICT,
      session_token TEXT NOT NULL UNIQUE,
      started_at TEXT NOT NULL,
      last_activity_at TEXT NOT NULL,
      ended_at TEXT,
      status TEXT NOT NULL DEFAULT 'active' CHECK (status IN ('active', 'locked', 'logged_out', 'expired'))
    );
    ''',
    '''
    CREATE TABLE settings (
      key TEXT PRIMARY KEY,
      value TEXT NOT NULL,
      updated_at TEXT NOT NULL
    );
    ''',

    // -------------------------------------------------------------------------
    // 2. Catalog & Locations
    // -------------------------------------------------------------------------
    '''
    CREATE TABLE categories (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      name TEXT NOT NULL UNIQUE,
      description TEXT,
      is_archived INTEGER NOT NULL DEFAULT 0,
      created_at TEXT NOT NULL
    );
    ''',
    '''
    CREATE TABLE brands (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      name TEXT NOT NULL UNIQUE,
      description TEXT,
      is_archived INTEGER NOT NULL DEFAULT 0,
      created_at TEXT NOT NULL
    );
    ''',
    '''
    CREATE TABLE units (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      name TEXT NOT NULL UNIQUE,
      short_name TEXT NOT NULL,
      is_archived INTEGER NOT NULL DEFAULT 0,
      created_at TEXT NOT NULL
    );
    ''',
    '''
    CREATE TABLE locations (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      name TEXT NOT NULL UNIQUE,
      address TEXT,
      is_default INTEGER NOT NULL DEFAULT 0,
      is_archived INTEGER NOT NULL DEFAULT 0,
      created_at TEXT NOT NULL
    );
    ''',
    '''
    CREATE TABLE products (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      name TEXT NOT NULL,
      sku TEXT NOT NULL UNIQUE,
      primary_barcode TEXT,
      category_id INTEGER REFERENCES categories(id) ON DELETE RESTRICT,
      brand_id INTEGER REFERENCES brands(id) ON DELETE RESTRICT,
      unit_id INTEGER NOT NULL REFERENCES units(id) ON DELETE RESTRICT,
      description TEXT,
      purchase_price_minor INTEGER NOT NULL DEFAULT 0 CHECK (purchase_price_minor >= 0),
      selling_price_minor INTEGER NOT NULL DEFAULT 0 CHECK (selling_price_minor >= 0),
      wholesale_price_minor INTEGER NOT NULL DEFAULT 0 CHECK (wholesale_price_minor >= 0),
      avg_cost_minor INTEGER NOT NULL DEFAULT 0 CHECK (avg_cost_minor >= 0),
      tax_rate_bps INTEGER NOT NULL DEFAULT 0 CHECK (tax_rate_bps >= 0),
      opening_stock INTEGER NOT NULL DEFAULT 0,
      current_stock INTEGER NOT NULL DEFAULT 0,
      min_stock_level INTEGER NOT NULL DEFAULT 5 CHECK (min_stock_level >= 0),
      track_batches INTEGER NOT NULL DEFAULT 0,
      track_serials INTEGER NOT NULL DEFAULT 0,
      image_path TEXT,
      status TEXT NOT NULL DEFAULT 'active' CHECK (status IN ('active', 'inactive')),
      is_archived INTEGER NOT NULL DEFAULT 0,
      created_at TEXT NOT NULL,
      updated_at TEXT NOT NULL
    );
    ''',
    'CREATE INDEX idx_products_name ON products(name);',
    'CREATE INDEX idx_products_barcode ON products(primary_barcode);',
    'CREATE INDEX idx_products_category ON products(category_id);',
    '''
    CREATE TABLE product_barcodes (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      product_id INTEGER NOT NULL REFERENCES products(id) ON DELETE CASCADE,
      barcode TEXT NOT NULL UNIQUE,
      unit_id INTEGER REFERENCES units(id) ON DELETE RESTRICT,
      conversion_factor INTEGER NOT NULL DEFAULT 1 CHECK (conversion_factor > 0),
      created_at TEXT NOT NULL
    );
    ''',
    '''
    CREATE TABLE product_price_history (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      product_id INTEGER NOT NULL REFERENCES products(id) ON DELETE RESTRICT,
      old_purchase_minor INTEGER NOT NULL,
      new_purchase_minor INTEGER NOT NULL,
      old_selling_minor INTEGER NOT NULL,
      new_selling_minor INTEGER NOT NULL,
      reason TEXT,
      changed_by INTEGER REFERENCES users(id) ON DELETE RESTRICT,
      changed_at TEXT NOT NULL
    );
    ''',
    '''
    CREATE TABLE batches (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      product_id INTEGER NOT NULL REFERENCES products(id) ON DELETE RESTRICT,
      location_id INTEGER NOT NULL REFERENCES locations(id) ON DELETE RESTRICT,
      batch_number TEXT NOT NULL,
      expiry_date TEXT,
      quantity_remaining INTEGER NOT NULL DEFAULT 0,
      cost_minor INTEGER NOT NULL DEFAULT 0 CHECK (cost_minor >= 0),
      created_at TEXT NOT NULL,
      UNIQUE(product_id, location_id, batch_number)
    );
    ''',
    'CREATE INDEX idx_batches_expiry ON batches(expiry_date);',

    // -------------------------------------------------------------------------
    // 3. Customers & Suppliers (CRM + Ledgers)
    // -------------------------------------------------------------------------
    '''
    CREATE TABLE customers (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      customer_code TEXT NOT NULL UNIQUE,
      name TEXT NOT NULL,
      phone TEXT,
      email TEXT,
      address TEXT,
      category TEXT DEFAULT 'Regular',
      notes TEXT,
      opening_balance_minor INTEGER NOT NULL DEFAULT 0,
      credit_limit_minor INTEGER NOT NULL DEFAULT 0 CHECK (credit_limit_minor >= 0),
      current_balance_minor INTEGER NOT NULL DEFAULT 0,
      store_credit_minor INTEGER NOT NULL DEFAULT 0 CHECK (store_credit_minor >= 0),
      is_walk_in INTEGER NOT NULL DEFAULT 0,
      is_archived INTEGER NOT NULL DEFAULT 0,
      created_at TEXT NOT NULL,
      updated_at TEXT NOT NULL
    );
    ''',
    'CREATE INDEX idx_customers_name ON customers(name);',
    'CREATE INDEX idx_customers_phone ON customers(phone);',
    '''
    CREATE TABLE customer_ledger (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      customer_id INTEGER NOT NULL REFERENCES customers(id) ON DELETE RESTRICT,
      entry_type TEXT NOT NULL CHECK (entry_type IN ('opening', 'sale', 'payment', 'return', 'adjustment', 'store_credit')),
      reference_type TEXT,
      reference_id INTEGER,
      debit_minor INTEGER NOT NULL DEFAULT 0 CHECK (debit_minor >= 0),
      credit_minor INTEGER NOT NULL DEFAULT 0 CHECK (credit_minor >= 0),
      running_balance_minor INTEGER NOT NULL,
      notes TEXT,
      entry_date TEXT NOT NULL,
      created_by INTEGER REFERENCES users(id) ON DELETE RESTRICT,
      created_at TEXT NOT NULL
    );
    ''',
    'CREATE INDEX idx_customer_ledger_cid_date ON customer_ledger(customer_id, entry_date);',

    '''
    CREATE TABLE suppliers (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      supplier_code TEXT NOT NULL UNIQUE,
      name TEXT NOT NULL,
      company_name TEXT,
      phone TEXT,
      email TEXT,
      address TEXT,
      tax_number TEXT,
      opening_balance_minor INTEGER NOT NULL DEFAULT 0,
      current_balance_minor INTEGER NOT NULL DEFAULT 0,
      notes TEXT,
      is_archived INTEGER NOT NULL DEFAULT 0,
      created_at TEXT NOT NULL,
      updated_at TEXT NOT NULL
    );
    ''',
    'CREATE INDEX idx_suppliers_name ON suppliers(name);',
    '''
    CREATE TABLE supplier_ledger (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      supplier_id INTEGER NOT NULL REFERENCES suppliers(id) ON DELETE RESTRICT,
      entry_type TEXT NOT NULL CHECK (entry_type IN ('opening', 'purchase', 'payment', 'return', 'adjustment')),
      reference_type TEXT,
      reference_id INTEGER,
      debit_minor INTEGER NOT NULL DEFAULT 0 CHECK (debit_minor >= 0),
      credit_minor INTEGER NOT NULL DEFAULT 0 CHECK (credit_minor >= 0),
      running_balance_minor INTEGER NOT NULL,
      notes TEXT,
      entry_date TEXT NOT NULL,
      created_by INTEGER REFERENCES users(id) ON DELETE RESTRICT,
      created_at TEXT NOT NULL
    );
    ''',
    'CREATE INDEX idx_supplier_ledger_sid_date ON supplier_ledger(supplier_id, entry_date);',

    // -------------------------------------------------------------------------
    // 4. Purchasing & Receiving
    // -------------------------------------------------------------------------
    '''
    CREATE TABLE purchase_orders (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      po_number TEXT NOT NULL UNIQUE,
      supplier_id INTEGER NOT NULL REFERENCES suppliers(id) ON DELETE RESTRICT,
      order_date TEXT NOT NULL,
      expected_date TEXT,
      status TEXT NOT NULL DEFAULT 'pending' CHECK (status IN ('draft', 'pending', 'partially_received', 'received', 'cancelled')),
      subtotal_minor INTEGER NOT NULL DEFAULT 0,
      discount_minor INTEGER NOT NULL DEFAULT 0,
      tax_minor INTEGER NOT NULL DEFAULT 0,
      grand_total_minor INTEGER NOT NULL DEFAULT 0,
      notes TEXT,
      created_by INTEGER REFERENCES users(id) ON DELETE RESTRICT,
      created_at TEXT NOT NULL,
      updated_at TEXT NOT NULL
    );
    ''',
    '''
    CREATE TABLE purchase_order_items (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      purchase_order_id INTEGER NOT NULL REFERENCES purchase_orders(id) ON DELETE CASCADE,
      product_id INTEGER NOT NULL REFERENCES products(id) ON DELETE RESTRICT,
      quantity_ordered INTEGER NOT NULL CHECK (quantity_ordered > 0),
      quantity_received INTEGER NOT NULL DEFAULT 0 CHECK (quantity_received >= 0),
      unit_cost_minor INTEGER NOT NULL CHECK (unit_cost_minor >= 0),
      discount_minor INTEGER NOT NULL DEFAULT 0 CHECK (discount_minor >= 0),
      tax_minor INTEGER NOT NULL DEFAULT 0 CHECK (tax_minor >= 0),
      line_total_minor INTEGER NOT NULL CHECK (line_total_minor >= 0)
    );
    ''',
    '''
    CREATE TABLE purchases (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      purchase_number TEXT NOT NULL UNIQUE,
      purchase_order_id INTEGER REFERENCES purchase_orders(id) ON DELETE RESTRICT,
      supplier_id INTEGER NOT NULL REFERENCES suppliers(id) ON DELETE RESTRICT,
      supplier_invoice_no TEXT,
      purchase_date TEXT NOT NULL,
      subtotal_minor INTEGER NOT NULL DEFAULT 0,
      discount_minor INTEGER NOT NULL DEFAULT 0,
      tax_minor INTEGER NOT NULL DEFAULT 0,
      grand_total_minor INTEGER NOT NULL DEFAULT 0,
      paid_minor INTEGER NOT NULL DEFAULT 0,
      due_minor INTEGER NOT NULL DEFAULT 0,
      payment_status TEXT NOT NULL DEFAULT 'unpaid' CHECK (payment_status IN ('paid', 'partial', 'unpaid')),
      status TEXT NOT NULL DEFAULT 'received' CHECK (status IN ('received', 'cancelled')),
      notes TEXT,
      created_by INTEGER REFERENCES users(id) ON DELETE RESTRICT,
      created_at TEXT NOT NULL
    );
    ''',
    'CREATE INDEX idx_purchases_supplier_date ON purchases(supplier_id, purchase_date);',
    '''
    CREATE TABLE purchase_items (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      purchase_id INTEGER NOT NULL REFERENCES purchases(id) ON DELETE CASCADE,
      product_id INTEGER NOT NULL REFERENCES products(id) ON DELETE RESTRICT,
      batch_id INTEGER REFERENCES batches(id) ON DELETE RESTRICT,
      quantity INTEGER NOT NULL CHECK (quantity > 0),
      unit_cost_minor INTEGER NOT NULL CHECK (unit_cost_minor >= 0),
      discount_minor INTEGER NOT NULL DEFAULT 0 CHECK (discount_minor >= 0),
      tax_minor INTEGER NOT NULL DEFAULT 0 CHECK (tax_minor >= 0),
      line_total_minor INTEGER NOT NULL CHECK (line_total_minor >= 0)
    );
    ''',
    '''
    CREATE TABLE supplier_payments (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      voucher_number TEXT NOT NULL UNIQUE,
      supplier_id INTEGER NOT NULL REFERENCES suppliers(id) ON DELETE RESTRICT,
      purchase_id INTEGER REFERENCES purchases(id) ON DELETE RESTRICT,
      payment_method TEXT NOT NULL CHECK (payment_method IN ('cash', 'bank', 'card', 'wallet', 'cheque')),
      amount_minor INTEGER NOT NULL CHECK (amount_minor > 0),
      reference_no TEXT,
      notes TEXT,
      payment_date TEXT NOT NULL,
      idempotency_key TEXT UNIQUE,
      created_by INTEGER REFERENCES users(id) ON DELETE RESTRICT,
      created_at TEXT NOT NULL
    );
    ''',

    // -------------------------------------------------------------------------
    // 5. POS, Sales, Payments & Returns
    // -------------------------------------------------------------------------
    '''
    CREATE TABLE sales (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      invoice_number TEXT NOT NULL UNIQUE,
      customer_id INTEGER NOT NULL REFERENCES customers(id) ON DELETE RESTRICT,
      sale_date TEXT NOT NULL,
      subtotal_minor INTEGER NOT NULL DEFAULT 0,
      item_discount_minor INTEGER NOT NULL DEFAULT 0,
      invoice_discount_minor INTEGER NOT NULL DEFAULT 0,
      tax_minor INTEGER NOT NULL DEFAULT 0,
      grand_total_minor INTEGER NOT NULL DEFAULT 0,
      paid_minor INTEGER NOT NULL DEFAULT 0,
      due_minor INTEGER NOT NULL DEFAULT 0,
      cogs_minor INTEGER NOT NULL DEFAULT 0,
      payment_status TEXT NOT NULL DEFAULT 'paid' CHECK (payment_status IN ('paid', 'partial', 'unpaid', 'credit')),
      status TEXT NOT NULL DEFAULT 'completed' CHECK (status IN ('completed', 'voided')),
      notes TEXT,
      idempotency_key TEXT UNIQUE,
      created_by INTEGER REFERENCES users(id) ON DELETE RESTRICT,
      created_at TEXT NOT NULL
    );
    ''',
    'CREATE INDEX idx_sales_customer_date ON sales(customer_id, status, sale_date);',
    'CREATE INDEX idx_sales_date ON sales(sale_date);',
    '''
    CREATE TABLE sale_items (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      sale_id INTEGER NOT NULL REFERENCES sales(id) ON DELETE CASCADE,
      product_id INTEGER NOT NULL REFERENCES products(id) ON DELETE RESTRICT,
      batch_id INTEGER REFERENCES batches(id) ON DELETE RESTRICT,
      quantity INTEGER NOT NULL CHECK (quantity > 0),
      unit_price_minor INTEGER NOT NULL CHECK (unit_price_minor >= 0),
      unit_cost_minor INTEGER NOT NULL CHECK (unit_cost_minor >= 0),
      discount_minor INTEGER NOT NULL DEFAULT 0 CHECK (discount_minor >= 0),
      tax_minor INTEGER NOT NULL DEFAULT 0 CHECK (tax_minor >= 0),
      line_total_minor INTEGER NOT NULL CHECK (line_total_minor >= 0)
    );
    ''',
    'CREATE INDEX idx_sale_items_sale ON sale_items(sale_id);',
    'CREATE INDEX idx_sale_items_product ON sale_items(product_id);',
    '''
    CREATE TABLE sales_payments (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      receipt_number TEXT NOT NULL UNIQUE,
      sale_id INTEGER REFERENCES sales(id) ON DELETE RESTRICT,
      customer_id INTEGER NOT NULL REFERENCES customers(id) ON DELETE RESTRICT,
      payment_method TEXT NOT NULL CHECK (payment_method IN ('cash', 'bank', 'card', 'wallet', 'store_credit')),
      amount_minor INTEGER NOT NULL CHECK (amount_minor > 0),
      reference_no TEXT,
      notes TEXT,
      payment_date TEXT NOT NULL,
      idempotency_key TEXT UNIQUE,
      created_by INTEGER REFERENCES users(id) ON DELETE RESTRICT,
      created_at TEXT NOT NULL
    );
    ''',
    'CREATE INDEX idx_sales_payments_customer ON sales_payments(customer_id, payment_date);',
    '''
    CREATE TABLE held_sales (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      hold_code TEXT NOT NULL UNIQUE,
      customer_id INTEGER REFERENCES customers(id) ON DELETE SET NULL,
      cart_json TEXT NOT NULL,
      notes TEXT,
      created_by INTEGER REFERENCES users(id) ON DELETE RESTRICT,
      created_at TEXT NOT NULL
    );
    ''',
    '''
    CREATE TABLE returns (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      return_number TEXT NOT NULL UNIQUE,
      return_type TEXT NOT NULL CHECK (return_type IN ('sales_return', 'purchase_return')),
      sale_id INTEGER REFERENCES sales(id) ON DELETE RESTRICT,
      purchase_id INTEGER REFERENCES purchases(id) ON DELETE RESTRICT,
      customer_id INTEGER REFERENCES customers(id) ON DELETE RESTRICT,
      supplier_id INTEGER REFERENCES suppliers(id) ON DELETE RESTRICT,
      return_date TEXT NOT NULL,
      total_amount_minor INTEGER NOT NULL CHECK (total_amount_minor >= 0),
      refund_method TEXT NOT NULL CHECK (refund_method IN ('cash', 'bank', 'store_credit', 'balance_adjustment')),
      reason TEXT NOT NULL,
      status TEXT NOT NULL DEFAULT 'completed' CHECK (status IN ('completed', 'cancelled')),
      created_by INTEGER REFERENCES users(id) ON DELETE RESTRICT,
      created_at TEXT NOT NULL
    );
    ''',
    '''
    CREATE TABLE return_items (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      return_id INTEGER NOT NULL REFERENCES returns(id) ON DELETE CASCADE,
      product_id INTEGER NOT NULL REFERENCES products(id) ON DELETE RESTRICT,
      quantity INTEGER NOT NULL CHECK (quantity > 0),
      unit_price_minor INTEGER NOT NULL CHECK (unit_price_minor >= 0),
      unit_cost_minor INTEGER NOT NULL CHECK (unit_cost_minor >= 0),
      line_total_minor INTEGER NOT NULL CHECK (line_total_minor >= 0),
      disposition TEXT NOT NULL CHECK (disposition IN ('restock', 'damaged', 'expired'))
    );
    ''',

    // -------------------------------------------------------------------------
    // 6. Inventory Movements & Adjustments
    // -------------------------------------------------------------------------
    '''
    CREATE TABLE stock_movements (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      product_id INTEGER NOT NULL REFERENCES products(id) ON DELETE RESTRICT,
      batch_id INTEGER REFERENCES batches(id) ON DELETE RESTRICT,
      location_id INTEGER NOT NULL REFERENCES locations(id) ON DELETE RESTRICT,
      movement_type TEXT NOT NULL CHECK (movement_type IN ('opening', 'sale', 'purchase', 'adjustment', 'return_in', 'return_out', 'transfer', 'void_reversal')),
      quantity_delta INTEGER NOT NULL,
      previous_qty INTEGER NOT NULL,
      new_qty INTEGER NOT NULL,
      unit_cost_minor INTEGER NOT NULL DEFAULT 0,
      reference_type TEXT,
      reference_id INTEGER,
      reason TEXT NOT NULL,
      created_by INTEGER REFERENCES users(id) ON DELETE RESTRICT,
      created_at TEXT NOT NULL
    );
    ''',
    'CREATE INDEX idx_stock_movements_prod_date ON stock_movements(product_id, created_at);',
    '''
    CREATE TABLE stock_adjustments (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      adjustment_number TEXT NOT NULL UNIQUE,
      product_id INTEGER NOT NULL REFERENCES products(id) ON DELETE RESTRICT,
      location_id INTEGER NOT NULL REFERENCES locations(id) ON DELETE RESTRICT,
      adjustment_type TEXT NOT NULL CHECK (adjustment_type IN ('increase', 'decrease', 'damaged', 'expired', 'reconciliation')),
      quantity_delta INTEGER NOT NULL,
      reason TEXT NOT NULL,
      notes TEXT,
      created_by INTEGER REFERENCES users(id) ON DELETE RESTRICT,
      created_at TEXT NOT NULL
    );
    ''',

    // -------------------------------------------------------------------------
    // 7. Expenses, Audit Logs & Backups
    // -------------------------------------------------------------------------
    '''
    CREATE TABLE expense_categories (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      name TEXT NOT NULL UNIQUE,
      description TEXT,
      is_archived INTEGER NOT NULL DEFAULT 0,
      created_at TEXT NOT NULL
    );
    ''',
    '''
    CREATE TABLE expenses (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      expense_number TEXT NOT NULL UNIQUE,
      category_id INTEGER NOT NULL REFERENCES expense_categories(id) ON DELETE RESTRICT,
      description TEXT NOT NULL,
      amount_minor INTEGER NOT NULL CHECK (amount_minor > 0),
      expense_date TEXT NOT NULL,
      payment_method TEXT NOT NULL CHECK (payment_method IN ('cash', 'bank', 'card', 'wallet')),
      reference_no TEXT,
      attachment_path TEXT,
      is_archived INTEGER NOT NULL DEFAULT 0,
      created_by INTEGER REFERENCES users(id) ON DELETE RESTRICT,
      created_at TEXT NOT NULL
    );
    ''',
    'CREATE INDEX idx_expenses_date ON expenses(expense_date);',
    '''
    CREATE TABLE audit_logs (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      user_id INTEGER REFERENCES users(id) ON DELETE RESTRICT,
      action TEXT NOT NULL,
      entity_type TEXT NOT NULL,
      entity_id INTEGER,
      summary TEXT NOT NULL,
      old_values_json TEXT,
      new_values_json TEXT,
      created_at TEXT NOT NULL
    );
    ''',
    'CREATE INDEX idx_audit_logs_date ON audit_logs(created_at);',
    '''
    CREATE TABLE backup_records (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      file_path TEXT NOT NULL,
      file_size_bytes INTEGER NOT NULL,
      checksum_sha256 TEXT NOT NULL,
      backup_type TEXT NOT NULL CHECK (backup_type IN ('manual', 'scheduled', 'pre_restore')),
      status TEXT NOT NULL CHECK (status IN ('completed', 'failed')),
      created_by INTEGER REFERENCES users(id) ON DELETE RESTRICT,
      created_at TEXT NOT NULL
    );
    ''',
  ];
}
