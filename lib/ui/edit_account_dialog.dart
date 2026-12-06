import 'package:material_ui/material_ui.dart';
import 'package:master_bean_core/master_bean_core.dart';

import 'theme.dart';

/// 编辑账户：账户名（级联更新历史引用）、开户日期、货币、中文别名。
/// 返回 (账户名, 日期, 货币逗号分隔, 别名)。
class EditAccountDialog extends StatefulWidget {
  final OpenEntry entry;

  const EditAccountDialog({super.key, required this.entry});

  @override
  State<EditAccountDialog> createState() => _EditAccountDialogState();
}

class _EditAccountDialogState extends State<EditAccountDialog> {
  late final _account = TextEditingController(text: widget.entry.account);
  late final _date = TextEditingController(text: widget.entry.date);
  late final _currencies =
      TextEditingController(text: widget.entry.currencies.join(','));
  late final _name = TextEditingController(text: widget.entry.name ?? '');

  @override
  void dispose() {
    _account.dispose();
    _date.dispose();
    _currencies.dispose();
    _name.dispose();
    super.dispose();
  }

  void _submit() {
    Navigator.pop(
        context,
        (
          _account.text.trim(),
          _date.text.trim(),
          _currencies.text.trim(),
          _name.text.trim(),
        ));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(AppSpacing.xl),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('编辑账户', style: theme.textTheme.titleLarge),
              const SizedBox(height: AppSpacing.lg),
              TextField(
                key: const Key('edit_account_name'),
                controller: _account,
                decoration: const InputDecoration(
                  labelText: '账户名（英文/数字，修改会同步历史交易）',
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              TextField(
                key: const Key('edit_account_alias'),
                controller: _name,
                decoration:
                    const InputDecoration(labelText: '中文别名（留空删除）'),
              ),
              const SizedBox(height: AppSpacing.md),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      key: const Key('edit_account_date'),
                      controller: _date,
                      decoration: const InputDecoration(labelText: '开户日期'),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.md),
                  SizedBox(
                    width: 140,
                    child: TextField(
                      key: const Key('edit_account_currencies'),
                      controller: _currencies,
                      decoration: const InputDecoration(
                          labelText: '货币（逗号分隔）'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.xl),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('取消'),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  FilledButton(
                    key: const Key('edit_account_submit'),
                    onPressed: _submit,
                    child: const Text('保存'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
