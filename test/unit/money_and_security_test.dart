import 'package:flutter_test/flutter_test.dart';
import 'package:pos_ims_crm/core/security/password_hasher.dart';
import 'package:pos_ims_crm/core/utils/money.dart';

void main() {
  group('Money decimal-safe arithmetic', () {
    test('parses strings accurately without floating point drift', () {
      expect(Money.parse('1250.50').minorUnits, 125050);
      expect(Money.parse('0.1').minorUnits, 10);
      expect(Money.parse('0.2').minorUnits, 20);
      expect((Money.parse('0.1') + Money.parse('0.2')).minorUnits, 30);
      expect(Money.parse('1,234.565').minorUnits, 123457); // half-up
      expect(Money.parse('-99.95').minorUnits, -9995);
    });

    test('computes basis point tax and discounts with half-up rounding', () {
      const price = Money(10000); // 100.00
      expect(price.percentBps(1700), const Money(1700)); // 17%
      expect(const Money(105).percentBps(500), const Money(5)); // 1.05 * 5% = 0.0525 -> 0.05
      expect(const Money(110).percentBps(500), const Money(6)); // 1.10 * 5% = 0.055 -> 0.06
    });

    test('formats currency cleanly', () {
      expect(const Money(125050).format(symbol: 'Rs.'), 'Rs. 1,250.50');
      expect(const Money(-500).format(symbol: 'Rs.'), '-Rs. 5.00');
    });
  });

  group('PasswordHasher PBKDF2-HMAC-SHA256', () {
    test('verifies matching password and rejects wrong password', () {
      final salt = PasswordHasher.generateSalt();
      final hash = PasswordHasher.hashPassword('SecurePass#2026', salt);

      expect(PasswordHasher.verifyPassword('SecurePass#2026', salt, hash), isTrue);
      expect(PasswordHasher.verifyPassword('WrongPass', salt, hash), isFalse);
    });
  });
}
