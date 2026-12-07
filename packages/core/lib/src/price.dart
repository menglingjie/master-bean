import 'amount.dart';
import 'document.dart';

/// 某一证券在某天的价格/净值。
final class PriceQuote {
  final String date;
  final String commodity;
  final Amount amount;

  /// `price` 指令优先于交易中的 `@` 价格。
  final bool fromPriceDirective;

  const PriceQuote({
    required this.date,
    required this.commodity,
    required this.amount,
    this.fromPriceDirective = true,
  });
}

/// 从账本构建的价格库。`price` 指令优先；没有指令时回退到交易 `@` 价格。
final class PriceBook {
  final Map<String, List<PriceQuote>> _history;

  PriceBook._(this._history);

  factory PriceBook.fromDocument(LedgerDocument doc) {
    final history = <String, List<PriceQuote>>{};

    void add(PriceQuote quote) {
      final list = history.putIfAbsent(quote.commodity, () => []);
      // 同日 price 指令覆盖交易价格；同来源保持文件顺序，最后一条生效。
      final index = list.indexWhere((q) => q.date == quote.date);
      if (index >= 0) {
        final existing = list[index];
        if (quote.fromPriceDirective || !existing.fromPriceDirective) {
          list[index] = quote;
        }
      } else {
        list.add(quote);
      }
    }

    for (final txnEntry in doc.transactions) {
      for (final posting in txnEntry.txn.postings) {
        final units = posting.amount;
        final price = posting.price;
        if (units == null || price == null) continue;
        add(
          PriceQuote(
            date: txnEntry.txn.date,
            commodity: units.currency,
            amount: price,
            fromPriceDirective: false,
          ),
        );
      }
    }
    for (final entry in doc.prices) {
      add(
        PriceQuote(
          date: entry.date,
          commodity: entry.commodity,
          amount: entry.amount,
        ),
      );
    }
    return PriceBook._(history);
  }

  List<PriceQuote> history(String commodity) =>
      List.unmodifiable(_history[commodity] ?? const <PriceQuote>[]);

  PriceQuote? latest(String commodity, {String? onOrBefore}) {
    final quotes = _history[commodity];
    if (quotes == null) return null;
    PriceQuote? result;
    for (final quote in quotes) {
      if (onOrBefore != null && quote.date.compareTo(onOrBefore) > 0) continue;
      // 列表按文件顺序保存；日期相同保留后出现的一条。
      if (result == null || quote.date.compareTo(result.date) >= 0) {
        result = quote;
      }
    }
    return result;
  }
}
