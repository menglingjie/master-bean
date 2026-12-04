import 'package:material_ui/material_ui.dart';

import '../account_templates.dart';

/// 添加账户对话框：从常用模板选择，或在自定义框输入 beancount 账户名。
/// 返回 (账户名, 货币)。
class AddAccountDialog extends StatefulWidget {
  const AddAccountDialog({super.key});

  @override
  State<AddAccountDialog> createState() => _AddAccountDialogState();
}

class _AddAccountDialogState extends State<AddAccountDialog> {
  AccountTemplate? _template = defaultAccountTemplates.first;
  final _custom = TextEditingController();
  final _currency = TextEditingController(text: 'CNY');

  @override
  void dispose() {
    _custom.dispose();
    _currency.dispose();
    super.dispose();
  }

  void _submit() {
    final custom = _custom.text.trim();
    final account = custom.isNotEmpty ? custom : _template?.account;
    if (account == null) return;
    final currency = _currency.text.trim().isEmpty
        ? _template?.currency ?? 'CNY'
        : _currency.text.trim();
    Navigator.pop(context, (account, currency));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('添加账户'),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            DropdownMenu<AccountTemplate>(
              key: const Key('account_template'),
              expandedInsets: EdgeInsets.zero,
              initialSelection: _template,
              label: const Text('常用账户模板'),
              dropdownMenuEntries: [
                for (final t in defaultAccountTemplates)
                  DropdownMenuEntry(value: t, label: '${t.label}（${t.account}）'),
              ],
              onSelected: (t) => setState(() {
                _template = t;
                if (t != null) _currency.text = t.currency;
              }),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const Key('account_custom'),
              controller: _custom,
              decoration: const InputDecoration(
                labelText: '自定义账户名（填写后优先于模板）',
                hintText: '如 Expenses:Books',
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const Key('account_currency'),
              controller: _currency,
              decoration: const InputDecoration(labelText: '货币'),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(
          key: const Key('account_submit'),
          onPressed: _submit,
          child: const Text('添加'),
        ),
      ],
    );
  }
}
