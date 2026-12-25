import 'package:material_ui/material_ui.dart';
import 'package:master_bean_core/master_bean_core.dart';

import '../l10n/app_localizations.dart';
import '../l10n/date_labels.dart';
import '../ledger_controller.dart';
import 'theme.dart';
import 'widgets/account_picker_field.dart';
import 'widgets/amount_text.dart';
import 'widgets/date_range_label.dart';
import 'widgets/empty_state.dart';
import 'widgets/section_card.dart';

/// 交易页（UI-2026-12-06 §6.1）：可收起工具条 + 按日分组列表。
///
/// 交互定稿：点行 = 编辑；行尾 ⋮ 菜单 = 编辑/删除。
/// 概览 / 搜索 / 账户 / 时间筛选默认收起（手风琴式互斥展开），不占用列表空间；
/// 时间筛选默认选中当前自然月。
class TransactionsPage extends StatefulWidget {
  final LedgerController controller;
  final String? month;

  /// 显式日期范围（闭区间），优先级高于 [month]；来自报表收支页的时间范围。
  final DateTime? rangeFrom;
  final DateTime? rangeTo;
  final String query;
  final String? account;
  final ValueChanged<String?> onMonthChanged;
  final ValueChanged<String> onQueryChanged;
  final ValueChanged<String?> onAccountChanged;
  final void Function(TransactionEntry) onEdit;
  final void Function(TransactionEntry) onDelete;
  final VoidCallback onAdd;

  const TransactionsPage({
    super.key,
    required this.controller,
    required this.month,
    this.rangeFrom,
    this.rangeTo,
    required this.query,
    required this.account,
    required this.onMonthChanged,
    required this.onQueryChanged,
    required this.onAccountChanged,
    required this.onEdit,
    required this.onDelete,
    required this.onAdd,
  });

  @override
  State<TransactionsPage> createState() => _TransactionsPageState();
}

/// 工具条可展开的面板（手风琴：同时只展开一个）。
enum _FilterPanel { none, overview, search, account, month }

class _TransactionsPageState extends State<TransactionsPage> {
  _FilterPanel _panel = _FilterPanel.none;

  @override
  void initState() {
    super.initState();
    // 带账户筛选进入（如报表收支页点击账户跳转）时直接展开账户面板，
    // 让用户清楚当前筛选条件并可一键清除。
    if (widget.account != null) _panel = _FilterPanel.account;
  }

  /// 月份 chips：账本出现过的月份 ∪ 当前选中月份，
  /// 让「当月无交易」的默认选中态在 chips 上依然可见。
  List<String> get _months {
    final all = {...widget.controller.txnMonths, ?widget.month}.toList();
    all.sort((a, b) => b.compareTo(a));
    return all;
  }

  /// 可筛选账户取全部 open 指令；已关闭账户的历史交易仍可查看。
  /// 选中账户若后来从 open 指令移除，也保留其显示项以便清除筛选。
  List<OpenEntry> get _accountOptions {
    final accounts = [...widget.controller.accounts];
    final selected = widget.account;
    if (selected != null && !accounts.any((a) => a.account == selected)) {
      accounts.add(OpenEntry(const [], date: '', account: selected));
    }
    return accounts;
  }

  String get _emptyMessage => widget.controller.hasTransactions
      ? context.tr('没有符合筛选条件的交易')
      : context.tr('还没有交易，点击右下角"记账"开始');

  void _toggle(_FilterPanel panel) {
    setState(() => _panel = _panel == panel ? _FilterPanel.none : panel);
  }

  @override
  Widget build(BuildContext context) {
    final names = {
      for (final a in widget.controller.accounts) a.account: a.name,
    };
    final securities = widget.controller.securityByCommodity;
    final txns = filterTransactions(
      widget.controller,
      widget.month,
      widget.query,
      account: widget.account,
      from: widget.rangeFrom,
      to: widget.rangeTo,
    );
    return Column(
      children: [
        _FilterBar(
          month: widget.month,
          rangeFrom: widget.rangeFrom,
          rangeTo: widget.rangeTo,
          query: widget.query,
          account: widget.account,
          openPanel: _panel,
          onToggle: _toggle,
        ),
        // 展开面板的高度动画；收起时不占列表空间。
        AnimatedSize(
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (_panel == _FilterPanel.overview)
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.lg,
                    AppSpacing.sm,
                    AppSpacing.lg,
                    AppSpacing.sm,
                  ),
                  child: _OverviewCard(
                    controller: widget.controller,
                    month: widget.month,
                  ),
                ),
              if (_panel == _FilterPanel.search)
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.lg,
                    AppSpacing.sm,
                    AppSpacing.lg,
                    AppSpacing.sm,
                  ),
                  child: _SearchField(
                    query: widget.query,
                    onChanged: widget.onQueryChanged,
                  ),
                ),
              if (_panel == _FilterPanel.account)
                Padding(
                  padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                  child: _AccountFilterDropdown(
                    account: widget.account,
                    options: _accountOptions,
                    onChanged: widget.onAccountChanged,
                  ),
                ),
              if (_panel == _FilterPanel.month)
                Padding(
                  padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                  child: _MonthChips(
                    months: _months,
                    month: widget.month,
                    rangeActive:
                        widget.rangeFrom != null || widget.rangeTo != null,
                    onChanged: widget.onMonthChanged,
                  ),
                ),
            ],
          ),
        ),
        Expanded(
          child: txns.isEmpty
              ? EmptyState(
                  icon: Icons.receipt_long_outlined,
                  message: _emptyMessage,
                  actionLabel: context.tr('记一笔'),
                  onAction: widget.onAdd,
                )
              : _GroupedList(
                  entries: txns,
                  names: names,
                  securities: securities,
                  onEdit: widget.onEdit,
                  onDelete: widget.onDelete,
                ),
        ),
      ],
    );
  }
}

/// 时间（月份或日期范围）+ 关键词 + 账户过滤（来源 ledger_home_page）。
List<TransactionEntry> filterTransactions(
  LedgerController controller,
  String? month,
  String query, {
  String? account,
  DateTime? from,
  DateTime? to,
}) {
  final fromKey = from == null ? null : isoDateOf(from);
  final toKey = to == null ? null : isoDateOf(to);
  final hasRange = fromKey != null || toKey != null;
  // 无筛选时直接用已缓存的全量排序结果。
  if (month == null && query.isEmpty && account == null && !hasRange) {
    return controller.transactions;
  }

  final accountNames = {for (final a in controller.accounts) a.account: a.name};
  final needle = query.toLowerCase();
  // 先按时间/关键词/账户过滤，再只对命中结果排序。
  return controller.transactionsWhere((e) {
    final t = e.txn;
    // 显式日期范围（来自报表收支页）优先于月份筛选。
    if (hasRange) {
      if (fromKey != null && t.date.compareTo(fromKey) < 0) return false;
      if (toKey != null && t.date.compareTo(toKey) > 0) return false;
    } else if (month != null && !t.date.startsWith(month)) {
      return false;
    }
    if (account != null && !t.postings.any((p) => p.account == account)) {
      return false;
    }
    if (needle.isNotEmpty) {
      final accountAliases = t.postings
          .map((p) => accountNames[p.account] ?? '')
          .join(' ');
      final securityNames = t.postings
          .map((p) => p.amount?.currency)
          .whereType<String>()
          .map((c) => controller.securityByCommodity[c]?.name ?? '')
          .join(' ');
      final hay =
          '${t.narration} ${t.payee ?? ''} '
                  '${t.postings.map((p) => p.account).join(' ')} '
                  '$accountAliases '
                  '${t.postings.map((p) => p.amount?.currency ?? '').join(' ')} '
                  '$securityNames'
              .toLowerCase();
      if (!hay.contains(needle)) return false;
    }
    return true;
  });
}

/// 工具条：概览 / 搜索 / 账户 / 时间筛选四枚开关，默认收起。
class _FilterBar extends StatelessWidget {
  final String? month;
  final DateTime? rangeFrom;
  final DateTime? rangeTo;
  final String query;
  final String? account;
  final _FilterPanel openPanel;
  final ValueChanged<_FilterPanel> onToggle;

  const _FilterBar({
    required this.month,
    required this.rangeFrom,
    required this.rangeTo,
    required this.query,
    required this.account,
    required this.openPanel,
    required this.onToggle,
  });

  /// 时间筛选标签：显式范围优先，其次月份，最后全部月份。
  String _timeLabel(BuildContext context) =>
      rangeFrom != null || rangeTo != null
      ? formatDateRangeLabel(context, rangeFrom, rangeTo)
      : (month ?? context.tr('全部月份'));

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        AppSpacing.lg,
        AppSpacing.lg,
        AppSpacing.sm,
      ),
      child: Row(
        children: [
          // 左侧：概览 / 搜索（紧凑，不需要 chevron）
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _FilterToggle(
                key: const Key('txn_toggle_overview'),
                icon: Icons.query_stats_outlined,
                label: context.tr('概览'),
                active: openPanel == _FilterPanel.overview,
                onTap: () => onToggle(_FilterPanel.overview),
              ),
              const SizedBox(width: AppSpacing.sm),
              _FilterToggle(
                key: const Key('txn_toggle_search'),
                icon: Icons.search,
                label: context.tr('搜索'),
                active: openPanel == _FilterPanel.search,
                // 面板收起但关键词仍生效时，用角标提示。
                dot: query.isNotEmpty,
                onTap: () => onToggle(_FilterPanel.search),
              ),
              const SizedBox(width: AppSpacing.sm),
              _FilterToggle(
                key: const Key('txn_toggle_account'),
                icon: Icons.account_balance_wallet_outlined,
                label: context.tr('按账户'),
                active: openPanel == _FilterPanel.account,
                dot: account != null,
                onTap: () => onToggle(_FilterPanel.account),
              ),
            ],
          ),
          // 右侧：时间筛选（月份或日期范围），超窄屏时才允许省略标签。
          Expanded(
            child: Align(
              alignment: Alignment.centerRight,
              child: _FilterToggle(
                key: const Key('txn_toggle_month'),
                icon: Icons.calendar_today_outlined,
                label: _timeLabel(context),
                active: openPanel == _FilterPanel.month,
                chevron: true,
                onTap: () => onToggle(_FilterPanel.month),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 工具条开关：描边 chip 样式，激活态用主题主色容器，chevron 随展开旋转。
class _FilterToggle extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool active;
  final bool dot;

  /// 是否显示可展开指示（chevron 随展开旋转）。
  final bool chevron;
  final VoidCallback onTap;

  const _FilterToggle({
    required this.icon,
    required this.label,
    required this.active,
    required this.onTap,
    this.dot = false,
    this.chevron = false,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = AppTheme.colorsOf(context);
    final fg = active
        ? theme.colorScheme.onPrimaryContainer
        : theme.colorScheme.onSurface;
    return Material(
      color: active ? theme.colorScheme.primaryContainer : colors.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.chip),
        side: BorderSide(
          color: active ? theme.colorScheme.primary : colors.border,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.sm,
            vertical: AppSpacing.sm,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 16, color: fg),
              const SizedBox(width: AppSpacing.xs),
              Flexible(
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelLarge?.copyWith(
                        color: fg,
                        fontWeight: active ? FontWeight.w600 : null,
                      ),
                    ),
                    if (dot)
                      Positioned(
                        top: -1,
                        right: -5,
                        child: Container(
                          width: 6,
                          height: 6,
                          decoration: BoxDecoration(
                            color: theme.colorScheme.primary,
                            shape: BoxShape.circle,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.xs),
              if (chevron)
                AnimatedRotation(
                  turns: active ? 0.5 : 0,
                  duration: const Duration(milliseconds: 200),
                  curve: Curves.easeOutCubic,
                  child: Icon(Icons.expand_more, size: 16, color: fg),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 某月/全部收支概览：支出、收入双栏 + 结余大数字。
class _OverviewCard extends StatelessWidget {
  final LedgerController controller;
  final String? month;

  const _OverviewCard({required this.controller, required this.month});

  @override
  Widget build(BuildContext context) {
    final summary = controller.summary(month: month);
    final colors = AppTheme.colorsOf(context);
    final theme = Theme.of(context);
    final m = month;

    // 窄屏大数字降档：等宽数字在部分中文字体下宽度接近全角。
    return LayoutBuilder(
      builder: (context, constraints) {
        final big = constraints.maxWidth >= 600 ? 28.0 : 22.0;
        return SectionCard(
          title: Text(
            m == null
                ? context.tr('全部月份 · 收支概览')
                : context.tf('{month} · 收支概览', {
                    'month': monthKeyLabel(context, m),
                  }),
            style: theme.textTheme.titleMedium,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              _statRow(
                context,
                context.tr('支出'),
                summary.expense,
                AmountTone.expense,
              ),
              const SizedBox(height: AppSpacing.xs),
              _statRow(
                context,
                context.tr('收入'),
                summary.income,
                AmountTone.income,
              ),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
                child: Divider(height: 1, color: colors.border),
              ),
              _statRow(
                context,
                context.tr('结余'),
                summary.net,
                AmountTone.income,
                size: big,
                emphasize: true,
              ),
            ],
          ),
        );
      },
    );
  }

  /// 「标签 + 右对齐金额」行；[positiveTone] 表示金额为正时的资金方向。
  /// 净退款/收入红冲会反转方向；同向金额取绝对值，避免重复负号。
  /// 多币种正负混合时保留原始符号并使用中性色。
  /// 窄屏不溢出（超长数字省略而非撑破）。
  Widget _statRow(
    BuildContext context,
    String label,
    Map<String, Decimal> value,
    AmountTone positiveTone, {
    double size = 15,
    bool emphasize = false,
  }) {
    final colors = AppTheme.colorsOf(context);
    final theme = Theme.of(context);
    final mixed = hasMixedSigns(value.values);
    final tone = toneForSignedAmounts(value.values, positiveTone);
    final color = switch (tone) {
      AmountTone.income => colors.income,
      AmountTone.expense => colors.expense,
      AmountTone.neutral => theme.colorScheme.onSurface,
    };
    return Row(
      children: [
        Text(
          label,
          style: emphasize
              ? theme.textTheme.titleSmall
              : theme.textTheme.bodySmall?.copyWith(color: colors.muted),
        ),
        const Spacer(),
        Flexible(
          child: AmountText.multi(
            mixed ? value : absAmounts(value),
            tone: tone,
            showSign: !mixed,
            style: AppText.amountLg(color, size: size),
          ),
        ),
      ],
    );
  }
}

/// 搜索框：摘要 / 收款方 / 账户或账户别名。
class _SearchField extends StatefulWidget {
  final String query;
  final ValueChanged<String> onChanged;

  const _SearchField({required this.query, required this.onChanged});

  @override
  State<_SearchField> createState() => _SearchFieldState();
}

class _SearchFieldState extends State<_SearchField> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.query,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _clear() {
    _controller.clear();
    widget.onChanged('');
    FocusScope.of(context).unfocus();
  }

  @override
  Widget build(BuildContext context) {
    return SectionCard(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.xs,
      ),
      child: TextField(
        key: const Key('txn_search'),
        controller: _controller,
        // 搜索面板展开即聚焦，省一次点击。
        autofocus: true,
        // 搜索框没有可见边框，文字需相对前后图标显式垂直居中。
        textAlignVertical: TextAlignVertical.center,
        decoration: InputDecoration(
          hintText: context.tr('搜索摘要 / 收款方 / 账户或别名'),
          contentPadding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
          prefixIcon: const Icon(Icons.search),
          suffixIcon: _controller.text.isEmpty
              ? null
              : IconButton(
                  key: const Key('txn_search_clear'),
                  icon: const Icon(Icons.close, size: 18),
                  tooltip: context.tr('清空搜索'),
                  onPressed: _clear,
                ),
          border: InputBorder.none,
          enabledBorder: InputBorder.none,
          focusedBorder: InputBorder.none,
          filled: false,
        ),
        onChanged: (q) {
          setState(() {}); // 刷新清除按钮显隐
          widget.onChanged(q.trim());
        },
      ),
    );
  }
}

/// 账户筛选：选择时只匹配完整账户路径；选择器内可搜索路径或别名。
class _AccountFilterDropdown extends StatelessWidget {
  final String? account;
  final List<OpenEntry> options;
  final ValueChanged<String?> onChanged;

  const _AccountFilterDropdown({
    required this.account,
    required this.options,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
      child: AccountPickerField(
        key: const Key('txn_account_filter'),
        accounts: options,
        value: account,
        label: context.tr('按账户筛选'),
        optionKeyPrefix: 'txn_account',
        additionalOptions: [
          AccountPickerOption(
            key: const Key('txn_account_all'),
            value: null,
            label: context.tr('全部账户'),
            icon: Icons.account_tree_outlined,
          ),
        ],
        onSelected: onChanged,
      ),
    );
  }
}

/// 月份筛选：横滑 chips（替代手机端下拉）。
class _MonthChips extends StatelessWidget {
  final List<String> months;
  final String? month;

  /// 是否处于显式日期范围筛选；此时不选中任何月份 chip。
  final bool rangeActive;
  final ValueChanged<String?> onChanged;

  const _MonthChips({
    required this.months,
    required this.month,
    required this.rangeActive,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    if (months.isEmpty) return const SizedBox.shrink();
    final colors = AppTheme.colorsOf(context);
    final theme = Theme.of(context);
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
      child: ChipTheme(
        data: ChipThemeData(
          backgroundColor: colors.card,
          selectedColor: theme.colorScheme.primaryContainer,
          side: BorderSide(color: colors.border),
          labelStyle: theme.textTheme.labelLarge!,
          secondaryLabelStyle: theme.textTheme.labelLarge!.copyWith(
            color: theme.colorScheme.onPrimaryContainer,
            fontWeight: FontWeight.w600,
          ),
          showCheckmark: false,
          shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.all(Radius.circular(AppRadius.chip)),
          ),
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md,
            vertical: AppSpacing.sm,
          ),
        ),
        child: Row(
          children: [
            ChoiceChip(
              key: const Key('txn_month_all'),
              label: Text(context.tr('全部月份')),
              // 显式日期范围生效时，月份筛选并未选中。
              selected: month == null && !rangeActive,
              onSelected: (_) => onChanged(null),
            ),
            for (final m in months) ...[
              const SizedBox(width: AppSpacing.sm),
              ChoiceChip(
                key: Key('txn_month_$m'),
                label: Text(monthKeyLabel(context, m)),
                selected: month == m,
                onSelected: (v) => onChanged(v ? m : null),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// 按日分组的交易列表。
class _GroupedList extends StatelessWidget {
  final List<TransactionEntry> entries;
  final Map<String, String?> names;
  final Map<String, CommodityEntry> securities;
  final void Function(TransactionEntry) onEdit;
  final void Function(TransactionEntry) onDelete;

  const _GroupedList({
    required this.entries,
    required this.names,
    required this.securities,
    required this.onEdit,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    // 按日期分组（Dart Map 保持插入顺序，entries 已按时间倒序）。
    final groups = <String, List<TransactionEntry>>{};
    for (final e in entries) {
      groups.putIfAbsent(e.txn.date, () => []).add(e);
    }
    // 平铺为「日期头 / 交易卡」序列，交给 ListView.builder。
    final items = <_ListItem>[
      for (final g in groups.entries) ...[
        _ListItem.header(g.key),
        for (final e in g.value) _ListItem.txn(e),
      ],
    ];
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        AppSpacing.xs,
        AppSpacing.lg,
        96,
      ),
      itemCount: items.length,
      itemBuilder: (context, index) {
        final item = items[index];
        if (item.isHeader) {
          return _DateGroupHeader(
            date: item.date!,
            count: groups[item.date]!.length,
          );
        }
        return _TxnCard(
          entry: item.entry!,
          names: names,
          securities: securities,
          onEdit: onEdit,
          onDelete: onDelete,
        );
      },
    );
  }
}

/// 列表行：日期分组头 或 交易卡片。
class _ListItem {
  final String? date;
  final TransactionEntry? entry;

  const _ListItem.header(this.date) : entry = null;

  const _ListItem.txn(this.entry) : date = null;

  bool get isHeader => entry == null;
}

class _DateGroupHeader extends StatelessWidget {
  final String date;
  final int count;

  const _DateGroupHeader({required this.date, required this.count});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = AppTheme.colorsOf(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.xs,
        AppSpacing.lg,
        AppSpacing.xs,
        AppSpacing.sm,
      ),
      child: Row(
        children: [
          Text(
            dateGroupLabel(context, date),
            style: theme.textTheme.labelLarge?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
          const Spacer(),
          Text(
            context.plural('{n} 笔', count),
            style: theme.textTheme.bodySmall?.copyWith(color: colors.muted),
          ),
        ],
      ),
    );
  }
}

/// 单条交易：分类色点 + 摘要/账户 + 右对齐金额；点击编辑，⋮ 菜单删除。
class _TxnCard extends StatelessWidget {
  final TransactionEntry entry;
  final Map<String, String?> names;
  final Map<String, CommodityEntry> securities;
  final void Function(TransactionEntry) onEdit;
  final void Function(TransactionEntry) onDelete;

  const _TxnCard({
    required this.entry,
    required this.names,
    required this.securities,
    required this.onEdit,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final t = entry.txn;
    final theme = Theme.of(context);
    final colors = AppTheme.colorsOf(context);
    final title = t.payee == null || t.payee!.isEmpty
        ? (t.narration.isEmpty ? context.tr('（无摘要）') : t.narration)
        : '${t.payee} · ${t.narration}';
    var accounts = t.postings
        .map((p) => names[p.account] ?? p.account)
        .join(' · ');

    // 主 posting 展示金额：按实际收支方向着色，其余中性。
    // Expenses 正数/Income 负数是通常的支出/收入；反号则是退款/红冲。
    Posting? primary = _primaryPosting(t);
    Decimal? shown;
    AmountTone tone = AmountTone.neutral;
    String? currency;
    final investmentPostings = t.postings
        .where((p) => p.cost != null && p.amount != null)
        .toList();
    if (investmentPostings.isNotEmpty) {
      primary = null;
      final first = investmentPostings.first;
      final commodity = first.amount!.currency;
      var units = Decimal.fromInt(0);
      var costBasis = Decimal.fromInt(0);
      var proceeds = Decimal.fromInt(0);
      for (final posting in investmentPostings) {
        units += posting.amount!.number;
        costBasis += posting.amount!.number * posting.cost!.number;
        if (posting.price != null) {
          proceeds += posting.amount!.number * posting.price!.number;
        }
      }
      final price =
          first.price ?? Amount(first.cost!.number, first.cost!.currency);
      final info = securities[commodity];
      accounts =
          '${units.abs.toPlainString()} $commodity @ '
          '${price.number.toPlainString(minScale: 2)} ${price.currency} · '
          '${info?.name ?? commodity}';
      if (units.isNegative && first.price != null) {
        final gain = costBasis - proceeds;
        accounts += context.tf(' · 盈亏 {amount}', {
          'amount':
              '${gain.isNegative ? '' : '+'}'
              '${formatCurrencyValue(gain.abs)} ${first.price!.currency}',
        });
      }
      final cash = t.postings
          .where(
            (p) =>
                p.cost == null &&
                p.amount != null &&
                (p.account.startsWith('Assets:') ||
                    p.account.startsWith('Liabilities:')),
          )
          .firstOrNull;
      if (cash?.amount != null) {
        shown = cash!.amount!.number;
        currency = cash.amount!.currency;
      } else if (!units.isNegative) {
        final dividend = t.postings
            .where(
              (p) =>
                  p.amount != null &&
                  (p.account == 'Income:Investments:Dividends' ||
                      p.account.startsWith('Income:Investments:Dividends:')),
            )
            .firstOrNull;
        if (dividend != null) {
          shown = dividend.amount!.number.abs;
          currency = dividend.amount!.currency;
          tone = AmountTone.income;
        }
      }
    }
    if (!entry.hasComplexPostings && primary?.amount != null) {
      final a = primary!.amount!;
      currency = a.currency;
      if (primary.account.startsWith('Expenses:') ||
          primary.account.startsWith('Income:')) {
        // beancount 约定：Expenses 为正、Income 为负；取反后统一成「现金流」。
        // 因此负数退款会显示 +，正数收入红冲会显示 -。
        final flow = -a.number;
        shown = flow.abs;
        tone =
            flow.isNegative ||
                (flow.isZero && primary.account.startsWith('Expenses:'))
            ? AmountTone.expense
            : AmountTone.income;
      } else {
        shown = a.number;
        tone = AmountTone.neutral;
      }
    }
    final dotColor = AppColors.categoryColor(
      primary?.account ??
          (t.postings.isNotEmpty ? t.postings.first.account : ''),
    );

    return Container(
      margin: const EdgeInsets.only(bottom: AppSpacing.sm),
      decoration: BoxDecoration(
        color: colors.card,
        border: Border.all(color: colors.border),
        borderRadius: BorderRadius.circular(AppRadius.card),
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(AppRadius.card),
          onTap: () => onEdit(entry),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg,
              AppSpacing.md,
              AppSpacing.sm,
              AppSpacing.md,
            ),
            child: Row(
              children: [
                Container(
                  width: 8,
                  height: 8,
                  margin: const EdgeInsets.only(right: AppSpacing.md),
                  decoration: BoxDecoration(
                    color: dotColor,
                    shape: BoxShape.circle,
                  ),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleSmall,
                      ),
                      if (accounts.isNotEmpty)
                        Text(
                          accounts,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colors.muted,
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (shown != null)
                      AmountText(
                        shown,
                        currency: currency,
                        tone: tone,
                        showSign: tone != AmountTone.neutral,
                      ),
                    if (entry.hasComplexPostings)
                      Text(
                        'complex',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.muted,
                        ),
                      ),
                    PopupMenuButton<String>(
                      key: Key('txn_more_${t.date}'),
                      tooltip: context.tr('更多操作'),
                      padding: EdgeInsets.zero,
                      splashRadius: 18,
                      icon: const Icon(Icons.more_horiz, size: 18),
                      onSelected: (v) =>
                          v == 'edit' ? onEdit(entry) : onDelete(entry),
                      itemBuilder: (_) => [
                        PopupMenuItem(
                          value: 'edit',
                          child: _MenuRow(
                            Icons.edit_outlined,
                            context.tr('编辑'),
                          ),
                        ),
                        PopupMenuItem(
                          key: Key('txn_delete_${t.date}'),
                          value: 'delete',
                          child: _MenuRow(
                            Icons.delete_outline,
                            context.tr('删除'),
                            color: theme.colorScheme.error,
                          ),
                        ),
                      ],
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

class _MenuRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color? color;

  const _MenuRow(this.icon, this.label, {this.color});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: 18, color: color),
        const SizedBox(width: AppSpacing.sm),
        Text(label, style: TextStyle(color: color)),
      ],
    );
  }
}

/// 主 posting：优先首个 Expenses/Income 账户，否则首个带金额的 posting。
Posting? _primaryPosting(Transaction t) {
  for (final p in t.postings) {
    if (p.account.startsWith('Expenses:') || p.account.startsWith('Income:')) {
      return p;
    }
  }
  for (final p in t.postings) {
    if (p.amount != null) return p;
  }
  return null;
}
