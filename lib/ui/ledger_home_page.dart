import 'package:material_ui/material_ui.dart';
import 'package:master_bean_core/master_bean_core.dart';

import '../ledger_controller.dart';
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

  Future<void> _addTransaction() async {
    final txn = await showDialog<Transaction>(
      context: context,
      builder: (_) => const TransactionEditor(),
    );
    if (txn == null || !mounted) return;
    try {
      controller.addTransaction(txn);
    } on Object catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('入账失败: $e')),
      );
    }
  }

  Future<void> _open() async {
    final path = await _askPath('打开账本', '/path/to/main.bean');
    if (path == null || !mounted) return;
    try {
      controller.open(path);
    } on Object catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('打开失败: $e')));
    }
  }

  Future<void> _save({bool saveAs = false}) async {
    var path = controller.filePath;
    if (saveAs || path == null) {
      path = await _askPath('保存账本', '/path/to/main.bean');
      if (path == null) return;
    }
    try {
      controller.save(path: path);
    } on Object catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('保存失败: $e')));
    }
  }

  Future<String?> _askPath(String title, String hint) async {
    final controller = TextEditingController();
    final result = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: TextField(
          key: const Key('path_input'),
          controller: controller,
          decoration: InputDecoration(hintText: hint, labelText: '文件路径'),
          autofocus: true,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          FilledButton(
            key: const Key('path_submit'),
            onPressed: () => Navigator.pop(context, controller.text.trim()),
            child: const Text('确定'),
          ),
        ],
      ),
    );
    return result == null || result.isEmpty ? null : result;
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
                tooltip: '新建账本',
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
                child: _tab == 0 ? _TransactionList(controller) : _AccountList(controller),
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

  const _AccountList(this.controller);

  @override
  Widget build(BuildContext context) {
    final accounts = controller.accounts;
    if (accounts.isEmpty) {
      return const Center(child: Text('账本中还没有 open 的账户'));
    }
    final closed = controller.closedAccounts;
    return ListView.builder(
      itemCount: accounts.length,
      itemBuilder: (context, i) {
        final a = accounts[i];
        final isClosed = closed.contains(a.account);
        return ListTile(
          title: Text(a.account),
          subtitle: a.currencies.isEmpty ? null : Text(a.currencies.join(', ')),
          trailing: isClosed ? const Text('已关闭') : null,
        );
      },
    );
  }
}
