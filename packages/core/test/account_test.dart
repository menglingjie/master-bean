import 'package:master_bean_core/master_bean_core.dart';
import 'package:test/test.dart';

void main() {
  group('Account.isValid', () {
    test('合法账户', () {
      expect(Account.isValid('Assets:Bank:ICBC'), isTrue);
      expect(Account.isValid('Expenses:Food'), isTrue);
      expect(Account.isValid('Liabilities:CreditCard:CMB'), isTrue);
      expect(Account.isValid('Income:Salary'), isTrue);
      expect(Account.isValid('Equity:Opening-Balances'), isTrue);
    });

    test('非法账户', () {
      expect(Account.isValid('Assets'), isFalse); // 只有一段
      expect(Account.isValid('Foo:Bar'), isFalse); // 非法根账户
      expect(Account.isValid('assets:Bank'), isFalse); // 根账户大小写
      expect(Account.isValid('Expenses:food'), isFalse); // 段首小写
      expect(Account.isValid('Expenses:'), isFalse); // 空段
      expect(Account.isValid('Expenses:Food:'), isFalse);
    });
  });

  group('Account.isValidComponent', () {
    test('供分级编辑器校验单个路径段', () {
      expect(Account.isValidComponent('Bank'), isTrue);
      expect(Account.isValidComponent('ICBC'), isTrue);
      expect(Account.isValidComponent('2026'), isTrue);
      expect(Account.isValidComponent('Opening-Balances'), isTrue);
      expect(Account.isValidComponent('bank'), isFalse);
      expect(Account.isValidComponent('We Chat'), isFalse);
      expect(Account.isValidComponent('微信'), isFalse);
      expect(Account.isValidComponent(''), isFalse);
    });
  });

  group('Amount.isValidCurrency', () {
    test('货币代码', () {
      expect(Amount.isValidCurrency('CNY'), isTrue);
      expect(Amount.isValidCurrency('USD'), isTrue);
      expect(Amount.isValidCurrency('cny'), isFalse);
      expect(Amount.isValidCurrency(''), isFalse);
    });
  });
}
