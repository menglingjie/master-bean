import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:master_bean_core/master_bean_core.dart';

/// 账本状态：文档 + 文件路径 + 未保存标记。所有账本逻辑委托 core。
class LedgerController extends ChangeNotifier {
  LedgerDocument doc;
  String? filePath;
  bool dirty = false;

  LedgerController({LedgerDocument? document, this.filePath})
      : doc = document ?? LedgerDocument.parse('');

  List<TransactionEntry> get transactions =>
      doc.transactions.toList().reversed.toList();

  List<OpenEntry> get accounts => doc.openDirectives.toList();

  Set<String> get closedAccounts =>
      {for (final e in doc.entries.whereType<CloseEntry>()) e.account};

  void newLedger() {
    doc = LedgerDocument.parse('');
    filePath = null;
    dirty = false;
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

  void addTransaction(Transaction txn) {
    doc.appendTransaction(txn);
    dirty = true;
    notifyListeners();
  }
}
