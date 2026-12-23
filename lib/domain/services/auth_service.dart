import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../core/database/app_database.dart';
import '../../core/database/database_provider.dart';
import '../../core/errors/app_exception.dart';
import '../../core/security/password_hasher.dart';
import 'audit_service.dart';
import 'settings_service.dart';

class AuthUser {
  const AuthUser({
    required this.id,
    required this.username,
    required this.fullName,
    this.email,
    required this.sessionToken,
    required this.sessionId,
    required this.lastActivityAt,
  });

  final int id;
  final String username;
  final String fullName;
  final String? email;
  final String sessionToken;
  final int sessionId;
  final DateTime lastActivityAt;

  AuthUser copyWith({DateTime? lastActivityAt}) {
    return AuthUser(
      id: id,
      username: username,
      fullName: fullName,
      email: email,
      sessionToken: sessionToken,
      sessionId: sessionId,
      lastActivityAt: lastActivityAt ?? this.lastActivityAt,
    );
  }
}

class AuthService {
  AuthService(this._db, this._audit, this._settings);

  final AppDatabase _db;
  final AuditService _audit;
  final SettingsService _settings;

  static const int maxFailedAttempts = 5;
  static const Duration lockoutDuration = Duration(minutes: 5);

  /// Authenticates the administrator, enforcing lockout after 5 failed attempts
  /// and creating an active session record.
  AuthUser login(String username, String password) {
    final cleanUser = username.trim();
    if (cleanUser.isEmpty || password.isEmpty) {
      throw const ValidationException('Username and password are required.');
    }

    final rows = _db.db.select(
      'SELECT * FROM users WHERE username = ? AND is_active = 1 LIMIT 1;',
      [cleanUser],
    );
    if (rows.isEmpty) {
      throw const AuthenticationException('Invalid username or password.');
    }

    final user = rows.first;
    final userId = user['id'] as int;
    final lockedUntilStr = user['locked_until'] as String?;
    final now = DateTime.now().toUtc();

    if (lockedUntilStr != null) {
      final lockedUntil = DateTime.parse(lockedUntilStr);
      if (now.isBefore(lockedUntil)) {
        final remaining = lockedUntil.difference(now).inMinutes + 1;
        throw AuthenticationException(
          'Account temporarily locked due to too many failed attempts. Try again in $remaining minute(s).',
          lockedUntil: lockedUntil,
        );
      }
    }

    final valid = PasswordHasher.verifyPassword(
      password,
      user['password_salt'] as String,
      user['password_hash'] as String,
    );

    if (!valid) {
      final attempts = (user['failed_attempts'] as int) + 1;
      String? newLock;
      if (attempts >= maxFailedAttempts) {
        newLock = now.add(lockoutDuration).toIso8601String();
      }
      _db.db.execute(
        'UPDATE users SET failed_attempts = ?, locked_until = ?, updated_at = ? WHERE id = ?;',
        [attempts, newLock, now.toIso8601String(), userId],
      );
      _audit.log(
        userId: userId,
        action: 'LOGIN_FAILED',
        entityType: 'user',
        entityId: userId,
        summary: 'Failed login attempt #$attempts for "$cleanUser"',
      );
      if (newLock != null) {
        throw AuthenticationException(
          'Too many failed attempts. Account locked for ${lockoutDuration.inMinutes} minutes.',
          lockedUntil: DateTime.parse(newLock),
        );
      }
      throw const AuthenticationException('Invalid username or password.');
    }

    final token = const Uuid().v4();
    final nowIso = now.toIso8601String();
    late int sessionId;

    _db.runInTransaction(() {
      _db.db.execute(
        '''
        UPDATE users
        SET failed_attempts = 0, locked_until = NULL, last_login_at = ?, updated_at = ?
        WHERE id = ?;
        ''',
        [nowIso, nowIso, userId],
      );
      _db.db.execute(
        '''
        INSERT INTO user_sessions (user_id, session_token, started_at, last_activity_at, status)
        VALUES (?, ?, ?, ?, 'active');
        ''',
        [userId, token, nowIso, nowIso],
      );
      sessionId = _db.db.lastInsertRowId;
      _audit.log(
        userId: userId,
        action: 'LOGIN_SUCCESS',
        entityType: 'user',
        entityId: userId,
        summary: 'Administrator "$cleanUser" signed in',
      );
    });

    return AuthUser(
      id: userId,
      username: user['username'] as String,
      fullName: user['full_name'] as String,
      email: user['email'] as String?,
      sessionToken: token,
      sessionId: sessionId,
      lastActivityAt: now,
    );
  }

  void logout(AuthUser user, {bool expired = false}) {
    final nowIso = DateTime.now().toUtc().toIso8601String();
    final status = expired ? 'expired' : 'logged_out';
    _db.db.execute(
      'UPDATE user_sessions SET ended_at = ?, status = ? WHERE id = ?;',
      [nowIso, status, user.sessionId],
    );
    _audit.log(
      userId: user.id,
      action: expired ? 'SESSION_EXPIRED' : 'LOGOUT',
      entityType: 'user',
      entityId: user.id,
      summary: expired
          ? 'Session timed out for "${user.username}"'
          : 'Administrator "${user.username}" signed out',
    );
  }

  void touchSession(AuthUser user) {
    final nowIso = DateTime.now().toUtc().toIso8601String();
    _db.db.execute(
      'UPDATE user_sessions SET last_activity_at = ? WHERE id = ?;',
      [nowIso, user.sessionId],
    );
  }

  bool isSessionExpired(AuthUser user) {
    final timeoutMinutes = _settings.sessionTimeoutMinutes;
    if (timeoutMinutes <= 0) return false;
    return DateTime.now().toUtc().difference(user.lastActivityAt) >=
        Duration(minutes: timeoutMinutes);
  }

  void changePassword({
    required int userId,
    required String currentPassword,
    required String newPassword,
  }) {
    if (newPassword.length < 6) {
      throw const ValidationException(
        'New password must be at least 6 characters long.',
      );
    }
    final rows = _db.db.select('SELECT * FROM users WHERE id = ?;', [userId]);
    if (rows.isEmpty) {
      throw const NotFoundException('User account not found.');
    }
    final user = rows.first;
    final valid = PasswordHasher.verifyPassword(
      currentPassword,
      user['password_salt'] as String,
      user['password_hash'] as String,
    );
    if (!valid) {
      throw const AuthenticationException('Current password is incorrect.');
    }

    final newSalt = PasswordHasher.generateSalt();
    final newHash = PasswordHasher.hashPassword(newPassword, newSalt);
    final nowIso = DateTime.now().toUtc().toIso8601String();

    _db.runInTransaction(() {
      _db.db.execute(
        '''
        UPDATE users
        SET password_hash = ?, password_salt = ?, updated_at = ?
        WHERE id = ?;
        ''',
        [newHash, newSalt, nowIso, userId],
      );
      _audit.log(
        userId: userId,
        action: 'PASSWORD_CHANGED',
        entityType: 'user',
        entityId: userId,
        summary: 'Administrator password updated',
      );
    });
  }

  void updateProfile({
    required int userId,
    required String fullName,
    String? email,
  }) {
    if (fullName.trim().isEmpty) {
      throw const ValidationException('Full name cannot be empty.');
    }
    final nowIso = DateTime.now().toUtc().toIso8601String();
    _db.db.execute(
      'UPDATE users SET full_name = ?, email = ?, updated_at = ? WHERE id = ?;',
      [fullName.trim(), email?.trim(), nowIso, userId],
    );
    _audit.log(
      userId: userId,
      action: 'PROFILE_UPDATED',
      entityType: 'user',
      entityId: userId,
      summary: 'Updated administrator profile',
    );
  }
}

final authServiceProvider = Provider<AuthService>((ref) {
  return AuthService(
    ref.watch(appDatabaseProvider),
    ref.watch(auditServiceProvider),
    ref.watch(settingsServiceProvider),
  );
});

class AuthController extends Notifier<AuthUser?> {
  @override
  AuthUser? build() => null;

  void signIn(String username, String password) {
    state = ref.read(authServiceProvider).login(username, password);
  }

  void signOut({bool expired = false}) {
    final current = state;
    if (current != null) {
      ref.read(authServiceProvider).logout(current, expired: expired);
    }
    state = null;
  }

  void recordActivity() {
    final current = state;
    if (current == null) return;
    final auth = ref.read(authServiceProvider);
    if (auth.isSessionExpired(current)) {
      signOut(expired: true);
      return;
    }
    final now = DateTime.now().toUtc();
    if (now.difference(current.lastActivityAt).inSeconds >= 30) {
      auth.touchSession(current);
      state = current.copyWith(lastActivityAt: now);
    }
  }
}

final authControllerProvider = NotifierProvider<AuthController, AuthUser?>(
  AuthController.new,
);
