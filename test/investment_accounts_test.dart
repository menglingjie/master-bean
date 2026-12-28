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

  test('证券代码空白、大小写与未知市场回退规则', () {
    expect(securityCommodityCode(market: 'A', code: '  '), '');
    expect(securityCommodityCode(market: 'A', code: ' 600519 '), 'SH-600519');
    expect(securityCommodityCode(market: 'US', code: ' aapl '), 'US-AAPL');
    expect(securityCommodityCode(market: 'HK', code: 'abc'), 'HK-ABC');
    expect(securityCommodityCode(market: 'A', code: '000001'), 'SZ-000001');
    expect(securityCommodityCode(market: 'OTHER', code: '600000'), 'SH-600000');
    expect(securityCommodityCode(market: 'OTHER', code: '300001'), 'SZ-300001');
  });

  test('平台代码与账户路径工具', () {
    expect(normalizedBrokerCode('  htzq  '), 'HTZQ');
    expect(brokerAccountForCode(' htzq '), 'Assets:Investments:HTZQ');
    expect(isInvestmentAccountPath(investmentRootAccount), isTrue);
    expect(
      isInvestmentAccountPath('Assets:Investments:HTZQ:Cash'),
      isTrue,
    );
    expect(isInvestmentAccountPath('Assets:InvestmentsX'), isFalse);
    expect(isInvestmentAccountPath('Assets:Bank'), isFalse);

    expect(
      brokerCodeOfAccount('Assets:Investments:HTZQ'),
      'HTZQ',
    );
    expect(
      brokerCodeOfAccount('Assets:Investments:HTZQ:Cash'),
      'HTZQ',
    );
    expect(brokerCodeOfAccount('Assets:Broker:HTZQ'), 'HTZQ');
    expect(brokerCodeOfAccount('Assets:Other'), 'Other');
    expect(brokerCodeOfAccount('Assets'), 'Assets');
  });
}
