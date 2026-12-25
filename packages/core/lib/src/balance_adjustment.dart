import 'account.dart';
import 'amount.dart';
import 'data_language.dart';
import 'decimal.dart';
import 'document.dart';
import 'equity_accounts.dart';
import 'errors.dart';
import 'iso_date.dart';
import 'report.dart';
import 'transaction.dart';

/// 余额调整（期初/对账）：把账户的实际余额与账面余额的差额补成一笔显式交易。
///
/// 覆盖两个场景：
/// - **期初金额**：账户从没有交易时，以真实余额入账（对方 [openingEquityAccount]）；
/// - **对账**：核对后发现账面与实际不一致，把差额补正（对方 [adjustmentEquityAccount]）。
///
/// 与 beancount 的 `pad` / `balance` 指令不同：二者都不生成可落盘的交易
/// （`pad` 是运行时隐式补全、`balance` 只是断言），差额不会进入报表、
/// 无法被后续交易引用成本。本设计坚持"账本即文本、显式交易是唯一事实来源"，
/// 与 ADR-0009 §11 的期初持仓初始化保持一致。
final class BalanceAdjustmentPlan {
  final String account;
  final String date;

  /// 账户是否为负债/收入：这些账户在 beancount 中符号为负，
  /// 但界面上按正数展示（如"信用卡实际欠 1000"）。
  /// 输入的实际余额与展示的差额都按界面口径换算，写回账本时再取反。
  final bool negated;

  /// 截至 [date] 的账面余额（beancount 符号：资产为正、负债为负）。
  final Map<String, Decimal> bookBalances;

  /// 用户输入的实际余额（界面展示口径，按货币分列）。
  ///
  /// **契约：这是「部分更新」而非完整快照**——只有其中列出的币种会被对账到
  /// 目标余额并产生差额；未列出的币种按「保持不变」处理，不会生成差额。
  /// 若账户账面仍有某币种余额但此处未提供，说明该币种被跳过未对齐，调用方
  /// （UI）应据此提示用户，而不是宣称「账面与实际一致」。见 [unadjustedBalances]。
  final Map<String, Decimal> actualAmounts;

  /// 需要入账的差额（beancount 符号；资产为正表示要补钱，负债为正表示要补欠债）。
  final Map<String, Decimal> differences;

  /// 账户在该日期之前是否完全没有余额（决定摘要文案与对方账户）。
  final bool isOpening;

  const BalanceAdjustmentPlan({
    required this.account,
    required this.date,
    required this.negated,
    required this.bookBalances,
    required this.actualAmounts,
    required this.differences,
    required this.isOpening,
  });

  bool get hasAdjustment => differences.isNotEmpty;

  /// 账面余额（界面展示口径：负债/收入取正）。
  Map<String, Decimal> get displayBookBalances => _display(bookBalances);

  /// 差额（界面展示口径）。
  Map<String, Decimal> get displayDifferences => _display(differences);

  /// 账面有非零余额、但调用方未在 [actualAmounts] 中提供实际值的币种及其
  /// 账面余额（beancount 符号）。
  ///
  /// 用于提示「哪些币种被留空、保持不变、尚未对齐」。当此 Map 非空时，
  /// [hasAdjustment] 只反映已填写币种的对账结果，并不代表全部币种都已对齐，
  /// 调用方不应据此显示「账面与实际一致」。
  Map<String, Decimal> get unadjustedBalances => {
    for (final e in bookBalances.entries)
      if (!actualAmounts.containsKey(e.key) && !e.value.isZero) e.key: e.value,
  };

  /// 界面展示口径的 [unadjustedBalances]（负债/收入取正，与账面展示一致）。
  Map<String, Decimal> get displayUnadjustedBalances =>
      _display(unadjustedBalances);

  /// 是否仍有账面币种被留空、未被调整（[unadjustedBalances] 非空）。
  bool get hasUnadjustedBalances => unadjustedBalances.isNotEmpty;

  Map<String, Decimal> _display(Map<String, Decimal> values) =>
      negated ? {for (final e in values.entries) e.key: -e.value} : values;

  /// 生成调整交易；无差额时返回 null。
  ///
  /// [narration] 为空时按 [languageCode] 生成默认摘要（未传回退中文）。
  Transaction? buildTransaction({
    required String equityAccount,
    String? narration,
    String languageCode = 'zh',
  }) {
    if (differences.isEmpty) return null;
    final defaultNarration = DataLanguage.fromCode(languageCode).pick(
      zh: isOpening ? '期初余额' : '余额调整',
      en: isOpening ? 'Opening balance' : 'Balance adjustment',
    );
    return Transaction(
      date: date,
      narration: narration ?? defaultNarration,
      postings: [
        for (final e in differences.entries)
          Posting(account, Amount(e.value, e.key)),
        for (final e in differences.entries)
          Posting(equityAccount, Amount(-e.value, e.key)),
      ],
    );
  }

  /// 默认对方账户（期初 → Opening-Balances，对账 → Balance-Adjustments）的交易。
  Transaction? get transaction => buildTransaction(
    equityAccount: isOpening ? openingEquityAccount : adjustmentEquityAccount,
  );
}

/// 计算余额调整：[actualAmounts] 为用户填写的实际余额（界面展示口径）。
///
/// **多币种语义：`actualAmounts` 是部分更新，不是完整快照。** 只有其中出现的
/// 币种会被对账到目标余额并产生差额；未出现的币种按「保持不变」处理。若账户
/// 账面仍有某币种余额但未在此提供，该币种不会被调整，其差额不会生成——调用方
/// 应通过 [BalanceAdjustmentPlan.unadjustedBalances] 提示用户仍有币种未对齐，
/// 避免误以为全部币种已完成对账。
///
/// 账面余额按 `to: date` 的闭区间统计，因此填写历史日期时只算该日期之前的
/// 流水；之后补记的交易不会影响本次调整。
BalanceAdjustmentPlan planBalanceAdjustment({
  required LedgerDocument doc,
  required String account,
  required String date,
  required Map<String, Decimal> actualAmounts,
  bool negated = false,
}) {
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
  if (!doc.openDirectives.any((e) => e.account == account)) {
    throw CodedStateError(
      CoreError(CoreErrorCode.accountNotOpen, {'account': account}),
    );
  }
  for (final e in doc.transactions) {
    for (final p in e.txn.postings) {
      if (p.account == account && (p.cost != null || p.price != null)) {
        throw CodedArgumentError(
          const CoreError(CoreErrorCode.securityCostLotsUseHoldingAdjustment),
        );
      }
    }
  }
  final zero = Decimal.fromInt(0);
  final normalized = <String, Decimal>{};
  actualAmounts.forEach((currency, value) {
    if (!Amount.isValidCurrency(currency)) {
      throw CodedArgumentError(
        CoreError(CoreErrorCode.invalidCurrencyCodeValue, {
          'currency': currency,
        }),
      );
    }
    normalized[currency] = value;
  });

  final book = <String, Decimal>{};
  final asOf = LedgerReport.build(doc, to: tryParseIsoDate(date));
  for (final line in asOf.lines) {
    if (line.account == account) book.addAll(line.amounts);
  }

  final differences = <String, Decimal>{};
  for (final e in normalized.entries) {
    final ledgerActual = negated ? -e.value : e.value;
    final ledgerBook = book[e.key] ?? zero;
    final diff = ledgerActual - ledgerBook;
    if (!diff.isZero) differences[e.key] = diff;
  }

  return BalanceAdjustmentPlan(
    account: account,
    date: date,
    negated: negated,
    bookBalances: book,
    actualAmounts: normalized,
    differences: differences,
    isOpening: book.values.every((v) => v.isZero),
  );
}

/// 直接构造余额调整交易（无差额时抛 [StateError]）。
///
/// [equityAccount] 为空时按 [plan.isOpening] 自动选择：期初用
/// [openingEquityAccount]、日常对账用 [adjustmentEquityAccount]；
/// 显式传入时以传入值为准。
Transaction buildBalanceAdjustment({
  required LedgerDocument doc,
  required String account,
  required String date,
  required Map<String, Decimal> actualAmounts,
  bool negated = false,
  String? equityAccount,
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
    equityAccount:
        equityAccount ??
        (plan.isOpening ? openingEquityAccount : adjustmentEquityAccount),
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
