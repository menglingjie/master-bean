import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:master_bean_core/master_bean_core.dart';

import 'account_templates.dart';
import 'investment_accounts.dart';

/// 账本状态：文档 + 文件路径 + 未保存标记。所有账本逻辑委托 core。
class LedgerController extends ChangeNotifier {
  LedgerDocument doc;
  String? filePath;
  bool dirty = false;

  /// 自动保存开关（默认开，见设置页）：开启且有可写回位置时，
  /// 每次改动后立即写盘；失败只记日志，不影响记账主流程。
  bool autoSave = true;

  /// 无本地路径时的自动保存写回实现（如 Android SAF content:// 文档，
  /// 需经平台通道异步写入）；由 UI 注入，null 表示仅支持本地文件路径。
  /// 实现返回 false 表示当前没有可写回的目标（如尚未保存过的新账本），
  /// 此时保持未保存标记；写失败应抛错。
  Future<bool> Function(String text)? saveExternal;

  /// 异步自动保存写盘中（防止同一文档并发写）。
  bool _autoSaving = false;

  /// Android SAF 文档 URI（content://）。非空时保存必须写回原文档，
  /// 不能当作本地路径（file_picker 容易把缓存副本路径误当原文件）。
  Uri? contentUri;

  /// iOS 原地文档的 security-scoped bookmark（base64）。非空时保存经原生通道
  /// 写回书签指向的原文档，不写入临时副本。
  String? iosBookmark;

  /// SAF / iOS 文档显示名，用于标题栏（非本地路径没有可直接展示的路径）。
  String? displayName;

  /// 关键操作日志；默认全局实例（未启用时为空操作）。
  final AppLogger logger;

  LedgerController({
    LedgerDocument? document,
    this.filePath,
    this.contentUri,
    this.iosBookmark,
    this.displayName,
    AppLogger? logger,
  }) : logger = logger ?? AppLogger.instance,
       doc = document ?? LedgerDocument.parse('');

  static String today() {
    final n = DateTime.now();
    return '${n.year.toString().padLeft(4, '0')}-'
        '${n.month.toString().padLeft(2, '0')}-'
        '${n.day.toString().padLeft(2, '0')}';
  }

  /// 按日期排好序的交易缓存；文档变更（revision 变化）前复用。
  List<TransactionEntry>? _txnCache;
  LedgerDocument? _txnCacheDoc;
  int _txnCacheRevision = -1;

  /// 交易列表：严格按交易日期倒序。
  ///
  /// 不能直接反转文档顺序：追加交易总是写到文件末尾，补记几天前的账目时
  /// 会排到最前面。同一天内保持「后录入的在前」，与历史行为一致。
  ///
  /// 排序结果按文档 revision 缓存，避免列表页每次重建都重排大账本。
  List<TransactionEntry> get transactions {
    final cache = _txnCache;
    if (cache != null &&
        identical(_txnCacheDoc, doc) &&
        _txnCacheRevision == doc.revision) {
      return cache;
    }

    final sorted = _sortedDescending(doc.transactions.toList());
    _txnCache = sorted;
    _txnCacheDoc = doc;
    _txnCacheRevision = doc.revision;
    return sorted;
  }

  bool get hasTransactions => doc.transactions.isNotEmpty;

  /// 先过滤再排序的交易列表。
  ///
  /// 列表页默认只展示当前月：先按日期/关键词/账户缩小范围，再对少量结果排序，
  /// 比「全量排序后过滤」快得多；[test] 保持文档顺序，同日交易的先后不变。
  List<TransactionEntry> transactionsWhere(
    bool Function(TransactionEntry) test,
  ) {
    return _sortedDescending([
      for (final e in doc.transactions)
        if (test(e)) e,
    ]);
  }

  /// 按交易日期倒序排列；同一天按文档位置倒序（后录入的在前）。
  List<TransactionEntry> _sortedDescending(List<TransactionEntry> source) {
    // 常见情况：账本按日期升序记录，整体反转即可，省去 O(n log n) 排序。
    var ascending = true;
    for (var i = 1; i < source.length; i++) {
      if (source[i - 1].txn.date.compareTo(source[i].txn.date) > 0) {
        ascending = false;
        break;
      }
    }
    if (ascending) {
      return List.unmodifiable(source.reversed.toList());
    }

    final dates = [for (final e in source) e.txn.date];
    final order = List<int>.generate(source.length, (i) => i)
      ..sort((a, b) {
        final byDate = dates[a].compareTo(dates[b]);
        return byDate != 0 ? byDate : a.compareTo(b);
      });
    return List.unmodifiable([for (final i in order.reversed) source[i]]);
  }

  List<OpenEntry> get accounts => doc.openDirectives.toList();

  Set<String> get closedAccounts => {
    for (final e in doc.entries.whereType<CloseEntry>()) e.account,
  };

  /// 记账可选账户：open 且未关闭。
  List<OpenEntry> get activeAccounts => [
    for (final a in accounts)
      if (!closedAccounts.contains(a.account)) a,
  ];

  /// 普通记账可选账户：排除券商分组和证券账户，避免绕开投资表单直接记份额。
  List<OpenEntry> get postingAccounts {
    final securities = securityCommodities(doc);
    return [
      for (final a in activeAccounts)
        if (!a.isBroker &&
            !a.currencies.any(securities.contains) &&
            !investmentReport.holdings.any((h) => h.account == a.account))
          a,
    ];
  }

  /// 可继续买卖/记账的投资平台；已关闭平台不参与新交易。
  List<OpenEntry> get brokerAccounts =>
      activeAccounts.where((a) => a.isBroker).toList();

  /// 账本中的全部投资平台，包括已关闭平台，用于账户列表和报表展示。
  List<OpenEntry> get allBrokerAccounts =>
      accounts.where((a) => a.isBroker).toList();

  OpenEntry? accountByPath(String account) {
    for (final open in accounts) {
      if (open.account == account) return open;
    }
    return null;
  }

  /// 按完整平台账户路径判断关闭状态；持有持仓时使用，避免同名代码混用。
  bool isBrokerClosedByAccount(String brokerAccount) =>
      closedAccounts.contains(brokerAccount);

  /// 平台下的全部子账户（现金、证券），不受关闭状态影响。
  List<OpenEntry> brokerDescendants(OpenEntry broker) => [
    for (final account in accounts)
      if (account.account.startsWith('${broker.account}:')) account,
  ];

  /// 平台下的现金子账户：排除证券账户，保留 Cash、Cash-USD 等多币种账户。
  List<OpenEntry> brokerCashAccounts(OpenEntry broker) {
    final securities = securityCommodities(doc);
    return [
      for (final account in brokerDescendants(broker))
        if (!account.currencies.any(securities.contains)) account,
    ];
  }

  /// 是否为投资账户（平台本身、平台现金或证券账户）。
  ///
  /// 平台身份来自 `type: "broker"`，关闭平台后其子账户仍按投资账户处理，
  /// 避免平台关闭时现金子账户漏回普通账户列表。
  bool isInvestmentAccount(OpenEntry account) {
    final securities = securityCommodities(doc);
    if (account.currencies.any(securities.contains)) return true;
    return allBrokerAccounts.any(
      (broker) =>
          account.account == broker.account ||
          account.account.startsWith('${broker.account}:'),
    );
  }

  List<CommodityEntry> get securities =>
      doc.commodities.where((c) => c.isSecurity).toList();

  Map<String, CommodityEntry> get securityByCommodity => {
    for (final c in securities) c.currency: c,
  };

  /// 投资买卖的付款/收款账户：普通资产与负债账户 + 投资平台现金。
  List<OpenEntry> get investmentCashAccounts {
    final securities = securityCommodities(doc);
    return [
      for (final a in activeAccounts)
        if (!a.isBroker &&
            !a.currencies.any(securities.contains) &&
            (a.account.startsWith('Assets:') ||
                a.account.startsWith('Liabilities:')))
          a,
    ];
  }

  InvestmentReport get investmentReport => InvestmentReport.build(doc);

  /// 投资与资产负债共用的估值口径，默认市值。
  ValuationBasis valuationBasis = ValuationBasis.market;

  /// 是否把估值口径写入 InvestmentConfig；由应用入口开启，测试默认关闭。
  bool persistInvestmentConfig = false;

  void setValuationBasis(ValuationBasis basis) {
    if (valuationBasis == basis) return;
    valuationBasis = basis;
    if (persistInvestmentConfig) {
      try {
        InvestmentConfig(basis: basis).save();
      } on Object catch (e, st) {
        logger.error('investment.config_save_failed', e, stackTrace: st);
      }
    }
    notifyListeners();
  }

  /// 新建投资平台（券商/基金销售平台）及其现金账户；代码用于账户路径，名称用于展示。
  ///
  /// 自动生成的现金账户别名与默认投资账户别名按 [languageCode] 生成，未传回退中文。
  /// 返回平台账户路径。
  String addBroker({
    required String date,
    required String code,
    required String name,
    String cashCurrency = 'CNY',
    String languageCode = 'zh',
  }) {
    final normalized = normalizedBrokerCode(code);
    if (!RegExp(r'^[A-Z][A-Z0-9-]*$').hasMatch(normalized)) {
      throw CodedArgumentError(
        const CoreError(CoreErrorCode.invalidBrokerCode),
      );
    }
    if (name.trim().isEmpty) {
      throw CodedArgumentError(const CoreError(CoreErrorCode.brokerNameEmpty));
    }
    if (!Amount.isValidCurrency(cashCurrency)) {
      throw CodedArgumentError(
        CoreError(CoreErrorCode.invalidCashCurrency, {
          'currency': cashCurrency,
        }),
      );
    }
    final account = brokerAccountForCode(normalized);
    final brokerName = name.trim();
    // 先校验全部待追加指令：任一失败都不改动文档，避免留下半个平台账户。
    doc.validateOpen(
      date: date,
      account: account,
      metadata: const {'type': 'broker'},
    );
    doc.validateOpen(
      date: date,
      account: '$account:Cash',
      currencies: [cashCurrency],
    );
    doc.appendOpen(
      date: date,
      account: account,
      name: brokerName,
      metadata: const {'type': 'broker'},
    );
    doc.appendOpen(
      date: date,
      account: '$account:Cash',
      currencies: [cashCurrency],
      name: DataLanguage.fromCode(languageCode)
          .pick(zh: '$brokerName现金', en: '$brokerName Cash'),
    );
    ensureInvestmentAccounts(date: date, languageCode: languageCode);
    logger.info('investment.broker_add', {'account': account, 'name': name});
    dirty = true;
    _notifyChanged();
    return account;
  }

  /// 在已有投资平台下新建现金账户；账户路径按币种自动去重。
  ///
  /// 平台默认已有 `:Cash`，追加美元等币种时生成 `:Cash-USD`；同一币种再次
  /// 新增时继续追加序号。返回新账户路径。
  String addBrokerCash({
    required String date,
    required String brokerAccount,
    required String currency,
    String? name,
    String languageCode = 'zh',
  }) {
    final broker = doc.openDirectives
        .where((account) => account.account == brokerAccount)
        .firstOrNull;
    if (broker == null || !broker.isBroker) {
      throw CodedStateError(
        CoreError(CoreErrorCode.investmentBrokerNotFound, {
          'account': brokerAccount,
        }),
      );
    }
    if (closedAccounts.contains(brokerAccount)) {
      throw CodedStateError(
        CoreError(CoreErrorCode.investmentBrokerClosed, {
          'account': brokerAccount,
        }),
      );
    }
    final normalizedCurrency = currency.trim().toUpperCase();
    if (!Amount.isValidCurrency(normalizedCurrency)) {
      throw CodedArgumentError(
        CoreError(CoreErrorCode.invalidCashCurrency, {'currency': currency}),
      );
    }

    final base = '$brokerAccount:Cash';
    final existing = doc.openDirectives.map((a) => a.account).toSet();
    var account = base;
    if (existing.contains(base)) {
      account = '$brokerAccount:Cash-$normalizedCurrency';
      var index = 2;
      while (existing.contains(account)) {
        account = '$brokerAccount:Cash-$normalizedCurrency-$index';
        index++;
      }
    }
    final alias = name?.trim();
    final platformName = broker.name ?? brokerCodeOfAccount(brokerAccount);
    final defaultName = DataLanguage.fromCode(languageCode).pick(
      zh: account == base
          ? '$platformName现金'
          : '$platformName$normalizedCurrency现金',
      en: account == base
          ? '$platformName Cash'
          : '$platformName $normalizedCurrency Cash',
    );
    final effectiveName = alias == null || alias.isEmpty ? defaultName : alias;
    doc.appendOpen(
      date: date,
      account: account,
      currencies: [normalizedCurrency],
      name: effectiveName,
    );
    ensureInvestmentAccounts(date: date, languageCode: languageCode);
    logger.info('investment.broker_cash_add', {
      'account': account,
      'currency': normalizedCurrency,
      'name': effectiveName,
    });
    dirty = true;
    _notifyChanged();
    return account;
  }

  /// 确保默认投资费用、收益、分红与利息账户存在；返回是否新增。
  ///
  /// 不自行通知界面：单独调用时只标记未保存，组合写操作（新增平台/证券等）
  /// 由上层在全部写入完成后统一通知一次，避免自动保存落到中间文档。
  bool ensureInvestmentAccounts({String? date, String languageCode = 'zh'}) {
    final openDate = date ?? today();
    final language = DataLanguage.fromCode(languageCode);
    var changed = false;
    void ensure(String account, String zhName, String enName) {
      if (doc.openDirectives.any((a) => a.account == account)) return;
      doc.appendOpen(
        date: openDate,
        account: account,
        name: language.pick(zh: zhName, en: enName),
      );
      changed = true;
    }

    ensure('Expenses:Investments:Fees', '投资费用', 'Investment fees');
    ensure('Income:Investments:Gains', '投资收益', 'Investment income');
    ensure('Income:Investments:Dividends', '分红收入', 'Dividend income');
    ensure('Income:Investments:Interest', '投资利息', 'Investment interest');
    if (changed) dirty = true;
    return changed;
  }

  /// 确保交易引用的按证券分红收入子账户存在；返回是否新增。
  ///
  /// 分红收入按 `Income:Investments:Dividends:<commodity>` 归属到具体券种，
  /// 由 [investmentReport] 汇总到该证券的累计收益。不自行通知界面。
  bool ensureTransactionInvestmentAccounts(
    Transaction txn, {
    String? date,
    String languageCode = 'zh',
  }) {
    final language = DataLanguage.fromCode(languageCode);
    var changed = false;
    for (final posting in txn.postings) {
      final commodity = dividendCommodityForAccount(posting.account);
      if (commodity == null) continue;
      if (doc.openDirectives.any((a) => a.account == posting.account)) {
        continue;
      }
      final securityName = securityByCommodity[commodity]?.name;
      String? brokerName;
      for (final open in doc.openDirectives) {
        if (!open.isBroker) continue;
        if (dividendIncomeAccountFor(commodity, brokerAccount: open.account) ==
            posting.account) {
          brokerName = open.name ?? open.account.split(':').last;
          break;
        }
      }
      final securityLabel = securityName == null || securityName.isEmpty
          ? commodity
          : securityName;
      doc.appendOpen(
        date: date ?? txn.date,
        account: posting.account,
        name: language.pick(
          zh: brokerName == null
              ? '分红收入 $securityLabel'
              : '分红收入 $securityLabel·$brokerName',
          en: brokerName == null
              ? 'Dividend income $securityLabel'
              : 'Dividend income $securityLabel·$brokerName',
        ),
      );
      changed = true;
    }
    if (changed) dirty = true;
    return changed;
  }

  /// 确保期初权益账户存在；旧账本首次初始化持仓/余额时自动补建。
  /// 返回是否新增，不自行通知，由上层统一通知一次。
  bool ensureOpeningBalancesAccount({
    String? date,
    String languageCode = 'zh',
  }) {
    if (doc.openDirectives.any((a) => a.account == openingEquityAccount)) {
      return false;
    }
    doc.appendOpen(
      date: date ?? today(),
      account: openingEquityAccount,
      name: DataLanguage.fromCode(languageCode)
          .pick(zh: '期初余额', en: 'Opening balance'),
    );
    dirty = true;
    return true;
  }

  /// 对账差额的对方权益账户：来路不明的差额走权益，不污染收支统计。
  static const balanceAdjustmentsAccount = adjustmentEquityAccount;

  /// 确保对账差额账户存在；首次对账/持仓调整时自动补建 open 指令。
  /// 返回是否新增，不自行通知，由上层统一通知一次。
  bool ensureBalanceAdjustmentsAccount({
    String? date,
    String languageCode = 'zh',
  }) {
    if (doc.openDirectives.any((a) => a.account == adjustmentEquityAccount)) {
      return false;
    }
    doc.appendOpen(
      date: date ?? today(),
      account: adjustmentEquityAccount,
      name: DataLanguage.fromCode(languageCode)
          .pick(zh: '余额调整', en: 'Balance adjustment'),
    );
    dirty = true;
    return true;
  }

  /// 补记余额调整交易：期初（账户无余额）走期初权益，日常对账差额走余额调整权益。
  /// 差额由 core 按 [date] 之前的流水计算；账面与实际一致时账本不动。
  void adjustBalance({
    required String account,
    required String date,
    required Map<String, Decimal> actualAmounts,
    bool negated = false,
    String? narration,
    String languageCode = 'zh',
  }) {
    final plan = planBalanceAdjustment(
      doc: doc,
      account: account,
      date: date,
      actualAmounts: actualAmounts,
      negated: negated,
    );
    final txn = plan.buildTransaction(
      equityAccount: plan.isOpening
          ? openingEquityAccount
          : adjustmentEquityAccount,
      narration: narration,
      languageCode: languageCode,
    );
    if (txn == null) return;
    // 先校验交易，再补建权益账户，确保校验失败时文档完全不变。
    doc.validateTransaction(txn);
    if (plan.isOpening) {
      ensureOpeningBalancesAccount(date: date, languageCode: languageCode);
    } else {
      ensureBalanceAdjustmentsAccount(date: date, languageCode: languageCode);
    }
    doc.appendTransaction(txn);
    logger.info('ledger.balance_adjust', {
      'account': account,
      'date': date,
      'opening': plan.isOpening,
      'differences': {
        for (final e in plan.differences.entries)
          e.key: e.value.toPlainString(),
      },
    });
    dirty = true;
    _notifyChanged();
  }

  /// 初始化或调整投资持仓：目标份额与每份成本由 core 生成显式调整交易。
  ///
  /// 无持仓时对方走期初权益；已有持仓时平掉原成本批次并重建一个目标批次，
  /// 成本合计差额走余额调整权益，不计入收支或已实现收益；账面一致时不改动
  /// 账本。账户已关闭时拒绝操作。
  void adjustInvestmentPosition({
    required String account,
    required String commodity,
    required String currency,
    required String date,
    required Decimal targetUnits,
    required Decimal targetCostPerUnit,
    String? acquiredDate,
    String? narration,
    String languageCode = 'zh',
  }) {
    if (closedAccounts.contains(account)) {
      throw CodedStateError(
        CoreError(CoreErrorCode.accountClosedReopenFirst, {'account': account}),
      );
    }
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
    final label = securityByCommodity[commodity]?.name ?? commodity;
    final defaultNarration = DataLanguage.fromCode(languageCode).pick(
      zh: plan.isOpening ? '期初持仓 $label' : '持仓调整 $label',
      en: plan.isOpening
          ? 'Opening holding $label'
          : 'Holding adjustment $label',
    );
    final txn = plan.buildTransaction(
      equityAccount: plan.isOpening
          ? openingEquityAccount
          : adjustmentEquityAccount,
      narration: narration ?? defaultNarration,
    );
    if (txn == null) return;
    // 先校验交易，再补建权益账户，确保校验失败时文档完全不变。
    doc.validateTransaction(txn);
    if (plan.isOpening) {
      ensureOpeningBalancesAccount(date: date, languageCode: languageCode);
    } else {
      ensureBalanceAdjustmentsAccount(date: date, languageCode: languageCode);
    }
    doc.appendTransaction(txn);
    logger.info('investment.position_adjust', {
      'account': account,
      'commodity': commodity,
      'currency': currency,
      'date': date,
      'opening': plan.isOpening,
      'currentUnits': plan.currentUnits.toPlainString(),
      'targetUnits': plan.targetUnits.toPlainString(),
      'currentCostBasis': plan.currentCostBasis.toPlainString(),
      'targetCostBasis': plan.targetCostBasis.toPlainString(),
      'targetCostPerUnit': plan.targetCostPerUnit.toPlainString(),
    });
    dirty = true;
    _notifyChanged();
  }

  /// 新建证券主数据与指定投资平台下的证券账户；commodity 已存在时复用。
  /// 返回证券账户路径。
  String addSecurity({
    required String date,
    required String brokerAccount,
    required String commodity,
    required String name,
    required String code,
    required String market,
    required String type,
    required String quoteCurrency,
    String languageCode = 'zh',
  }) {
    if (!Amount.isValidCurrency(commodity)) {
      throw CodedArgumentError(
        CoreError(CoreErrorCode.invalidSecurityCode, {'code': commodity}),
      );
    }
    if (!Amount.isValidCurrency(quoteCurrency)) {
      throw CodedArgumentError(
        CoreError(CoreErrorCode.invalidQuoteCurrency, {
          'currency': quoteCurrency,
        }),
      );
    }
    if (name.trim().isEmpty || code.trim().isEmpty) {
      throw CodedArgumentError(
        const CoreError(CoreErrorCode.securityNameAndCodeEmpty),
      );
    }
    if (!const {'stock', 'fund', 'etf'}.contains(type)) {
      throw CodedArgumentError(
        CoreError(CoreErrorCode.invalidSecurityType, {'type': type}),
      );
    }
    final broker = doc.openDirectives
        .where((a) => a.account == brokerAccount)
        .firstOrNull;
    if (broker == null || !broker.isBroker) {
      throw CodedStateError(
        CoreError(CoreErrorCode.investmentBrokerNotFound, {
          'account': brokerAccount,
        }),
      );
    }
    if (closedAccounts.contains(brokerAccount)) {
      throw CodedStateError(
        CoreError(CoreErrorCode.investmentBrokerClosed, {
          'account': brokerAccount,
        }),
      );
    }
    if (!doc.commodities.any((c) => c.currency == commodity)) {
      doc.appendCommodity(
        date: date,
        currency: commodity,
        metadata: {
          'name': name.trim(),
          'code': code.trim(),
          'market': market,
          'type': type,
          'quote': quoteCurrency,
        },
      );
    }
    final account = '$brokerAccount:$commodity';
    if (!doc.openDirectives.any((a) => a.account == account)) {
      doc.appendOpen(
        date: date,
        account: account,
        currencies: [commodity],
        name: name.trim(),
      );
    }
    ensureInvestmentAccounts(date: date, languageCode: languageCode);
    logger.info('investment.security_add', {
      'account': account,
      'commodity': commodity,
      'name': name,
    });
    dirty = true;
    _notifyChanged();
    return account;
  }

  void updatePrice({
    required String date,
    required String commodity,
    required Amount amount,
  }) {
    updatePrices(date: date, prices: {commodity: amount});
  }

  /// 批量更新净值，只有一次 dirty/自动保存/界面通知。
  /// [metadataByCommodity] 按 commodity 记录 price 指令来源，缺省为 manual。
  ///
  /// 先校验全部价格，再统一追加：任一价格非法时文档保持不变、dirty 不变。
  void updatePrices({
    required String date,
    required Map<String, Amount> prices,
    Map<String, Map<String, String>> metadataByCommodity = const {},
  }) {
    if (prices.isEmpty) return;
    for (final entry in prices.entries) {
      doc.validatePrice(
        date: date,
        commodity: entry.key,
        amount: entry.value,
        metadata: metadataByCommodity[entry.key] ?? const {'source': 'manual'},
      );
    }
    for (final entry in prices.entries) {
      final metadata =
          metadataByCommodity[entry.key] ?? const {'source': 'manual'};
      doc.appendPrice(
        date: date,
        commodity: entry.key,
        amount: entry.value,
        metadata: metadata,
      );
      logger.info('investment.price_update', {
        'date': date,
        'commodity': entry.key,
        'amount': entry.value.toString(),
        'source': metadata['source'],
      });
    }
    dirty = true;
    _notifyChanged();
  }

  /// 自动保存：仅开关打开且有未保存改动时执行。
  /// - 本地路径：同步写盘（失败只记日志，不中断用户操作）；
  /// - 无本地路径（Android SAF 等）：交给注入的 [saveExternal] 异步写回，
  ///   串行执行，写盘期间的新改动会在此次写盘完成后接着落盘。
  void _autoSaveIfEnabled() {
    if (!autoSave || !dirty) return;
    if (filePath != null) {
      try {
        // 自动保存走不通知的写盘入口，统一由 _notifyChanged 通知一次。
        _saveLocal();
      } on Object catch (e, st) {
        logger.error(
          'ledger.autosave_failed',
          e,
          data: {'path': filePath},
          stackTrace: st,
        );
      }
      return;
    }
    if (saveExternal == null) return;
    unawaited(_autoSaveExternal());
  }

  Future<void> _autoSaveExternal() async {
    if (_autoSaving) return;
    _autoSaving = true;
    try {
      while (dirty && saveExternal != null) {
        final savedDoc = doc;
        final savedRevision = doc.revision;
        final text = doc.toText();
        bool written;
        try {
          written = await saveExternal!(text);
        } on Object catch (e, st) {
          // 失败不重试，保持 dirty 等下一次改动再触发
          logger.error('ledger.autosave_failed', e, stackTrace: st);
          return;
        }
        // 无写回目标（未命名账本等）：保持未保存标记，等用户手动保存
        if (!written) return;
        // 写盘期间若又有改动（revision 变化或切换了文档），不能清掉 dirty，
        // 否则后续改动只会停留在内存里，关闭重开后就丢失了。
        if (identical(doc, savedDoc) && doc.revision == savedRevision) {
          dirty = false;
        }
        logger.info('ledger.autosave', {'chars': text.length});
        notifyListeners();
      }
    } finally {
      _autoSaving = false;
    }
  }

  /// 改动统一出口：先尝试自动保存，再通知界面刷新。
  void _notifyChanged() {
    _autoSaveIfEnabled();
    notifyListeners();
  }

  /// 新建账本，默认初始化一套常用账户（现金/银行卡/餐饮等）。
  ///
  /// 模板别名按创建时的界面语言 [languageCode] 写入 name meta（未传回退中文），
  /// 之后以账本数据为准，不随界面语言切换改写。
  void newLedger({
    bool withDefaultAccounts = true,
    String languageCode = 'zh',
  }) {
    doc = LedgerDocument.parse('');
    filePath = null;
    contentUri = null;
    iosBookmark = null;
    displayName = null;
    dirty = false;
    if (withDefaultAccounts) {
      for (final t in defaultAccountTemplates) {
        doc.appendOpen(
          date: today(),
          account: t.account,
          currencies: [t.currency],
          name: t.labelFor(languageCode),
        );
      }
      dirty = true;
    }
    logger.info('ledger.new', {'withDefaultAccounts': withDefaultAccounts});
    _notifyChanged();
  }

  void addAccount({
    required String date,
    required String account,
    List<String> currencies = const ['CNY'],
    String? name,
  }) {
    doc.appendOpen(
      date: date,
      account: account,
      currencies: currencies,
      name: name,
    );
    logger.info('account.add', {
      'date': date,
      'account': account,
      'currencies': currencies,
      'name': name,
    });
    dirty = true;
    _notifyChanged();
  }

  OpenEntry editAccount(
    OpenEntry entry, {
    String? date,
    String? account,
    List<String>? currencies,
    String? name,
  }) {
    final updated = doc.editAccount(
      entry,
      date: date,
      account: account,
      currencies: currencies,
      name: name,
    );
    logger.info('account.edit', {
      'oldAccount': entry.account,
      'date': date,
      'account': account,
      'currencies': currencies,
      'name': name,
    });
    dirty = true;
    _notifyChanged();
    return updated;
  }

  /// 关闭账户；投资平台会连同现金、证券子账户一起关闭，避免平台关闭后
  /// 子账户仍处于打开状态，导出账本也能保持生命周期一致。
  void closeAccount(OpenEntry entry) {
    final closed = closedAccounts;
    final targets = <String>[
      entry.account,
      if (entry.isBroker)
        for (final child in brokerDescendants(entry)) child.account,
    ];
    final date = today();
    var count = 0;
    for (final account in targets) {
      if (closed.contains(account)) continue;
      doc.appendClose(date: date, account: account);
      count++;
    }
    logger.info('account.close', {
      'account': entry.account,
      'cascaded': entry.isBroker,
      'closed': count,
    });
    dirty = true;
    _notifyChanged();
  }

  /// 重新开启账户；投资平台会一并重新开启其现金、证券子账户。
  void reopenAccount(OpenEntry entry) {
    final closed = closedAccounts;
    final targets = <String>[
      entry.account,
      if (entry.isBroker)
        for (final child in brokerDescendants(entry)) child.account,
    ];
    var count = 0;
    for (final account in targets) {
      if (!closed.contains(account)) continue;
      doc.reopenAccount(account: account);
      count++;
    }
    logger.info('account.reopen', {
      'account': entry.account,
      'cascaded': entry.isBroker,
      'reopened': count,
    });
    dirty = true;
    _notifyChanged();
  }

  /// 收支汇总（展示层聚合，纯读取不改状态）：
  /// 支出 = Expenses:* 各 posting 的代数和（负数退款冲减支出）；
  /// 收入 = 非投资 Income:* 各 posting 取负后的代数和（正数红冲冲减收入）；
  /// 投资收入由 [investmentReport] 按收益、分红和其他投资收入单独承接；
  /// 结余 = 收入 - 支出。均按货币分列，[month] 为 YYYY-MM（null=全部）。
  /// complex 交易与 core 报表、投资统计保持一致，整笔跳过。
  ({
    Map<String, Decimal> expense,
    Map<String, Decimal> income,
    Map<String, Decimal> net,
  })
  summary({String? month}) {
    final expense = <String, Decimal>{};
    final income = <String, Decimal>{};

    void add(Map<String, Decimal> map, Posting p, {bool negate = false}) {
      final a = p.amount;
      if (a == null) return;
      final value = negate ? -a.number : a.number;
      map.update(a.currency, (v) => v + value, ifAbsent: () => value);
    }

    for (final e in doc.transactions) {
      final txn = e.txn;
      if (e.hasComplexPostings) continue;
      if (month != null && !txn.date.startsWith(month)) continue;
      for (final p in txn.postings) {
        if (p.account.startsWith('Expenses:')) {
          add(expense, p);
        } else if (p.account.startsWith('Income:') &&
            !isInvestmentIncomeAccount(p.account)) {
          add(income, p, negate: true);
        }
      }
    }
    final net = <String, Decimal>{};
    for (final c in {...expense.keys, ...income.keys}) {
      net[c] =
          (income[c] ?? Decimal.fromInt(0)) -
          (expense[c] ?? Decimal.fromInt(0));
    }
    return (expense: expense, income: income, net: net);
  }

  /// 全账本报表（各账户余额/试算），账户页与报表页共用。
  /// complex 交易跳过（ADR-0002）。每次调用重建，账本量级小无需缓存。
  LedgerReport get report => LedgerReport.build(doc);

  /// 账本中交易出现过的月份（YYYY-MM，倒序），用于筛选。
  List<String> get txnMonths {
    final months = <String>{
      for (final t in doc.transactions) t.txn.date.substring(0, 7),
    }.toList();
    months.sort((a, b) => b.compareTo(a));
    return months;
  }

  OpenEntry updateAccountName(OpenEntry entry, String? name) {
    final updated = doc.updateOpenName(entry, name);
    logger.info('account.rename', {'account': entry.account, 'name': name});
    dirty = true;
    _notifyChanged();
    return updated;
  }

  void deleteTransaction(TransactionEntry entry) {
    doc.deleteTransaction(entry);
    logger.info('transaction.delete', {
      'txn': formatTransaction(entry.txn).join('\n'),
    });
    dirty = true;
    _notifyChanged();
  }

  void updateTransaction(TransactionEntry entry, Transaction txn) {
    doc.replaceTransaction(entry, txn);
    logger.info('transaction.update', {
      'old': formatTransaction(entry.txn).join('\n'),
      'new': formatTransaction(txn).join('\n'),
    });
    dirty = true;
    _notifyChanged();
  }

  void open(String path) => openText(File(path).readAsStringSync(), path);

  /// 从文本打开账本（移动端读取后无本地路径时 path 为 null）。
  /// Android SAF 文档额外传 [uri] 与 [name]，保存时写回该 content URI；
  /// iOS 原地文档传 [iosBookmark] 与 [name]，保存时写回书签指向的原文档。
  void openText(
    String text,
    String? path, {
    Uri? uri,
    String? iosBookmark,
    String? name,
  }) {
    try {
      doc = LedgerDocument.parse(text);
    } on Object catch (e, st) {
      logger.error(
        'ledger.open_failed',
        e,
        data: {
          'path': path,
          'uri': uri?.toString(),
          'hasIosBookmark': iosBookmark != null,
        },
        stackTrace: st,
      );
      rethrow;
    }
    filePath = path;
    contentUri = uri;
    this.iosBookmark = iosBookmark;
    displayName = name;
    dirty = false;
    logger.info('ledger.open', {
      'path': path,
      'uri': uri?.toString(),
      'hasIosBookmark': iosBookmark != null,
      'chars': text.length,
    });
    notifyListeners();
  }

  void save({String? path}) {
    _saveLocal(path: path);
    notifyListeners();
  }

  /// 写盘并同步保存状态，不通知界面；自动保存由统一出口只通知一次。
  void _saveLocal({String? path}) {
    final target = path ?? filePath;
    if (target == null) {
      throw CodedStateError(const CoreError(CoreErrorCode.noSavePath));
    }
    final text = doc.toText();
    try {
      File(target).writeAsStringSync(text);
    } on Object catch (e, st) {
      logger.error(
        'ledger.save_failed',
        e,
        data: {'path': target},
        stackTrace: st,
      );
      rethrow;
    }
    filePath = target;
    contentUri = null;
    iosBookmark = null;
    displayName = null;
    dirty = false;
    logger.info('ledger.save', {'path': target, 'chars': text.length});
  }

  /// 文件已由外部（如原生保存对话框 / SAF / iOS 书签通道）写入后，同步状态。
  /// 移动端文档无本地路径时 [path] 传 null；Android 传回 content [uri]，
  /// iOS 传回 security-scoped [iosBookmark]。
  void markSaved(String? path, {Uri? uri, String? iosBookmark, String? name}) {
    filePath = path;
    contentUri = uri;
    this.iosBookmark = iosBookmark;
    displayName = name;
    dirty = false;
    logger.info('ledger.mark_saved', {
      'path': path,
      'uri': uri?.toString(),
      'hasIosBookmark': iosBookmark != null,
    });
    notifyListeners();
  }

  /// 追加交易。投资分红等场景可传 [withInvestmentAccounts]，在同一写操作内
  /// 补齐默认投资账户并只通知一次。
  void addTransaction(
    Transaction txn, {
    bool withInvestmentAccounts = false,
    String languageCode = 'zh',
  }) {
    if (withInvestmentAccounts) {
      // 先校验交易，避免交易非法时留下补建的账户 open。
      doc.validateTransaction(txn);
      ensureInvestmentAccounts(date: txn.date, languageCode: languageCode);
      ensureTransactionInvestmentAccounts(
        txn,
        date: txn.date,
        languageCode: languageCode,
      );
    }
    doc.appendTransaction(txn);
    logger.info('transaction.add', {'txn': formatTransaction(txn).join('\n')});
    dirty = true;
    _notifyChanged();
  }
}
