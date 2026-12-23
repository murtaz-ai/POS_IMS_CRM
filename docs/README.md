# POS, Inventory & Business Management Suite (Flutter Desktop)

A complete, local-first **Windows Desktop** Point of Sale (POS), Inventory Management, Customer CRM (with 5-Year Purchase History), Supplier & Purchasing, Accounting/P&L, Returns, and Backup & Audit suite built with **Flutter Desktop**, **Riverpod**, and **SQLite**.

---

## 1. Architecture & Technical Overview

- **Decimal-Safe Monetary Engine (`lib/core/utils/money.dart`)**: All monetary amounts are stored as `INTEGER` minor units (`100` = `1.00 PKR`) in SQLite and processed via `Money` with half-up integer rounding—zero floating-point arithmetic.
- **Normalized SQLite Schema (`lib/core/database/schema_v1.dart`)**: 29 relational tables with `PRAGMA foreign_keys = ON`, `PRAGMA journal_mode = WAL`, `CHECK` constraints, `UNIQUE` constraints, and composite indexes (including `idx_sales_customer_date` for instant 5-year customer purchase history queries).
- **ACID Transactions & Idempotency**: POS checkout, purchase receiving, customer/supplier payments, and returns execute inside `BEGIN IMMEDIATE ... COMMIT` transactions with `idempotency_key` protection against duplicate submissions.
- **Security (`lib/core/security/password_hasher.dart`, `lib/domain/services/auth_service.dart`)**: PBKDF2-HMAC-SHA256 password hashing (100,000 iterations + per-user 16-byte random salt), 5-attempt login lockout, configurable idle session timeout, and immutable `audit_logs`.

---

## 2. Prerequisites & Installation (Windows Desktop)

1. **Flutter SDK**: Installed at `C:\src\flutter` (Flutter 3.50.1 / Dart 3.14.0).
2. **Visual Studio 2022** with the **Desktop development with C++** workload (required to compile the native Windows `.exe`).
3. **Windows Developer Mode**: Required for Flutter plugin symlinks (`start ms-settings:developers`).

### Run & Build Commands

```powershell
# Fetch dependencies
flutter pub get

# Run static analysis & automated tests
flutter analyze --no-fatal-infos
flutter test

# Run on Windows Desktop (requires Visual Studio C++ workload)
flutter run -d windows

# Build Release Windows Executable
flutter build windows --release
```

The release executable will be generated at:
`build\windows\x64\runner\Release\pos_ims_crm.exe`

---

## 3. User Manual Quick Start

1. **Sign In**:
   - Default administrator credentials: `admin` / `admin123`.
   - Go to **Settings & Profile** immediately after first login to change the password and configure your Business Name, Address, Currency (`PKR` / `Rs.`), Invoice Prefix, Costing Method (`WAC` or `Last Cost`), and Credit Limit policy.
2. **Products & Inventory**:
   - Add products in **Products** (or import via CSV).
   - Every stock change (opening stock, sale, purchase, return, or manual adjustment) is recorded in **Inventory & Stock** with previous/new quantities and reasons.
3. **Point of Sale (POS)** (`F2` shortcut):
   - Scan a barcode or search by name/SKU.
   - Select **Walk-in Customer** (full payment required) or a **Registered Customer** (supports full, partial, or credit sales).
   - Park/resume sales via **Hold Sale** / **Held Sales**.
   - Print **80mm Thermal Receipts** or **A4 PDF Invoices** immediately after checkout.
4. **Customers (CRM & 5-Year Purchase History)**:
   - Open **Customers (CRM)** and select any registered customer to view their **Account Ledger** and **5-Year Purchase History** (filterable by Today, Week, Month, Year, Last Year, Last 5 Years, or Custom Range, with top products and invoice reprints).
5. **Backup & Restore**:
   - Use **Backup & Restore** to create hot SQLite backups (`VACUUM INTO`) with SHA-256 verification, and validate/stage backups safely with automatic pre-restore backup creation.
