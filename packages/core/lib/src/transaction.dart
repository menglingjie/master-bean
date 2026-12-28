import 'amount.dart';
import 'decimal.dart';
import 'errors.dart';

/// 持仓成本：每份成本、货币、可选买入日期与 label。
///
/// 对应 beancount 的 `{150.00 CNY}` 或 `{150.00 CNY, 2026-01-05}`。
final class Cost {
  final Decimal number;
  final String currency;
  final String? date;
  final String? label;

  const Cost(this.number, this.currency, {this.date, this.label});
}

final class Posting {
  final String account;

  /// null 表示金额留空，等待自动平衡补全（每笔交易至多一条）。
  /// 对证券 posting 而言，该数量是份额，不是现金金额。
  final Amount? amount;

  /// 持仓成本 `{...}`；卖出时由 core 写入显式批次。
  final Cost? cost;

  /// 每份成交价格 `@`；有成本时不参与平衡，只用于计算盈亏和价格历史。
  final Amount? price;

  const Posting(this.account, [this.amount, this.cost, this.price]);

  bool get hasCostOrPrice => cost != null || price != null;

  /// beancount 平衡权重：优先成本，其次价格，最后才是原始数量。
  /// 金额留空时返回 null。
  Amount? get weight {
    final a = amount;
    if (a == null) return null;
    final c = cost;
    if (c != null) return Amount(a.number * c.number, c.currency);
    final p = price;
    if (p != null) return Amount(a.number * p.number, p.currency);
    return a;
  }
}

/// 校验 posting 金额币种，返回结构化错误；合法时返回 null。
///
/// 金额留空是合法的（等待自动平衡补全）；空字符串、小写币种和货币符号等
/// 无法被解析器识别的写法一律拒绝，避免写入后重开账本变成 complex 交易。
CoreError? postingAmountCurrencyCoreError(Posting posting) {
  final amount = posting.amount;
  if (amount == null || Amount.isValidCurrency(amount.currency)) return null;
  if (amount.currency.isEmpty) {
    return CoreError(CoreErrorCode.invalidAmountCurrencyEmpty, {
      'account': posting.account,
    });
  }
  return CoreError(CoreErrorCode.invalidAmountCurrency, {
    'currency': amount.currency,
    'account': posting.account,
  });
}

/// 兼容旧调用方：返回中文错误描述；合法时返回 null。
String? postingAmountCurrencyError(Posting posting) =>
    postingAmountCurrencyCoreError(posting)?.zhMessage;

final class Transaction {
  /// YYYY-MM-DD，保持字符串避免时区问题。
  final String date;
  final String? payee;
  final String narration;
  final List<Posting> postings;

  const Transaction({
    required this.date,
    this.payee,
    this.narration = '',
    required this.postings,
  });
}

final class BalanceReport {
  /// 各货币的差额（借正贷负的代数和）。
  final Map<String, Decimal> residuals;

  /// 存在金额留空的 posting。
  final bool hasEmptyPosting;

  const BalanceReport(this.residuals, {this.hasEmptyPosting = false});

  bool get balanced =>
      !hasEmptyPosting && residuals.values.every((r) => r.isZero);
}

/// 按货币分别求和；M1 不做多币种换算（ADR-0002）。
BalanceReport checkBalance(Transaction txn) {
  final residuals = <String, Decimal>{};
  var hasEmpty = false;
  for (final p in txn.postings) {
    final a = p.weight;
    if (a == null) {
      hasEmpty = true;
      continue;
    }
    residuals.update(a.currency, (v) => v + a.number, ifAbsent: () => a.number);
  }
  return BalanceReport(residuals, hasEmptyPosting: hasEmpty);
}

/// 自动补全：恰好一条空 posting 且其余为单一货币时，填入平衡金额。
/// 不满足条件则抛 [StateError]。
Transaction autoBalance(Transaction txn) {
  final empty = txn.postings.where((p) => p.amount == null).toList();
  if (empty.length != 1) {
    throw CodedStateError(
      const CoreError(CoreErrorCode.autoBalanceNeedsOneEmptyPosting),
    );
  }
  if (empty.single.hasCostOrPrice) {
    throw CodedStateError(
      const CoreError(CoreErrorCode.autoBalanceEmptyPostingWithCostOrPrice),
    );
  }
  final report = checkBalance(txn);
  if (report.residuals.length != 1) {
    throw CodedStateError(
      const CoreError(CoreErrorCode.autoBalanceSingleCurrencyOnly),
    );
  }
  final entry = report.residuals.entries.single;
  final fill = Amount(-entry.value, entry.key);
  return Transaction(
    date: txn.date,
    payee: txn.payee,
    narration: txn.narration,
    postings: [
      for (final p in txn.postings)
        p.amount == null ? Posting(p.account, fill) : p,
    ],
  );
}
