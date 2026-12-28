import 'account.dart';
import 'amount.dart';
import 'data_language.dart';
import 'decimal.dart';
import 'document.dart';
import 'equity_accounts.dart';
import 'errors.dart';
import 'iso_date.dart';
import 'price.dart';
import 'transaction.dart';

/// 投资统计口径。
enum ValuationBasis { cost, market }

/// 投资账户根路径：`Assets:Investments` 下的账户按证券账户处理。
const _investmentRoot = 'Assets:Investments';

/// 账本中声明的券商/投资平台分组账户。
List<String> _brokerAccounts(LedgerDocument doc) => [
  for (final open in doc.openDirectives)
    if (open.isBroker) open.account,
];

/// 是否为投资/证券账户：标准 `Assets:Investments` 路径，或已声明券商分组之下。
///
/// 只有这类账户上的 `@` 才按成交价处理；普通资产账户（如 `Assets:Cash`、
/// `Assets:USDCash`）上的 `@` 是外币兑换汇率，不能据此把货币误判为证券。
bool _isSecurityAccount(String account, List<String> brokerAccounts) {
  if (account == _investmentRoot || account.startsWith('$_investmentRoot:')) {
    return true;
  }
  for (final broker in brokerAccounts) {
    if (account == broker || account.startsWith('$broker:')) return true;
  }
  return false;
}

/// 账本中的证券 commodity：显式声明类型，或出现在带成本/成交价格的 posting 中。
///
/// 独立 `price` 指令不参与证券识别：它既可能记录净值，也可能只是汇率
/// （如 `price USD 7.2 CNY`），不能据此把 commodity 从货币资产中排除。
///
/// 显式成本 `{}` 只用于证券批次，因此任何带成本的 posting 都按证券识别。
/// 仅有 `@` 成交价的 posting 需要位于证券账户（投资平台/券商之下）或对应
/// commodity 已显式声明，否则视为普通资产账户上的外币兑换：例如
/// `Assets:USDCash 100 USD @ 7.2 CNY` 中的 `USD` 是货币，不是证券。
Set<String> securityCommodities(LedgerDocument doc) {
  final result = <String>{
    for (final commodity in doc.commodities)
      if (commodity.isSecurity) commodity.currency,
  };
  final brokerAccounts = _brokerAccounts(doc);
  for (final entry in doc.transactions) {
    for (final posting in entry.txn.postings) {
      final amount = posting.amount;
      if (amount == null) continue;
      if (posting.cost != null) {
        result.add(amount.currency);
      } else if (posting.price != null &&
          _isSecurityAccount(posting.account, brokerAccounts)) {
        result.add(amount.currency);
      }
    }
  }
  return result;
}

/// 是否为投资收入账户（包含 `Income:Investments` 及其全部子账户）。
///
/// 投资收入不进日常收支，而是由 [InvestmentReport] 按收益、分红和其他
/// 投资收入分别承接。账户判断集中在这里，避免各报表的前缀规则不一致。
bool isInvestmentIncomeAccount(String account) =>
    account == 'Income:Investments' ||
    account.startsWith('Income:Investments:');

bool _isAccountOrChild(String account, String root) =>
    account == root || account.startsWith('$root:');

bool _isRealizedGainAccount(String account) =>
    _isAccountOrChild(account, 'Income:Investments:Gains');

const dividendIncomeRoot = 'Income:Investments:Dividends';

bool _isDividendAccount(String account) =>
    _isAccountOrChild(account, dividendIncomeRoot);

/// 平台账户对应的分红子账户路径段：标准平台路径使用平台代码，非标准路径把
/// 完整路径扁平化，避免不同父路径下的同代码平台落到同一分红账户。
String _dividendBrokerComponentOf(String brokerAccount) {
  const standardPrefix = 'Assets:Investments:';
  if (brokerAccount.startsWith(standardPrefix)) {
    final rest = brokerAccount.substring(standardPrefix.length);
    if (rest.isNotEmpty &&
        !rest.contains(':') &&
        Account.isValidComponent(rest)) {
      return rest;
    }
  }
  final flattened = brokerAccount
      .split(':')
      .where((part) => part.isNotEmpty)
      .join('-');
  if (!Account.isValidComponent(flattened)) {
    throw CodedArgumentError(
      CoreError(CoreErrorCode.invalidInvestmentBrokerAccount, {
        'account': brokerAccount,
      }),
    );
  }
  return flattened;
}

/// 按证券与投资平台归属的分红收入子账户：
/// `Income:Investments:Dividends:<broker>:<commodity>`。
///
/// [brokerAccount] 为空时退化为 `Dividends:<commodity>`（仅按证券归属），供
/// 无平台上下文的调用方使用。同一只股票在不同平台应传入各自平台账户，这样
/// 分红可按证券账户区分，同时仍能按 commodity 汇总到证券维度。
String dividendIncomeAccountFor(String commodity, {String? brokerAccount}) {
  if (!Amount.isValidCurrency(commodity)) {
    throw CodedArgumentError(
      CoreError(CoreErrorCode.invalidSecurityCode, {'code': commodity}),
    );
  }
  final broker = brokerAccount?.trim() ?? '';
  if (broker.isEmpty) return '$dividendIncomeRoot:$commodity';
  final component = _dividendBrokerComponentOf(broker);
  return '$dividendIncomeRoot:$component:$commodity';
}

/// 从分红收入账户反推证券 commodity；兼容 `Dividends:<commodity>` 与
/// `Dividends:<broker>:<commodity>`。根账户或无法识别时返回 null。
String? dividendCommodityForAccount(String account) {
  final prefix = '$dividendIncomeRoot:';
  if (!account.startsWith(prefix)) return null;
  final rest = account.substring(prefix.length);
  if (rest.isEmpty) return null;
  final last = rest.split(':').last;
  if (!Amount.isValidCurrency(last)) return null;
  return last;
}

/// 从分红收入账户提取平台路径段；旧格式 `Dividends:<commodity>` 返回 null。
String? dividendBrokerComponentForAccount(String account) {
  final prefix = '$dividendIncomeRoot:';
  if (!account.startsWith(prefix)) return null;
  final rest = account.substring(prefix.length);
  final parts = rest.split(':');
  if (parts.length < 2) return null;
  return parts[parts.length - 2];
}

/// 从投资收入子账户路径提取首段 commodity；普通根账户返回 null。
String? _incomeSubAccountCommodity(String account, String root) {
  final prefix = '$root:';
  if (!account.startsWith(prefix)) return null;
  final rest = account.substring(prefix.length);
  final first = rest.split(':').first;
  if (!Amount.isValidCurrency(first)) return null;
  return first;
}

/// 交易内所有证券 posting 都指向同一证券账户与 commodity 时返回该身份。
///
/// 用于把显式投资收益/红利再投收入 posting 归属到具体证券账户：卖出交易的
/// 收益 posting 通常写在汇总账户 `Income:Investments:Gains`，但同一笔交易里
/// 只有一只证券（可能拆成多条 FIFO 批次 posting）。多只证券混合交易返回 null。
({String account, String commodity})? _singleSecurityPosting(
  Transaction txn,
  List<String> brokerAccounts,
  Set<String> declaredSecurities,
) {
  final identities = <String, ({String account, String commodity})>{};
  for (final posting in txn.postings) {
    final amount = posting.amount;
    if (amount == null) continue;
    if (posting.cost == null) {
      if (posting.price == null) continue;
      if (!_isSecurityAccount(posting.account, brokerAccounts) &&
          !declaredSecurities.contains(amount.currency)) {
        continue;
      }
    }
    identities.putIfAbsent(
      '${posting.account}\u0000${amount.currency}',
      () => (account: posting.account, commodity: amount.currency),
    );
  }
  return identities.length == 1 ? identities.values.single : null;
}

/// 一个持仓批次。数量始终为正；异常账本产生的负批次仅用于展示警告。
final class Lot {
  final String account;
  final String commodity;
  final String acquiredDate;
  final Decimal units;
  final Decimal costPerUnit;
  final String currency;

  /// 批次在账本中的原始录入顺序，用于同日批次的稳定 FIFO tie-break。
  ///
  /// 同一取得日期可能存在多个不同成本批次；只按日期排序会依赖
  /// `List.sort` 的稳定性（Dart 不保证），导致结转成本不确定。
  final int sequence;

  const Lot({
    required this.account,
    required this.commodity,
    required this.acquiredDate,
    required this.units,
    required this.costPerUnit,
    required this.currency,
    this.sequence = 0,
  });

  Decimal get costBasis => units * costPerUnit;

  Lot copyWith({Decimal? units}) => Lot(
    account: account,
    commodity: commodity,
    acquiredDate: acquiredDate,
    units: units ?? this.units,
    costPerUnit: costPerUnit,
    currency: currency,
    sequence: sequence,
  );
}

/// FIFO 排序：先按取得日期，再按批次原始录入顺序。
///
/// 买入、卖出扣减和卖出预览必须共用这一规则，保证同日多个成本批次
/// 始终按录入顺序结转，预览与最终入账结果一致。
int _compareLotsByFifo(Lot a, Lot b) {
  final byDate = a.acquiredDate.compareTo(b.acquiredDate);
  if (byDate != 0) return byDate;
  return a.sequence.compareTo(b.sequence);
}

/// 一个证券账户的当前持仓。
final class Holding {
  final String account;

  /// 平台账户完整路径；不依赖 `Assets:Investments` 路径约定。
  final String brokerAccount;

  /// 平台代码（用于展示/旧版按代码汇总）；同代码但不同父路径时以
  /// [brokerAccount] 为准。
  final String broker;
  final String commodity;
  final Decimal units;
  final Decimal costBasis;
  final String costCurrency;
  final PriceQuote? price;

  const Holding({
    required this.account,
    required this.brokerAccount,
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

/// 投资报表：当前持仓、已实现盈亏、分红、其他投资收入、费用与价格库。
final class InvestmentReport {
  final List<Holding> holdings;
  final PriceBook prices;
  final Map<String, Decimal> realizedGain;
  final Map<String, Decimal> dividends;

  /// 按证券 commodity 归集的已实现盈亏：commodity -> 货币 -> 金额。
  /// 汇总账户上的收益 posting 在交易只有一只证券时也会归属到该证券；
  /// 无法归属的手工收益仍只出现在 [realizedGain]。
  final Map<String, Map<String, Decimal>> realizedGainByCommodity;

  /// 按证券 commodity 归集的分红收入：commodity -> 货币 -> 金额。
  /// 未归属到具体证券的分红仍只出现在 [dividends] 中。
  final Map<String, Map<String, Decimal>> dividendsByCommodity;

  /// 按证券账户（含平台）归集的已实现盈亏：account -> 货币 -> 金额。
  final Map<String, Map<String, Decimal>> realizedGainBySecurityAccount;

  /// 按证券账户（含平台）归集的分红收入：account -> 货币 -> 金额。
  final Map<String, Map<String, Decimal>> dividendsBySecurityAccount;

  /// 每个证券最近一次买入/取得批次的每份成本：commodity -> 价格。
  ///
  /// 仅在缺少 `price` 指令和交易 `@` 价时作为表单参考价回退，不参与持仓估值；
  /// 估值无净值时仍按成本合计计市值并标记“净值未更新”。
  final Map<String, PriceQuote> latestBuyPrices;

  /// 利息等其他投资收入；按收入账户的负数 posting 归一化为正数。
  /// 收益与分红分别在 [realizedGain]、[dividends] 中展示，不重复计入这里。
  final Map<String, Decimal> otherIncome;
  final Map<String, Decimal> fees;

  /// 结构化持仓警告（错误码 + 参数），UI/CLI 按当前语言本地化。
  final List<CoreError> warningDetails;

  const InvestmentReport({
    required this.holdings,
    required this.prices,
    required this.realizedGain,
    this.dividends = const {},
    this.realizedGainByCommodity = const {},
    this.dividendsByCommodity = const {},
    this.realizedGainBySecurityAccount = const {},
    this.dividendsBySecurityAccount = const {},
    this.latestBuyPrices = const {},
    this.otherIncome = const {},
    required this.fees,
    this.warningDetails = const [],
  });

  /// 兼容旧调用方：中文警告文案列表。
  List<String> get warnings => [
    for (final warning in warningDetails) warning.zhMessage,
  ];

  factory InvestmentReport.build(LedgerDocument doc, {String? onOrBefore}) {
    final inventory = _Inventory.build(doc, onOrBefore: onOrBefore);
    final prices = PriceBook.fromDocument(doc);
    final brokerAccounts = doc.openDirectives.where((a) => a.isBroker).toList();
    String brokerAccountOf(String account) {
      String? matched;
      for (final broker in brokerAccounts) {
        if (account == broker.account ||
            account.startsWith('${broker.account}:')) {
          if (matched == null || broker.account.length > matched.length) {
            matched = broker.account;
          }
        }
      }
      if (matched != null) return matched;
      // 旧账本可能没有 open 的 broker 分组，仍按标准路径回退识别平台。
      final parts = account.split(':');
      if (parts.length >= 4 &&
          parts[0] == 'Assets' &&
          parts[1] == 'Investments') {
        return '${parts[0]}:${parts[1]}:${parts[2]}';
      }
      return '';
    }

    final latestBuyPrices = <String, PriceQuote>{};
    final zero = Decimal.fromInt(0);
    for (final entry in doc.transactions) {
      if (onOrBefore != null && entry.txn.date.compareTo(onOrBefore) > 0) {
        continue;
      }
      for (final posting in entry.txn.postings) {
        final amount = posting.amount;
        final cost = posting.cost;
        if (amount == null || cost == null) continue;
        // 正份额带成本表示买入/再投/期初等取得批次；卖出是负份额，不参与回退。
        if (amount.number.compareTo(zero) <= 0) continue;
        final quote = PriceQuote(
          date: entry.txn.date,
          commodity: amount.currency,
          amount: Amount(cost.number, cost.currency),
          fromPriceDirective: false,
        );
        final existing = latestBuyPrices[amount.currency];
        if (existing == null || quote.date.compareTo(existing.date) >= 0) {
          latestBuyPrices[amount.currency] = quote;
        }
      }
    }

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
        final brokerAccount = brokerAccountOf(key.account);
        holdings.add(
          Holding(
            account: key.account,
            brokerAccount: brokerAccount,
            broker: _brokerCodeOf(brokerAccount),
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
      realizedGainByCommodity: inventory.realizedGainByCommodity,
      dividendsByCommodity: inventory.dividendsByCommodity,
      realizedGainBySecurityAccount: inventory.realizedGainBySecurityAccount,
      dividendsBySecurityAccount: inventory.dividendsBySecurityAccount,
      latestBuyPrices: latestBuyPrices,
      otherIncome: inventory.otherIncome,
      fees: inventory.fees,
      warningDetails: inventory.warnings,
    );
  }

  List<String> get brokers {
    final result = holdings.map((h) => h.broker).toSet().toList()..sort();
    return result;
  }

  List<Holding> holdingsUnderBroker(String broker) =>
      holdings.where((h) => h.broker == broker).toList();

  /// 按平台账户完整路径汇总持仓；路径不同的同名平台不会混在一起。
  List<Holding> holdingsUnderBrokerAccount(String brokerAccount) =>
      holdings.where((h) => h.brokerAccount == brokerAccount).toList();

  List<Holding> holdingsForCommodity(String commodity) =>
      holdings.where((h) => h.commodity == commodity).toList();

  /// 表单参考价：优先最新价格/净值（`price` 指令优先，其次交易 `@` 价），
  /// 都没有时回退到最近一次买入/取得该证券的每份成本；仍没有返回 null。
  PriceQuote? referencePrice(String commodity) {
    if (commodity.isEmpty) return null;
    return prices.latest(commodity) ?? latestBuyPrices[commodity];
  }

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

  /// 某只证券的累计分红（按货币，含全部平台）。
  Map<String, Decimal> dividendsForCommodity(String commodity) =>
      dividendsByCommodity[commodity] ?? const {};

  /// 某只证券的已实现盈亏（按货币，含全部平台）。
  Map<String, Decimal> realizedGainForCommodity(String commodity) =>
      realizedGainByCommodity[commodity] ?? const {};

  /// 某个证券账户的累计分红（按货币，区分平台）。
  Map<String, Decimal> dividendsForAccount(String account) =>
      dividendsBySecurityAccount[account] ?? const {};

  /// 某个证券账户的已实现盈亏（按货币，区分平台）。
  Map<String, Decimal> realizedGainForAccount(String account) =>
      realizedGainBySecurityAccount[account] ?? const {};

  /// 某个持仓账户的累计分红（按货币）。
  ///
  /// 优先使用按证券账户归集的金额；兼容旧账本只有按证券（未带平台）的
  /// 分红：仅当该证券只在一个账户持有时才可安全归到该账户，多账户并存时
  /// 需看证券维度合计，避免把同一笔分红重复算给各平台。
  Map<String, Decimal> dividendsForHolding(Holding holding) {
    final specific = dividendsBySecurityAccount[holding.account];
    if (specific != null && specific.isNotEmpty) return specific;
    final accounts = {
      for (final h in holdings)
        if (h.commodity == holding.commodity) h.account,
    };
    if (accounts.length == 1 && accounts.contains(holding.account)) {
      return dividendsForCommodity(holding.commodity);
    }
    return const {};
  }

  /// 某个持仓账户的已实现盈亏（按货币）。
  Map<String, Decimal> realizedGainForHolding(Holding holding) =>
      realizedGainForAccount(holding.account);

  /// 某个持仓账户的累计收益 = 该账户浮动盈亏 + 已实现盈亏 + 累计分红。
  Map<String, Decimal> totalReturnForHolding(Holding holding) {
    final result = <String, Decimal>{};
    void add(Map<String, Decimal> values) {
      for (final entry in values.entries) {
        result.update(
          entry.key,
          (v) => v + entry.value,
          ifAbsent: () => entry.value,
        );
      }
    }

    if (holding.hasComparableCurrency) {
      add({holding.costCurrency: holding.unrealizedGain});
    }
    add(realizedGainForHolding(holding));
    add(dividendsForHolding(holding));
    return result;
  }

  /// 某只证券的浮动盈亏（全部平台同 commodity 持仓，按成本币种）。
  Map<String, Decimal> unrealizedGainForCommodity(String commodity) => _sum(
    holdings.where((h) => h.commodity == commodity && h.hasComparableCurrency),
    (h) => h.unrealizedGain,
    currency: (h) => h.costCurrency,
  );

  /// 某只证券的累计收益 = 浮动盈亏 + 已实现盈亏 + 累计分红。
  ///
  /// 除息造成的价格回落会拉低浮动盈亏，但现金分红/红利再投已计入分红收入，
  /// 合计到证券维度即可看到完整收益，不会把分红误判为亏损。
  Map<String, Decimal> totalReturnForCommodity(String commodity) {
    final result = <String, Decimal>{};
    void add(Map<String, Decimal> values) {
      for (final entry in values.entries) {
        result.update(
          entry.key,
          (v) => v + entry.value,
          ifAbsent: () => entry.value,
        );
      }
    }

    add(unrealizedGainForCommodity(commodity));
    add(realizedGainForCommodity(commodity));
    add(dividendsForCommodity(commodity));
    return result;
  }

  /// 全部持仓与已实现/分红合并后的累计收益（按货币）。
  Map<String, Decimal> get totalReturn {
    final result = <String, Decimal>{};
    void add(Map<String, Decimal> values) {
      for (final entry in values.entries) {
        result.update(
          entry.key,
          (v) => v + entry.value,
          ifAbsent: () => entry.value,
        );
      }
    }

    add(totalUnrealizedGain);
    add(realizedGain);
    add(dividends);
    return result;
  }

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

/// 从平台账户路径提取展示用平台代码：取最后一段，不要求固定路径层级。
String _brokerCodeOf(String brokerAccount) {
  if (brokerAccount.isEmpty) return '';
  final parts = brokerAccount.split(':');
  return parts.isEmpty ? brokerAccount : parts.last;
}

/// 一笔交易对某个批次造成的数量变化。红冲时按相反顺序应用逆变化，
/// 因而能恢复真实的取得日期和成本，而不是把红冲当成一笔新的买入。
final class _LotChange {
  final String key;
  final String account;
  final String commodity;
  final String acquiredDate;
  final Decimal costPerUnit;
  final String currency;
  final int sequence;
  final Decimal delta;

  const _LotChange({
    required this.key,
    required this.account,
    required this.commodity,
    required this.acquiredDate,
    required this.costPerUnit,
    required this.currency,
    required this.sequence,
    required this.delta,
  });

  bool matches(Lot lot) =>
      lot.account == account &&
      lot.commodity == commodity &&
      lot.acquiredDate == acquiredDate &&
      lot.costPerUnit == costPerUnit &&
      lot.currency == currency &&
      lot.sequence == sequence;

  _LotChange inverse() => _LotChange(
    key: key,
    account: account,
    commodity: commodity,
    acquiredDate: acquiredDate,
    costPerUnit: costPerUnit,
    currency: currency,
    sequence: sequence,
    delta: -delta,
  );

  Lot toLot(Decimal units) => Lot(
    account: account,
    commodity: commodity,
    acquiredDate: acquiredDate,
    units: units,
    costPerUnit: costPerUnit,
    currency: currency,
    sequence: sequence,
  );
}

final class _TransactionEffect {
  final Transaction txn;
  final List<_LotChange> lotChanges;

  /// 仅记录由 `@` 推导的已实现收益
  /// （证券账户 + commodity -> 货币 -> 金额），显式收益 posting 不在这里重复记录。
  final Map<({String account, String commodity}), Map<String, Decimal>>
  derivedRealized;
  final bool isReversal;
  bool consumed = false;

  _TransactionEffect(
    this.txn,
    this.lotChanges,
    this.derivedRealized, {
    required this.isReversal,
  });
}

bool _hasSecurityPostings(Transaction txn) => txn.postings.any(
  (posting) =>
      posting.amount != null && (posting.cost != null || posting.price != null),
);

bool _hasInvestmentIncomePostings(Transaction txn) => txn.postings.any(
  (posting) =>
      posting.amount != null &&
      posting.cost == null &&
      isInvestmentIncomeAccount(posting.account),
);

/// 纯成交价格交易没有显式收益 posting 时，镜像交易和普通再次买入在账本
/// 结构上完全相同。用明确的红冲摘要区分二者；有显式投资收入的镜像交易
/// 则可以直接认定为红冲。
bool _hasReversalNarration(Transaction txn) {
  final text = '${txn.payee ?? ''} ${txn.narration}'.toLowerCase();
  return RegExp(r'红冲|冲正|冲销|撤销|revers|void').hasMatch(text);
}

String _decimalSignature(Decimal value) {
  var unscaled = value.unscaled;
  var scale = value.scale;
  final ten = BigInt.from(10);
  while (scale > 0 && unscaled % ten == BigInt.zero) {
    unscaled = unscaled ~/ ten;
    scale--;
  }
  return '$unscaled/$scale';
}

String _postingSignature(Posting posting, {required bool negateAmounts}) {
  final amount = posting.amount;
  final amountKey = amount == null
      ? 'null'
      : '${_decimalSignature(negateAmounts ? -amount.number : amount.number)}:'
            '${amount.currency}';
  final cost = posting.cost;
  final costKey = cost == null
      ? '-'
      : '${_decimalSignature(cost.number)}:${cost.currency}:'
            '${cost.date ?? ''}:${cost.label ?? ''}';
  final price = posting.price;
  final priceKey = price == null
      ? '-'
      : '${_decimalSignature(price.number)}:${price.currency}';
  return '${posting.account}\u0002$amountKey\u0002$costKey\u0002$priceKey';
}

/// 交易签名忽略日期、摘要和 posting 顺序，但保留账户、数量、成本与成交价。
/// 用反号数量查找另一笔交易，即可识别完整红冲。
String _transactionSignature(Transaction txn, {bool negateAmounts = false}) {
  final postings = [
    for (final posting in txn.postings)
      _postingSignature(posting, negateAmounts: negateAmounts),
  ]..sort();
  return postings.join('\u0001');
}

_TransactionEffect? _findReversal(
  Transaction txn,
  Map<String, List<_TransactionEffect>> effectsBySignature,
) {
  if (!_hasSecurityPostings(txn)) return null;
  if (!_hasReversalNarration(txn) && !_hasInvestmentIncomePostings(txn)) {
    return null;
  }
  final candidates =
      effectsBySignature[_transactionSignature(txn, negateAmounts: true)];
  if (candidates == null) return null;
  for (final candidate in candidates.reversed) {
    if (!candidate.consumed &&
        !candidate.isReversal &&
        _hasSecurityPostings(candidate.txn)) {
      return candidate;
    }
  }
  return null;
}

void _applyLotChange(
  Map<String, List<Lot>> lots,
  _LotChange change,
  Decimal delta,
  Transaction txn,
  List<CoreError> warnings,
) {
  if (delta.isZero) return;
  final accountLots = lots.putIfAbsent(change.key, () => []);
  final index = accountLots.indexWhere(change.matches);
  if (index >= 0) {
    final lot = accountLots[index];
    final units = lot.units + delta;
    if (units.isZero) {
      accountLots.removeAt(index);
    } else {
      accountLots[index] = lot.copyWith(units: units);
    }
    return;
  }

  // 原批次后来又被其他交易消耗时，保留负批次并给出警告，不静默丢数量。
  accountLots.add(change.toLot(delta));
  if (delta.compareTo(Decimal.fromInt(0)) < 0) {
    warnings.add(
      CoreError(CoreErrorCode.holdingReversalMissingLot, {
        'date': txn.date,
        'account': change.account,
        'commodity': change.commodity,
      }),
    );
  }
}

final class _Inventory {
  final Map<String, List<Lot>> lots;
  final Map<String, Decimal> realizedGain;
  final Map<String, Decimal> dividends;
  final Map<String, Map<String, Decimal>> realizedGainByCommodity;
  final Map<String, Map<String, Decimal>> dividendsByCommodity;
  final Map<String, Map<String, Decimal>> realizedGainBySecurityAccount;
  final Map<String, Map<String, Decimal>> dividendsBySecurityAccount;
  final Map<String, Decimal> otherIncome;
  final Map<String, Decimal> fees;
  final List<CoreError> warnings;

  const _Inventory(
    this.lots,
    this.realizedGain,
    this.dividends,
    this.realizedGainByCommodity,
    this.dividendsByCommodity,
    this.realizedGainBySecurityAccount,
    this.dividendsBySecurityAccount,
    this.otherIncome,
    this.fees,
    this.warnings,
  );

  static _Inventory build(LedgerDocument doc, {String? onOrBefore}) {
    final lots = <String, List<Lot>>{};
    final realized = <String, Decimal>{};
    final dividends = <String, Decimal>{};
    final realizedByCommodity = <String, Map<String, Decimal>>{};
    final dividendsByCommodity = <String, Map<String, Decimal>>{};
    final realizedBySecurityAccount = <String, Map<String, Decimal>>{};
    final dividendsBySecurityAccount = <String, Map<String, Decimal>>{};
    final otherIncome = <String, Decimal>{};
    final fees = <String, Decimal>{};
    final warnings = <CoreError>[];
    final brokerAccounts = _brokerAccounts(doc);
    final brokerAccountByComponent = <String, String>{
      for (final broker in brokerAccounts)
        _dividendBrokerComponentOf(broker): broker,
    };
    final declaredSecurities = {
      for (final commodity in doc.commodities)
        if (commodity.isSecurity) commodity.currency,
    };
    final effectsBySignature = <String, List<_TransactionEffect>>{};
    final transactions = doc.transactions.toList().indexed.toList()
      // 同日交易保持文件顺序，与 beancount 一致；显式记录索引避免依赖
      // List.sort 是否稳定。
      ..sort((a, b) {
        final byDate = a.$2.txn.date.compareTo(b.$2.txn.date);
        return byDate != 0 ? byDate : a.$1.compareTo(b.$1);
      });
    // 批次录入顺序：同日多批次 FIFO 的稳定 tie-break，必须跨多次构建保持一致。
    var nextSequence = 0;

    void accumulate(Map<String, Decimal> map, String currency, Decimal value) {
      map.update(currency, (v) => v + value, ifAbsent: () => value);
    }

    void accumulateByCommodity(
      Map<String, Map<String, Decimal>> map,
      String? commodity,
      String currency,
      Decimal value,
    ) {
      if (commodity == null || commodity.isEmpty) return;
      accumulate(map.putIfAbsent(commodity, () => {}), currency, value);
    }

    void accumulateByAccount(
      Map<String, Map<String, Decimal>> map,
      String? account,
      String currency,
      Decimal value,
    ) {
      if (account == null || account.isEmpty) return;
      accumulate(map.putIfAbsent(account, () => {}), currency, value);
    }

    for (final indexed in transactions) {
      final entry = indexed.$2;
      final txn = entry.txn;
      if (onOrBefore != null && txn.date.compareTo(onOrBefore) > 0) continue;
      if (entry.hasComplexPostings) continue;

      final reversal = _findReversal(txn, effectsBySignature);
      final lotChanges = <_LotChange>[];
      final derived =
          <({String account, String commodity}), Map<String, Decimal>>{};
      final txnSecurity = _singleSecurityPosting(
        txn,
        brokerAccounts,
        declaredSecurities,
      );
      final txnSecurityCommodity = txnSecurity?.commodity;
      final hasExplicitGain = txn.postings.any(
        (posting) =>
            posting.amount != null &&
            posting.cost == null &&
            _isRealizedGainAccount(posting.account),
      );

      for (final posting in txn.postings) {
        final amount = posting.amount;
        // 投资收入以 posting 为事实来源：收益、分红和其他投资收入分别承接；
        // 红冲保留方向并冲减统计。显式收益存在时，后面不再用 @ 重复推导。
        if (amount == null || posting.cost != null) continue;
        if (posting.account.startsWith('Expenses:Investments:')) {
          accumulate(fees, amount.currency, amount.number);
        } else if (_isDividendAccount(posting.account)) {
          accumulate(dividends, amount.currency, -amount.number);
          final commodity =
              dividendCommodityForAccount(posting.account) ??
              txnSecurityCommodity;
          accumulateByCommodity(
            dividendsByCommodity,
            commodity,
            amount.currency,
            -amount.number,
          );
          String? securityAccount;
          if (commodity != null) {
            final brokerComponent = dividendBrokerComponentForAccount(
              posting.account,
            );
            if (brokerComponent != null) {
              final broker =
                  brokerAccountByComponent[brokerComponent] ??
                  'Assets:Investments:$brokerComponent';
              securityAccount = '$broker:$commodity';
            } else {
              securityAccount = txnSecurity?.account;
            }
          }
          accumulateByAccount(
            dividendsBySecurityAccount,
            securityAccount,
            amount.currency,
            -amount.number,
          );
        } else if (_isRealizedGainAccount(posting.account)) {
          accumulate(realized, amount.currency, -amount.number);
          final commodity =
              _incomeSubAccountCommodity(
                posting.account,
                'Income:Investments:Gains',
              ) ??
              txnSecurityCommodity;
          accumulateByCommodity(
            realizedByCommodity,
            commodity,
            amount.currency,
            -amount.number,
          );
          accumulateByAccount(
            realizedBySecurityAccount,
            txnSecurity?.account,
            amount.currency,
            -amount.number,
          );
        } else if (isInvestmentIncomeAccount(posting.account)) {
          accumulate(otherIncome, amount.currency, -amount.number);
        }
      }

      if (reversal != null) {
        // 先恢复原交易的批次变化，再冲回原交易由 @ 推导的收益；当前交易
        // 自己的显式收益 posting 已在上面按相反方向计入。
        for (final change in reversal.lotChanges.reversed) {
          final inverse = change.inverse();
          lotChanges.add(inverse);
          _applyLotChange(lots, change, inverse.delta, txn, warnings);
        }
        for (final entry in reversal.derivedRealized.entries) {
          final identity = entry.key;
          for (final gain in entry.value.entries) {
            accumulate(realized, gain.key, -gain.value);
            accumulateByCommodity(
              realizedByCommodity,
              identity.commodity,
              gain.key,
              -gain.value,
            );
            accumulateByAccount(
              realizedBySecurityAccount,
              identity.account,
              gain.key,
              -gain.value,
            );
            accumulate(
              derived.putIfAbsent(identity, () => {}),
              gain.key,
              -gain.value,
            );
          }
        }
        reversal.consumed = true;
      } else {
        for (final posting in txn.postings) {
          final amount = posting.amount;
          final explicitCost = posting.cost;
          final price = posting.price;
          if (amount == null || (explicitCost == null && price == null)) {
            continue;
          }
          // 仅有 `@` 的 posting 只有在证券账户或已声明证券时才作为成交价批次；
          // 普通资产账户上的 `@` 是外币兑换汇率，不能把换汇当成买入。
          if (explicitCost == null &&
              !_isSecurityAccount(posting.account, brokerAccounts) &&
              !declaredSecurities.contains(amount.currency)) {
            continue;
          }
          final units = amount.number;
          if (units.isZero) continue;
          // 只有 @ 的买入以成交价作为成本、交易日作为取得日期，使这类账本
          // 也能形成持仓并参与后续 FIFO 结转；显式成本批次语义保持不变。
          final cost =
              explicitCost ??
              Cost(price!.number, price.currency, date: txn.date);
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
            final int sequence;
            if (existingIndex >= 0) {
              final existing = accountLots[existingIndex];
              sequence = existing.sequence;
              accountLots[existingIndex] = existing.copyWith(
                units: existing.units + units,
              );
            } else {
              sequence = nextSequence++;
              accountLots.add(
                Lot(
                  account: posting.account,
                  commodity: amount.currency,
                  acquiredDate: acquiredDate,
                  units: units,
                  costPerUnit: cost.number,
                  currency: cost.currency,
                  sequence: sequence,
                ),
              );
            }
            lotChanges.add(
              _LotChange(
                key: key,
                account: posting.account,
                commodity: amount.currency,
                acquiredDate: acquiredDate,
                costPerUnit: cost.number,
                currency: cost.currency,
                sequence: sequence,
                delta: units,
              ),
            );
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
              CoreError(CoreErrorCode.holdingSaleCostCurrencyMismatch, {
                'date': txn.date,
                'account': posting.account,
                'currency': cost.currency,
              }),
            );
            continue;
          }

          var remaining = -units;
          var removedCost = Decimal.fromInt(0);
          var removedUnits = Decimal.fromInt(0);
          accountLots.sort(_compareLotsByFifo);
          for (var i = 0; i < accountLots.length && !remaining.isZero; i++) {
            final lot = accountLots[i];
            if (lot.units.compareTo(Decimal.fromInt(0)) <= 0 ||
                lot.currency != cost.currency ||
                (explicitCost != null &&
                    (lot.costPerUnit != cost.number ||
                        (cost.date != null &&
                            lot.acquiredDate != cost.date)))) {
              continue;
            }
            final take = lot.units.compareTo(remaining) <= 0
                ? lot.units
                : remaining;
            removedCost += take * lot.costPerUnit;
            removedUnits += take;
            remaining -= take;
            lotChanges.add(
              _LotChange(
                key: key,
                account: lot.account,
                commodity: lot.commodity,
                acquiredDate: lot.acquiredDate,
                costPerUnit: lot.costPerUnit,
                currency: lot.currency,
                sequence: lot.sequence,
                delta: -take,
              ),
            );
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
              CoreError(CoreErrorCode.holdingSaleExceedsAvailableLots, {
                'date': txn.date,
                'account': posting.account,
                'remaining': remaining.toPlainString(),
                'commodity': amount.currency,
              }),
            );
            final negativeLot = Lot(
              account: posting.account,
              commodity: amount.currency,
              acquiredDate: cost.date ?? txn.date,
              units: -remaining,
              costPerUnit: cost.number,
              currency: cost.currency,
              sequence: nextSequence++,
            );
            accountLots.add(negativeLot);
            lotChanges.add(
              _LotChange(
                key: key,
                account: negativeLot.account,
                commodity: negativeLot.commodity,
                acquiredDate: negativeLot.acquiredDate,
                costPerUnit: negativeLot.costPerUnit,
                currency: negativeLot.currency,
                sequence: negativeLot.sequence,
                delta: -remaining,
              ),
            );
            removedCost += remaining * cost.number;
            removedUnits += remaining;
          }
          if (!hasExplicitGain && price != null && !removedUnits.isZero) {
            if (price.currency != cost.currency) {
              warnings.add(
                CoreError(CoreErrorCode.holdingTradePriceCurrencyMismatch, {
                  'date': txn.date,
                  'account': posting.account,
                  'priceCurrency': price.currency,
                  'costCurrency': cost.currency,
                }),
              );
            } else {
              final gain = removedUnits * price.number - removedCost;
              final identity = (
                account: posting.account,
                commodity: amount.currency,
              );
              accumulate(
                derived.putIfAbsent(identity, () => {}),
                price.currency,
                gain,
              );
            }
          }
        }
        for (final entry in derived.entries) {
          final identity = entry.key;
          for (final gain in entry.value.entries) {
            accumulate(realized, gain.key, gain.value);
            accumulateByCommodity(
              realizedByCommodity,
              identity.commodity,
              gain.key,
              gain.value,
            );
            accumulateByAccount(
              realizedBySecurityAccount,
              identity.account,
              gain.key,
              gain.value,
            );
          }
        }
      }

      final effect = _TransactionEffect(
        txn,
        lotChanges,
        derived,
        isReversal: reversal != null,
      );
      effectsBySignature
          .putIfAbsent(_transactionSignature(txn), () => [])
          .add(effect);
    }
    return _Inventory(
      lots,
      realized,
      dividends,
      realizedByCommodity,
      dividendsByCommodity,
      realizedBySecurityAccount,
      dividendsBySecurityAccount,
      otherIncome,
      fees,
      warnings,
    );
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
  if (!isValidIsoDate(date)) {
    throw CodedArgumentError(
      CoreError(CoreErrorCode.invalidDate, {'date': date}),
    );
  }
  if (units.compareTo(zero) <= 0) {
    throw CodedArgumentError(
      const CoreError(CoreErrorCode.buyUnitsMustBePositive),
    );
  }
  if (price.compareTo(zero) <= 0) {
    throw CodedArgumentError(
      const CoreError(CoreErrorCode.buyPriceMustBePositive),
    );
  }
  if (actualFee.compareTo(zero) < 0) {
    throw CodedArgumentError(
      const CoreError(CoreErrorCode.feeCannotBeNegative),
    );
  }
  if (!Amount.isValidCurrency(commodity) || !Amount.isValidCurrency(currency)) {
    throw CodedArgumentError(
      const CoreError(CoreErrorCode.invalidCurrencyCode),
    );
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

/// 投资持仓调整（初始化或对账）的预览、差额与交易。
///
/// 把指定证券账户在 [date] 之前（含当日）的某个成本币种持仓，调整为
/// [targetUnits] 份额与 [targetCostPerUnit] 每份成本，成本合计由权益账户
/// 承接差额（ADR-0017）：
/// - 账户没有持仓批次时按**期初持仓**入账，对方为 [openingEquityAccount]；
/// - 已有持仓批次时平掉旧批次并以目标份额/成本重建一个新批次，对方为
///   [adjustmentEquityAccount]。
///
/// 调整交易不带 `@` 成交价，因此不会产生已实现盈亏，也不计入手续费或日常
/// 收支；其他成本币种的持仓保持不变。
final class InvestmentAdjustmentPlan {
  final String account;
  final String date;
  final String commodity;
  final String currency;

  /// 调整日之前的当前持仓批次（指定成本币种，按 FIFO 排序）。
  final List<Lot> currentLots;
  final Decimal currentUnits;
  final Decimal currentCostBasis;

  /// 当前每份成本（成本合计 ÷ 份额，保留 6 位小数）；无持仓时为 0。
  final Decimal currentAverageCost;
  final Decimal targetUnits;
  final Decimal targetCostPerUnit;
  final Decimal targetCostBasis;

  /// 新批次的取得日期：显式传入、沿用当前最早批次日期；无持仓时为调整日期。
  final String acquiredDate;

  const InvestmentAdjustmentPlan({
    required this.account,
    required this.date,
    required this.commodity,
    required this.currency,
    required this.currentLots,
    required this.currentUnits,
    required this.currentCostBasis,
    required this.currentAverageCost,
    required this.targetUnits,
    required this.targetCostPerUnit,
    required this.targetCostBasis,
    required this.acquiredDate,
  });

  /// 调整前是否没有该成本币种的持仓批次。
  bool get isOpening => currentLots.isEmpty;

  /// 目标份额或每份成本是否与当前持仓不同；一致时不写入空交易。
  bool get hasAdjustment {
    if (targetUnits != currentUnits) return true;
    if (targetUnits.isZero) return false;
    return targetCostPerUnit != currentAverageCost;
  }

  Decimal get unitsDelta => targetUnits - currentUnits;
  Decimal get costBasisDelta => targetCostBasis - currentCostBasis;

  /// 生成调整交易；无差额时返回 null。
  ///
  /// [narration] 为空时按 [languageCode] 生成默认摘要（未传回退中文）。
  Transaction? buildTransaction({
    String? equityAccount,
    String? narration,
    String languageCode = 'zh',
  }) {
    if (!hasAdjustment) return null;
    final postings = <Posting>[
      for (final lot in currentLots)
        Posting(
          account,
          Amount(-lot.units, commodity),
          Cost(lot.costPerUnit, lot.currency, date: lot.acquiredDate),
        ),
      if (!targetUnits.isZero)
        Posting(
          account,
          Amount(targetUnits, commodity),
          Cost(targetCostPerUnit, currency, date: acquiredDate),
        ),
    ];
    final equityAmount = currentCostBasis - targetCostBasis;
    if (!equityAmount.isZero) {
      postings.add(
        Posting(
          equityAccount ??
              (isOpening ? openingEquityAccount : adjustmentEquityAccount),
          Amount(equityAmount, currency),
        ),
      );
    }
    final defaultNarration = DataLanguage.fromCode(languageCode).pick(
      zh: isOpening ? '期初持仓' : '持仓调整',
      en: isOpening ? 'Opening holding' : 'Holding adjustment',
    );
    return Transaction(
      date: date,
      narration: narration ?? defaultNarration,
      postings: postings,
    );
  }

  /// 默认对方账户（期初 → Opening-Balances，对账 → Balance-Adjustments）。
  Transaction? get transaction => buildTransaction();
}

/// 计算投资持仓调整计划。
///
/// 仅统计截至 [date]（含当日）的流水；多成本币种时只处理 [currency]，
/// 其他币种持仓保持不变。目标份额为 0 表示清空该成本币种持仓。
InvestmentAdjustmentPlan planInvestmentAdjustment({
  required LedgerDocument doc,
  required String account,
  required String commodity,
  required String date,
  required String currency,
  required Decimal targetUnits,
  required Decimal targetCostPerUnit,
  String? acquiredDate,
}) {
  final zero = Decimal.fromInt(0);
  if (!isValidIsoDate(date)) {
    throw CodedArgumentError(
      CoreError(CoreErrorCode.invalidDate, {'date': date}),
    );
  }
  if (!Account.isValid(account)) {
    throw CodedArgumentError(
      CoreError(CoreErrorCode.invalidAccount, {'account': account}),
    );
  }
  if (!Amount.isValidCurrency(commodity) || !Amount.isValidCurrency(currency)) {
    throw CodedArgumentError(
      const CoreError(CoreErrorCode.invalidCurrencyCode),
    );
  }
  if (targetUnits.compareTo(zero) < 0) {
    throw CodedArgumentError(
      const CoreError(CoreErrorCode.targetUnitsCannotBeNegative),
    );
  }
  if (targetCostPerUnit.compareTo(zero) < 0) {
    throw CodedArgumentError(
      const CoreError(CoreErrorCode.costPerUnitCannotBeNegative),
    );
  }
  if (targetUnits.compareTo(zero) > 0 &&
      targetCostPerUnit.compareTo(zero) <= 0) {
    throw CodedArgumentError(
      const CoreError(CoreErrorCode.costPerUnitMustBePositive),
    );
  }
  final open = doc.openDirectives
      .where((entry) => entry.account == account)
      .firstOrNull;
  if (open == null) {
    throw CodedStateError(
      CoreError(CoreErrorCode.accountNotOpen, {'account': account}),
    );
  }
  if (open.isBroker) {
    throw CodedArgumentError(
      const CoreError(CoreErrorCode.investmentBrokerNoHoldingAdjustment),
    );
  }
  final securities = securityCommodities(doc);
  final accountCommodity = account.split(':').last;
  if (accountCommodity != commodity && !securities.contains(commodity)) {
    throw CodedArgumentError(
      CoreError(CoreErrorCode.notSecurityAccountOrCodeMismatch, {
        'account': account,
        'commodity': commodity,
      }),
    );
  }
  if (open.currencies.isNotEmpty && !open.currencies.contains(commodity)) {
    throw CodedArgumentError(
      CoreError(CoreErrorCode.securityAccountCurrencyMismatch, {
        'account': account,
      }),
    );
  }

  final inventory = _Inventory.build(doc, onOrBefore: date);
  final lots = <Lot>[
    for (final lot
        in inventory.lots[_LotKey.of(account, commodity)] ?? const <Lot>[])
      if (lot.currency == currency && !lot.units.isZero) lot,
  ]..sort(_compareLotsByFifo);
  for (final lot in lots) {
    if (lot.units.compareTo(zero) < 0) {
      throw CodedStateError(
        CoreError(CoreErrorCode.negativeHoldingLots, {
          'account': account,
          'commodity': commodity,
        }),
      );
    }
  }

  var currentUnits = zero;
  var currentCostBasis = zero;
  for (final lot in lots) {
    currentUnits += lot.units;
    currentCostBasis += lot.costBasis;
  }
  final currentAverageCost = currentUnits.isZero
      ? zero
      : currentCostBasis.divide(currentUnits, scale: 6);
  final effectiveAcquiredDate =
      acquiredDate ??
      (lots.isEmpty
          ? date
          : lots
                .map((lot) => lot.acquiredDate)
                .reduce((a, b) => a.compareTo(b) <= 0 ? a : b));
  if (!isValidIsoDate(effectiveAcquiredDate)) {
    throw CodedArgumentError(
      CoreError(CoreErrorCode.invalidAcquiredDate, {
        'date': effectiveAcquiredDate,
      }),
    );
  }
  if (effectiveAcquiredDate.compareTo(date) > 0) {
    throw CodedArgumentError(
      const CoreError(CoreErrorCode.acquiredDateAfterAdjustment),
    );
  }
  final effectiveTargetCost = targetUnits.isZero ? zero : targetCostPerUnit;
  final targetCostBasis = targetUnits * effectiveTargetCost;
  return InvestmentAdjustmentPlan(
    account: account,
    date: date,
    commodity: commodity,
    currency: currency,
    currentLots: List.unmodifiable(lots),
    currentUnits: currentUnits,
    currentCostBasis: currentCostBasis,
    currentAverageCost: currentAverageCost,
    targetUnits: targetUnits,
    targetCostPerUnit: effectiveTargetCost,
    targetCostBasis: targetCostBasis,
    acquiredDate: effectiveAcquiredDate,
  );
}

/// 直接构造投资持仓调整交易（无差额时抛 [StateError]）。
///
/// 默认对方账户按 [InvestmentAdjustmentPlan.isOpening] 自动选择；显式传入
/// [equityAccount] 时以传入值为准。
Transaction buildInvestmentAdjustment({
  required LedgerDocument doc,
  required String account,
  required String commodity,
  required String date,
  required String currency,
  required Decimal targetUnits,
  required Decimal targetCostPerUnit,
  String? acquiredDate,
  String? equityAccount,
  String? narration,
  String languageCode = 'zh',
}) {
  final plan = planInvestmentAdjustment(
    doc: doc,
    account: account,
    commodity: commodity,
    date: date,
    currency: currency,
    targetUnits: targetUnits,
    targetCostPerUnit: targetCostPerUnit,
    acquiredDate: acquiredDate,
  );
  final txn = plan.buildTransaction(
    equityAccount: equityAccount,
    narration: narration,
    languageCode: languageCode,
  );
  if (txn == null) {
    throw CodedStateError(
      const CoreError(CoreErrorCode.balanceMatchesNoAdjustment),
    );
  }
  return txn;
}

/// 按金额申购时估算份额，最终现金支出以 planBuy 的精确计算为准。
Decimal unitsForAmount({
  required Decimal amount,
  required Decimal price,
  Decimal? fee,
  int scale = 4,
}) {
  final actualFee = fee ?? Decimal.fromInt(0);
  if (actualFee.compareTo(Decimal.fromInt(0)) < 0) {
    throw CodedArgumentError(
      const CoreError(CoreErrorCode.feeCannotBeNegative),
    );
  }
  final net = amount - actualFee;
  if (net.compareTo(Decimal.fromInt(0)) <= 0) {
    throw CodedArgumentError(
      const CoreError(CoreErrorCode.buyAmountNetMustBePositive),
    );
  }
  if (price.compareTo(Decimal.fromInt(0)) <= 0) {
    throw CodedArgumentError(const CoreError(CoreErrorCode.navMustBePositive));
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
  if (!isValidIsoDate(date)) {
    throw CodedArgumentError(
      CoreError(CoreErrorCode.invalidDate, {'date': date}),
    );
  }
  if (units.compareTo(zero) <= 0) {
    throw CodedArgumentError(
      const CoreError(CoreErrorCode.sellUnitsMustBePositive),
    );
  }
  if (price.compareTo(zero) <= 0) {
    throw CodedArgumentError(
      const CoreError(CoreErrorCode.sellPriceMustBePositive),
    );
  }
  if (actualFee.compareTo(zero) < 0) {
    throw CodedArgumentError(
      const CoreError(CoreErrorCode.feeCannotBeNegative),
    );
  }
  if (!Amount.isValidCurrency(currency)) {
    throw CodedArgumentError(
      const CoreError(CoreErrorCode.invalidCurrencyCode),
    );
  }
  final inventory = _Inventory.build(doc, onOrBefore: date);
  final availableLots = [
    for (final lot
        in inventory.lots[_LotKey.of(securityAccount, commodity)] ??
            const <Lot>[])
      if (lot.units.compareTo(zero) > 0 && lot.currency == currency) lot,
  ]..sort(_compareLotsByFifo);
  final available = availableLots.fold<Decimal>(
    zero,
    (sum, lot) => sum + lot.units,
  );
  if (units.compareTo(available) > 0) {
    throw CodedStateError(
      CoreError(CoreErrorCode.insufficientUnitsToSell, {
        'available': available.toPlainString(),
        'requested': units.toPlainString(),
      }),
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
  if (!isValidIsoDate(date)) {
    throw CodedArgumentError(
      CoreError(CoreErrorCode.invalidDate, {'date': date}),
    );
  }
  if (amount.compareTo(zero) <= 0) {
    throw CodedArgumentError(
      const CoreError(CoreErrorCode.dividendAmountMustBePositive),
    );
  }
  if (!Amount.isValidCurrency(currency)) {
    throw CodedArgumentError(
      const CoreError(CoreErrorCode.invalidCurrencyCode),
    );
  }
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
  if (!isValidIsoDate(date)) {
    throw CodedArgumentError(
      CoreError(CoreErrorCode.invalidDate, {'date': date}),
    );
  }
  if (units.compareTo(zero) <= 0) {
    throw CodedArgumentError(
      const CoreError(CoreErrorCode.reinvestUnitsMustBePositive),
    );
  }
  if (price.compareTo(zero) <= 0) {
    throw CodedArgumentError(
      const CoreError(CoreErrorCode.reinvestPriceMustBePositive),
    );
  }
  if (!Amount.isValidCurrency(commodity) || !Amount.isValidCurrency(currency)) {
    throw CodedArgumentError(
      const CoreError(CoreErrorCode.invalidCurrencyCode),
    );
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
