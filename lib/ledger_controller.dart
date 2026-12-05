import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:master_bean_core/master_bean_core.dart';

import 'account_templates.dart';

/// 账本状态：文档 + 文件路径 + 未保存标记。所有账本逻辑委托 core。
class LedgerController extends ChangeNotifier {
  LedgerDocument doc;
  String? filePath;
  bool dirty = false;

  LedgerController({LedgerDocument? document, this.filePath})
      : doc = document ?? LedgerDocument.parse('');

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
    dirty = true;
    notifyListeners();
  }

  void closeAccount(OpenEntry entry) {
    doc.appendClose(date: today(), account: entry.account);
    dirty = true;
    notifyListeners();
  }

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
    dirty = true;
    notifyListeners();
  }

  void deleteTransaction(TransactionEntry entry) {
    doc.deleteTransaction(entry);
    dirty = true;
    notifyListeners();
  }

  void updateTransaction(TransactionEntry entry, Transaction txn) {
    doc.replaceTransaction(entry, txn);
    dirty = true;
    notifyListeners();
  }

  void open(String path) => openText(File(path).readAsStringSync(), path);

  /// 从文本打开账本（移动端 SAF 读取后无本地路径时 path 为 null）。
  void openText(String text, String? path) {
    doc = LedgerDocument.parse(text);
    filePath = path;
    dirty = false;
    notifyListeners();
  }

  void save({String? path}) {
    final target = path ?? filePath;
    if (target == null) {
      throw StateError('未指定保存路径');
    }
    File(target).writeAsStringSync(doc.toText());
    filePath = target;
    dirty = false;
    notifyListeners();
  }

  /// 文件已由外部（如原生保存对话框）写入后，同步状态。
  /// 移动端 SAF URI 无本地路径时传 null（下次保存仍走系统对话框）。
  void markSaved(String? path) {
    filePath = path;
    dirty = false;
    notifyListeners();
  }

  void addTransaction(Transaction txn) {
    doc.appendTransaction(txn);
    dirty = true;
    notifyListeners();
  }
}
