import 'package:material_ui/material_ui.dart';
import 'package:master_bean_core/master_bean_core.dart';

import '../l10n/app_localizations.dart';
import '../l10n/error_l10n.dart';
import '../ledger_controller.dart';
import 'account_entry_helpers.dart';
import 'llm_entry_dialog.dart';
import 'theme.dart';
import 'widgets/account_picker_field.dart';
import 'widgets/amount_text.dart';
import 'widgets/section_card.dart';

/// 打开记账编辑器（UI-2026-12-06 §6.2）：
/// 紧凑屏走全屏页（拇指操作、完整宽度），中/大屏走居中对话框。
Future<Transaction?> showTransactionEditor(
  BuildContext context, {
  required LedgerController controller,
  bool useActiveAccounts = false,
  Transaction? initial,
  Future<LlmEntryDraft> Function(String input)? llmParser,
}) {
  // 始终走路由：紧凑屏/中屏的外观由页面 build 时依据自身宽度决定
  // （调用点宽度在布局切换期可能不准确，见 widget 测试）。
  return Navigator.of(context).push<Transaction>(
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => TransactionEditorPage(
        controller: controller,
        useActiveAccounts: useActiveAccounts,
        initial: initial,
        llmParser: llmParser,
      ),
    ),
  );
}

/// 手工记账：大金额 hero 卡 + 基本信息 + 动态分录行 + 实时平衡指示。
/// 账户从账本已 open 的账户中下拉选择（显示账本内别名）；留空一行金额自动平衡。
/// 账户选择器内可直接新增账户并自动选中。传入 [initial] 时为编辑模式，预填原交易内容。
class TransactionEditorPage extends StatefulWidget {
  final LedgerController controller;

  /// 编辑投资交易时允许选择投资账户；普通记账只用 [LedgerController.postingAccounts]。
  final bool useActiveAccounts;
  final Transaction? initial;
  final Future<LlmEntryDraft> Function(String input)? llmParser;

  const TransactionEditorPage({
    super.key,
    required this.controller,
    this.useActiveAccounts = false,
    this.initial,
    this.llmParser,
  });

  @override
  State<TransactionEditorPage> createState() => _TransactionEditorPageState();
}

class _PostingRow {
  String? account;
  final amount = TextEditingController();
  final currency = TextEditingController(text: 'CNY');
  final costAmount = TextEditingController();
  final costCurrency = TextEditingController(text: 'CNY');
  final costDate = TextEditingController();
  final priceAmount = TextEditingController();
  final priceCurrency = TextEditingController(text: 'CNY');

  void fill(Posting posting) {
    account = posting.account;
    amount.text = posting.amount?.number.toPlainString() ?? '';
    currency.text = posting.amount?.currency ?? 'CNY';
    final cost = posting.cost;
    if (cost != null) {
      costAmount.text = cost.number.toPlainString();
      costCurrency.text = cost.currency;
      costDate.text = cost.date ?? '';
    }
    final price = posting.price;
    if (price != null) {
      priceAmount.text = price.number.toPlainString();
      priceCurrency.text = price.currency;
    }
  }

  void dispose() {
    amount.dispose();
    currency.dispose();
    costAmount.dispose();
    costCurrency.dispose();
    costDate.dispose();
    priceAmount.dispose();
    priceCurrency.dispose();
  }
}

class _TransactionEditorPageState extends State<TransactionEditorPage> {
  final _date = TextEditingController();
  final _payee = TextEditingController();
  final _narration = TextEditingController();
  final _rows = <_PostingRow>[];

  /// hero 金额框与第一行分录双向联动（共享数据源是 [_rows][0]）。
  late final _topAmount = TextEditingController();
  String? _amountError;

  /// 高级模式：编辑每条 posting 的成本、成本日期与成交价格。
  var _advanced = false;

  List<OpenEntry> get _accounts => widget.useActiveAccounts
      ? widget.controller.activeAccounts
      : widget.controller.postingAccounts;

  @override
  void initState() {
    super.initState();
    final initial = widget.initial;
    if (initial != null) {
      _date.text = initial.date;
      _payee.text = initial.payee ?? '';
      _narration.text = initial.narration;
      for (final p in initial.postings) {
        final row = _PostingRow()..fill(p);
        _rows.add(row);
      }
      _advanced = initial.postings.any((p) => p.hasCostOrPrice);
    } else {
      _date.text = LedgerController.today();
    }
    while (_rows.length < 2) {
      _rows.add(_PostingRow());
    }
    _topAmount.text = _rows.first.amount.text;
  }

  @override
  void dispose() {
    _date.dispose();
    _payee.dispose();
    _narration.dispose();
    _topAmount.dispose();
    for (final r in _rows) {
      r.dispose();
    }
    super.dispose();
  }

  /// 第一行金额 → hero 金额框。
  void _syncTopFromRow() {
    final text = _rows.first.amount.text;
    if (_topAmount.text != text) {
      _topAmount.value = TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
      );
    }
    setState(() {}); // 刷新平衡徽标
  }

  /// hero 金额框 → 第一行金额。
  void _syncRowFromTop(String text) {
    if (_rows.first.amount.text != text) {
      _rows.first.amount.value = TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
      );
    }
    setState(() {});
  }

  /// 从记账页打开新增账户；成功后返回新账户路径供当前分录选中。
  Future<String?> _addAccountInline() =>
      showAddAccountAndCreate(context, controller: widget.controller);

  /// AI 填充：唤出 LLM 输入框，用生成结果替换当前表单内容；
  /// 若 LLM 建议新增账户，先预填新增账户界面，确认添加后再填入交易草稿。
  Future<void> _aiFill() async {
    final draft = await showLlmEntryDialog(
      context,
      accounts: _accounts,
      parser: widget.llmParser,
    );
    if (draft == null || !mounted) return;
    var txn = draft.transaction;
    final suggestion = draft.newAccount;
    if (suggestion != null) {
      final added = await showAddAccountAndCreate(
        context,
        controller: widget.controller,
        initialAccount: suggestion.account,
        initialName: suggestion.name,
        initialCurrency: suggestedAccountCurrency(suggestion, txn),
        initialDate: txn.date,
        suggestedByAi: true,
      );
      if (added == null || !mounted) return;
      txn = remapDraftAccount(txn, from: suggestion.account, to: added);
    }
    setState(() {
      _amountError = null;
      _date.text = txn.date;
      _payee.text = txn.payee ?? '';
      _narration.text = txn.narration;
      for (final r in _rows) {
        r.dispose();
      }
      _rows.clear();
      for (final p in txn.postings) {
        final row = _PostingRow()..fill(p);
        _rows.add(row);
      }
      _advanced = txn.postings.any((p) => p.hasCostOrPrice);
      while (_rows.length < 2) {
        _rows.add(_PostingRow());
      }
      _topAmount.text = _rows.first.amount.text;
    });
  }

  /// 当前表单构造的预览交易（金额解析失败按留空处理，提交时再内联报错）。
  Transaction _preview() {
    final postings = [
      for (final r in _rows)
        if (r.account != null) _parsePosting(r, strict: false),
    ];
    return Transaction(
      date: _date.text.trim(),
      payee: _payee.text.trim().isEmpty ? null : _payee.text.trim(),
      narration: _narration.text.trim(),
      postings: postings,
    );
  }

  Posting _parsePosting(_PostingRow row, {required bool strict}) {
    Amount? parseAmount(String text, String currency) {
      final value = text.trim();
      if (value.isEmpty) return null;
      try {
        return Amount(Decimal.parse(value), currency.trim());
      } on Object {
        if (strict) {
          throw FormatException(
            context.tf('金额格式不正确: {value}', {'value': value}),
          );
        }
        return null;
      }
    }

    final amount = parseAmount(row.amount.text, row.currency.text);
    Cost? cost;
    final costText = row.costAmount.text.trim();
    if (costText.isNotEmpty) {
      final date = row.costDate.text.trim();
      if (date.isNotEmpty && !isValidIsoDate(date)) {
        if (strict) {
          throw FormatException(context.tr('成本日期应为有效的 YYYY-MM-DD'));
        }
      } else {
        try {
          cost = Cost(
            Decimal.parse(costText),
            row.costCurrency.text.trim(),
            date: date.isEmpty ? null : date,
          );
        } on FormatException {
          if (strict) rethrow;
        }
      }
    } else if (strict &&
        (row.costDate.text.trim().isNotEmpty ||
            row.costCurrency.text.trim() != 'CNY')) {
      throw FormatException(context.tr('填写成本日期前请先填写成本价'));
    }
    final price = parseAmount(row.priceAmount.text, row.priceCurrency.text);
    final posting = Posting(row.account!, amount, cost, price);
    if (strict) {
      final currencyError = postingAmountCurrencyError(posting);
      if (currencyError != null) throw FormatException(currencyError);
    }
    return posting;
  }

  void _submit() {
    final date = _date.text.trim();
    if (!isValidIsoDate(date)) {
      setState(() => _amountError = context.tr('日期应为有效的 YYYY-MM-DD'));
      return;
    }
    final postings = <Posting>[];
    try {
      for (final r in _rows) {
        if (r.account == null) continue;
        postings.add(_parsePosting(r, strict: true));
      }
    } on FormatException catch (e) {
      setState(() => _amountError = context.localizeCoreMessage(e.message));
      return;
    }
    if (postings.length < 2) {
      setState(() => _amountError = context.tr('请至少选择两条分录（账户）后再入账'));
      return;
    }
    Navigator.pop(
      context,
      Transaction(
        date: _date.text.trim(),
        payee: _payee.text.trim().isEmpty ? null : _payee.text.trim(),
        narration: _narration.text.trim(),
        postings: postings,
      ),
    );
  }

  Future<void> _pickDate() async {
    final current = tryParseIsoDate(_date.text.trim()) ?? DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: current,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (picked == null || !mounted) return;
    setState(() => _date.text = _formatDate(picked));
  }

  static String _formatDate(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    // 用 LayoutBuilder 判定档位（约束变化即时可靠）。
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < Breakpoints.compact;
        if (compact) return _fullscreen(context);
        // 中/大屏：居中对话框 + 遮罩，视觉等同 showDialog。
        return Scaffold(
          backgroundColor: const Color(0x99000000),
          body: Center(child: _dialog(context)),
        );
      },
    );
  }

  // ---------- 外壳：全屏页（紧凑屏） ----------

  Widget _fullscreen(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          key: const Key('editor_close'),
          icon: const Icon(Icons.close),
          tooltip: context.tr('放弃'),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text(
          widget.initial == null ? context.tr('记一笔') : context.tr('编辑交易'),
        ),
        actions: [
          IconButton(
            key: const Key('editor_ai'),
            icon: const Icon(Icons.auto_awesome),
            tooltip: context.tr('AI 填充（自然语言生成）'),
            onPressed: _aiFill,
          ),
        ],
        bottom: _appBarDivider(context),
      ),
      body: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: _form(context, true),
        ),
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: Container(
          padding: const EdgeInsets.all(AppSpacing.lg),
          decoration: BoxDecoration(
            color: AppTheme.colorsOf(context).card,
            border: Border(
              top: BorderSide(color: AppTheme.colorsOf(context).border),
            ),
          ),
          child: Row(
            children: [
              Expanded(
                child: TextButton(
                  key: const Key('editor_cancel'),
                  onPressed: () => Navigator.pop(context),
                  child: Text(context.tr('取消')),
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                flex: 2,
                child: FilledButton(
                  key: const Key('editor_submit'),
                  onPressed: _submit,
                  child: Text(context.tr('入账')),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  PreferredSizeWidget _appBarDivider(BuildContext context) => PreferredSize(
    preferredSize: const Size.fromHeight(1),
    child: Container(height: 1, color: AppTheme.colorsOf(context).border),
  );

  // ---------- 外壳：居中对话框（中/大屏） ----------

  Widget _dialog(BuildContext context) {
    final theme = Theme.of(context);
    return Dialog(
      child: Container(
        width: 560,
        padding: const EdgeInsets.all(AppSpacing.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Text(
                  widget.initial == null
                      ? context.tr('记一笔')
                      : context.tr('编辑交易'),
                  style: theme.textTheme.titleLarge,
                ),
                const Spacer(),
                IconButton(
                  key: const Key('editor_ai'),
                  icon: const Icon(Icons.auto_awesome),
                  tooltip: context.tr('AI 填充（自然语言生成）'),
                  onPressed: _aiFill,
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.lg),
            Flexible(
              child: SingleChildScrollView(child: _form(context, false)),
            ),
            const SizedBox(height: AppSpacing.lg),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  key: const Key('editor_cancel'),
                  onPressed: () => Navigator.pop(context),
                  child: Text(context.tr('取消')),
                ),
                const SizedBox(width: AppSpacing.sm),
                FilledButton(
                  key: const Key('editor_submit'),
                  onPressed: _submit,
                  child: Text(context.tr('入账')),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  // ---------- 表单 ----------

  Widget _form(BuildContext context, bool compact) {
    final theme = Theme.of(context);
    final colors = AppTheme.colorsOf(context);
    final first = _rows.first;
    final accounts = _accounts;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (accounts.isEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.md),
            child: Text(
              context.tr('还没有账户，点击账户选择栏即可新增并选中'),
              style: TextStyle(color: theme.colorScheme.error),
            ),
          ),
        // hero 金额卡：与第一行分录双向联动。
        SectionCard(
          title: Text(context.tr('金额'), style: theme.textTheme.titleMedium),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      key: const Key('editor_amount_top'),
                      controller: _topAmount,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      textAlign: TextAlign.end,
                      style: AppText.amountLg(theme.colorScheme.onSurface),
                      decoration: const InputDecoration(
                        hintText: '0.00',
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        filled: false,
                      ),
                      onChanged: _syncRowFromTop,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.md),
                  _CurrencyChip(
                    controller: first.currency,
                    onChanged: () => setState(() {}),
                  ),
                ],
              ),
              if (_amountError != null)
                Padding(
                  padding: const EdgeInsets.only(top: AppSpacing.sm),
                  child: Text(
                    _amountError!,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.error,
                    ),
                  ),
                )
              else
                Padding(
                  padding: const EdgeInsets.only(top: AppSpacing.xs),
                  child: Text(
                    context.tr('默认填入第一行分录金额'),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.muted,
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        // 基本信息。
        SectionCard(
          title: Text(context.tr('基本信息'), style: theme.textTheme.titleMedium),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                key: const Key('editor_date'),
                controller: _date,
                decoration: InputDecoration(
                  labelText: context.tr('日期 YYYY-MM-DD'),
                  suffixIcon: IconButton(
                    key: const Key('editor_date_pick'),
                    icon: const Icon(Icons.calendar_today_outlined),
                    tooltip: context.tr('选择日期'),
                    onPressed: _pickDate,
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              TextField(
                key: const Key('editor_payee'),
                controller: _payee,
                decoration: InputDecoration(labelText: context.tr('收款方（可空）')),
              ),
              const SizedBox(height: AppSpacing.md),
              TextField(
                key: const Key('editor_narration'),
                controller: _narration,
                decoration: InputDecoration(labelText: context.tr('摘要')),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        // 分录行 + 实时平衡指示。
        SectionCard(
          title: Text(context.tr('分录'), style: theme.textTheme.titleMedium),
          trailing: _BalanceBadge(preview: _preview()),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (i, row) in _rows.indexed) ...[
                if (i > 0) const Divider(height: AppSpacing.lg),
                _PostingRowEditor(
                  index: i,
                  row: row,
                  accounts: accounts,
                  compact: compact,
                  advanced: _advanced,
                  onAmountChanged: _syncTopFromRow,
                  onCurrencyChanged: () => setState(() {}),
                  onAddAccount: _addAccountInline,
                  onRemove: _rows.length <= 2
                      ? null
                      : () => setState(() {
                          final removed = _rows.removeAt(i);
                          removed.dispose();
                        }),
                ),
              ],
              const SizedBox(height: AppSpacing.sm),
              Wrap(
                spacing: AppSpacing.sm,
                children: [
                  TextButton.icon(
                    key: const Key('editor_add_row'),
                    onPressed: () => setState(() => _rows.add(_PostingRow())),
                    icon: const Icon(Icons.add),
                    label: Text(context.tr('添加账户行')),
                  ),
                  TextButton.icon(
                    key: const Key('editor_advanced'),
                    onPressed: () => setState(() => _advanced = !_advanced),
                    icon: const Icon(Icons.tune, size: 18),
                    label: Text(
                      _advanced ? context.tr('隐藏成本/价格') : context.tr('成本/价格'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// hero 卡内的币种选择 chip：短小、不占宽度。
class _CurrencyChip extends StatelessWidget {
  final TextEditingController controller;
  final VoidCallback onChanged;

  const _CurrencyChip({required this.controller, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<String>(
      key: const Key('editor_currency_top'),
      tooltip: context.tr('货币'),
      padding: EdgeInsets.zero,
      onSelected: (v) {
        controller.text = v;
        onChanged();
      },
      itemBuilder: (_) => const [
        PopupMenuItem(value: 'CNY', child: Text('CNY')),
        PopupMenuItem(value: 'USD', child: Text('USD')),
        PopupMenuItem(value: 'EUR', child: Text('EUR')),
        PopupMenuItem(value: 'HKD', child: Text('HKD')),
        PopupMenuItem(value: 'JPY', child: Text('JPY')),
      ],
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.sm,
        ),
        decoration: BoxDecoration(
          border: Border.all(color: AppTheme.colorsOf(context).border),
          borderRadius: BorderRadius.circular(AppRadius.chip),
        ),
        child: ValueListenableBuilder<TextEditingValue>(
          valueListenable: controller,
          builder: (context, value, _) => Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                value.text.isEmpty ? 'CNY' : value.text,
                style: Theme.of(context).textTheme.labelLarge,
              ),
              const SizedBox(width: AppSpacing.xs),
              const Icon(Icons.arrow_drop_down, size: 18),
            ],
          ),
        ),
      ),
    );
  }
}

/// 单条分录编辑：紧凑屏「账户独占一行 / 金额+币种+删除一行」，
/// 中/大屏四控件同行。
class _PostingRowEditor extends StatelessWidget {
  final int index;
  final _PostingRow row;
  final List<OpenEntry> accounts;
  final bool compact;
  final bool advanced;
  final VoidCallback onAmountChanged;
  final VoidCallback onCurrencyChanged;
  final Future<String?> Function()? onAddAccount;
  final VoidCallback? onRemove;

  const _PostingRowEditor({
    required this.index,
    required this.row,
    required this.accounts,
    required this.compact,
    required this.advanced,
    required this.onAmountChanged,
    required this.onCurrencyChanged,
    this.onAddAccount,
    this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    final accountField = AccountPickerField(
      key: Key('editor_account_$index'),
      accounts: accounts,
      value: row.account,
      label: context.tr('账户'),
      hintText: context.tr('选择账户'),
      enabled: accounts.isNotEmpty || onAddAccount != null,
      onAddAccount: onAddAccount,
      onSelected: (v) {
        if (v == null) return;
        row.account = v;
        onCurrencyChanged(); // 触发重建
      },
    );

    final amountField = TextField(
      key: Key('editor_amount_$index'),
      controller: row.amount,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      decoration: InputDecoration(
        labelText: index == 0 ? context.tr('金额') : context.tr('金额（留空自动平衡）'),
      ),
      onChanged: (_) => onAmountChanged(),
    );

    final currencyField = SizedBox(
      width: 96,
      child: TextField(
        key: Key('editor_currency_$index'),
        controller: row.currency,
        decoration: InputDecoration(labelText: context.tr('货币')),
        onChanged: (_) => onCurrencyChanged(),
      ),
    );

    final removeButton = IconButton(
      key: Key('editor_remove_$index'),
      icon: const Icon(Icons.remove_circle_outline),
      tooltip: context.tr('删除此行'),
      onPressed: onRemove,
    );

    final advancedFields = !advanced
        ? const <Widget>[]
        : <Widget>[
            const SizedBox(height: AppSpacing.sm),
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              children: [
                SizedBox(
                  width: compact ? 150 : 170,
                  child: TextField(
                    key: Key('editor_cost_$index'),
                    controller: row.costAmount,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: InputDecoration(labelText: context.tr('每份成本')),
                    onChanged: (_) => onCurrencyChanged(),
                  ),
                ),
                SizedBox(
                  width: 92,
                  child: TextField(
                    key: Key('editor_cost_currency_$index'),
                    controller: row.costCurrency,
                    decoration: InputDecoration(labelText: context.tr('成本货币')),
                    onChanged: (_) => onCurrencyChanged(),
                  ),
                ),
                SizedBox(
                  width: compact ? 160 : 180,
                  child: TextField(
                    key: Key('editor_cost_date_$index'),
                    controller: row.costDate,
                    decoration: InputDecoration(
                      labelText: context.tr('成本日期（可空）'),
                    ),
                    onChanged: (_) => onCurrencyChanged(),
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              children: [
                SizedBox(
                  width: compact ? 150 : 170,
                  child: TextField(
                    key: Key('editor_price_$index'),
                    controller: row.priceAmount,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: InputDecoration(
                      labelText: context.tr('每份成交价 @'),
                    ),
                    onChanged: (_) => onCurrencyChanged(),
                  ),
                ),
                SizedBox(
                  width: 92,
                  child: TextField(
                    key: Key('editor_price_currency_$index'),
                    controller: row.priceCurrency,
                    decoration: InputDecoration(labelText: context.tr('价格货币')),
                    onChanged: (_) => onCurrencyChanged(),
                  ),
                ),
              ],
            ),
          ];

    if (!compact) {
      return Column(
        children: [
          Row(
            children: [
              Expanded(flex: 3, child: accountField),
              const SizedBox(width: AppSpacing.sm),
              Expanded(flex: 2, child: amountField),
              const SizedBox(width: AppSpacing.sm),
              currencyField,
              removeButton,
            ],
          ),
          ...advancedFields,
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        accountField,
        const SizedBox(height: AppSpacing.sm),
        Row(
          children: [
            Expanded(flex: 3, child: amountField),
            const SizedBox(width: AppSpacing.sm),
            currencyField,
            const SizedBox(width: AppSpacing.xs),
            removeButton,
          ],
        ),
        ...advancedFields,
      ],
    );
  }
}

/// 分录卡标题右侧的实时平衡徽标。
class _BalanceBadge extends StatelessWidget {
  final Transaction preview;

  const _BalanceBadge({required this.preview});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = AppTheme.colorsOf(context);
    final report = checkBalance(preview);

    // 尚未选择任何账户：不显示"已平衡"，避免误导。
    if (preview.postings.isEmpty) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.edit_note_outlined, size: 14, color: colors.muted),
          const SizedBox(width: AppSpacing.xs),
          Text(
            context.tr('待填写'),
            style: theme.textTheme.bodySmall?.copyWith(color: colors.muted),
          ),
        ],
      );
    }
    if (report.hasEmptyPosting) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.autorenew, size: 14, color: colors.muted),
          const SizedBox(width: AppSpacing.xs),
          Text(
            context.tr('自动平衡'),
            style: theme.textTheme.bodySmall?.copyWith(color: colors.muted),
          ),
        ],
      );
    }
    if (report.balanced) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.check_circle_outline, size: 14, color: colors.income),
          const SizedBox(width: AppSpacing.xs),
          Text(
            context.tr('已平衡'),
            style: theme.textTheme.bodySmall?.copyWith(color: colors.income),
          ),
        ],
      );
    }
    final residual = report.residuals.entries.firstWhere(
      (e) => !e.value.isZero,
      orElse: () => report.residuals.entries.first,
    );
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.error_outline, size: 14, color: colors.expense),
        const SizedBox(width: AppSpacing.xs),
        Text(
          context.tf('差额 {amount}', {
            'amount': '${formatCurrencyValue(residual.value)} ${residual.key}',
          }),
          style: theme.textTheme.bodySmall?.copyWith(color: colors.expense),
        ),
      ],
    );
  }
}
