import 'account.dart';
import 'amount.dart';
import 'decimal.dart';
import 'document.dart';
import 'report.dart';
import 'transaction.dart';

/// 期初/对账的对方权益账户（与投资期初持仓共用）。
const String openingEquityAccount = 'Equity:Opening-Balances';

/// 日常对账差额的对方权益账户。
///
/// 对账差额「来路不明」（漏记、外币折算差、手续费），走权益而不是
/// Income/Expenses，避免污染月度收支统计；净资产数字仍然正确。
const String adjustmentEquityAccount = 'Equity:Balance-Adjustments';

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

  Map<String, Decimal> _display(Map<String, Decimal> values) =>
      negated ? {for (final e in values.entries) e.key: -e.value} : values;

  /// 生成调整交易；无差额时返回 null。
  Transaction? buildTransaction({
    required String equityAccount,
    String? narration,
  }) {
    if (differences.isEmpty) return null;
    return Transaction(
      date: date,
      narration: narration ?? (isOpening ? '期初余额' : '余额调整'),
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
/// 账面余额按 `to: date` 的闭区间统计，因此填写历史日期时只算该日期之前的
/// 流水；之后补记的交易不会影响本次调整。
BalanceAdjustmentPlan planBalanceAdjustment({
  required LedgerDocument doc,
  required String account,
  required String date,
  required Map<String, Decimal> actualAmounts,
  bool negated = false,
}) {
  final datePattern = RegExp(r'^\d{4}-\d{2}-\d{2}$');
  if (!datePattern.hasMatch(date)) throw ArgumentError('非法日期: $date');
  if (!Account.isValid(account)) throw ArgumentError('非法账户: $account');
  if (!doc.openDirectives.any((e) => e.account == account)) {
    throw StateError('账户未 open: $account');
  }
  for (final e in doc.transactions) {
    for (final p in e.txn.postings) {
      if (p.account == account && (p.cost != null || p.price != null)) {
        throw ArgumentError('该账户持有证券成本批次，请使用投资页的「期初持仓」初始化');
      }
    }
  }
  final zero = Decimal.fromInt(0);
  final normalized = <String, Decimal>{};
  actualAmounts.forEach((currency, value) {
    if (!Amount.isValidCurrency(currency)) {
      throw ArgumentError('非法货币代码: $currency');
    }
    normalized[currency] = value;
  });

  final book = <String, Decimal>{};
  final asOf = LedgerReport.build(doc, to: DateTime.parse(date));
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
  );
  if (txn == null) throw StateError('账面与实际一致，无需调整');
  return txn;
}
