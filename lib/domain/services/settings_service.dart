import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/database/app_database.dart';
import '../../core/database/database_provider.dart';
import 'audit_service.dart';

class SettingsService {
  SettingsService(this._db, this._audit);

  final AppDatabase _db;
  final AuditService _audit;

  Map<String, String> getAll() {
    final rows = _db.db.select('SELECT key, value FROM settings;');
    return {for (final r in rows) r['key'] as String: r['value'] as String};
  }

  String getString(String key, {String fallback = ''}) {
    final rows = _db.db.select('SELECT value FROM settings WHERE key = ?;', [key]);
    if (rows.isEmpty) return fallback;
    return rows.first['value'] as String;
  }

  int getInt(String key, {int fallback = 0}) {
    return int.tryParse(getString(key)) ?? fallback;
  }

  bool getBool(String key, {bool fallback = false}) {
    final v = getString(key).toLowerCase();
    if (v == 'true' || v == '1') return true;
    if (v == 'false' || v == '0') return false;
    return fallback;
  }

  String get currencySymbol => getString('currency_symbol', fallback: 'Rs.');
  String get costingMethod => getString('costing_method', fallback: 'wac');
  bool get allowNegativeStock => getBool('allow_negative_stock', fallback: false);
  String get creditLimitMode => getString('credit_limit_mode', fallback: 'warn');
  int get sessionTimeoutMinutes => getInt('session_timeout_minutes', fallback: 30);

  void updateMany(Map<String, String> updates, {int? userId}) {
    if (updates.isEmpty) return;
    final now = DateTime.now().toUtc().toIso8601String();
    _db.runInTransaction(() {
      final oldValues = <String, dynamic>{};
      for (final entry in updates.entries) {
        oldValues[entry.key] = getString(entry.key);
        _db.db.execute(
          '''
          INSERT INTO settings (key, value, updated_at)
          VALUES (?, ?, ?)
          ON CONFLICT(key) DO UPDATE SET value = excluded.value, updated_at = excluded.updated_at
          ''',
          [entry.key, entry.value, now],
        );
      }
      _audit.log(
        userId: userId,
        action: 'SETTINGS_UPDATED',
        entityType: 'settings',
        summary: 'Updated ${updates.length} system setting(s)',
        oldValues: oldValues,
        newValues: updates,
      );
    });
  }

  /// Generates a sequential document number such as `INV-00001`.
  String nextSequenceNumber(String prefixSettingKey, String table, String column) {
    final prefix = getString(prefixSettingKey, fallback: 'DOC-');
    final rows = _db.db.select('SELECT COALESCE(MAX(id), 0) + 1 AS next_id FROM $table;');
    final nextId = rows.first['next_id'] as int;
    return '$prefix${nextId.toString().padLeft(5, '0')}';
  }
}

final settingsServiceProvider = Provider<SettingsService>((ref) {
  return SettingsService(
    ref.watch(appDatabaseProvider),
    ref.watch(auditServiceProvider),
  );
});
