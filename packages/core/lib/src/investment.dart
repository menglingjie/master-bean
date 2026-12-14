import 'account.dart';
import 'amount.dart';
import 'decimal.dart';
import 'document.dart';
import 'price.dart';
import 'transaction.dart';

/// 投资统计口径。
enum ValuationBasis { cost, market }

/// 账本中的证券 commodity：显式声明类型，或出现在带成本/成交价格的 posting 中。
///
/// 独立 `price` 指令不参与证券识别：它既可能记录净值，也可能只是汇率
/// （如 `price USD 7.2 CNY`），不能据此把 commodity 从货币资产中排除。
Set<String> securityCommodities(LedgerDocument doc) {
  final result = <String>{
    for (final commodity in doc.commodities)
      if (commodity.isSecurity) commodity.currency,
  };
  for (final entry in doc.transactions) {
    for (final posting in entry.txn.postings) {
      final amount = posting.amount;
      if (amount != null && (posting.cost != null || posting.price != null)) {
        result.add(amount.currency);
      }
    }
  }
  return result;
}

/// 一个持仓批次。数量始终为正；异常账本产生的负批次仅用于展示警告。
final class Lot {
  final String account;
  final String commodity;
  final String acquiredDate;
  final Decimal units;
  final Decimal costPerUnit;
  final String currency;

  const Lot({
    required this.account,
    required this.commodity,
    required this.acquiredDate,
    required this.units,
    required this.costPerUnit,
    required this.currency,
  });

  Decimal get costBasis => units * costPerUnit;

  Lot copyWith({Decimal? units}) => Lot(
    account: account,
    commodity: commodity,
    acquiredDate: acquiredDate,
    units: units ?? this.units,
    costPerUnit: costPerUnit,
    currency: currency,
  );
}

/// 一个证券账户的当前持仓。
final class Holding {
  final String account;
  final String broker;
  final String commodity;
  final Decimal units;
  final Decimal costBasis;
  final String costCurrency;
  final PriceQuote? price;

  const Holding({
    required this.account,
    required this.broker,
    required this.commodity,
    required this.units,
    required this.costBasis,
    required this.costCurrency,
    this.price,
  });

  Decimal get averageCost =>
      units.isZero ? Decimal.fromInt(0) : costBasis.divide(units, scale: 6);

  Decimal get marketValue =>
      price == null ? costBasis : units * price!.amount.number;

  String get marketCurrency => price?.amount.currency ?? costCurrency;

  bool get hasMarketPrice => price != null;

  /// 报价币种与成本币种一致时才能直接相减；否则必须先按汇率折算。
  bool get hasComparableCurrency => marketCurrency == costCurrency;

  /// 成本币种与报价币种不同，当前没有汇率换算，浮动盈亏未折算。
  bool get hasCurrencyMismatch => !hasComparableCurrency;

  /// 报价与成本同币种时才可计算浮动盈亏；异币种报价需要汇率转换。
  ///
  /// 异币种时返回 0，仅表示“没有可计算的浮盈数字”，不代表真实盈亏为零。
  /// 展示层应先用 [hasCurrencyMismatch] 判断并显示“未折算”提示，
  /// 不得把这个 0 伪装成成本币种的盈亏。
  Decimal get unrealizedGain =>
      hasComparableCurrency ? marketValue - costBasis : Decimal.fromInt(0);
}

/// 投资报表：当前持仓、已实现盈亏、分红、费用与价格库。
final class InvestmentReport {
  final List<Holding> holdings;
  final PriceBook prices;
  final Map<String, Decimal> realizedGain;
  final Map<String, Decimal> dividends;
  final Map<String, Decimal> fees;
  final List<String> warnings;

  const InvestmentReport({
    required this.holdings,
    required this.prices,
    required this.realizedGain,
    this.dividends = const {},
    required this.fees,
    this.warnings = const [],
  });

  factory InvestmentReport.build(LedgerDocument doc, {String? onOrBefore}) {
    final inventory = _Inventory.build(doc, onOrBefore: onOrBefore);
    final prices = PriceBook.fromDocument(doc);
    final holdings = <Holding>[];
    for (final entry in inventory.lots.entries) {
      final key = _LotKey.parse(entry.key);
      final price = prices.latest(key.commodity, onOrBefore: onOrBefore);
      final lotsByCurrency = <String, List<Lot>>{};
      for (final lot in entry.value) {
        if (lot.units.isZero) continue;
        lotsByCurrency.putIfAbsent(lot.currency, () => []).add(lot);
      }
      for (final currencyLots in lotsByCurrency.entries) {
        var units = Decimal.fromInt(0);
        var cost = Decimal.fromInt(0);
        for (final lot in currencyLots.value) {
          units += lot.units;
          cost += lot.costBasis;
        }
        if (units.isZero) continue;
        holdings.add(
          Holding(
            account: key.account,
            broker: _brokerOf(key.account),
            commodity: key.commodity,
            units: units,
            costBasis: cost,
            costCurrency: currencyLots.key,
            price: price,
          ),
        );
      }
    }
    holdings.sort((a, b) {
      final byAccount = a.account.compareTo(b.account);
      if (byAccount != 0) return byAccount;
      final byCommodity = a.commodity.compareTo(b.commodity);
      if (byCommodity != 0) return byCommodity;
      return a.costCurrency.compareTo(b.costCurrency);
    });
    return InvestmentReport(
      holdings: holdings,
      prices: prices,
      realizedGain: inventory.realizedGain,
      dividends: inventory.dividends,
      fees: inventory.fees,
      warnings: inventory.warnings,
    );
  }

  List<String> get brokers {
    final result = holdings.map((h) => h.broker).toSet().toList()..sort();
    return result;
  }

  List<Holding> holdingsUnderBroker(String broker) =>
      holdings.where((h) => h.broker == broker).toList();

  List<Holding> holdingsForCommodity(String commodity) =>
      holdings.where((h) => h.commodity == commodity).toList();

  /// 成本币种与报价币种不同、浮动盈亏未折算的持仓。
  List<Holding> get unconvertedHoldings =>
      holdings.where((h) => h.hasCurrencyMismatch).toList();

  Map<String, Decimal> get totalCost =>
      _sum(holdings, (h) => h.costBasis, currency: (h) => h.costCurrency);

  Map<String, Decimal> get totalMarketValue =>
      _sum(holdings, (h) => h.marketValue, currency: (h) => h.marketCurrency);

  Map<String, Decimal> get totalUnrealizedGain => _sum(
    holdings.where((h) => h.hasComparableCurrency),
    (h) => h.unrealizedGain,
    currency: (h) => h.costCurrency,
  );

  static Map<String, Decimal> totalsFor(
    Iterable<Holding> holdings, {
    required ValuationBasis basis,
  }) {
    return switch (basis) {
      ValuationBasis.cost => _sum(
        holdings,
        (h) => h.costBasis,
        currency: (h) => h.costCurrency,
      ),
      ValuationBasis.market => _sum(
        holdings,
        (h) => h.marketValue,
        currency: (h) => h.marketCurrency,
      ),
    };
  }

  static Map<String, Decimal> _sum(
    Iterable<Holding> holdings,
    Decimal Function(Holding) value, {
    required String Function(Holding) currency,
  }) {
    final result = <String, Decimal>{};
    for (final holding in holdings) {
      final key = currency(holding);
      final number = value(holding);
      result.update(key, (v) => v + number, ifAbsent: () => number);
    }
    return result;
  }
}

final class _LotKey {
  final String account;
  final String commodity;

  const _LotKey(this.account, this.commodity);

  static String of(String account, String commodity) => '$account|$commodity';

  static _LotKey parse(String key) {
    final index = key.lastIndexOf('|');
    return _LotKey(key.substring(0, index), key.substring(index + 1));
  }
}

String _brokerOf(String account) {
  final parts = account.split(':');
  if (parts.length >= 4 && parts[0] == 'Assets' && parts[1] == 'Investments') {
    return parts[2];
  }
  return '';
}

final class _Inventory {
  final Map<String, List<Lot>> lots;
  final Map<String, Decimal> realizedGain;
  final Map<String, Decimal> dividends;
  final Map<String, Decimal> fees;
  final List<String> warnings;

  const _Inventory(
    this.lots,
    this.realizedGain,
    this.dividends,
    this.fees,
    this.warnings,
  );

  static _Inventory build(LedgerDocument doc, {String? onOrBefore}) {
    final lots = <String, List<Lot>>{};
    final realized = <String, Decimal>{};
    final dividends = <String, Decimal>{};
    final fees = <String, Decimal>{};
    final warnings = <String>[];
    final transactions = doc.transactions.toList().indexed.toList()
      // 同日交易保持文件顺序，与 beancount 一致；显式记录索引避免依赖
      // List.sort 是否稳定。
      ..sort((a, b) {
        final byDate = a.$2.txn.date.compareTo(b.$2.txn.date);
        return byDate != 0 ? byDate : a.$1.compareTo(b.$1);
      });

    void accumulate(Map<String, Decimal> map, String currency, Decimal value) {
      map.update(currency, (v) => v + value, ifAbsent: () => value);
    }

    for (final indexed in transactions) {
      final entry = indexed.$2;
      final txn = entry.txn;
      if (onOrBefore != null && txn.date.compareTo(onOrBefore) > 0) continue;
      if (entry.hasComplexPostings) continue;
      for (final posting in txn.postings) {
        final amount = posting.amount;
        // 费用、分红收入均归一化为正数展示；退款/红冲保留方向并冲减统计。
        if (amount != null && posting.cost == null) {
          if (posting.account.startsWith('Expenses:Investments:')) {
            accumulate(fees, amount.currency, amount.number);
          } else if (posting.account == 'Income:Investments:Dividends' ||
              posting.account.startsWith('Income:Investments:Dividends:')) {
            accumulate(dividends, amount.currency, -amount.number);
          }
        }
        final explicitCost = posting.cost;
        final price = posting.price;
        if (amount == null || (explicitCost == null && price == null)) continue;
        final units = amount.number;
        if (units.isZero) continue;
        // 只有 @ 的买入以成交价作为成本、交易日作为取得日期，使这类账本
        // 也能形成持仓并参与后续 FIFO 结转；显式成本批次语义保持不变。
        final cost =
            explicitCost ?? Cost(price!.number, price.currency, date: txn.date);
        final key = _LotKey.of(posting.account, amount.currency);
        final accountLots = lots.putIfAbsent(key, () => []);
        if (units.compareTo(Decimal.fromInt(0)) > 0) {
          final acquiredDate = cost.date ?? txn.date;
          final existingIndex = accountLots.indexWhere(
            (lot) =>
                lot.acquiredDate == acquiredDate &&
                lot.costPerUnit == cost.number &&
                lot.currency == cost.currency &&
                lot.units.compareTo(Decimal.fromInt(0)) > 0,
          );
          if (existingIndex >= 0) {
            final existing = accountLots[existingIndex];
            accountLots[existingIndex] = existing.copyWith(
              units: existing.units + units,
            );
          } else {
            accountLots.add(
              Lot(
                account: posting.account,
                commodity: amount.currency,
                acquiredDate: acquiredDate,
                units: units,
                costPerUnit: cost.number,
                currency: cost.currency,
              ),
            );
          }
          continue;
        }

        final hasPositiveLot = accountLots.any(
          (lot) => lot.units.compareTo(Decimal.fromInt(0)) > 0,
        );
        final hasCostCurrencyLot = accountLots.any(
          (lot) =>
              lot.units.compareTo(Decimal.fromInt(0)) > 0 &&
              lot.currency == cost.currency,
        );
        if (hasPositiveLot && !hasCostCurrencyLot) {
          warnings.add(
            '${txn.date} ${posting.account} 卖出/转出成本币种 '
            '${cost.currency} 与现有持仓批次币种不一致，'
            '未扣减持仓或计算已实现收益',
          );
          continue;
        }

        var remaining = -units;
        var removedCost = Decimal.fromInt(0);
        var removedUnits = Decimal.fromInt(0);
        accountLots.sort((a, b) => a.acquiredDate.compareTo(b.acquiredDate));
        for (var i = 0; i < accountLots.length && !remaining.isZero; i++) {
          final lot = accountLots[i];
          if (lot.units.compareTo(Decimal.fromInt(0)) <= 0 ||
              lot.currency != cost.currency ||
              (explicitCost != null &&
                  (lot.costPerUnit != cost.number ||
                      (cost.date != null && lot.acquiredDate != cost.date)))) {
            continue;
          }
          final take = lot.units.compareTo(remaining) <= 0
              ? lot.units
              : remaining;
          removedCost += take * lot.costPerUnit;
          removedUnits += take;
          remaining -= take;
          final left = lot.units - take;
          if (left.isZero) {
            accountLots.removeAt(i);
            i--;
          } else {
            accountLots[i] = lot.copyWith(units: left);
          }
        }
        if (!remaining.isZero) {
          warnings.add(
            '${txn.date} ${posting.account} 卖出/转出超过可用批次 '
            '${remaining.toPlainString()} ${amount.currency}',
          );
          accountLots.add(
            Lot(
              account: posting.account,
              commodity: amount.currency,
              acquiredDate: cost.date ?? txn.date,
              units: -remaining,
              costPerUnit: cost.number,
              currency: cost.currency,
            ),
          );
          removedCost += remaining * cost.number;
          removedUnits += remaining;
        }
        if (price != null && !removedUnits.isZero) {
          if (price.currency != cost.currency) {
            warnings.add(
              '${txn.date} ${posting.account} 成交价币种 ${price.currency} '
              '与结转成本币种 ${cost.currency} 不一致，未计算已实现收益',
            );
          } else {
            final gain = removedUnits * price.number - removedCost;
            accumulate(realized, price.currency, gain);
          }
        }
      }
    }
    return _Inventory(lots, realized, dividends, fees, warnings);
  }
}

/// 买入预览与交易。
final class BuyPlan {
  final Transaction transaction;
  final Decimal tradeAmount;
  final Decimal cashAmount;
  final Decimal fee;
  final String currency;

  const BuyPlan({
    required this.transaction,
    required this.tradeAmount,
    required this.cashAmount,
    required this.fee,
    required this.currency,
  });
}

/// 构造买入：份额 × 成本价 + 手续费 = 现金支出，严格平衡。
BuyPlan planBuy({
  required String date,
  required String securityAccount,
  required String cashAccount,
  required String feeAccount,
  required String commodity,
  required Decimal units,
  required Decimal price,
  required String currency,
  Decimal? fee,
  String? payee,
  String narration = '',
}) {
  final zero = Decimal.fromInt(0);
  final actualFee = fee ?? zero;
  if (units.compareTo(zero) <= 0) throw ArgumentError('买入份额必须大于零');
  if (price.compareTo(zero) <= 0) throw ArgumentError('买入价格必须大于零');
  if (actualFee.compareTo(zero) < 0) throw ArgumentError('手续费不能为负数');
  if (!Amount.isValidCurrency(commodity) || !Amount.isValidCurrency(currency)) {
    throw ArgumentError('非法货币代码');
  }
  final trade = units * price;
  final cash = trade + actualFee;
  final postings = <Posting>[
    Posting(cashAccount, Amount(-cash, currency)),
    Posting(
      securityAccount,
      Amount(units, commodity),
      Cost(price, currency, date: date),
    ),
    if (!actualFee.isZero) Posting(feeAccount, Amount(actualFee, currency)),
  ];
  return BuyPlan(
    transaction: Transaction(
      date: date,
      payee: payee,
      narration: narration,
      postings: postings,
    ),
    tradeAmount: trade,
    cashAmount: cash,
    fee: actualFee,
    currency: currency,
  );
}

Transaction buildBuy({
  required String date,
  required String securityAccount,
  required String cashAccount,
  required String feeAccount,
  required String commodity,
  required Decimal units,
  required Decimal price,
  required String currency,
  Decimal? fee,
  String? payee,
  String narration = '',
}) => planBuy(
  date: date,
  securityAccount: securityAccount,
  cashAccount: cashAccount,
  feeAccount: feeAccount,
  commodity: commodity,
  units: units,
  price: price,
  currency: currency,
  fee: fee,
  payee: payee,
  narration: narration,
).transaction;

/// 期初持仓预览与交易：把记账前已持有的份额作为显式成本批次入账。
final class InitialPositionPlan {
  final Transaction transaction;
  final Decimal units;
  final Decimal costPerUnit;
  final Decimal costBasis;
  final String currency;

  const InitialPositionPlan({
    required this.transaction,
    required this.units,
    required this.costPerUnit,
    required this.costBasis,
    required this.currency,
  });
}

/// 构造期初持仓：证券按成本入账，对方贷记期初权益，不经过现金账户。
///
/// 取得日期写入成本批次，后续卖出仍按 FIFO 结转。不同取得日期或成本的
/// 份额应分批调用本构造函数，分别形成 lot。
InitialPositionPlan planInitialPosition({
  required String date,
  required String securityAccount,
  required String commodity,
  required Decimal units,
  required Decimal costPerUnit,
  required String currency,
  String equityAccount = 'Equity:Opening-Balances',
  String? acquiredDate,
  String? payee,
  String narration = '',
}) {
  final zero = Decimal.fromInt(0);
  final effectiveAcquiredDate = acquiredDate ?? date;
  if (units.compareTo(zero) <= 0) throw ArgumentError('期初份额必须大于零');
  if (costPerUnit.compareTo(zero) <= 0) throw ArgumentError('期初成本必须大于零');
  if (!Amount.isValidCurrency(commodity) || !Amount.isValidCurrency(currency)) {
    throw ArgumentError('非法货币代码');
  }
  final datePattern = RegExp(r'^\d{4}-\d{2}-\d{2}$');
  if (!datePattern.hasMatch(date)) throw ArgumentError('非法日期: $date');
  if (!datePattern.hasMatch(effectiveAcquiredDate)) {
    throw ArgumentError('非法取得日期: $effectiveAcquiredDate');
  }
  if (effectiveAcquiredDate.compareTo(date) > 0) {
    throw ArgumentError('取得日期不能晚于期初日期');
  }
  if (!Account.isValid(securityAccount) || !Account.isValid(equityAccount)) {
    throw ArgumentError('非法账户');
  }
  final costBasis = units * costPerUnit;
  return InitialPositionPlan(
    transaction: Transaction(
      date: date,
      payee: payee,
      narration: narration,
      postings: [
        Posting(
          securityAccount,
          Amount(units, commodity),
          Cost(costPerUnit, currency, date: effectiveAcquiredDate),
        ),
        Posting(equityAccount, Amount(-costBasis, currency)),
      ],
    ),
    units: units,
    costPerUnit: costPerUnit,
    costBasis: costBasis,
    currency: currency,
  );
}

Transaction buildInitialPosition({
  required String date,
  required String securityAccount,
  required String commodity,
  required Decimal units,
  required Decimal costPerUnit,
  required String currency,
  String equityAccount = 'Equity:Opening-Balances',
  String? acquiredDate,
  String? payee,
  String narration = '',
}) => planInitialPosition(
  date: date,
  securityAccount: securityAccount,
  commodity: commodity,
  units: units,
  costPerUnit: costPerUnit,
  currency: currency,
  equityAccount: equityAccount,
  acquiredDate: acquiredDate,
  payee: payee,
  narration: narration,
).transaction;

/// 按金额申购时估算份额，最终现金支出以 planBuy 的精确计算为准。
Decimal unitsForAmount({
  required Decimal amount,
  required Decimal price,
  Decimal? fee,
  int scale = 4,
}) {
  final actualFee = fee ?? Decimal.fromInt(0);
  final net = amount - actualFee;
  if (net.compareTo(Decimal.fromInt(0)) <= 0) {
    throw ArgumentError('买入金额扣除手续费后必须大于零');
  }
  if (price.compareTo(Decimal.fromInt(0)) <= 0) {
    throw ArgumentError('净值必须大于零');
  }
  return net.divide(price, scale: scale);
}

/// 卖出时实际结转的一个批次。
final class SellLot {
  final Lot lot;
  final Decimal units;

  const SellLot(this.lot, this.units);

  Decimal get costBasis => units * lot.costPerUnit;
}

/// 卖出预览与交易。
final class SellPlan {
  final Transaction transaction;
  final List<SellLot> lots;
  final Decimal units;
  final Decimal price;
  final Decimal proceeds;
  final Decimal costBasis;
  final Decimal fee;
  final Decimal gain;
  final Decimal cashAmount;
  final String currency;

  const SellPlan({
    required this.transaction,
    required this.lots,
    required this.units,
    required this.price,
    required this.proceeds,
    required this.costBasis,
    required this.fee,
    required this.gain,
    required this.cashAmount,
    required this.currency,
  });

  Decimal get netGain => gain - fee;
}

/// 按 FIFO 构造卖出，每个结转批次生成一条显式成本 posting。
SellPlan planSell(
  LedgerDocument doc, {
  required String date,
  required String securityAccount,
  required String commodity,
  required String cashAccount,
  required String feeAccount,
  required String gainAccount,
  required Decimal units,
  required Decimal price,
  required String currency,
  Decimal? fee,
  String? payee,
  String narration = '',
}) {
  final zero = Decimal.fromInt(0);
  final actualFee = fee ?? zero;
  if (units.compareTo(zero) <= 0) throw ArgumentError('卖出份额必须大于零');
  if (price.compareTo(zero) <= 0) throw ArgumentError('卖出价格必须大于零');
  if (actualFee.compareTo(zero) < 0) throw ArgumentError('手续费不能为负数');
  final inventory = _Inventory.build(doc, onOrBefore: date);
  final availableLots = [
    for (final lot
        in inventory.lots[_LotKey.of(securityAccount, commodity)] ??
            const <Lot>[])
      if (lot.units.compareTo(zero) > 0 && lot.currency == currency) lot,
  ]..sort((a, b) => a.acquiredDate.compareTo(b.acquiredDate));
  final available = availableLots.fold<Decimal>(
    zero,
    (sum, lot) => sum + lot.units,
  );
  if (units.compareTo(available) > 0) {
    throw StateError(
      '可卖份额不足：当前 ${available.toPlainString()}，'
      '尝试卖出 ${units.toPlainString()}',
    );
  }
  var remaining = units;
  final sellLots = <SellLot>[];
  var costBasis = zero;
  for (final lot in availableLots) {
    if (remaining.isZero) break;
    final take = lot.units.compareTo(remaining) <= 0 ? lot.units : remaining;
    sellLots.add(SellLot(lot, take));
    costBasis += take * lot.costPerUnit;
    remaining -= take;
  }
  final proceeds = units * price;
  final gain = proceeds - costBasis;
  final cash = proceeds - actualFee;
  final priceAmount = Amount(price, currency);
  final postings = <Posting>[
    for (final sellLot in sellLots)
      Posting(
        securityAccount,
        Amount(-sellLot.units, commodity),
        Cost(
          sellLot.lot.costPerUnit,
          sellLot.lot.currency,
          date: sellLot.lot.acquiredDate,
        ),
        priceAmount,
      ),
    Posting(cashAccount, Amount(cash, currency)),
    if (!actualFee.isZero) Posting(feeAccount, Amount(actualFee, currency)),
    if (!gain.isZero) Posting(gainAccount, Amount(-gain, currency)),
  ];
  return SellPlan(
    transaction: Transaction(
      date: date,
      payee: payee,
      narration: narration,
      postings: postings,
    ),
    lots: sellLots,
    units: units,
    price: price,
    proceeds: proceeds,
    costBasis: costBasis,
    fee: actualFee,
    gain: gain,
    cashAmount: cash,
    currency: currency,
  );
}

Transaction buildSell(
  LedgerDocument doc, {
  required String date,
  required String securityAccount,
  required String commodity,
  required String cashAccount,
  required String feeAccount,
  required String gainAccount,
  required Decimal units,
  required Decimal price,
  required String currency,
  Decimal? fee,
  String? payee,
  String narration = '',
}) => planSell(
  doc,
  date: date,
  securityAccount: securityAccount,
  commodity: commodity,
  cashAccount: cashAccount,
  feeAccount: feeAccount,
  gainAccount: gainAccount,
  units: units,
  price: price,
  currency: currency,
  fee: fee,
  payee: payee,
  narration: narration,
).transaction;

/// 现金分红预览与交易。
final class CashDividendPlan {
  final Transaction transaction;
  final Decimal amount;
  final String currency;

  const CashDividendPlan({
    required this.transaction,
    required this.amount,
    required this.currency,
  });
}

/// 构造现金分红：现金增加，同时确认股息收入，严格平衡。
CashDividendPlan planCashDividend({
  required String date,
  required String cashAccount,
  required String incomeAccount,
  required Decimal amount,
  required String currency,
  String? payee,
  String narration = '',
}) {
  final zero = Decimal.fromInt(0);
  if (amount.compareTo(zero) <= 0) throw ArgumentError('分红金额必须大于零');
  if (!Amount.isValidCurrency(currency)) throw ArgumentError('非法货币代码');
  return CashDividendPlan(
    transaction: Transaction(
      date: date,
      payee: payee,
      narration: narration,
      postings: [
        Posting(cashAccount, Amount(amount, currency)),
        Posting(incomeAccount, Amount(-amount, currency)),
      ],
    ),
    amount: amount,
    currency: currency,
  );
}

Transaction buildCashDividend({
  required String date,
  required String cashAccount,
  required String incomeAccount,
  required Decimal amount,
  required String currency,
  String? payee,
  String narration = '',
}) => planCashDividend(
  date: date,
  cashAccount: cashAccount,
  incomeAccount: incomeAccount,
  amount: amount,
  currency: currency,
  payee: payee,
  narration: narration,
).transaction;

/// 红利再投预览与交易。
final class ReinvestDividendPlan {
  final Transaction transaction;
  final Decimal units;
  final Decimal price;
  final Decimal amount;
  final String currency;

  const ReinvestDividendPlan({
    required this.transaction,
    required this.units,
    required this.price,
    required this.amount,
    required this.currency,
  });
}

/// 构造红利再投：按再投价格形成新持仓批次，同时确认等额股息收入。
///
/// 不经过现金账户；[amount] 始终等于 [units] × [price]，避免估算份额
/// 造成分红金额与持仓成本不一致。
ReinvestDividendPlan planReinvestDividend({
  required String date,
  required String securityAccount,
  required String incomeAccount,
  required String commodity,
  required Decimal units,
  required Decimal price,
  required String currency,
  String? payee,
  String narration = '',
}) {
  final zero = Decimal.fromInt(0);
  if (units.compareTo(zero) <= 0) throw ArgumentError('再投份额必须大于零');
  if (price.compareTo(zero) <= 0) throw ArgumentError('再投价格必须大于零');
  if (!Amount.isValidCurrency(commodity) || !Amount.isValidCurrency(currency)) {
    throw ArgumentError('非法货币代码');
  }
  final amount = units * price;
  return ReinvestDividendPlan(
    transaction: Transaction(
      date: date,
      payee: payee,
      narration: narration,
      postings: [
        Posting(
          securityAccount,
          Amount(units, commodity),
          Cost(price, currency, date: date),
        ),
        Posting(incomeAccount, Amount(-amount, currency)),
      ],
    ),
    units: units,
    price: price,
    amount: amount,
    currency: currency,
  );
}

Transaction buildReinvestDividend({
  required String date,
  required String securityAccount,
  required String incomeAccount,
  required String commodity,
  required Decimal units,
  required Decimal price,
  required String currency,
  String? payee,
  String narration = '',
}) => planReinvestDividend(
  date: date,
  securityAccount: securityAccount,
  incomeAccount: incomeAccount,
  commodity: commodity,
  units: units,
  price: price,
  currency: currency,
  payee: payee,
  narration: narration,
).transaction;
