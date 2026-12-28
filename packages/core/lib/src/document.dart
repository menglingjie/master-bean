import 'account.dart';
import 'amount.dart';
import 'beancount_string.dart';
import 'decimal.dart';
import 'entries.dart';
import 'errors.dart';
import 'formatter.dart';
import 'iso_date.dart';
import 'parser.dart';
import 'transaction.dart';

/// 账本文档：条目列表 + 行尾符，序列化即拼接原始行，保证无损。
final class LedgerDocument {
  final List<LedgerEntry> entries;
  final String lineSeparator;

  /// 内容版本号：每次展开/编辑等写操作后自增，供调用方缓存派生数据
  /// （如按日期排序的交易列表）并在文档变化时失效。
  int _revision = 0;

  int get revision => _revision;

  void _markChanged() => _revision++;

  LedgerDocument._(this.entries, this.lineSeparator);

  factory LedgerDocument.parse(String text) {
    final sep = text.contains('\r\n') ? '\r\n' : '\n';
    final lines = text.replaceAll('\r\n', '\n').split('\n');
    return LedgerDocument._(parseEntries(lines), sep);
  }

  String toText() =>
      entries.map((e) => e.rawLines.join(lineSeparator)).join(lineSeparator);

  Iterable<TransactionEntry> get transactions =>
      entries.whereType<TransactionEntry>();

  Iterable<OpenEntry> get openDirectives => entries.whereType<OpenEntry>();

  Iterable<CommodityEntry> get commodities =>
      entries.whereType<CommodityEntry>();

  Iterable<PriceEntry> get prices => entries.whereType<PriceEntry>();

  /// 追加交易：校验账户与日期，必要时自动补全空 posting；
  /// 不平衡且无法补全时抛 [StateError]，非法输入抛 [ArgumentError]。
  void appendTransaction(Transaction txn) {
    final t = _prepare(txn);
    _append(TransactionEntry(formatTransaction(t), txn: t));
  }

  /// 校验交易可入账但不写入文档；供组合写入前预检，避免部分修改。
  void validateTransaction(Transaction txn) => _prepare(txn);

  /// 删除已有交易，其他条目不受影响。
  void deleteTransaction(TransactionEntry entry) {
    final removed = entries.remove(entry);
    if (!removed) {
      throw CodedStateError(
        const CoreError(CoreErrorCode.transactionEntryNotFound),
      );
    }
    _markChanged();
  }

  /// 替换已有交易（编辑），原位置不变，其他条目不受影响。
  void replaceTransaction(TransactionEntry entry, Transaction txn) {
    final index = entries.indexOf(entry);
    if (index < 0) {
      throw CodedStateError(
        const CoreError(CoreErrorCode.transactionEntryNotFound),
      );
    }
    final t = _prepare(txn);
    entries[index] = TransactionEntry(formatTransaction(t), txn: t);
    _markChanged();
  }

  /// 校验账户与日期，必要时自动补全空 posting，返回可入账的交易。
  Transaction _prepare(Transaction txn) {
    // 交易至少需要两条 posting，避免生成只有交易头的空交易。
    if (txn.postings.length < 2) {
      throw CodedArgumentError(
        const CoreError(CoreErrorCode.transactionNeedsTwoPostings),
      );
    }
    if (!isValidIsoDate(txn.date)) {
      throw CodedArgumentError(
        CoreError(CoreErrorCode.invalidDate, {'date': txn.date}),
      );
    }
    for (final p in txn.postings) {
      if (!Account.isValid(p.account)) {
        throw CodedArgumentError(
          CoreError(CoreErrorCode.invalidAccount, {'account': p.account}),
        );
      }
      final currencyError = postingAmountCurrencyCoreError(p);
      if (currencyError != null) throw CodedArgumentError(currencyError);
      final cost = p.cost;
      if (cost != null) {
        if (!Amount.isValidCurrency(cost.currency) ||
            cost.number.compareTo(Decimal.fromInt(0)) <= 0) {
          throw CodedArgumentError(
            CoreError(CoreErrorCode.invalidCost, {
              'number': '${cost.number}',
              'currency': cost.currency,
            }),
          );
        }
        if (cost.date != null && !isValidIsoDate(cost.date)) {
          throw CodedArgumentError(
            CoreError(CoreErrorCode.invalidCostDate, {'date': cost.date}),
          );
        }
      }
      final price = p.price;
      if (price != null &&
          (!Amount.isValidCurrency(price.currency) ||
              price.number.compareTo(Decimal.fromInt(0)) <= 0)) {
        throw CodedArgumentError(
          CoreError(CoreErrorCode.invalidPrice, {'price': '$price'}),
        );
      }
    }
    var t = txn;
    if (!checkBalance(t).balanced) {
      t = autoBalance(t);
      if (!checkBalance(t).balanced) {
        throw CodedStateError(
          const CoreError(CoreErrorCode.transactionNotBalanced),
        );
      }
    }
    return t;
  }

  /// 校验 open 指令参数；不修改文档、不推进 revision。
  ///
  /// 供需要连续追加多条指令的调用方先完成全部校验，避免后面的指令失败时
  /// 留下部分修改。
  void validateOpen({
    required String date,
    required String account,
    List<String> currencies = const [],
    Map<String, String> metadata = const {},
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
    for (final c in currencies) {
      if (!Amount.isValidCurrency(c)) {
        throw CodedArgumentError(
          CoreError(CoreErrorCode.invalidCurrency, {'currency': c}),
        );
      }
    }
    if (openDirectives.any((e) => e.account == account)) {
      throw CodedStateError(
        CoreError(CoreErrorCode.accountAlreadyExists, {'account': account}),
      );
    }
    _validateMetadata(metadata);
  }

  /// 追加 open 账户指令；账户重复或非法时抛异常。
  /// [name] 为账户备注名称（中文别名），以 `name` meta 行写入，beancount 兼容。
  void appendOpen({
    required String date,
    required String account,
    List<String> currencies = const [],
    String? name,
    Map<String, String> metadata = const {},
    String? bookingMethod,
  }) {
    validateOpen(
      date: date,
      account: account,
      currencies: currencies,
      metadata: metadata,
    );
    final line =
        '$date open $account'
        '${currencies.isEmpty ? '' : ' ${currencies.join(',')}'}'
        '${bookingMethod == null ? '' : ' "${encodeBeancountString(bookingMethod)}"'}';
    final meta = <String, String>{...metadata};
    if (name != null && name.isNotEmpty) meta['name'] = name;
    _append(
      OpenEntry(
        [
          line,
          for (final e in meta.entries)
            formatBeancountMetadataLine(e.key, e.value),
        ],
        date: date,
        account: account,
        currencies: currencies,
        name: meta['name'],
        metadata: meta,
        bookingMethod: bookingMethod,
      ),
    );
  }

  /// 更新账户备注名称：替换/新增/删除 `name` meta 行，其他行原样保留。
  /// [name] 为 null 或空字符串时删除别名。
  ///
  /// 本方法会替换 [entry] 对应的 [OpenEntry] 对象并返回新对象；旧引用随即失效，
  /// 调用方应更新引用后再做后续编辑，否则会抛出 StateError('账户条目不存在')。
  OpenEntry updateOpenName(OpenEntry entry, String? name) {
    final index = entries.indexOf(entry);
    if (index < 0) {
      throw CodedStateError(
        const CoreError(CoreErrorCode.accountEntryNotFound),
      );
    }
    final result = _updateOpenNameAt(index, name);
    _markChanged();
    return result;
  }

  /// 就地更新 [entries][index] 处 OpenEntry 的别名行，返回新对象；不推进 revision，
  /// 供 [updateOpenName] 与 [editAccount] 组合复用，保证一次逻辑编辑只推进一次版本。
  OpenEntry _updateOpenNameAt(int index, String? name) {
    final entry = entries[index] as OpenEntry;
    final effective = (name == null || name.isEmpty) ? null : name;
    final lines = <String>[entry.rawLines.first];
    var replaced = false;
    for (final line in entry.rawLines.skip(1)) {
      if (RegExp(r'^\s+name:\s*').hasMatch(line)) {
        replaced = true;
        if (effective != null) {
          lines.add(formatBeancountMetadataLine('name', effective));
        }
      } else {
        lines.add(line);
      }
    }
    if (!replaced && effective != null) {
      lines.add(formatBeancountMetadataLine('name', effective));
    }
    final metadata = <String, String>{...entry.metadata};
    if (effective == null) {
      metadata.remove('name');
    } else {
      metadata['name'] = effective;
    }
    entries[index] = OpenEntry(
      lines,
      date: entry.date,
      account: entry.account,
      currencies: entry.currencies,
      name: effective,
      metadata: metadata,
      bookingMethod: entry.bookingMethod,
    );
    return entries[index] as OpenEntry;
  }

  /// 追加 close 指令；账户未 open 或已关闭时抛异常。
  void appendClose({required String date, required String account}) {
    if (!isValidIsoDate(date)) {
      throw CodedArgumentError(
        CoreError(CoreErrorCode.invalidDate, {'date': date}),
      );
    }
    if (!openDirectives.any((e) => e.account == account)) {
      throw CodedStateError(
        CoreError(CoreErrorCode.accountNotOpen, {'account': account}),
      );
    }
    if (entries.whereType<CloseEntry>().any((e) => e.account == account)) {
      throw CodedStateError(
        CoreError(CoreErrorCode.accountClosed, {'account': account}),
      );
    }
    _append(CloseEntry(['$date close $account'], date: date, account: account));
  }

  /// 重新开启已关闭账户：删除该账户的 close 指令。
  /// beancount 不允许账户关闭后再次 open，重新开启即移除 close；
  /// 账户未 open 或未关闭时抛异常。
  void reopenAccount({required String account}) {
    if (!openDirectives.any((e) => e.account == account)) {
      throw CodedStateError(
        CoreError(CoreErrorCode.accountNotOpen, {'account': account}),
      );
    }
    if (!entries.any((e) => e is CloseEntry && e.account == account)) {
      throw CodedStateError(
        CoreError(CoreErrorCode.accountNotClosed, {'account': account}),
      );
    }
    entries.removeWhere((e) => e is CloseEntry && e.account == account);
    _markChanged();
  }

  /// 编辑账户：开户日期/货币/别名，以及账户名（级联更新所有历史引用）。
  /// 参数为 null 表示该项不变；[name] 传空字符串表示删除别名。
  ///
  /// 全部参数校验通过后才修改文档，且只推进一次 [revision]；任一校验失败
  /// （非法日期/账户/币种、metadata key 非法、目标账户已存在、条目已失效）时
  /// 文档保持不变、[revision] 不变，并抛出 [ArgumentError]/[StateError]。
  ///
  /// 本方法会替换 [entry] 对应的 [OpenEntry] 对象（账户名变更时还会替换引用它的
  /// 交易/指令对象），返回新的 [OpenEntry]；旧引用随即失效，调用方应更新引用后再
  /// 继续编辑，否则会抛出 StateError('账户条目不存在')。
  OpenEntry editAccount(
    OpenEntry entry, {
    String? date,
    String? account,
    List<String>? currencies,
    String? name,
  }) {
    final index = entries.indexOf(entry);
    if (index < 0) {
      throw CodedStateError(
        const CoreError(CoreErrorCode.accountEntryNotFound),
      );
    }
    final oldAccount = entry.account;
    final newAccount = account ?? oldAccount;
    final newDate = date ?? entry.date;
    final newCurrencies = currencies ?? entry.currencies;
    // 先做全部校验：任何非法输入都不改动文档、不推进 revision。
    if (!isValidIsoDate(newDate)) {
      throw CodedArgumentError(
        CoreError(CoreErrorCode.invalidDate, {'date': newDate}),
      );
    }
    if (!Account.isValid(newAccount)) {
      throw CodedArgumentError(
        CoreError(CoreErrorCode.invalidAccount, {'account': newAccount}),
      );
    }
    for (final c in newCurrencies) {
      if (!Amount.isValidCurrency(c)) {
        throw CodedArgumentError(
          CoreError(CoreErrorCode.invalidCurrency, {'currency': c}),
        );
      }
    }
    _validateMetadata(entry.metadata);
    if (newAccount != oldAccount &&
        openDirectives.any((e) => e.account == newAccount)) {
      throw CodedStateError(
        CoreError(CoreErrorCode.targetAccountAlreadyExists, {
          'account': newAccount,
        }),
      );
    }
    // 校验通过，替换条目对象（旧引用在此失效）。
    final firstLine =
        '$newDate open $newAccount'
        '${newCurrencies.isEmpty ? '' : ' ${newCurrencies.join(',')}'}'
        '${entry.bookingMethod == null ? '' : ' "${encodeBeancountString(entry.bookingMethod!)}"'}';
    entries[index] = OpenEntry(
      [firstLine, ...entry.rawLines.skip(1)],
      date: newDate,
      account: newAccount,
      currencies: newCurrencies,
      name: entry.name,
      metadata: entry.metadata,
      bookingMethod: entry.bookingMethod,
    );
    if (name != null) {
      // 别名变更复用内部实现，避免二次推进 revision。
      _updateOpenNameAt(index, name);
    }
    if (newAccount != oldAccount) {
      // 券商是分组账户，重命名时必须连同现金和证券子账户一起迁移。
      final descendants = entry.isBroker
          ? openDirectives
                .map((e) => e.account)
                .where((name) => name.startsWith('$oldAccount:'))
                .toList()
          : const <String>[];
      _renameAccountAt(oldAccount, newAccount);
      for (final descendant in descendants) {
        _renameAccountAt(
          descendant,
          '$newAccount${descendant.substring(oldAccount.length)}',
        );
      }
    }
    _markChanged();
    return entries[index] as OpenEntry;
  }

  /// 级联重命名账户：只替换账户引用位置（open/close/balance 的账户列、
  /// 交易 posting 的账户列），摘要、收款方、metadata 与注释保持原文。
  /// 账户 token 必须完整匹配，不会误伤更长账户名的前缀；[RawEntry] 不替换。
  /// 本方法会替换引用该账户的条目对象，原账户对应的 [OpenEntry] 引用失效。
  void renameAccount(String oldAccount, String newAccount) {
    _renameAccountAt(oldAccount, newAccount);
    _markChanged();
  }

  /// [renameAccount] 的核心实现：替换账户引用位置，不推进 revision，
  /// 供 [editAccount] 组合复用，保证一次逻辑编辑只推进一次版本。
  void _renameAccountAt(String oldAccount, String newAccount) {
    if (!Account.isValid(newAccount)) {
      throw CodedArgumentError(
        CoreError(CoreErrorCode.invalidAccount, {'account': newAccount}),
      );
    }
    for (var i = 0; i < entries.length; i++) {
      final entry = entries[i];
      final newLines = switch (entry) {
        OpenEntry() || CloseEntry() || BalanceEntry() => [
          _replaceDirectiveAccount(
            entry.rawLines.first,
            oldAccount,
            newAccount,
          ),
          ...entry.rawLines.skip(1),
        ],
        TransactionEntry() => [
          entry.rawLines.first,
          for (final line in entry.rawLines.skip(1))
            _replacePostingAccount(line, oldAccount, newAccount),
        ],
        _ => entry.rawLines,
      };
      if (!_sameLines(newLines, entry.rawLines)) {
        entries[i] = parseSingleEntry(newLines);
      }
    }
  }

  /// 追加证券/商品主数据。名称、代码、市场、类型等以 meta 保存。
  void appendCommodity({
    required String date,
    required String currency,
    Map<String, String> metadata = const {},
  }) {
    if (!isValidIsoDate(date)) {
      throw CodedArgumentError(
        CoreError(CoreErrorCode.invalidDate, {'date': date}),
      );
    }
    if (!Amount.isValidCurrency(currency)) {
      throw CodedArgumentError(
        CoreError(CoreErrorCode.invalidCommodityCode, {'commodity': currency}),
      );
    }
    if (commodities.any((e) => e.currency == currency)) {
      throw CodedStateError(
        CoreError(CoreErrorCode.commodityAlreadyExists, {
          'commodity': currency,
        }),
      );
    }
    _validateMetadata(metadata);
    _append(
      CommodityEntry(
        [
          '$date commodity $currency',
          for (final e in metadata.entries)
            formatBeancountMetadataLine(e.key, e.value),
        ],
        date: date,
        currency: currency,
        metadata: metadata,
      ),
    );
  }

  /// 校验 price 指令参数；不修改文档、不推进 revision。
  ///
  /// 批量更新价格前先逐条校验，保证任一价格非法时不会产生部分写入。
  void validatePrice({
    required String date,
    required String commodity,
    required Amount amount,
    Map<String, String> metadata = const {},
  }) {
    if (!isValidIsoDate(date)) {
      throw CodedArgumentError(
        CoreError(CoreErrorCode.invalidDate, {'date': date}),
      );
    }
    if (!Amount.isValidCurrency(commodity) ||
        !Amount.isValidCurrency(amount.currency)) {
      throw CodedArgumentError(
        const CoreError(CoreErrorCode.invalidCurrencyCode),
      );
    }
    if (amount.number.compareTo(Decimal.fromInt(0)) <= 0) {
      throw CodedArgumentError(
        const CoreError(CoreErrorCode.priceMustBePositive),
      );
    }
    _validateMetadata(metadata);
  }

  /// 追加价格/净值指令。同一天重复更新时保留多条，最后一条生效。
  PriceEntry appendPrice({
    required String date,
    required String commodity,
    required Amount amount,
    Map<String, String> metadata = const {},
  }) {
    validatePrice(
      date: date,
      commodity: commodity,
      amount: amount,
      metadata: metadata,
    );
    final entry = PriceEntry(
      [
        '$date price $commodity $amount',
        for (final e in metadata.entries)
          formatBeancountMetadataLine(e.key, e.value),
      ],
      date: date,
      commodity: commodity,
      amount: amount,
      metadata: metadata,
    );
    _append(entry);
    return entry;
  }

  /// 校验 metadata key 可被解析器识别；非法 key 会被静默丢弃，因此直接拒绝。
  void _validateMetadata(Map<String, String> metadata) {
    for (final key in metadata.keys) {
      if (!isValidMetadataKey(key)) {
        throw CodedArgumentError(
          CoreError(CoreErrorCode.invalidMetadataKey, {'key': key}),
        );
      }
    }
  }

  void _append(LedgerEntry entry) {
    // 空白文档（只有空行）视为空文档，避免追加后开头多余换行。
    if (entries.every((e) => e.rawLines.every((l) => l.trim().isEmpty))) {
      entries.clear();
    }
    if (entries.isNotEmpty && entries.last.rawLines.last.trim().isNotEmpty) {
      entries.add(const RawEntry(['']));
    }
    entries.add(entry);
    // 保证文件以换行结尾；该空行也充当与下一条追加内容的分隔。
    entries.add(const RawEntry(['']));
    _markChanged();
  }
}

/// 替换日期指令首行的账户列（`YYYY-MM-DD <directive> <account> ...`）。
/// 仅当账户 token 完整匹配时替换，其余原文（货币、备注、行内注释）保持不变。
String _replaceDirectiveAccount(
  String line,
  String oldAccount,
  String newAccount,
) {
  final match = RegExp(r'^(\s*\S+\s+\S+\s+)(\S+)(.*)$').firstMatch(line);
  if (match == null || match[2] != oldAccount) return line;
  return '${match[1]}$newAccount${match[3]}';
}

/// 替换交易 posting 行的账户列；摘要、收款方、metadata 与行内注释不动。
String _replacePostingAccount(
  String line,
  String oldAccount,
  String newAccount,
) {
  final match = RegExp(r'^(\s+)([A-Za-z0-9:-]+)(.*)$').firstMatch(line);
  if (match == null || match[2] != oldAccount) return line;
  return '${match[1]}$newAccount${match[3]}';
}

bool _sameLines(List<String> a, List<String> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
