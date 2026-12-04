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
  List<String> get activeAccountNames => [
        for (final a in accounts)
          if (!closedAccounts.contains(a.account)) a.account,
      ];

  /// 新建账本，默认初始化一套常用账户（现金/银行卡/餐饮等）。
  void newLedger({bool withDefaultAccounts = true}) {
    doc = LedgerDocument.parse('');
    filePath = null;
    dirty = false;
    if (withDefaultAccounts) {
      for (final t in defaultAccountTemplates) {
        doc.appendOpen(
            date: today(), account: t.account, currencies: [t.currency]);
      }
      dirty = true;
    }
    notifyListeners();
  }

  void addAccount(String account, {List<String> currencies = const ['CNY']}) {
    doc.appendOpen(date: today(), account: account, currencies: currencies);
    dirty = true;
    notifyListeners();
  }

  void open(String path) {
    doc = LedgerDocument.parse(File(path).readAsStringSync());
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
  void markSaved(String path) {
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
