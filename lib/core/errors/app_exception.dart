/// Base exception for all domain and persistence errors in the application.
sealed class AppException implements Exception {
  const AppException(this.message, {this.code, this.cause});

  final String message;
  final String? code;
  final Object? cause;

  @override
  String toString() => code != null ? '[$code] $message' : message;
}

class ValidationException extends AppException {
  const ValidationException(super.message, {super.code = 'VALIDATION_ERROR'});
}

class AuthenticationException extends AppException {
  const AuthenticationException(
    super.message, {
    super.code = 'AUTH_ERROR',
    this.lockedUntil,
  });

  final DateTime? lockedUntil;
}

class InsufficientStockException extends AppException {
  const InsufficientStockException(
    super.message, {
    super.code = 'INSUFFICIENT_STOCK',
    required this.productId,
    required this.availableQty,
    required this.requestedQty,
  });

  final int productId;
  final int availableQty;
  final int requestedQty;
}

class CreditLimitExceededException extends AppException {
  const CreditLimitExceededException(
    super.message, {
    super.code = 'CREDIT_LIMIT_EXCEEDED',
  });
}

class DuplicateEntryException extends AppException {
  const DuplicateEntryException(super.message, {super.code = 'DUPLICATE_ENTRY'});
}

class NotFoundException extends AppException {
  const NotFoundException(super.message, {super.code = 'NOT_FOUND'});
}

class DatabaseAppException extends AppException {
  const DatabaseAppException(
    super.message, {
    super.code = 'DATABASE_ERROR',
    super.cause,
  });
}
