import 'package:master_bean_core/master_bean_core.dart';
import 'package:test/test.dart';

void main() {
  group('Decimal', () {
    test('parse 各种字面量', () {
      expect(Decimal.parse('35').toPlainString(), '35');
      expect(Decimal.parse('-12.50').toPlainString(), '-12.50');
      expect(Decimal.parse('.5').toPlainString(), '0.5');
      expect(Decimal.parse('+3.25').toPlainString(), '3.25');
      expect(Decimal.parse('0.00').isZero, isTrue);
    });

    test('parse 拒绝非法输入', () {
      expect(() => Decimal.parse(''), throwsFormatException);
      expect(() => Decimal.parse('abc'), throwsFormatException);
      expect(() => Decimal.parse('1+2'), throwsFormatException);
      expect(() => Decimal.parse('1,000'), throwsFormatException);
    });

    test('精确加减，无浮点误差', () {
      final r = Decimal.parse('0.1') + Decimal.parse('0.2');
      expect(r.toPlainString(), '0.3');
      final s = Decimal.parse('100') - Decimal.parse('35.5');
      expect(s.toPlainString(), '64.5');
      expect((Decimal.parse('35') + Decimal.parse('-35')).isZero, isTrue);
    });

    test('相等与比较忽略 scale', () {
      expect(Decimal.parse('1.50'), Decimal.parse('1.5'));
      expect(Decimal.parse('1.5').hashCode, Decimal.parse('1.50').hashCode);
      expect(Decimal.parse('2').compareTo(Decimal.parse('10.1')) < 0, isTrue);
    });
  });
}
