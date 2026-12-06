import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:master_bean_core/master_bean_core.dart';

import 'account_templates.dart';

/// 账本状态：文档 + 文件路径 + 未保存标记。所有账本逻辑委托 core。
class LedgerController extends ChangeNotifier {
  LedgerDocument doc;
  String? filePath;
  bool dirty = false;

  /// 关键操作日志；默认全局实例（未启用时为空操作）。
  final AppLogger logger;

  LedgerController({LedgerDocument? document, this.filePath, AppLogger? logger})
      : logger = logger ?? AppLogger.instance,
        doc = document ?? LedgerDocument.parse('');

  static String today() {
    final n = DateTime.now();
    return '${n.year.toString().padLeft(4, '0')}-'
        '${n.month.toString().padLeft(2, '0')}-'
        '${n.day.toString().padLeft(2, '0')}';
  }

  List<TransactionEntry> get transactions =>
      doc.transactions.toList().reversed.toList();

  List<OpenEntry> get accounts => doc.openDirectives.toList();

  Set<String> get closedAccounts =>
      {for (final e in doc.entries.whereType<CloseEntry>()) e.account};

  /// 记账可选账户：open 且未关闭。
  List<OpenEntry> get activeAccounts => [
        for (final a in accounts)
          if (!closedAccounts.contains(a.account)) a,
      ];

  /// 新建账本，默认初始化一套常用账户（现金/银行卡/餐饮等），
  /// 模板中文别名以 name meta 写入账本。
  void newLedger({bool withDefaultAccounts = true}) {
    doc = LedgerDocument.parse('');
    filePath = null;
    dirty = false;
    if (withDefaultAccounts) {
      for (final t in defaultAccountTemplates) {
        doc.appendOpen(
            date: today(),
            account: t.account,
            currencies: [t.currency],
            name: t.label);
      }
      dirty = true;
    }
    logger.info('ledger.new', {'withDefaultAccounts': withDefaultAccounts});
    notifyListeners();
  }

  void addAccount({
    required String date,
    required String account,
    List<String> currencies = const ['CNY'],
    String? name,
  }) {
    doc.appendOpen(
        date: date, account: account, currencies: currencies, name: name);
    logger.info('account.add', {
      'date': date,
      'account': account,
      'currencies': currencies,
      'name': name,
    });
    dirty = true;
    notifyListeners();
  }

  void editAccount(
    OpenEntry entry, {
    String? date,
    String? account,
    List<String>? currencies,
    String? name,
  }) {
    doc.editAccount(entry,
        date: date, account: account, currencies: currencies, name: name);
    logger.info('account.edit', {
      'oldAccount': entry.account,
      'date': date,
      'account': account,
      'currencies': currencies,
      'name': name,
    });
    dirty = true;
    notifyListeners();
  }

  void closeAccount(OpenEntry entry) {
    doc.appendClose(date: today(), account: entry.account);
    logger.info('account.close', {'account': entry.account});
    dirty = true;
    notifyListeners();
  }

  /// 收支汇总（展示层聚合，纯读取不改状态）：
  /// 支出 = Expenses:* 各 posting 绝对值之和；收入 = Income:* 绝对值之和；
  /// 结余 = 收入 - 支出。均按货币分列，[month] 为 YYYY-MM（null=全部）。
  ({Map<String, Decimal> expense, Map<String, Decimal> income, Map<String, Decimal> net})
      summary({String? month}) {
    final expense = <String, Decimal>{};
    final income = <String, Decimal>{};

    void add(Map<String, Decimal> map, Posting p) {
      final a = p.amount;
      if (a == null) return;
      final raw = a.number;
      final value = raw.compareTo(Decimal.fromInt(0)) < 0 ? -raw : raw;
      map.update(a.currency, (v) => v + value, ifAbsent: () => value);
    }

    for (final e in doc.transactions) {
      final txn = e.txn;
      if (month != null && !txn.date.startsWith(month)) continue;
      for (final p in txn.postings) {
        if (p.account.startsWith('Expenses:')) {
          add(expense, p);
        } else if (p.account.startsWith('Income:')) {
          add(income, p);
        }
      }
    }
    final net = <String, Decimal>{};
    for (final c in {...expense.keys, ...income.keys}) {
      net[c] = (income[c] ?? Decimal.fromInt(0)) -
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

  void updateAccountName(OpenEntry entry, String? name) {
    doc.updateOpenName(entry, name);
    logger.info('account.rename', {'account': entry.account, 'name': name});
    dirty = true;
    notifyListeners();
  }

  void deleteTransaction(TransactionEntry entry) {
    doc.deleteTransaction(entry);
    logger.info('transaction.delete', {
      'txn': formatTransaction(entry.txn).join('\n'),
    });
    dirty = true;
    notifyListeners();
  }

  void updateTransaction(TransactionEntry entry, Transaction txn) {
    doc.replaceTransaction(entry, txn);
    logger.info('transaction.update', {
      'old': formatTransaction(entry.txn).join('\n'),
      'new': formatTransaction(txn).join('\n'),
    });
    dirty = true;
    notifyListeners();
  }

  void open(String path) => openText(File(path).readAsStringSync(), path);

  /// 从文本打开账本（移动端 SAF 读取后无本地路径时 path 为 null）。
  void openText(String text, String? path) {
    try {
      doc = LedgerDocument.parse(text);
    } on Object catch (e, st) {
      logger.error('ledger.open_failed', e,
          data: {'path': path}, stackTrace: st);
      rethrow;
    }
    filePath = path;
    dirty = false;
    logger.info('ledger.open', {'path': path, 'chars': text.length});
    notifyListeners();
  }

  void save({String? path}) {
    final target = path ?? filePath;
    if (target == null) {
      throw StateError('未指定保存路径');
    }
    final text = doc.toText();
    try {
      File(target).writeAsStringSync(text);
    } on Object catch (e, st) {
      logger.error('ledger.save_failed', e,
          data: {'path': target}, stackTrace: st);
      rethrow;
    }
    filePath = target;
    dirty = false;
    logger.info('ledger.save', {'path': target, 'chars': text.length});
    notifyListeners();
  }

  /// 文件已由外部（如原生保存对话框）写入后，同步状态。
  /// 移动端 SAF URI 无本地路径时传 null（下次保存仍走系统对话框）。
  void markSaved(String? path) {
    filePath = path;
    dirty = false;
    logger.info('ledger.mark_saved', {'path': path});
    notifyListeners();
  }

  void addTransaction(Transaction txn) {
    doc.appendTransaction(txn);
    logger.info('transaction.add', {
      'txn': formatTransaction(txn).join('\n'),
    });
    dirty = true;
    notifyListeners();
  }
}
