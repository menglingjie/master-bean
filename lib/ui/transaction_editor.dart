import 'package:material_ui/material_ui.dart';
import 'package:master_bean_core/master_bean_core.dart';

/// 手工记账对话框：日期/payee/摘要 + 动态 posting 行。
/// 留空一行金额即可自动平衡（core 校验，错误由调用方展示）。
class TransactionEditor extends StatefulWidget {
  const TransactionEditor({super.key});

  @override
  State<TransactionEditor> createState() => _TransactionEditorState();
}

class _PostingRow {
  final account = TextEditingController();
  final amount = TextEditingController();
  final currency = TextEditingController(text: 'CNY');

  void dispose() {
    account.dispose();
    amount.dispose();
    currency.dispose();
  }
}

class _TransactionEditorState extends State<TransactionEditor> {
  final _date = TextEditingController();
  final _payee = TextEditingController();
  final _narration = TextEditingController();
  final _rows = [_PostingRow(), _PostingRow()];

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _date.text = '${now.year.toString().padLeft(4, '0')}-'
        '${now.month.toString().padLeft(2, '0')}-'
        '${now.day.toString().padLeft(2, '0')}';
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

  void _submit() {
    final postings = [
      for (final r in _rows)
        if (r.account.text.trim().isNotEmpty)
          Posting(
            r.account.text.trim(),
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
      title: const Text('记一笔'),
      content: SizedBox(
        width: 560,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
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
                        child: TextField(
                          key: Key('editor_account_$i'),
                          controller: row.account,
                          decoration:
                              InputDecoration(labelText: '账户 ${i + 1}'),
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
