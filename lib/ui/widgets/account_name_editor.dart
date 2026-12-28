import 'package:material_ui/material_ui.dart';
import 'package:master_bean_core/master_bean_core.dart';

import '../../account_templates.dart';
import '../../l10n/app_localizations.dart';
import '../../l10n/error_l10n.dart';
import '../theme.dart';

/// AI 账户命名请求。账户列表用于避免模型建议已存在的路径。
typedef AccountNameSuggester = Future<AccountNameSuggestion> Function(
  String input,
  List<OpenEntry> accounts,
);

/// 分级账户路径编辑器。
///
/// 一级只能选择 beancount 的五种根账户；二级可选择常用分类、账本已有分类
/// 或自定义；三级及更深分类由用户逐级添加。完整路径由控件生成到 [controller]，
/// 不让普通用户直接面对 `Assets:Bank:CMB` 这种专业写法。
class AccountNameEditor extends StatefulWidget {
  static const customSecondLevel = '__custom__';

  final TextEditingController controller;
  final String initialAccount;
  final List<OpenEntry> accounts;
  final String keyPrefix;
  final Key? accountPreviewKey;
  final AccountNameSuggester? suggester;
  final ValueChanged<String>? onAliasSuggested;

  const AccountNameEditor({
    super.key,
    required this.controller,
    this.initialAccount = 'Assets:Cash',
    this.accounts = const [],
    this.keyPrefix = 'account',
    this.accountPreviewKey,
    this.suggester,
    this.onAliasSuggested,
  });

  @override
  State<AccountNameEditor> createState() => _AccountNameEditorState();
}

class _AccountNameEditorState extends State<AccountNameEditor> {
  static const _existingSuffix = '（账本已有）';

  String _categoryOptionLabel(BuildContext context, AccountCategory category) {
    final label = category.label;
    if (label.endsWith(_existingSuffix)) {
      final name = label.substring(0, label.length - _existingSuffix.length);
      return context.tf('{name}（账本已有）', {'name': name});
    }
    return context.tf('{label}（{code}）', {
      'label': context.tr(label),
      'code': category.segment,
    });
  }

  late String _root;
  late String _second;
  final _customSecond = TextEditingController();
  final _deeperSegments = <TextEditingController>[];

  final _aiInput = TextEditingController();
  bool _showAi = false;
  bool _aiBusy = false;
  String? _aiError;

  @override
  void initState() {
    super.initState();
    _loadAccount(widget.initialAccount);
  }

  @override
  void dispose() {
    _customSecond.dispose();
    _disposeDeeperSegments();
    _aiInput.dispose();
    super.dispose();
  }

  void _disposeDeeperSegments() {
    for (final controller in _deeperSegments) {
      controller.dispose();
    }
    _deeperSegments.clear();
  }

  List<AccountCategory> get _categories {
    final categories = <String, AccountCategory>{
      for (final category
          in accountCategoryPresets[_root] ?? const <AccountCategory>[])
        category.segment: category,
    };
    for (final entry in widget.accounts) {
      final parts = entry.account.split(':');
      if (parts.length < 2 || parts.first != _root) continue;
      categories.putIfAbsent(
        parts[1],
        () => AccountCategory(parts[1], '${parts[1]}（账本已有）'),
      );
    }
    return categories.values.toList(growable: false);
  }

  void _loadAccount(String account) {
    final parts = account.split(':');
    _root = Account.roots.contains(parts.first)
        ? parts.first
        : Account.roots.first;
    final categories = _categories;
    final initialSecond = parts.length > 1 && parts[1].isNotEmpty
        ? parts[1]
        : categories.first.segment;
    final isKnown = categories.any(
      (category) => category.segment == initialSecond,
    );
    _second = isKnown ? initialSecond : AccountNameEditor.customSecondLevel;
    _customSecond.text = isKnown ? '' : initialSecond;
    _disposeDeeperSegments();
    if (parts.length > 2) {
      for (final segment in parts.skip(2)) {
        _deeperSegments.add(TextEditingController(text: segment));
      }
    }
    _syncAccount();
  }

  List<String> get _accountParts => [
    _root,
    if (_second == AccountNameEditor.customSecondLevel)
      _customSecond.text.trim()
    else
      _second,
    for (final controller in _deeperSegments) controller.text.trim(),
  ];

  void _syncAccount() {
    widget.controller.text = _accountParts.join(':');
  }

  void _selectRoot(String? root) {
    if (root == null || root == _root) return;
    setState(() {
      _root = root;
      _second = _categories.first.segment;
      _customSecond.clear();
      _disposeDeeperSegments();
      _syncAccount();
    });
  }

  void _selectSecond(String? segment) {
    if (segment == null) return;
    setState(() {
      _second = segment;
      _syncAccount();
    });
  }

  void _addSegment() {
    setState(() {
      _deeperSegments.add(TextEditingController());
      _syncAccount();
    });
  }

  void _removeSegment(int index) {
    setState(() {
      _deeperSegments.removeAt(index).dispose();
      _syncAccount();
    });
  }

  String? _validateSegment(String? value) {
    if (value == null || value.trim().isEmpty) return context.tr('请填写这一级分类');
    if (!Account.isValidComponent(value.trim())) {
      return context.tr('以英文大写字母或数字开头，仅含字母、数字和短横线');
    }
    return null;
  }

  Future<void> _generateWithAi() async {
    final input = _aiInput.text.trim();
    if (input.isEmpty || _aiBusy) return;
    setState(() {
      _aiBusy = true;
      _aiError = null;
    });
    try {
      final suggester = widget.suggester;
      final suggestion = suggester == null
          ? await _defaultSuggestion(input)
          : await suggester(input, widget.accounts);
      if (!mounted) return;
      setState(() {
        _loadAccount(suggestion.account);
        _aiBusy = false;
        _showAi = false;
      });
      final alias = suggestion.name?.trim();
      if (alias != null && alias.isNotEmpty) {
        widget.onAliasSuggested?.call(alias);
      }
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _aiBusy = false;
        _aiError = context.localizeError(error);
      });
    }
  }

  Future<AccountNameSuggestion> _defaultSuggestion(String input) {
    final config = LlmConfig.load();
    if (config == null) {
      throw CodedStateError(
        const CoreError(CoreErrorCode.llmNotConfigured),
      );
    }
    final languageCode = context.dataLanguageCode;
    return LlmClient(
      config,
      sessionId: LlmSessionId.forFeature(LlmSessionId.accountNameFeature),
    ).suggestAccountName(
      input,
      accounts: widget.accounts,
      languageCode: languageCode,
    );
  }

  Widget _buildAiAssistant(BuildContext context) {
    final theme = Theme.of(context);
    final colors = AppTheme.colorsOf(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            key: Key('${widget.keyPrefix}_ai_toggle'),
            onPressed: _aiBusy
                ? null
                : () => setState(() {
                    _showAi = !_showAi;
                    _aiError = null;
                  }),
            icon: const Icon(Icons.auto_awesome_outlined, size: 18),
            label: Text(context.tr('AI 辅助命名（可选）')),
          ),
        ),
        if (_showAi) ...[
          const SizedBox(height: AppSpacing.xs),
          Container(
            padding: const EdgeInsets.all(AppSpacing.md),
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(AppRadius.card),
              border: Border.all(color: colors.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  key: Key('${widget.keyPrefix}_ai_input'),
                  controller: _aiInput,
                  enabled: !_aiBusy,
                  minLines: 1,
                  maxLines: 2,
                  decoration: InputDecoration(
                    labelText: context.tr('描述账户用途'),
                    hintText: context.tr('如：招商银行的信用卡 / 日常乘坐地铁'),
                  ),
                  onChanged: (_) => setState(() {}),
                  onSubmitted: (_) => _generateWithAi(),
                ),
                const SizedBox(height: AppSpacing.sm),
                Text(
                  context.tr('AI 只会填写下方账户路径和中文别名，检查并保存后才会修改账本。'),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.muted,
                  ),
                ),
                const SizedBox(height: AppSpacing.sm),
                Align(
                  alignment: Alignment.centerRight,
                  child: FilledButton.tonalIcon(
                    key: Key('${widget.keyPrefix}_ai_generate'),
                    onPressed: _aiBusy || _aiInput.text.trim().isEmpty
                        ? null
                        : _generateWithAi,
                    icon: _aiBusy
                        ? const SizedBox.square(
                            dimension: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.auto_awesome_outlined, size: 18),
                    label: Text(
                      _aiBusy ? context.tr('正在生成…') : context.tr('生成建议'),
                    ),
                  ),
                ),
                if (_aiError != null) ...[
                  const SizedBox(height: AppSpacing.sm),
                  Text(
                    _aiError!,
                    key: Key('${widget.keyPrefix}_ai_error'),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.error,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppTheme.colorsOf(context);
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          context.tr('逐级选择账户分类，无需手动输入完整路径。'),
          style: theme.textTheme.bodySmall?.copyWith(color: colors.muted),
        ),
        const SizedBox(height: AppSpacing.xs),
        _buildAiAssistant(context),
        const SizedBox(height: AppSpacing.sm),
        DropdownButtonFormField<String>(
          key: Key('${widget.keyPrefix}_root'),
          initialValue: _root,
          isExpanded: true,
          decoration: InputDecoration(
            labelText: context.tr('一级账户类型'),
            helperText: context.tr('beancount 固定五种类型'),
          ),
          items: [
            for (final root in Account.roots)
              DropdownMenuItem(
                value: root,
                child: Text(
                  context.tf('{label}（{code}）', {
                    'label': context.tr(accountRootLabels[root] ?? root),
                    'code': root,
                  }),
                ),
              ),
          ],
          onChanged: _selectRoot,
        ),
        const SizedBox(height: AppSpacing.md),
        DropdownButtonFormField<String>(
          key: Key('${widget.keyPrefix}_second'),
          initialValue: _second,
          isExpanded: true,
          decoration: InputDecoration(labelText: context.tr('二级分类')),
          items: [
            DropdownMenuItem(
              value: AccountNameEditor.customSecondLevel,
              child: Text(context.tr('自定义…')),
            ),
            for (final category in _categories)
              DropdownMenuItem(
                value: category.segment,
                child: Text(_categoryOptionLabel(context, category)),
              ),
          ],
          onChanged: _selectSecond,
        ),
        if (_second == AccountNameEditor.customSecondLevel) ...[
          const SizedBox(height: AppSpacing.md),
          TextFormField(
            key: Key('${widget.keyPrefix}_second_custom'),
            controller: _customSecond,
            decoration: InputDecoration(
              labelText: context.tr('自定义二级分类'),
              hintText: context.tr('如 WeChat、CMB（英文/数字）'),
            ),
            validator: _validateSegment,
            onChanged: (_) => _syncAccount(),
          ),
        ],
        for (var index = 0; index < _deeperSegments.length; index++) ...[
          const SizedBox(height: AppSpacing.md),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: TextFormField(
                  key: Key('${widget.keyPrefix}_segment_${index + 3}'),
                  controller: _deeperSegments[index],
                  decoration: InputDecoration(
                    labelText: context.tf('第 {level} 级分类', {
                      'level': index + 3,
                    }),
                    hintText: index == 0
                        ? context.tr('如 CMB、Alipay')
                        : context.tr('继续细分（英文/数字）'),
                  ),
                  validator: _validateSegment,
                  onChanged: (_) => _syncAccount(),
                ),
              ),
              const SizedBox(width: AppSpacing.xs),
              IconButton(
                key: Key('${widget.keyPrefix}_remove_segment_${index + 3}'),
                onPressed: () => _removeSegment(index),
                icon: const Icon(Icons.remove_circle_outline),
                tooltip: context.tf('删除第 {level} 级分类', {'level': index + 3}),
              ),
            ],
          ),
        ],
        const SizedBox(height: AppSpacing.xs),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            key: Key('${widget.keyPrefix}_add_segment'),
            onPressed: _addSegment,
            icon: const Icon(Icons.add, size: 18),
            label: Text(
              _deeperSegments.isEmpty
                  ? context.tr('添加下一级（可选）')
                  : context.tr('继续添加下一级'),
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.xs),
        TextFormField(
          key: widget.accountPreviewKey ?? Key('${widget.keyPrefix}_path'),
          controller: widget.controller,
          readOnly: true,
          decoration: InputDecoration(
            labelText: context.tr('完整账户路径（自动生成）'),
            helperText: context.tr('每级以大写字母或数字开头，可含字母、数字和短横线'),
          ),
          validator: (value) =>
              Account.isValid(value ?? '') ? null : context.tr('请完成各级分类并修正格式'),
        ),
      ],
    );
  }
}
