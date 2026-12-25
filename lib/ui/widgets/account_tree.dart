import 'package:material_ui/material_ui.dart';
import 'package:master_bean_core/master_bean_core.dart';

import '../../l10n/app_localizations.dart';
import '../theme.dart';

/// 账户路径/别名是否命中搜索词。
///
/// 支持空格分隔多个关键词（如「招行 银行」），全部命中才显示；
/// 大小写不敏感，别名与完整路径都参与匹配。
bool accountMatches(OpenEntry account, String query) {
  final terms = query
      .trim()
      .toLowerCase()
      .split(RegExp(r'\s+'))
      .where((term) => term.isNotEmpty);
  if (terms.isEmpty) return true;
  final haystack = '${account.account} ${account.name ?? ''}'.toLowerCase();
  return terms.every(haystack.contains);
}

/// 账户树中的一行：账户本身，或可折叠的分组标题。
class AccountTreeEntry {
  final OpenEntry account;

  /// 用于分组的路径；默认使用账户真实路径。
  ///
  /// 已关闭账户可传入 `Closed:原账户路径`，归入独立的「已关闭」根分组。
  final String? treePath;

  const AccountTreeEntry(this.account, {this.treePath});

  String get path => treePath ?? account.account;
}

/// 按 `:` 分层展示账户，支持搜索与逐级折叠。
///
/// 小列表（不超过 [smallTreeSize] 个账户）默认全部展开，避免为少量账户
/// 增加额外点击；大列表默认展开一级分组、收起二级及更深分组。搜索时
/// 自动展开所有命中路径，清空搜索后恢复用户之前的折叠状态。
class AccountTreeList extends StatefulWidget {
  final List<AccountTreeEntry> entries;
  final String query;
  final Widget Function(BuildContext context, OpenEntry account, int depth)
  itemBuilder;
  final EdgeInsetsGeometry padding;
  final String? emptyText;
  final String keyPrefix;

  /// 不超过该数量时默认展开全部分组。
  static const smallTreeSize = 12;

  const AccountTreeList({
    super.key,
    required this.entries,
    required this.query,
    required this.itemBuilder,
    this.padding = EdgeInsets.zero,
    this.emptyText,
    this.keyPrefix = 'account_tree',
  });

  @override
  State<AccountTreeList> createState() => _AccountTreeListState();
}

class _AccountTreeListState extends State<AccountTreeList> {
  /// 用户主动展开的分组（覆盖默认收起）。
  final _expanded = <String>{};

  /// 用户主动收起的分组（覆盖默认展开）。
  final _collapsed = <String>{};

  static const _rootOrder = [
    'Assets',
    'Liabilities',
    'Equity',
    'Income',
    'Expenses',
    'Other',
    'Closed',
  ];

  static const _rootLabels = {
    'Assets': '资产',
    'Liabilities': '负债',
    'Equity': '权益',
    'Income': '收入',
    'Expenses': '支出',
    'Other': '其他',
    'Closed': '已关闭账户',
  };

  bool get _searching => widget.query.trim().isNotEmpty;

  bool _isExpanded(String path, int depth) {
    if (_searching) return true;
    if (_expanded.contains(path)) return true;
    final defaultExpanded =
        widget.entries.length <= AccountTreeList.smallTreeSize || depth == 0;
    return defaultExpanded && !_collapsed.contains(path);
  }

  void _toggle(String path, int depth) {
    if (_searching) return;
    setState(() {
      if (_isExpanded(path, depth)) {
        _expanded.remove(path);
        _collapsed.add(path);
      } else {
        _collapsed.remove(path);
        _expanded.add(path);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final visible = [
      for (final entry in widget.entries)
        if (accountMatches(entry.account, widget.query)) entry,
    ];
    final items = _buildItems(visible);
    if (items.isEmpty) {
      return ListView(
        padding: widget.padding,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.xl,
              AppSpacing.xl * 2,
              AppSpacing.xl,
              AppSpacing.xl,
            ),
            child: Column(
              children: [
                Icon(
                  Icons.search_off,
                  size: 32,
                  color: AppTheme.colorsOf(context).muted,
                ),
                const SizedBox(height: AppSpacing.sm),
                Text(
                  widget.emptyText ?? context.tr('没有找到匹配的账户'),
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodyMedium
                      ?.copyWith(color: AppTheme.colorsOf(context).muted),
                ),
              ],
            ),
          ),
        ],
      );
    }
    return ListView.builder(
      padding: widget.padding,
      itemCount: items.length,
      itemBuilder: (context, index) {
        final item = items[index];
        if (item.header != null) {
          return _GroupHeader(
            key: Key('${widget.keyPrefix}_group_${item.header!.path}'),
            label: item.header!.label,
            count: item.header!.count,
            depth: item.header!.depth,
            expanded: item.header!.expanded,
            onTap: _searching
                ? null
                : () => _toggle(item.header!.path, item.header!.depth),
          );
        }
        return Padding(
          padding: EdgeInsets.only(left: item.depth * 8.0),
          child: widget.itemBuilder(context, item.account!, item.depth),
        );
      },
    );
  }

  List<_TreeItem> _buildItems(List<AccountTreeEntry> entries) {
    final roots = <String, _TreeNode>{};
    for (final entry in entries) {
      final parts = entry.path
          .split(':')
          .where((part) => part.isNotEmpty)
          .toList();
      if (parts.isEmpty) continue;
      final root = roots.putIfAbsent(parts.first, () => _TreeNode(parts.first));
      var node = root;
      for (final part in parts.skip(1)) {
        node = node.children.putIfAbsent(
          part,
          () => _TreeNode(part, node.path),
        );
      }
      node.accounts.add(entry.account);
    }

    final rootNames = roots.keys.toList()
      ..sort((a, b) {
        final ai = _rootOrder.indexOf(a);
        final bi = _rootOrder.indexOf(b);
        if (ai >= 0 && bi >= 0) return ai.compareTo(bi);
        if (ai >= 0) return -1;
        if (bi >= 0) return 1;
        return a.compareTo(b);
      });

    final items = <_TreeItem>[];
    for (final name in rootNames) {
      final root = roots[name]!;
      final path = root.path;
      items.add(
        _TreeItem.header(
          path: path,
          label: context.tr(_rootLabels[name] ?? name),
          depth: 0,
          count: root.count,
          expanded: _isExpanded(path, 0),
        ),
      );
      if (_isExpanded(path, 0)) _appendChildren(items, root, 1);
    }
    return items;
  }

  void _appendChildren(List<_TreeItem> items, _TreeNode node, int depth) {
    for (final account in node.accounts) {
      items.add(_TreeItem.account(account, depth));
    }
    for (final child in node.children.values) {
      final path = child.path;
      if (child.children.isEmpty) {
        for (final account in child.accounts) {
          items.add(_TreeItem.account(account, depth));
        }
        continue;
      }
      items.add(
        _TreeItem.header(
          path: path,
          label: context.tr(_rootLabels[child.segment] ?? child.segment),
          depth: depth,
          count: child.count,
          expanded: _isExpanded(path, depth),
        ),
      );
      if (_isExpanded(path, depth)) {
        _appendChildren(items, child, depth + 1);
      }
    }
  }
}

class _TreeNode {
  final String segment;
  final String path;
  final accounts = <OpenEntry>[];
  final children = <String, _TreeNode>{};

  _TreeNode(this.segment, [String? parentPath])
    : path = parentPath == null ? segment : '$parentPath:$segment';

  int get count =>
      accounts.length +
      children.values.fold(0, (sum, child) => sum + child.count);
}

class _TreeItem {
  final _HeaderData? header;
  final OpenEntry? account;
  final int depth;

  _TreeItem.header({
    required String path,
    required String label,
    required this.depth,
    required int count,
    required bool expanded,
  }) : header = _HeaderData(
         path: path,
         label: label,
         depth: depth,
         count: count,
         expanded: expanded,
       ),
       account = null;

  const _TreeItem.account(this.account, this.depth) : header = null;
}

class _HeaderData {
  final String path;
  final String label;
  final int depth;
  final int count;
  final bool expanded;

  const _HeaderData({
    required this.path,
    required this.label,
    required this.depth,
    required this.count,
    required this.expanded,
  });
}

class _GroupHeader extends StatelessWidget {
  final String label;
  final int count;
  final int depth;
  final bool expanded;
  final VoidCallback? onTap;

  const _GroupHeader({
    super.key,
    required this.label,
    required this.count,
    required this.depth,
    required this.expanded,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = AppTheme.colorsOf(context);
    final radius = BorderRadius.circular(AppRadius.card);
    return Padding(
      padding: EdgeInsets.fromLTRB(
        0,
        depth == 0 ? AppSpacing.md : AppSpacing.xs,
        0,
        AppSpacing.xs,
      ),
      child: Material(
        color: depth == 0
            ? theme.colorScheme.surfaceContainerHighest
            : colors.card,
        borderRadius: radius,
        child: InkWell(
          borderRadius: radius,
          onTap: onTap,
          child: Semantics(
            button: onTap != null,
            expanded: expanded,
            label: context.tf('{label}，{n} 个账户', {'label': label, 'n': count}),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md,
                vertical: AppSpacing.sm,
              ),
              child: Row(
                children: [
                  if (onTap != null)
                    Icon(
                      expanded ? Icons.expand_more : Icons.chevron_right,
                      size: 20,
                      color: colors.muted,
                    )
                  else
                    const SizedBox(width: 20),
                  const SizedBox(width: AppSpacing.xs),
                  Expanded(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelLarge?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  Text(
                    '$count',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.muted,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
