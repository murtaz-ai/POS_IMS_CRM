import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqlite3/sqlite3.dart';

import '../../core/database/app_database.dart';
import '../../core/database/database_provider.dart';
import '../../core/errors/app_exception.dart';
import 'audit_service.dart';

class BackupRecordEntry {
  const BackupRecordEntry({
    required this.id,
    required this.filePath,
    required this.fileSizeBytes,
    required this.checksumSha256,
    required this.backupType,
    required this.status,
    required this.createdAt,
  });

  final int id;
  final String filePath;
  final int fileSizeBytes;
  final String checksumSha256;
  final String backupType;
  final String status;
  final String createdAt;
}

class BackupService {
  BackupService(this._db, this._audit);

  final AppDatabase _db;
  final AuditService _audit;

  /// Creates a consistent SQLite backup using `VACUUM INTO` and records its
  /// SHA-256 checksum in `backup_records`.
  Future<BackupRecordEntry> createBackup({
    required String targetDirectory,
    String backupType = 'manual',
    int? userId,
  }) async {
    final dir = Directory(targetDirectory);
    await dir.create(recursive: true);
    final stamp = DateTime.now()
        .toUtc()
        .toIso8601String()
        .replaceAll(':', '-')
        .replaceAll('.', '-');
    final destPath = p.join(dir.path, 'pos_ims_backup_$stamp.db');

    // Escape single quotes for SQLite VACUUM INTO
    final escaped = destPath.replaceAll("'", "''");
    _db.db.execute("VACUUM INTO '$escaped';");

    final file = File(destPath);
    if (!await file.exists()) {
      throw const DatabaseAppException('Backup file was not created.');
    }
    final bytes = await file.readAsBytes();
    final checksum = sha256.convert(bytes).toString();
    final now = DateTime.now().toUtc().toIso8601String();

    _db.db.execute(
      '''
      INSERT INTO backup_records (file_path, file_size_bytes, checksum_sha256, backup_type, status, created_by, created_at)
      VALUES (?, ?, ?, ?, 'completed', ?, ?);
      ''',
      [destPath, bytes.length, checksum, backupType, userId, now],
    );
    final id = _db.db.lastInsertRowId;

    _audit.log(
      userId: userId,
      action: 'BACKUP_CREATED',
      entityType: 'backup',
      entityId: id,
      summary: 'Created $backupType backup at $destPath (${bytes.length} bytes)',
    );

    return BackupRecordEntry(
      id: id,
      filePath: destPath,
      fileSizeBytes: bytes.length,
      checksumSha256: checksum,
      backupType: backupType,
      status: 'completed',
      createdAt: now,
    );
  }

  /// Returns the default backup directory under Documents\POS_IMS_CRM_Backups.
  Future<String> defaultBackupDirectory() async {
    final docs = await getApplicationDocumentsDirectory();
    final dir = Directory(p.join(docs.path, 'POS_IMS_CRM_Backups'));
    await dir.create(recursive: true);
    return dir.path;
  }

  /// Validates that a backup file is a readable SQLite database with required
  /// application tables before allowing restore.
  Future<bool> validateBackupFile(String filePath) async {
    final file = File(filePath);
    if (!await file.exists()) return false;
    final bytes = await file.readAsBytes();
    if (bytes.length < 100) return false;
    final header = String.fromCharCodes(bytes.sublist(0, 15));
    if (header != 'SQLite format 3') return false;

    try {
      final testDb = sqlite3.open(filePath, mode: OpenMode.readOnly);
      try {
        final tables = testDb.select(
          "SELECT name FROM sqlite_master WHERE type = 'table' AND name IN ('users', 'products', 'customers', 'sales');",
        );
        return tables.length == 4;
      } finally {
        testDb.close();
      }
    } catch (_) {
      return false;
    }
  }

  List<BackupRecordEntry> listBackups() {
    final rows = _db.db.select('SELECT * FROM backup_records ORDER BY id DESC;');
    return rows
        .map(
          (r) => BackupRecordEntry(
            id: r['id'] as int,
            filePath: r['file_path'] as String,
            fileSizeBytes: r['file_size_bytes'] as int,
            checksumSha256: r['checksum_sha256'] as String,
            backupType: r['backup_type'] as String,
            status: r['status'] as String,
            createdAt: r['created_at'] as String,
          ),
        )
        .toList();
  }
}

final backupServiceProvider = Provider<BackupService>((ref) {
  return BackupService(
    ref.watch(appDatabaseProvider),
    ref.watch(auditServiceProvider),
  );
});
