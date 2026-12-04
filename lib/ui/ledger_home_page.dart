import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:master_bean_core/master_bean_core.dart';

import '../account_templates.dart';
import '../ledger_controller.dart';
import 'add_account_dialog.dart';
import 'transaction_editor.dart';

class LedgerHomePage extends StatefulWidget {
  final LedgerController controller;

  const LedgerHomePage({super.key, required this.controller});

  @override
  State<LedgerHomePage> createState() => _LedgerHomePageState();
}

class _LedgerHomePageState extends State<LedgerHomePage> {
  int _tab = 0;

  LedgerController get controller => widget.controller;

  void _showError(String prefix, Object e) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text('$prefix: $e')));
  }

  Future<void> _addTransaction() async {
    final txn = await showDialog<Transaction>(
      context: context,
      builder: (_) => TransactionEditor(
          accounts: controller.activeAccountNames),
    );
    if (txn == null || !mounted) return;
    try {
      controller.addTransaction(txn);
    } on Object catch (e) {
      _showError('入账失败', e);
    }
  }

  Future<void> _addAccount() async {
    final result = await showDialog<(String, String)>(
      context: context,
      builder: (_) => const AddAccountDialog(),
    );
    if (result == null || !mounted) return;
    try {
      controller.addAccount(result.$1, currencies: [result.$2]);
    } on Object catch (e) {
      _showError('添加账户失败', e);
    }
  }

  Future<void> _open() async {
    try {
      final file = await FilePicker.pickFile(
        dialogTitle: '打开账本',
        type: FileType.custom,
        allowedExtensions: ['bean', 'beancount', 'txt'],
      );
      final path = file?.path;
      if (path == null || !mounted) return;
      controller.open(path);
    } on Object catch (e) {
      _showError('打开失败', e);
    }
  }

  Future<void> _save({bool saveAs = false}) async {
    try {
      if (saveAs || controller.filePath == null) {
        // file_picker v13：saveFile 直接写入字节内容，返回保存位置
        final uri = await FilePicker.saveFile(
          dialogTitle: '保存账本',
          fileName: 'main.bean',
          bytes: Uint8List.fromList(utf8.encode(controller.doc.toText())),
        );
        if (uri == null) return;
        controller.markSaved(uri.toFilePath());
      } else {
        controller.save();
      }
    } on Object catch (e) {
      _showError('保存失败', e);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final title = controller.filePath ?? '未命名账本';
        return Scaffold(
          appBar: AppBar(
            title: Text('MasterBean  $title${controller.dirty ? ' *' : ''}'),
            actions: [
              IconButton(
                key: const Key('new_ledger'),
                icon: const Icon(Icons.note_add_outlined),
                tooltip: '新建账本（自动创建常用账户）',
                onPressed: controller.newLedger,
              ),
              IconButton(
                key: const Key('open_ledger'),
                icon: const Icon(Icons.folder_open_outlined),
                tooltip: '打开账本',
                onPressed: _open,
              ),
              IconButton(
                key: const Key('save_ledger'),
                icon: const Icon(Icons.save_outlined),
                tooltip: '保存',
                onPressed: () => _save(),
              ),
              IconButton(
                key: const Key('save_as_ledger'),
                icon: const Icon(Icons.save_as_outlined),
                tooltip: '另存为',
                onPressed: () => _save(saveAs: true),
              ),
            ],
          ),
          body: Row(
            children: [
              NavigationRail(
                selectedIndex: _tab,
                onDestinationSelected: (i) => setState(() => _tab = i),
                labelType: NavigationRailLabelType.all,
                destinations: const [
                  NavigationRailDestination(
                    icon: Icon(Icons.receipt_long_outlined),
                    label: Text('交易'),
                  ),
                  NavigationRailDestination(
                    icon: Icon(Icons.account_tree_outlined),
                    label: Text('账户'),
                  ),
                ],
              ),
              const VerticalDivider(width: 1),
              Expanded(
                child: _tab == 0
                    ? _TransactionList(controller)
                    : _AccountList(controller, onAdd: _addAccount),
              ),
            ],
          ),
          floatingActionButton: FloatingActionButton.extended(
            key: const Key('add_txn'),
            onPressed: _addTransaction,
            icon: const Icon(Icons.add),
            label: const Text('记账'),
          ),
        );
      },
    );
  }
}

class _TransactionList extends StatelessWidget {
  final LedgerController controller;

  const _TransactionList(this.controller);

  @override
  Widget build(BuildContext context) {
    final txns = controller.transactions;
    if (txns.isEmpty) {
      return const Center(child: Text('还没有交易，点击右下角"记账"开始'));
    }
    return ListView.builder(
      itemCount: txns.length,
      itemBuilder: (context, i) {
        final e = txns[i];
        final t = e.txn;
        final title =
            t.payee == null ? t.narration : '${t.payee} · ${t.narration}';
        return ExpansionTile(
          leading: Text(t.date),
          title: Text(title.isEmpty ? '（无摘要）' : title),
          trailing: e.hasComplexPostings ? const Text('complex') : null,
          children: [
            for (final p in t.postings)
              ListTile(
                dense: true,
                title: Text(p.account),
                trailing: Text(p.amount?.toString() ?? '（留空）'),
              ),
          ],
        );
      },
    );
  }
}

class _AccountList extends StatelessWidget {
  final LedgerController controller;
  final VoidCallback onAdd;

  const _AccountList(this.controller, {required this.onAdd});

  @override
  Widget build(BuildContext context) {
    final accounts = controller.accounts;
    final closed = controller.closedAccounts;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: Align(
            alignment: Alignment.centerLeft,
            child: FilledButton.icon(
              key: const Key('add_account'),
              onPressed: onAdd,
              icon: const Icon(Icons.add),
              label: const Text('添加账户'),
            ),
          ),
        ),
        Expanded(
          child: accounts.isEmpty
              ? const Center(child: Text('账本中还没有 open 的账户，点击上方"添加账户"'))
              : ListView.builder(
                  itemCount: accounts.length,
                  itemBuilder: (context, i) {
                    final a = accounts[i];
                    final isClosed = closed.contains(a.account);
                    return ListTile(
                      title: Text(accountDisplay(a.account)),
                      subtitle: a.currencies.isEmpty
                          ? null
                          : Text(a.currencies.join(', ')),
                      trailing: isClosed ? const Text('已关闭') : null,
                    );
                  },
                ),
        ),
      ],
    );
  }
}
