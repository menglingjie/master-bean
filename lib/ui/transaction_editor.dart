import 'package:material_ui/material_ui.dart';
import 'package:master_bean_core/master_bean_core.dart';

import '../account_templates.dart';
import 'llm_entry_dialog.dart';

/// 手工记账对话框：日期/payee/摘要 + 动态 posting 行。
/// 账户从账本已 open 的账户中下拉选择（显示账本内别名）；留空一行金额自动平衡。
/// 传入 [initial] 时为编辑模式，预填原交易内容。
class TransactionEditor extends StatefulWidget {
  final List<OpenEntry> accounts;
  final Transaction? initial;

  const TransactionEditor({super.key, required this.accounts, this.initial});

  @override
  State<TransactionEditor> createState() => _TransactionEditorState();
}

class _PostingRow {
  String? account;
  final amount = TextEditingController();
  final currency = TextEditingController(text: 'CNY');

  void dispose() {
    amount.dispose();
    currency.dispose();
  }
}

class _TransactionEditorState extends State<TransactionEditor> {
  final _date = TextEditingController();
  final _payee = TextEditingController();
  final _narration = TextEditingController();
  final _rows = <_PostingRow>[];

  @override
  void initState() {
    super.initState();
    final initial = widget.initial;
    if (initial != null) {
      _date.text = initial.date;
      _payee.text = initial.payee ?? '';
      _narration.text = initial.narration;
      for (final p in initial.postings) {
        final row = _PostingRow()..account = p.account;
        row.amount.text = p.amount?.number.toPlainString() ?? '';
        row.currency.text = p.amount?.currency ?? 'CNY';
        _rows.add(row);
      }
    } else {
      final now = DateTime.now();
      _date.text = '${now.year.toString().padLeft(4, '0')}-'
          '${now.month.toString().padLeft(2, '0')}-'
          '${now.day.toString().padLeft(2, '0')}';
    }
    while (_rows.length < 2) {
      _rows.add(_PostingRow());
    }
  }

  @override
  void dispose() {
    _date.dispose();
    _payee.dispose();
    _narration.dispose();
    for (final r in _rows) {
      r.dispose();
    }
    super.dispose();
  }

  /// AI 填充：唤出 LLM 输入框，用生成结果替换当前表单内容。
  Future<void> _aiFill() async {
    final txn = await showDialog<Transaction>(
      context: context,
      builder: (_) => LlmEntryDialog(accounts: widget.accounts),
    );
    if (txn == null || !mounted) return;
    setState(() {
      _date.text = txn.date;
      _payee.text = txn.payee ?? '';
      _narration.text = txn.narration;
      for (final r in _rows) {
        r.dispose();
      }
      _rows.clear();
      for (final p in txn.postings) {
        final row = _PostingRow()..account = p.account;
        row.amount.text = p.amount?.number.toPlainString() ?? '';
        row.currency.text = p.amount?.currency ?? 'CNY';
        _rows.add(row);
      }
      while (_rows.length < 2) {
        _rows.add(_PostingRow());
      }
    });
  }

  void _submit() {
    final postings = [
      for (final r in _rows)
        if (r.account != null)
          Posting(
            r.account!,
            r.amount.text.trim().isEmpty
                ? null
                : Amount(Decimal.parse(r.amount.text.trim()),
                    r.currency.text.trim()),
          ),
    ];
    final txn = Transaction(
      date: _date.text.trim(),
      payee: _payee.text.trim().isEmpty ? null : _payee.text.trim(),
      narration: _narration.text.trim(),
      postings: postings,
    );
    Navigator.pop(context, txn);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Row(
        children: [
          Expanded(
              child: Text(widget.initial == null ? '记一笔' : '编辑交易')),
          IconButton(
            key: const Key('editor_ai'),
            icon: const Icon(Icons.auto_awesome, size: 20),
            tooltip: 'AI 填充（自然语言生成）',
            onPressed: _aiFill,
          ),
        ],
      ),
      content: SizedBox(
        width: 560,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (widget.accounts.isEmpty)
                const Padding(
                  padding: EdgeInsets.only(bottom: 12),
                  child: Text('还没有账户，请先到"账户"页添加账户',
                      style: TextStyle(color: Colors.orange)),
                ),
              TextField(
                key: const Key('editor_date'),
                controller: _date,
                decoration: const InputDecoration(labelText: '日期 YYYY-MM-DD'),
              ),
              TextField(
                key: const Key('editor_payee'),
                controller: _payee,
                decoration: const InputDecoration(labelText: '收款方（可空）'),
              ),
              TextField(
                key: const Key('editor_narration'),
                controller: _narration,
                decoration: const InputDecoration(labelText: '摘要'),
              ),
              const SizedBox(height: 12),
              for (final (i, row) in _rows.indexed)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    children: [
                      Expanded(
                        flex: 3,
                        child: DropdownMenu<String>(
                          key: Key('editor_account_$i'),
                          expandedInsets: EdgeInsets.zero,
                          hintText: '选择账户',
                          enabled: widget.accounts.isNotEmpty,
                          initialSelection: row.account,
                          dropdownMenuEntries: [
                            for (final a in widget.accounts)
                              DropdownMenuEntry(
                                  value: a.account, label: accountDisplay(a)),
                          ],
                          onSelected: (v) => row.account = v,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        flex: 2,
                        child: TextField(
                          key: Key('editor_amount_$i'),
                          controller: row.amount,
                          decoration: const InputDecoration(
                              labelText: '金额（留空自动平衡）'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          key: Key('editor_currency_$i'),
                          controller: row.currency,
                          decoration: const InputDecoration(labelText: '货币'),
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.remove_circle_outline),
                        onPressed: _rows.length <= 2
                            ? null
                            : () => setState(() {
                                  final removed = _rows.removeAt(i);
                                  removed.dispose();
                                }),
                      ),
                    ],
                  ),
                ),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  key: const Key('editor_add_row'),
                  onPressed: () => setState(() => _rows.add(_PostingRow())),
                  icon: const Icon(Icons.add),
                  label: const Text('添加账户行'),
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(
          key: const Key('editor_submit'),
          onPressed: _submit,
          child: const Text('入账'),
        ),
      ],
    );
  }
}
