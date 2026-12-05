import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:master_bean_core/master_bean_core.dart';

import '../account_templates.dart';
import '../ledger_controller.dart';
import 'add_account_dialog.dart';
import 'llm_entry_dialog.dart';
import 'report_page.dart';
import 'settings_dialog.dart';
import 'transaction_editor.dart';

class LedgerHomePage extends StatefulWidget {
  final LedgerController controller;
  final Future<Transaction> Function(String input)? llmParser;

  const LedgerHomePage({super.key, required this.controller, this.llmParser});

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
      builder: (_) => TransactionEditor(accounts: controller.activeAccounts),
    );
    if (txn == null || !mounted) return;
    try {
      controller.addTransaction(txn);
    } on Object catch (e) {
      _showError('入账失败', e);
    }
  }

  /// 一句话记账：LLM 生成草稿 → 打开编辑器预填 → 用户确认保存。
  Future<void> _aiEntry() async {
    final draft = await showDialog<Transaction>(
      context: context,
      builder: (_) => LlmEntryDialog(
          accounts: controller.activeAccounts, parser: widget.llmParser),
    );
    if (draft == null || !mounted) return;
    final txn = await showDialog<Transaction>(
      context: context,
      builder: (_) => TransactionEditor(
          accounts: controller.activeAccounts, initial: draft),
    );
    if (txn == null || !mounted) return;
    try {
      controller.addTransaction(txn);
    } on Object catch (e) {
      _showError('入账失败', e);
    }
  }

  Future<void> _openSettings() async {
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => SettingsDialog(accounts: controller.activeAccounts),
    );
    if (saved == true && mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('LLM 设置已保存')));
    }
  }

  Future<void> _editTransaction(TransactionEntry entry) async {
    final txn = await showDialog<Transaction>(
      context: context,
      builder: (_) => TransactionEditor(
          accounts: controller.activeAccounts, initial: entry.txn),
    );
    if (txn == null || !mounted) return;
    try {
      controller.updateTransaction(entry, txn);
    } on Object catch (e) {
      _showError('保存修改失败', e);
    }
  }

  Future<void> _deleteTransaction(TransactionEntry entry) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('删除交易'),
        content: Text(
            '确定删除「${entry.txn.narration.isEmpty ? entry.txn.date : entry.txn.narration}」吗？此操作保存后不可恢复。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            key: const Key('delete_txn_confirm'),
            style: FilledButton.styleFrom(
                backgroundColor: Theme.of(context).colorScheme.error),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      controller.deleteTransaction(entry);
    } on Object catch (e) {
      _showError('删除失败', e);
    }
  }

  Future<void> _addAccount() async {
    final result = await showDialog<(String, String, String, String?)>(
      context: context,
      builder: (_) => const AddAccountDialog(),
    );
    if (result == null || !mounted) return;
    try {
      controller.addAccount(
          date: result.$1,
          account: result.$2,
          currencies: [result.$3],
          name: result.$4);
    } on Object catch (e) {
      _showError('添加账户失败', e);
    }
  }

  Future<void> _editAccountName(OpenEntry entry) async {
    final nameController = TextEditingController(text: entry.name ?? '');
    final name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('备注名称（${entry.account}）'),
        content: TextField(
          key: const Key('edit_name_input'),
          controller: nameController,
          decoration: const InputDecoration(
              labelText: '中文别名，留空则删除', hintText: '如 招行信用卡'),
          autofocus: true,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          FilledButton(
            key: const Key('edit_name_submit'),
            onPressed: () =>
                Navigator.pop(context, nameController.text.trim()),
            child: const Text('确定'),
          ),
        ],
      ),
    );
    if (name == null || !mounted) return;
    try {
      controller.updateAccountName(entry, name);
    } on Object catch (e) {
      _showError('修改备注失败', e);
    }
  }

  Future<void> _open() async {
    try {
      final file = await FilePicker.pickFile(
        dialogTitle: '打开账本',
        type: FileType.custom,
        allowedExtensions: ['bean', 'beancount', 'txt'],
      );
      if (file == null || !mounted) return;
      final path = file.path;
      if (path != null) {
        controller.open(path);
      } else {
        // 移动端 SAF：无本地路径，按内容读取
        final bytes = await file.readAsBytes();
        if (!mounted) return;
        controller.openText(utf8.decode(bytes), null);
      }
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
        controller.markSaved(uri.scheme == 'file' ? uri.toFilePath() : null);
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
                key: const Key('settings'),
                icon: const Icon(Icons.settings_outlined),
                tooltip: 'LLM 设置',
                onPressed: _openSettings,
              ),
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
                  NavigationRailDestination(
                    icon: Icon(Icons.bar_chart_outlined),
                    label: Text('报表'),
                  ),
                ],
              ),
              const VerticalDivider(width: 1),
              Expanded(
                child: switch (_tab) {
                  0 => _TransactionList(controller,
                      onEdit: _editTransaction, onDelete: _deleteTransaction),
                  1 => _AccountList(controller,
                      onAdd: _addAccount, onEditName: _editAccountName),
                  _ => ReportPage(controller: controller),
                },
              ),
            ],
          ),
          floatingActionButton: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              FloatingActionButton.small(
                key: const Key('ai_entry'),
                heroTag: 'ai_entry',
                tooltip: '一句话记账（LLM）',
                onPressed: _aiEntry,
                child: const Icon(Icons.auto_awesome),
              ),
              const SizedBox(height: 12),
              FloatingActionButton.extended(
                key: const Key('add_txn'),
                heroTag: 'add_txn',
                onPressed: _addTransaction,
                icon: const Icon(Icons.add),
                label: const Text('记账'),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _TransactionList extends StatelessWidget {
  final LedgerController controller;
  final void Function(TransactionEntry) onEdit;
  final void Function(TransactionEntry) onDelete;

  const _TransactionList(this.controller,
      {required this.onEdit, required this.onDelete});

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
            Align(
              alignment: Alignment.centerRight,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (!e.hasComplexPostings)
                    TextButton.icon(
                      key: Key('edit_txn_${t.date}_$i'),
                      onPressed: () => onEdit(e),
                      icon: const Icon(Icons.edit_outlined, size: 18),
                      label: const Text('编辑'),
                    ),
                  TextButton.icon(
                    key: Key('delete_txn_${t.date}_$i'),
                    onPressed: () => onDelete(e),
                    icon: Icon(Icons.delete_outline,
                        size: 18, color: Theme.of(context).colorScheme.error),
                    label: Text('删除',
                        style: TextStyle(
                            color: Theme.of(context).colorScheme.error)),
                  ),
                ],
              ),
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
  final void Function(OpenEntry) onEditName;

  const _AccountList(this.controller,
      {required this.onAdd, required this.onEditName});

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
                      title: Text(accountDisplay(a)),
                      subtitle: Text([
                        if (a.name != null) a.account,
                        a.currencies.join(', '),
                        '开户 ${a.date}',
                      ].where((s) => s.isNotEmpty).join('  ·  ')),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (isClosed) const Text('已关闭'),
                          IconButton(
                            key: Key('edit_name_${a.account}'),
                            icon: const Icon(Icons.edit_outlined, size: 18),
                            tooltip: '修改备注名称',
                            onPressed: () => onEditName(a),
                          ),
                        ],
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}
