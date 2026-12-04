import 'package:material_ui/material_ui.dart';

import '../account_templates.dart';
import '../ledger_controller.dart';

/// 添加账户对话框：常用模板或自定义账户名，支持开户日期与中文备注名称。
/// 返回 (日期, 账户名, 货币, 备注名称?)。
class AddAccountDialog extends StatefulWidget {
  const AddAccountDialog({super.key});

  @override
  State<AddAccountDialog> createState() => _AddAccountDialogState();
}

class _AddAccountDialogState extends State<AddAccountDialog> {
  AccountTemplate? _template = defaultAccountTemplates.first;
  final _custom = TextEditingController();
  final _currency = TextEditingController(text: 'CNY');
  final _date = TextEditingController();
  final _name = TextEditingController();

  @override
  void initState() {
    super.initState();
    _date.text = LedgerController.today();
  }

  @override
  void dispose() {
    _custom.dispose();
    _currency.dispose();
    _date.dispose();
    _name.dispose();
    super.dispose();
  }

  void _submit() {
    final custom = _custom.text.trim();
    final account = custom.isNotEmpty ? custom : _template?.account;
    if (account == null) return;
    final currency = _currency.text.trim().isEmpty
        ? _template?.currency ?? 'CNY'
        : _currency.text.trim();
    final name = _name.text.trim();
    Navigator.pop(
        context, (_date.text.trim(), account, currency, name.isEmpty ? null : name));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('添加账户'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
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
                    DropdownMenuEntry(
                        value: t, label: '${t.label}（${t.account}）'),
                ],
                onSelected: (t) => setState(() {
                  _template = t;
                  if (t != null) {
                    _currency.text = t.currency;
                    if (_name.text.trim().isEmpty) _name.text = t.label;
                  }
                }),
              ),
              const SizedBox(height: 12),
              TextField(
                key: const Key('account_custom'),
                controller: _custom,
                decoration: const InputDecoration(
                  labelText: '自定义账户名（填写后优先于模板）',
                  hintText: '如 Liabilities:CreditCard:CMB（仅英文/数字）',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                key: const Key('account_name'),
                controller: _name,
                decoration: const InputDecoration(
                  labelText: '备注名称（中文别名，可空）',
                  hintText: '如 招行信用卡',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                key: const Key('account_date'),
                controller: _date,
                decoration: const InputDecoration(labelText: '开户日期 YYYY-MM-DD'),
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
