import 'package:material_ui/material_ui.dart';
import 'package:master_bean_core/master_bean_core.dart';

import '../investment_accounts.dart';
import '../l10n/app_localizations.dart';
import 'theme.dart';
import 'widgets/account_name_editor.dart';

/// 编辑账户：分级账户名（级联更新历史引用）、开户日期、货币、中文别名。
/// 返回 (账户名, 日期, 货币逗号分隔, 别名)。
class EditAccountDialog extends StatefulWidget {
  final OpenEntry entry;
  final List<OpenEntry> accounts;
  final AccountNameSuggester? suggester;

  const EditAccountDialog({
    super.key,
    required this.entry,
    this.accounts = const [],
    this.suggester,
  });

  @override
  State<EditAccountDialog> createState() => _EditAccountDialogState();
}

class _EditAccountDialogState extends State<EditAccountDialog> {
  final _formKey = GlobalKey<FormState>();
  late final _account = TextEditingController(text: widget.entry.account);
  late final _date = TextEditingController(text: widget.entry.date);
  late final _currencies = TextEditingController(
    text: widget.entry.currencies.join(','),
  );
  late final _name = TextEditingController(text: widget.entry.name ?? '');
  String? _error;

  @override
  void dispose() {
    _account.dispose();
    _date.dispose();
    _currencies.dispose();
    _name.dispose();
    super.dispose();
  }

  void _submit() {
    if (!_formKey.currentState!.validate()) return;
    final account = _account.text.trim();
    final wasInvestmentPath = isInvestmentAccountPath(widget.entry.account);
    if (widget.entry.isBroker && !isInvestmentAccountPath(account)) {
      setState(() {
        _error = context.tf('投资平台必须位于 {root} 下，请保留现有路径层级。', {
          'root': investmentRootAccount,
        });
      });
      return;
    }
    if (wasInvestmentPath && !isInvestmentAccountPath(account)) {
      setState(() {
        _error = context.tf('投资账户必须保留在 {root} 下。', {
          'root': investmentRootAccount,
        });
      });
      return;
    }
    if (!widget.entry.isBroker &&
        !wasInvestmentPath &&
        isInvestmentAccountPath(account)) {
      setState(() {
        _error = context.tr('不能把普通账户改成投资账户路径；请使用“添加投资账户”入口创建。');
      });
      return;
    }
    setState(() => _error = null);
    Navigator.pop(context, (
      account,
      _date.text.trim(),
      _currencies.text.trim(),
      _name.text.trim(),
    ));
  }

  String? _validateCurrencies(String? value) {
    final text = value?.trim() ?? '';
    if (text.isEmpty) return null;
    final currencies = text.split(',').map((currency) => currency.trim());
    return currencies.every(Amount.isValidCurrency)
        ? null
        : context.tr('货币代码如 CNY，多个货币用英文逗号分隔');
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(AppSpacing.xl),
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(context.tr('编辑账户'), style: theme.textTheme.titleLarge),
                const SizedBox(height: AppSpacing.lg),
                AccountNameEditor(
                  controller: _account,
                  initialAccount: widget.entry.account,
                  accounts: widget.accounts,
                  keyPrefix: 'edit_account',
                  accountPreviewKey: const Key('edit_account_name'),
                  suggester: widget.suggester,
                  onAliasSuggested: (alias) => _name.text = alias,
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  context.tr('修改账户路径会同步更新历史交易中的引用。'),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: AppTheme.colorsOf(context).muted,
                  ),
                ),
                const SizedBox(height: AppSpacing.lg),
                TextFormField(
                  key: const Key('edit_account_alias'),
                  controller: _name,
                  decoration: InputDecoration(
                    labelText: context.tr('中文别名（留空删除）'),
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: TextFormField(
                        key: const Key('edit_account_date'),
                        controller: _date,
                        decoration: InputDecoration(
                          labelText: context.tr('开户日期'),
                        ),
                        validator: (value) => isValidIsoDate(value?.trim())
                            ? null
                            : context.tr('请输入有效的 YYYY-MM-DD 日期'),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.md),
                    SizedBox(
                      width: 140,
                      child: TextFormField(
                        key: const Key('edit_account_currencies'),
                        controller: _currencies,
                        decoration: InputDecoration(
                          labelText: context.tr('货币（逗号分隔）'),
                        ),
                        validator: _validateCurrencies,
                      ),
                    ),
                  ],
                ),
                if (_error != null) ...[
                  const SizedBox(height: AppSpacing.sm),
                  Text(
                    _error!,
                    key: const Key('edit_account_error'),
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ],
                const SizedBox(height: AppSpacing.xl),
                Wrap(
                  alignment: WrapAlignment.end,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.xs,
                  children: [
                    TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: Text(context.tr('取消')),
                    ),
                    FilledButton(
                      key: const Key('edit_account_submit'),
                      onPressed: _submit,
                      child: Text(context.tr('保存')),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
