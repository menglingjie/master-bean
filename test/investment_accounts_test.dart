import 'package:flutter_test/flutter_test.dart';
import 'package:master_bean/investment_accounts.dart';

void main() {
  test('港股代码补齐五位前导零，A股/ETF/场外基金保持六位', () {
    expect(securityCommodityCode(market: 'HK', code: '1810'), 'HK-01810');
    expect(securityCommodityCode(market: 'HK', code: '01810'), 'HK-01810');
    expect(securityCommodityCode(market: 'HK', code: '700'), 'HK-00700');
    expect(securityCommodityCode(market: 'A', code: '600519'), 'SH-600519');
    expect(securityCommodityCode(market: 'A', code: '510300'), 'SH-510300');
    expect(securityCommodityCode(market: 'A', code: '159915'), 'SZ-159915');
    expect(
      securityCommodityCode(market: 'FUND', code: '005827'),
      'FUND-005827',
    );
  });
}
