import 'package:material_ui/material_ui.dart';
import 'package:master_bean_core/master_bean_core.dart';

import '../../account_templates.dart';
import '../../l10n/app_localizations.dart';
import '../theme.dart';
import 'account_tree.dart';

/// 账户选择器中额外的固定选项，例如「全部账户」或「+ 新增投资平台」。
class AccountPickerOption {
  final String? value;
  final String label;
  final Key? key;
  final IconData? icon;

  const AccountPickerOption({
    required this.value,
    required this.label,
    this.key,
    this.icon,
  });
}

/// 带搜索与分层折叠的账户选择控件。
///
/// 账户很多时不再把全部选项塞进下拉菜单，而是在对话框中显示可搜索的
/// 账户树；少量账户仍保持一次点击即可选择。`value == null` 时优先显示
/// [additionalOptions] 中的空值选项，否则显示 [hintText]。
class AccountPickerField extends StatelessWidget {
  final List<OpenEntry> accounts;
  final String? value;
  final ValueChanged<String?> onSelected;
  final String label;
  final String? hintText;
  final bool enabled;
  final List<AccountPickerOption> additionalOptions;
  final String optionKeyPrefix;
  final String? dialogTitle;
  final String? searchHint;

  /// 非空时在账户选择器中显示“新增账户”入口；返回新增账户路径后自动选中。
  final Future<String?> Function()? onAddAccount;

  /// key 放在实际可点击的 InkWell 上，避免外层 StatelessWidget 与 InkWell
  /// 同时响应同一个 finder（也保证 ensureVisible 能定位到 RenderBox）。
  final Key? _tapKey;

  const AccountPickerField({
    Key? key,
    required this.accounts,
    required this.value,
    required this.onSelected,
    required this.label,
    this.hintText,
    this.enabled = true,
    this.additionalOptions = const [],
    this.optionKeyPrefix = 'account_picker_option',
    this.dialogTitle,
    this.searchHint,
    this.onAddAccount,
  }) : _tapKey = key,
       super(key: null);

  String? get _selectedLabel {
    for (final option in additionalOptions) {
      if (option.value == value) return option.label;
    }
    for (final account in accounts) {
      if (account.account == value) return accountDisplay(account);
    }
    // 即使账户已从 open 指令移除，也保留原选择，避免历史交易无法清除筛选。
    return value;
  }

  Future<void> _open(BuildContext context) async {
    // 还没有任何可选项时，直接进入新增账户，省去空选择器这一层。
    if (accounts.isEmpty && onAddAccount != null) {
      final added = await onAddAccount!();
      if (added != null && context.mounted) onSelected(added);
      return;
    }
    final result = await showDialog<_AccountPickerResult>(
      context: context,
      builder: (_) => _AccountPickerDialog(
        accounts: accounts,
        value: value,
        title: dialogTitle ?? label,
        searchHint: searchHint ?? context.tr('搜索账户路径或别名'),
        additionalOptions: additionalOptions,
        optionKeyPrefix: optionKeyPrefix,
        onAddAccount: onAddAccount,
      ),
    );
    if (result != null) onSelected(result.value);
  }

  @override
  Widget build(BuildContext context) {
    final selectedLabel = _selectedLabel;
    final decoration = InputDecoration(
      labelText: label,
      hintText: hintText,
      enabled: enabled,
      suffixIcon: const Icon(Icons.arrow_drop_down),
    );
    return Semantics(
      button: true,
      enabled: enabled,
      label: label,
      value: selectedLabel,
      child: InkWell(
        key: _tapKey,
        onTap: enabled ? () => _open(context) : null,
        canRequestFocus: enabled,
        borderRadius: BorderRadius.circular(AppRadius.card),
        child: InputDecorator(
          isEmpty: selectedLabel == null,
          decoration: decoration,
          child: selectedLabel == null
              ? null
              : Text(
                  selectedLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
        ),
      ),
    );
  }
}

class _AccountPickerResult {
  final String? value;

  const _AccountPickerResult(this.value);
}

class _AccountPickerDialog extends StatefulWidget {
  final List<OpenEntry> accounts;
  final String? value;
  final String title;
  final String searchHint;
  final List<AccountPickerOption> additionalOptions;
  final String optionKeyPrefix;
  final Future<String?> Function()? onAddAccount;

  const _AccountPickerDialog({
    required this.accounts,
    required this.value,
    required this.title,
    required this.searchHint,
    required this.additionalOptions,
    required this.optionKeyPrefix,
    this.onAddAccount,
  });

  @override
  State<_AccountPickerDialog> createState() => _AccountPickerDialogState();
}

class _AccountPickerDialogState extends State<_AccountPickerDialog> {
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _select(String? value) {
    Navigator.pop(context, _AccountPickerResult(value));
  }

  Future<void> _addAccount() async {
    final added = await widget.onAddAccount?.call();
    if (!mounted || added == null) return;
    _select(added);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = AppTheme.colorsOf(context);
    final query = _search.text;
    final count = widget.accounts
        .where((account) => accountMatches(account, query))
        .length;
    return Dialog(
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560, maxHeight: 640),
        child: SizedBox(
          width: 560,
          height: MediaQuery.sizeOf(context).height * .72,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.xl,
                  AppSpacing.lg,
                  AppSpacing.md,
                  AppSpacing.sm,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        widget.title,
                        style: theme.textTheme.titleLarge,
                      ),
                    ),
                    IconButton(
                      key: const Key('account_picker_close'),
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.close),
                      tooltip: context.tr('关闭'),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xl),
                child: TextField(
                  key: const Key('account_picker_search'),
                  controller: _search,
                  autofocus: true,
                  textAlignVertical: TextAlignVertical.center,
                  decoration: InputDecoration(
                    hintText: widget.searchHint,
                    prefixIcon: const Icon(Icons.search),
                    suffixIcon: query.isEmpty
                        ? null
                        : IconButton(
                            key: const Key('account_picker_search_clear'),
                            icon: const Icon(Icons.close, size: 18),
                            tooltip: context.tr('清空搜索'),
                            onPressed: () => setState(_search.clear),
                          ),
                  ),
                  onChanged: (_) => setState(() {}),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.xl,
                  AppSpacing.xs,
                  AppSpacing.xl,
                  AppSpacing.sm,
                ),
                child: Text(
                  context.tf('{n} 个账户 · 点击分组展开或收起', {'n': count}),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.muted,
                  ),
                ),
              ),
              if (widget.onAddAccount != null) ...[
                ListTile(
                  key: const Key('account_picker_add'),
                  leading: Icon(Icons.add_circle_outline, color: colors.muted),
                  title: Text(context.tr('新增账户')),
                  subtitle: Text(context.tr('找不到合适的账户？直接新建并选中')),
                  onTap: _addAccount,
                ),
                const Divider(height: 1),
              ],
              if (widget.additionalOptions.isNotEmpty)
                ...widget.additionalOptions.map(
                  (option) => ListTile(
                    key: option.key,
                    leading: Icon(
                      option.icon ?? Icons.more_horiz,
                      color: colors.muted,
                    ),
                    title: Text(option.label),
                    trailing: option.value == widget.value
                        ? const Icon(Icons.check)
                        : null,
                    onTap: () => _select(option.value),
                  ),
                ),
              const Divider(height: 1),
              Expanded(
                child: AccountTreeList(
                  keyPrefix: 'account_picker',
                  query: query,
                  entries: [
                    for (final account in widget.accounts)
                      AccountTreeEntry(account),
                  ],
                  emptyText: widget.accounts.isEmpty
                      ? context.tr('还没有账户，点击上方“新增账户”创建')
                      : context.tr('没有找到匹配的账户'),
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.lg,
                    AppSpacing.sm,
                    AppSpacing.lg,
                    AppSpacing.xl,
                  ),
                  itemBuilder: (context, account, depth) => ListTile(
                    key: Key('${widget.optionKeyPrefix}_${account.account}'),
                    title: Text(
                      accountDisplay(account),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    trailing: account.account == widget.value
                        ? const Icon(Icons.check)
                        : null,
                    onTap: () => _select(account.account),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
