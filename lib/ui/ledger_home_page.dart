import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:master_bean_core/master_bean_core.dart';

import '../ledger_controller.dart';
import 'edit_account_dialog.dart';
import 'accounts_page.dart';
import 'llm_entry_dialog.dart';
import 'report_page.dart';
import 'settings_page.dart';
import 'theme.dart';
import 'transaction_editor_page.dart';
import 'transactions_page.dart';

const _ledgerFileExtensions = ['bean', 'beancount', 'txt'];

bool isSupportedLedgerFileName(String name) {
  final lowerName = name.toLowerCase();
  return _ledgerFileExtensions.any((ext) => lowerName.endsWith('.$ext'));
}

class LedgerHomePage extends StatefulWidget {
  final LedgerController controller;
  final Future<Transaction> Function(String input)? llmParser;

  const LedgerHomePage({super.key, required this.controller, this.llmParser});

  @override
  State<LedgerHomePage> createState() => _LedgerHomePageState();
}

class _LedgerHomePageState extends State<LedgerHomePage> {
  int _tab = 0;

  /// 时间筛选默认当前自然月（概览默认选中当前月）；null = 全部月份。
  late String? _month = _currentMonth();
  String _query = '';

  LedgerController get controller => widget.controller;

  /// 当前自然月 key（YYYY-MM）。
  static String _currentMonth() {
    final n = DateTime.now();
    return '${n.year.toString().padLeft(4, '0')}-'
        '${n.month.toString().padLeft(2, '0')}';
  }

  void _showError(String prefix, Object e) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text('$prefix: $e')));
  }

  Future<void> _addTransaction() async {
    final txn = await showTransactionEditor(
      context,
      accounts: controller.activeAccounts,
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
    final draft = await showLlmEntryDialog(
      context,
      accounts: controller.activeAccounts,
      parser: widget.llmParser,
    );
    if (draft == null || !mounted) return;
    final txn = await showTransactionEditor(
      context,
      accounts: controller.activeAccounts,
      initial: draft,
    );
    if (txn == null || !mounted) return;
    try {
      controller.addTransaction(txn);
    } on Object catch (e) {
      _showError('入账失败', e);
    }
  }

  Future<void> _openSettings() async {
    final saved = await showSettings(
      context,
      accounts: controller.activeAccounts,
    );
    if (saved == true && mounted) {
      // 自动保存等开关保存后立即生效，无需重启。
      controller.autoSave = AutoSaveConfig.load().enabled;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('设置已保存')));
    }
  }

  Future<void> _editTransaction(TransactionEntry entry) async {
    final txn = await showTransactionEditor(
      context,
      accounts: controller.activeAccounts,
      initial: entry.txn,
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

  Future<void> _editAccount(OpenEntry entry) async {
    final result = await showDialog<(String, String, String, String)>(
      context: context,
      builder: (_) => EditAccountDialog(entry: entry),
    );
    if (result == null || !mounted) return;
    try {
      controller.editAccount(
        entry,
        account: result.$1 == entry.account ? null : result.$1,
        date: result.$2 == entry.date ? null : result.$2,
        currencies: result.$3 == entry.currencies.join(',')
            ? null
            : result.$3
                .split(',')
                .map((s) => s.trim())
                .where((s) => s.isNotEmpty)
                .toList(),
        name: result.$4 == (entry.name ?? '') ? null : result.$4,
      );
    } on Object catch (e) {
      _showError('编辑账户失败', e);
    }
  }

  Future<void> _closeAccount(OpenEntry entry) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('关闭账户'),
        content: Text('确定关闭「${entry.name ?? entry.account}」吗？'
            '关闭后不会再出现在记账账户列表中（历史交易保留）。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            key: const Key('close_account_confirm'),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('关闭'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      controller.closeAccount(entry);
    } on Object catch (e) {
      _showError('关闭账户失败', e);
    }
  }

  Future<void> _open() async {
    try {
      final isAndroid = defaultTargetPlatform == TargetPlatform.android;
      final file = await FilePicker.pickFile(
        dialogTitle: '打开账本',
        // Android SAF 按 MIME 类型过滤，无法可靠识别自定义的 .bean 扩展名，
        // 会把已保存的账本置灰；改为选中后按扩展名校验。
        type: isAndroid ? FileType.any : FileType.custom,
        allowedExtensions: isAndroid ? null : _ledgerFileExtensions,
      );
      if (file == null || !mounted) return;
      if (isAndroid && !isSupportedLedgerFileName(file.name)) {
        _showError('打开失败', '请选择 .bean、.beancount 或 .txt 账本文件');
        return;
      }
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
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('已保存')));
    } on Object catch (e) {
      _showError('保存失败', e);
    }
  }

  /// 交易页 FAB：AI 记账在左、主操作在右，横排不遮挡列表。
  Widget _entryFab(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(
          bottom: MediaQuery.sizeOf(context).height < 700 ? AppSpacing.md : 0),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          FloatingActionButton.small(
            key: const Key('ai_entry'),
            heroTag: 'ai_entry',
            tooltip: '一句话记账（LLM）',
            onPressed: _aiEntry,
            child: const Icon(Icons.auto_awesome),
          ),
          const SizedBox(width: AppSpacing.md),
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
  }

  /// AppBar 标题：账本文件名（去掉目录）+ 未保存圆点，避免长路径挤爆一行。
  String _ledgerTitle() {
    final path = controller.filePath;
    if (path == null) return '未命名账本';
    final name = path.replaceAll(r'\', '/').split('/').last;
    return name.isEmpty ? path : name;
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        // 响应式（UI-2026-12-06 §3）：compact 底部导航，medium+ 左侧 Rail。
        final compact = constraints.maxWidth < Breakpoints.compact;
        return ListenableBuilder(
          listenable: controller,
          builder: (context, _) {
            return Scaffold(
              appBar: AppBar(
                title: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: Text(
                        _ledgerTitle(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (controller.dirty)
                      Padding(
                        padding: const EdgeInsets.only(left: AppSpacing.xs),
                        child: Text(
                          '●',
                          style: TextStyle(
                              color: Theme.of(context).colorScheme.primary,
                              fontSize: 11),
                        ),
                      ),
                  ],
                ),
                actions: [
                  IconButton(
                    key: const Key('settings'),
                    icon: const Icon(Icons.settings_outlined),
                    tooltip: '设置',
                    onPressed: _openSettings,
                  ),
                  PopupMenuButton<String>(
                    key: const Key('ledger_menu'),
                    tooltip: '账本操作',
                    icon: const Icon(Icons.more_vert),
                    onSelected: (value) {
                      switch (value) {
                        case 'new':
                          controller.newLedger();
                        case 'open':
                          _open();
                        case 'save':
                          _save();
                        case 'save_as':
                          _save(saveAs: true);
                      }
                    },
                    itemBuilder: (_) => const [
                      PopupMenuItem(
                        key: Key('new_ledger'),
                        value: 'new',
                        child: ListTile(
                          leading: Icon(Icons.note_add_outlined),
                          title: Text('新建账本'),
                          contentPadding: EdgeInsets.zero,
                        ),
                      ),
                      PopupMenuItem(
                        key: Key('open_ledger'),
                        value: 'open',
                        child: ListTile(
                          leading: Icon(Icons.folder_open_outlined),
                          title: Text('打开账本'),
                          contentPadding: EdgeInsets.zero,
                        ),
                      ),
                      PopupMenuItem(
                        key: Key('save_ledger'),
                        value: 'save',
                        child: ListTile(
                          leading: Icon(Icons.save_outlined),
                          title: Text('保存'),
                          contentPadding: EdgeInsets.zero,
                        ),
                      ),
                      PopupMenuItem(
                        key: Key('save_as_ledger'),
                        value: 'save_as',
                        child: ListTile(
                          leading: Icon(Icons.save_as_outlined),
                          title: Text('另存为'),
                          contentPadding: EdgeInsets.zero,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              body: compact
                  ? _buildBody(context)
                  : Row(
                      children: [
                        NavigationRail(
                          selectedIndex: _tab,
                          onDestinationSelected: (i) =>
                              setState(() => _tab = i),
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
                          child: constraints.maxWidth >= Breakpoints.medium
                              ? Center(
                                  child: ConstrainedBox(
                                    constraints: const BoxConstraints(
                                        maxWidth: 960),
                                    child: _buildBody(context),
                                  ),
                                )
                              : _buildBody(context),
                        ),
                      ],
                    ),
              bottomNavigationBar: compact
                  ? NavigationBar(
                      selectedIndex: _tab,
                      onDestinationSelected: (i) => setState(() => _tab = i),
                      destinations: const [
                        NavigationDestination(
                          icon: Icon(Icons.receipt_long_outlined),
                          selectedIcon: Icon(Icons.receipt_long),
                          label: '交易',
                        ),
                        NavigationDestination(
                          icon: Icon(Icons.account_tree_outlined),
                          selectedIcon: Icon(Icons.account_tree),
                          label: '账户',
                        ),
                        NavigationDestination(
                          icon: Icon(Icons.bar_chart_outlined),
                          selectedIcon: Icon(Icons.bar_chart),
                          label: '报表',
                        ),
                      ],
                    )
                  : null,
              // FAB 随 tab 切换：交易页=记账入口，账户页=添加账户。
              floatingActionButton: switch (_tab) {
                0 => _entryFab(context),
                1 => FloatingActionButton.extended(
                    key: const Key('add_account'),
                    heroTag: 'add_account',
                    onPressed: _addAccount,
                    icon: const Icon(Icons.add),
                    label: const Text('添加账户'),
                  ),
                _ => null,
              },
            );
          },
        );
      },
    );
  }

  /// tab 内容：交易 / 账户 / 报表。
  Widget _buildBody(BuildContext context) {
    return switch (_tab) {
      0 => TransactionsPage(
          controller: controller,
          month: _month,
          query: _query,
          onMonthChanged: (m) => setState(() => _month = m),
          onQueryChanged: (q) => setState(() => _query = q),
          onEdit: _editTransaction,
          onDelete: _deleteTransaction,
          onAdd: _addTransaction,
        ),
      1 => AccountsPage(
          controller: controller,
          onAdd: _addAccount,
          onEdit: _editAccount,
          onClose: _closeAccount,
        ),
      _ => ReportPage(controller: controller),
    };
  }
}
