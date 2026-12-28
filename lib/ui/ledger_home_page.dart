import 'dart:async';
import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:master_bean_core/master_bean_core.dart';
import 'package:url_launcher/url_launcher.dart';

import '../android_ledger_file.dart';
import '../app_update.dart';
import '../ios_ledger_file.dart';
import '../l10n/app_localizations.dart';
import '../l10n/error_l10n.dart';
import '../ledger_controller.dart';
import '../locale_controller.dart';
import 'account_entry_helpers.dart';
import 'balance_adjustment_dialog.dart';
import 'edit_account_dialog.dart';
import 'accounts_page.dart';
import 'dividend_editor_page.dart';
import 'investment_account_dialogs.dart';
import 'investment_adjustment_dialog.dart';
import 'investment_detail_page.dart';
import 'investment_editor_page.dart';
import 'investments_page.dart';
import 'llm_entry_dialog.dart';
import 'report_page.dart';
import 'settings_page.dart';
import 'theme.dart';
import 'transaction_editor_page.dart';
import 'transactions_page.dart';
import 'update_available_dialog.dart';
import 'update_prices_dialog.dart';
import 'widgets/date_range_label.dart';

const _ledgerFileExtensions = ['bean', 'beancount', 'txt'];

bool isSupportedLedgerFileName(String name) {
  final lowerName = name.toLowerCase();
  return _ledgerFileExtensions.any((ext) => lowerName.endsWith('.$ext'));
}

class LedgerHomePage extends StatefulWidget {
  final LedgerController controller;
  final Future<LlmEntryDraft> Function(String input)? llmParser;
  final AppUpdateChecker? updateChecker;

  /// 行情网关客户端（设置页配置后自动生效）；测试可注入。
  final QuoteGatewayClient? quoteGateway;

  /// 界面语言控制器；传递给设置页以支持运行时切换。
  final LocaleController? localeController;

  const LedgerHomePage({
    super.key,
    required this.controller,
    this.llmParser,
    this.updateChecker,
    this.quoteGateway,
    this.localeController,
  });

  @override
  State<LedgerHomePage> createState() => _LedgerHomePageState();
}

class _LedgerHomePageState extends State<LedgerHomePage>
    with WidgetsBindingObserver {
  /// 顶部导航 tab 下标。
  static const int _tabTransactions = 0;
  static const int _tabInvestments = 1;
  static const int _tabReports = 2;
  static const int _tabAccounts = 3;

  int _tab = 0;

  /// 从账户页点击某个投资平台后，投资页只展示该平台，避免跳转后失去上下文。
  String? _investmentFocusBroker;

  /// 跳转来源 tab；非空时系统返回先回来源页，而非退出应用。
  /// 账户页 → 投资页、报表收支 → 交易页共用此机制。
  int? _returnTab;

  /// 报表页当前子页签（0 资产负债 / 1 收支 / 2 试算平衡）。
  /// 从收支跳转交易页后返回时恢复到收支页。
  int _reportSubTab = 0;

  /// 报表收支页时间范围（闭区间），由上层持有：
  /// 离开报表页再返回、或跳转交易页后返回时都不丢失。
  DateTime? _reportFrom;
  DateTime? _reportTo;

  /// 交易页显式日期范围（来自报表收支页）；非空时优先于月份筛选。
  DateTime? _txnFrom;
  DateTime? _txnTo;

  /// 从报表收支页跳转交易页前保存的交易筛选，返回报表时恢复。
  ({
    String? account,
    String? month,
    String query,
    DateTime? from,
    DateTime? to,
  })?
  _savedTxnFilter;

  /// 用于识别账本切换（新文档实例）后重置报表默认范围。
  LedgerDocument? _trackedDoc;

  /// Android SAF 文档读写通道；其他平台仍走 file_picker / dart:io。
  final _androidFiles = const AndroidLedgerFileChannel();

  /// iOS 原地文档读写通道（security-scoped bookmark）。
  final _iosFiles = const IosLedgerFileChannel();

  /// 时间筛选默认当前自然月（概览默认选中当前月）；null = 全部月份。
  late String? _month = _currentMonth();
  String _query = '';
  String? _account;

  LedgerController get controller => widget.controller;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // 自动保存写回：Android SAF / iOS 书签文档没有本地路径，需经平台通道
    // 异步写入；桌面端 saveExternal 不会被调用（本地路径由控制器同步写盘）。
    controller.saveExternal = _writeBackMobileDocument;
    _resetReportRangeToDefault();
    _trackedDoc = controller.doc;
    controller.addListener(_onLedgerChanged);
    if (widget.updateChecker != null) {
      // 首帧后异步检查，网络状况不会拖延应用启动或账本恢复。
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _checkForUpdate();
      });
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    controller.removeListener(_onLedgerChanged);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_reloadIosLedgerIfChanged());
    }
  }

  /// 报表默认范围：当前自然月有交易则选当月，否则不限（全部时间）。
  void _resetReportRangeToDefault() {
    final now = DateTime.now();
    if (controller.txnMonths.contains(_currentMonth())) {
      _reportFrom = DateTime(now.year, now.month);
      _reportTo = DateTime(now.year, now.month + 1, 0);
    } else {
      _reportFrom = null;
      _reportTo = null;
    }
  }

  /// 账本切换到新文档（新建/打开）时重置报表范围，避免沿用旧账本的月份。
  void _onLedgerChanged() {
    if (identical(_trackedDoc, controller.doc)) return;
    _trackedDoc = controller.doc;
    setState(_resetReportRangeToDefault);
  }

  Future<void> _checkForUpdate() async {
    final UpdateCheckResult? result;
    try {
      result = await widget.updateChecker!.check();
    } on Object catch (e, st) {
      // 离线、API 限流或响应异常时静默降级，下次启动再试。
      AppLogger.instance.error('update.check_failed', e, stackTrace: st);
      return;
    }
    if (result == null || !mounted) return;

    final release = await showUpdateAvailableDialog(context, result: result);
    if (release == null || !mounted) return;
    await _openRelease(release);
  }

  Future<void> _openRelease(AppRelease release) async {
    try {
      final opened = await launchUrl(
        release.url,
        mode: LaunchMode.externalApplication,
      );
      if (!opened && mounted) {
        _showError(context.tr('无法打开下载页面'), context.tr('系统未找到可用浏览器'));
      }
    } on Object catch (e, st) {
      AppLogger.instance.error('update.open_failed', e, stackTrace: st);
      if (mounted) _showError(context.tr('无法打开下载页面'), e);
    }
  }

  /// 写回当前打开的 Android SAF / iOS 书签原文档；
  /// 无外部目标时返回 false（保持未保存标记）。
  Future<bool> _writeBackMobileDocument(String text) async {
    final uri = controller.contentUri;
    if (uri != null) {
      await _androidFiles.write(uri, text);
      return true;
    }
    final bookmark = controller.iosBookmark;
    if (bookmark != null) {
      await _iosFiles.write(bookmark, text);
      return true;
    }
    return false;
  }

  /// iOS 回到前台时检查原文档是否被其他应用（如 Working Copy pull）修改。
  /// 有未保存改动时只提示、不自动替换，避免覆盖用户正在编辑的内容。
  Future<void> _reloadIosLedgerIfChanged() async {
    final bookmark = controller.iosBookmark;
    if (bookmark == null) return;
    final IosLedgerFile file;
    try {
      file = await _iosFiles.read(bookmark);
    } on Object catch (e, st) {
      AppLogger.instance.error('ledger.refresh_failed', e, stackTrace: st);
      return;
    }
    if (!mounted || controller.iosBookmark != bookmark) return;

    final currentText = controller.doc.toText();
    if (file.text == currentText) {
      // 书签被系统刷新（stale）时同步保存新书签。
      if (file.bookmark != bookmark) {
        controller.markSaved(
          null,
          iosBookmark: file.bookmark,
          name: controller.displayName ?? file.name,
        );
      }
      return;
    }
    if (controller.dirty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(context.tr('检测到账本文件已在其他应用中修改；当前有未保存改动，未自动重新加载')),
        ),
      );
      return;
    }
    controller.openText(
      file.text,
      null,
      iosBookmark: file.bookmark,
      name: file.name,
    );
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(context.tr('检测到账本文件已在其他应用中修改，已重新加载'))),
    );
  }

  /// 当前自然月 key（YYYY-MM）。
  static String _currentMonth() {
    final n = DateTime.now();
    return '${n.year.toString().padLeft(4, '0')}-'
        '${n.month.toString().padLeft(2, '0')}';
  }

  void _showError(String prefix, Object e) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('$prefix: ${context.localizeError(e)}')),
    );
  }

  Future<void> _addTransaction() async {
    final txn = await showTransactionEditor(
      context,
      controller: controller,
      llmParser: widget.llmParser,
    );
    if (txn == null || !mounted) return;
    try {
      controller.addTransaction(txn);
    } on Object catch (e) {
      _showError(context.tr('入账失败'), e);
    }
  }

  /// 一句话记账：LLM 生成草稿 → 如建议新增账户则先预填添加账户界面 →
  /// 打开编辑器预填交易草稿 → 用户确认保存。
  Future<void> _aiEntry() async {
    final result = await showLlmEntryDialog(
      context,
      accounts: controller.postingAccounts,
      parser: widget.llmParser,
    );
    if (result == null || !mounted) return;
    var draft = result.transaction;
    final suggestion = result.newAccount;
    if (suggestion != null) {
      final added = await showAddAccountAndCreate(
        context,
        controller: controller,
        initialAccount: suggestion.account,
        initialName: suggestion.name,
        initialCurrency: suggestedAccountCurrency(suggestion, draft),
        initialDate: draft.date,
        suggestedByAi: true,
      );
      if (added == null || !mounted) return;
      draft = remapDraftAccount(draft, from: suggestion.account, to: added);
    }
    final txn = await showTransactionEditor(
      context,
      controller: controller,
      initial: draft,
      llmParser: widget.llmParser,
    );
    if (txn == null || !mounted) return;
    try {
      controller.addTransaction(txn);
    } on Object catch (e) {
      _showError(context.tr('入账失败'), e);
    }
  }

  Future<void> _openSettings() async {
    final saved = await showSettings(
      context,
      accounts: controller.postingAccounts,
      localeController: widget.localeController,
    );
    if (saved == true && mounted) {
      // 自动保存等开关保存后立即生效，无需重启。
      controller.autoSave = AutoSaveConfig.load().enabled;
    }
  }

  Future<void> _editTransaction(TransactionEntry entry) async {
    // 暂不支持的复杂语法只读展示，绝不让表单保存后丢成本/价格。
    if (entry.hasComplexPostings) {
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(context.tr('复杂交易（只读）')),
          content: SingleChildScrollView(
            child: SelectableText(entry.rawLines.join('\n')),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(context.tr('关闭')),
            ),
          ],
        ),
      );
      return;
    }
    final isInvestment = entry.txn.postings.any((p) => p.hasCostOrPrice);
    final txn = await showTransactionEditor(
      context,
      controller: controller,
      useActiveAccounts: isInvestment,
      initial: entry.txn,
      llmParser: widget.llmParser,
    );
    if (txn == null || !mounted) return;
    try {
      controller.updateTransaction(entry, txn);
    } on Object catch (e) {
      _showError(context.tr('保存修改失败'), e);
    }
  }

  Future<void> _openInvestmentEditor(
    InvestmentEditorAction action, {
    Holding? holding,
  }) async {
    if (holding != null &&
        controller.isBrokerClosedByAccount(holding.brokerAccount)) {
      _showError(context.tr('投资平台已关闭'), context.tr('请先在账户页重新开启平台后再操作'));
      return;
    }
    if (action == InvestmentEditorAction.sell &&
        controller.investmentReport.holdings
            .where(
              (h) =>
                  h.units.compareTo(Decimal.fromInt(0)) > 0 &&
                  !controller.isBrokerClosedByAccount(h.brokerAccount),
            )
            .isEmpty) {
      _showError(context.tr('无法卖出'), context.tr('当前没有可卖出的持仓'));
      return;
    }
    final result = await showInvestmentEditor(
      context,
      controller: controller,
      action: action,
      initialHolding: holding,
    );
    if (result == null || !mounted) return;
    try {
      final date = result.transaction.date;
      final broker = result.newBroker;
      if (broker != null) {
        controller.addBroker(
          date: date,
          code: broker.code,
          name: broker.name,
          cashCurrency: broker.cashCurrency,
          languageCode: context.dataLanguageCode,
        );
      }
      final security = result.newSecurity;
      if (security != null) {
        controller.addSecurity(
          date: date,
          brokerAccount: security.brokerAccount,
          commodity: security.commodity,
          name: security.name,
          code: security.code,
          market: security.market,
          type: security.type,
          quoteCurrency: security.quoteCurrency,
          languageCode: context.dataLanguageCode,
        );
      }
      controller.addTransaction(result.transaction);
    } on Object catch (e) {
      _showError(context.tr('投资入账失败'), e);
    }
  }

  Future<void> _openDividendEditor(
    DividendEditorAction action, {
    Holding? holding,
  }) async {
    if (holding != null &&
        controller.isBrokerClosedByAccount(holding.brokerAccount)) {
      _showError(context.tr('投资平台已关闭'), context.tr('请先在账户页重新开启平台后再操作'));
      return;
    }
    if (controller.investmentReport.holdings
        .where(
          (h) =>
              h.units.compareTo(Decimal.fromInt(0)) > 0 &&
              !controller.isBrokerClosedByAccount(h.brokerAccount),
        )
        .isEmpty) {
      _showError(context.tr('无法记录分红'), context.tr('当前没有可记录分红的持仓'));
      return;
    }
    final txn = await showDividendEditor(
      context,
      controller: controller,
      action: action,
      initialHolding: holding,
    );
    if (txn == null || !mounted) return;
    try {
      controller.addTransaction(
        txn,
        withInvestmentAccounts: true,
        languageCode: context.dataLanguageCode,
      );
    } on Object catch (e) {
      _showError(context.tr('分红入账失败'), e);
    }
  }

  Future<void> _updatePrices() async {
    final changed = await showUpdatePricesDialog(
      context,
      controller: controller,
      gateway: widget.quoteGateway,
    );
    if (changed == null || !mounted) return;
    try {
      if (changed.prices.isEmpty) {
        if (mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text(context.tr('没有需要更新的净值/价格'))));
        }
        return;
      }
      // 网络行情按接口返回的数据日期写入，手工修改用对话框日期。
      final groups = <String, Map<String, Amount>>{};
      final metadata = <String, Map<String, Map<String, String>>>{};
      for (final entry in changed.prices.entries) {
        final quote = changed.online[entry.key];
        final date = quote?.date ?? changed.date;
        (groups[date] ??= {})[entry.key] = entry.value;
        if (quote != null) {
          (metadata[date] ??= {})[entry.key] = {
            'source': quote.source,
            if (quote.fetchedAt != null) 'fetched_at': quote.fetchedAt!,
          };
        }
      }
      for (final group in groups.entries) {
        controller.updatePrices(
          date: group.key,
          prices: group.value,
          metadataByCommodity: metadata[group.key] ?? const {},
        );
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              context.plural('已更新 {n} 项净值/价格', changed.prices.length),
            ),
          ),
        );
      }
    } on Object catch (e) {
      _showError(context.tr('更新净值失败'), e);
    }
  }

  Future<void> _openInvestmentDetail(Holding holding) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => InvestmentDetailPage(
          controller: controller,
          initialHolding: holding,
          closed: controller.isBrokerClosedByAccount(holding.brokerAccount),
          onBuy: () => _openInvestmentEditor(
            InvestmentEditorAction.buy,
            holding: holding,
          ),
          onSell: () => _openInvestmentEditor(
            InvestmentEditorAction.sell,
            holding: holding,
          ),
          onAdjust: () => _adjustHolding(holding),
          onCashDividend: () =>
              _openDividendEditor(DividendEditorAction.cash, holding: holding),
          onReinvestDividend: () => _openDividendEditor(
            DividendEditorAction.reinvest,
            holding: holding,
          ),
          onUpdatePrices: _updatePrices,
          onEdit: _editTransaction,
        ),
      ),
    );
  }

  Future<void> _deleteTransaction(TransactionEntry entry) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(context.tr('删除交易')),
        content: Text(
          context.tf('确定删除「{name}」吗？此操作保存后不可恢复。', {
            'name': entry.txn.narration.isEmpty
                ? entry.txn.date
                : entry.txn.narration,
          }),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(context.tr('取消')),
          ),
          FilledButton(
            key: const Key('delete_txn_confirm'),
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
            ),
            onPressed: () => Navigator.pop(context, true),
            child: Text(context.tr('删除')),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      controller.deleteTransaction(entry);
    } on Object catch (e) {
      _showError(context.tr('删除失败'), e);
    }
  }

  Future<void> _addAccount() async {
    final action = await showAddAccountActionSheet(
      context,
      hasBrokers: controller.brokerAccounts.isNotEmpty,
    );
    if (action == null || !mounted) return;
    switch (action) {
      case AddAccountAction.normal:
        await _addNormalAccount();
      case AddAccountAction.platform:
        await _addInvestmentPlatform();
      case AddAccountAction.cash:
        await _addBrokerCash();
      case AddAccountAction.security:
        await _addInvestmentSecurity();
    }
  }

  Future<void> _addNormalAccount() async {
    await showAddAccountAndCreate(context, controller: controller);
  }

  Future<void> _addInvestmentPlatform() async {
    final draft = await showAddInvestmentPlatformDialog(context);
    if (draft == null || !mounted) return;
    try {
      controller.addBroker(
        date: draft.date,
        code: draft.code,
        name: draft.name,
        cashCurrency: draft.cashCurrency,
        languageCode: context.dataLanguageCode,
      );
    } on Object catch (e) {
      _showError(context.tr('新增投资平台失败'), e);
    }
  }

  Future<void> _addBrokerCash({OpenEntry? broker}) async {
    final draft = await showAddBrokerCashDialog(
      context,
      brokers: controller.brokerAccounts,
      initialBroker: broker,
    );
    if (draft == null || !mounted) return;
    try {
      controller.addBrokerCash(
        date: draft.date,
        brokerAccount: draft.brokerAccount,
        currency: draft.currency,
        name: draft.name,
        languageCode: context.dataLanguageCode,
      );
    } on Object catch (e) {
      _showError(context.tr('新增现金账户失败'), e);
    }
  }

  Future<void> _addInvestmentSecurity({OpenEntry? broker}) async {
    final draft = await showAddInvestmentSecurityDialog(
      context,
      brokers: controller.brokerAccounts,
      initialBroker: broker,
    );
    if (draft == null || !mounted) return;
    try {
      controller.addSecurity(
        date: draft.date,
        brokerAccount: draft.brokerAccount,
        commodity: draft.commodity,
        name: draft.name,
        code: draft.code,
        market: draft.market,
        type: draft.type,
        quoteCurrency: draft.quoteCurrency,
        languageCode: context.dataLanguageCode,
      );
    } on Object catch (e) {
      _showError(context.tr('新增证券账户失败'), e);
    }
  }

  Future<void> _manageBroker(OpenEntry broker) async {
    await showDialog<void>(
      context: context,
      builder: (_) => InvestmentPlatformAccountsDialog(
        controller: controller,
        broker: broker,
        onAddCash: () => _addBrokerCash(broker: broker),
        onAddSecurity: () => _addInvestmentSecurity(broker: broker),
        onEdit: _editAccount,
        onAdjust: _adjustInvestmentAccount,
      ),
    );
  }

  void _openBrokerInvestments(OpenEntry broker) {
    setState(() {
      _returnTab = _tab;
      _tab = _tabInvestments;
      _investmentFocusBroker = broker.account;
    });
  }

  /// 报表收支页点击账户：跳到交易页并按该账户 + 报表时间范围筛选。
  /// 记录来源 tab 与原有交易筛选，返回报表时恢复。
  void _openTransactionsForAccount(
    String account,
    DateTime? from,
    DateTime? to,
  ) {
    // 整月范围映射到月份筛选，让月份 chip 保持选中、交互一致；
    // 整年/自定义范围则用显式日期范围（月份 chip 不选中）。
    final month = fullMonthKeyOf(from, to);
    setState(() {
      _returnTab = _tab;
      _savedTxnFilter = (
        account: _account,
        month: _month,
        query: _query,
        from: _txnFrom,
        to: _txnTo,
      );
      _tab = _tabTransactions;
      _account = account;
      _month = month;
      _txnFrom = month == null ? from : null;
      _txnTo = month == null ? to : null;
      _query = '';
    });
  }

  /// 返回来源页（AppBar 返回按钮与系统返回键共用）。
  void _returnToPreviousTab() {
    final target = _returnTab;
    if (target == null || !mounted) return;
    setState(() {
      _tab = target;
      _returnTab = null;
      _investmentFocusBroker = null;
      // 从收支跳转交易页时恢复原有交易筛选，避免污染交易页状态。
      final saved = _savedTxnFilter;
      if (saved != null) {
        _account = saved.account;
        _month = saved.month;
        _query = saved.query;
        _txnFrom = saved.from;
        _txnTo = saved.to;
        _savedTxnFilter = null;
      }
    });
  }

  void _selectTab(int index) {
    setState(() {
      _tab = index;
      // 手动切换导航时清空临时返回目标；再进投资页即回到总览。
      _returnTab = null;
      _savedTxnFilter = null;
      if (index == _tabInvestments) _investmentFocusBroker = null;
    });
  }

  /// 返回按钮文案：账户页 → 投资页回账户；报表收支 → 交易页回报表。
  String get _backTooltip =>
      _returnTab == _tabAccounts ? context.tr('返回账户') : context.tr('返回报表');

  /// 返回按钮 key：区分来源，便于测试与无障碍定位。
  Key get _backKey => _returnTab == _tabAccounts
      ? const Key('back_to_accounts')
      : const Key('back_to_report');

  Future<void> _editAccount(OpenEntry entry) async {
    final result = await showDialog<(String, String, String, String)>(
      context: context,
      builder: (_) =>
          EditAccountDialog(entry: entry, accounts: controller.accounts),
    );
    if (result == null || !mounted) return;
    try {
      controller.editAccount(
        entry,
        account: result.$1 == entry.account ? null : result.$1,
        date: result.$2 == entry.date ? null : result.$2,
        currencies: result.$3 == entry.currencies.join(',')
            ? null
            : result.$3
                  .split(',')
                  .map((s) => s.trim())
                  .where((s) => s.isNotEmpty)
                  .toList(),
        name: result.$4 == (entry.name ?? '') ? null : result.$4,
      );
    } on Object catch (e) {
      _showError(context.tr('编辑账户失败'), e);
    }
  }

  Future<void> _closeAccount(OpenEntry entry) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(context.tr('关闭账户')),
        content: Text(
          entry.isBroker
              ? context.tf(
                  '确定关闭「{name}」吗？平台及其现金、证券子账户会一并关闭；关闭后不能继续买卖或记账，历史持仓和报表仍保留，可随时重新开启。',
                  {'name': entry.name ?? entry.account},
                )
              : context.tf('确定关闭「{name}」吗？关闭后不会再出现在记账账户列表中（历史交易保留）。', {
                  'name': entry.name ?? entry.account,
                }),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(context.tr('取消')),
          ),
          FilledButton(
            key: const Key('close_account_confirm'),
            onPressed: () => Navigator.pop(context, true),
            child: Text(context.tr('关闭')),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      controller.closeAccount(entry);
    } on Object catch (e) {
      _showError(context.tr('关闭账户失败'), e);
    }
  }

  Future<void> _reopenAccount(OpenEntry entry) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(context.tr('重新开启账户')),
        content: Text(
          entry.isBroker
              ? context.tf('确定重新开启「{name}」吗？平台及其现金、证券子账户会一并重新开启，之后可继续买卖和记账。', {
                  'name': entry.name ?? entry.account,
                })
              : context.tf('确定重新开启「{name}」吗？重新开启后可继续记账，历史交易保留。', {
                  'name': entry.name ?? entry.account,
                }),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(context.tr('取消')),
          ),
          FilledButton(
            key: const Key('reopen_account_confirm'),
            onPressed: () => Navigator.pop(context, true),
            child: Text(context.tr('重新开启')),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      controller.reopenAccount(entry);
    } on Object catch (e) {
      _showError(context.tr('重新开启账户失败'), e);
    }
  }

  /// 期初金额 / 对账：填写实际余额，差额由 core 生成显式调整交易。
  Future<void> _adjustBalance(OpenEntry entry) async {
    final result = await showDialog<(String, Map<String, Decimal>)>(
      context: context,
      builder: (_) => BalanceAdjustmentDialog(
        entry: entry,
        doc: controller.doc,
        negated: isNegatedAccount(entry.account),
      ),
    );
    if (result == null || !mounted) return;
    try {
      controller.adjustBalance(
        account: entry.account,
        date: result.$1,
        actualAmounts: result.$2,
        negated: isNegatedAccount(entry.account),
        languageCode: context.dataLanguageCode,
      );
    } on Object catch (e) {
      _showError(context.tr('余额调整失败'), e);
    }
  }

  /// 投资子账户调整：证券账户走份额/成本调整，平台现金走余额对账。
  Future<void> _adjustInvestmentAccount(OpenEntry account) async {
    if (_isSecurityAccountEntry(account)) {
      final holding = controller.investmentReport.holdings
          .where((h) => h.account == account.account)
          .firstOrNull;
      await _adjustInvestmentPosition(account: account, holding: holding);
      return;
    }
    await _adjustBalance(account);
  }

  bool _isSecurityAccountEntry(OpenEntry account) {
    final securities = securityCommodities(controller.doc);
    if (account.currencies.any(securities.contains)) return true;
    if (controller.investmentReport.holdings.any(
      (h) => h.account == account.account,
    )) {
      return true;
    }
    // 旧账本可能没有 commodity 元数据：证券账户路径最后一段与账户货币一致，
    // 平台现金账户（Cash / Cash-USD）则不同。
    return account.currencies.isNotEmpty &&
        account.account.split(':').last == account.currencies.first;
  }

  Future<void> _adjustHolding(Holding holding) async {
    final account = controller.accountByPath(holding.account);
    if (account == null) {
      _showError(
        context.tr('持仓调整失败'),
        context.tf('找不到证券账户 {account}', {'account': holding.account}),
      );
      return;
    }
    await _adjustInvestmentPosition(account: account, holding: holding);
  }

  /// 证券持仓初始化/调整：按实际份额与每份成本重建显式成本批次。
  Future<void> _adjustInvestmentPosition({
    required OpenEntry account,
    Holding? holding,
  }) async {
    if (controller.closedAccounts.contains(account.account)) {
      _showError(context.tr('持仓调整失败'), context.tr('账户已关闭，请先在账户页重新开启'));
      return;
    }
    final draft = await showDialog<InvestmentAdjustmentDraft>(
      context: context,
      builder: (_) => InvestmentAdjustmentDialog(
        entry: account,
        doc: controller.doc,
        holding: holding,
      ),
    );
    if (draft == null || !mounted) return;
    try {
      controller.adjustInvestmentPosition(
        account: account.account,
        commodity: draft.commodity,
        currency: draft.currency,
        date: draft.date,
        targetUnits: draft.targetUnits,
        targetCostPerUnit: draft.targetCostPerUnit,
        acquiredDate: draft.acquiredDate,
        languageCode: context.dataLanguageCode,
      );
    } on Object catch (e) {
      _showError(context.tr('持仓调整失败'), e);
    }
  }

  Future<void> _open() async {
    try {
      // Android 必须保留 SAF 的 content:// 目标；iOS 必须原地打开并保存
      // security-scoped bookmark；file_picker 在这两个平台返回的都是临时副本。
      if (defaultTargetPlatform == TargetPlatform.android) {
        final opened = await _androidFiles.open();
        if (opened == null || !mounted) return;
        // 系统文件选择器无法可靠按 .bean 过滤，选中后按扩展名校验。
        if (!isSupportedLedgerFileName(opened.name)) {
          _showError(
            context.tr('打开失败'),
            context.tr('请选择 .bean、.beancount 或 .txt 账本文件'),
          );
          return;
        }
        controller.openText(
          opened.text,
          null,
          uri: opened.uri,
          name: opened.name,
        );
        return;
      }
      if (defaultTargetPlatform == TargetPlatform.iOS) {
        final opened = await _iosFiles.open();
        if (opened == null || !mounted) return;
        if (!isSupportedLedgerFileName(opened.name)) {
          _showError(
            context.tr('打开失败'),
            context.tr('请选择 .bean、.beancount 或 .txt 账本文件'),
          );
          return;
        }
        controller.openText(
          opened.text,
          null,
          iosBookmark: opened.bookmark,
          name: opened.name,
        );
        return;
      }
      final file = await FilePicker.pickFile(
        dialogTitle: context.tr('打开账本'),
        type: FileType.custom,
        allowedExtensions: _ledgerFileExtensions,
      );
      if (file == null || !mounted) return;
      final path = file.path;
      if (path != null) {
        controller.open(path);
      } else {
        // 无本地路径时按内容读取。
        final bytes = await file.readAsBytes();
        if (!mounted) return;
        controller.openText(utf8.decode(bytes), null);
      }
    } on Object catch (e) {
      _showError(context.tr('打开失败'), e);
    }
  }

  Future<void> _save({bool saveAs = false}) async {
    try {
      final isAndroid = defaultTargetPlatform == TargetPlatform.android;
      final isIOS = defaultTargetPlatform == TargetPlatform.iOS;
      final text = controller.doc.toText();
      if (isAndroid && !saveAs && controller.contentUri != null) {
        // 写回用户打开的 SAF 原文档，而不是应用缓存里的副本。
        await _androidFiles.write(controller.contentUri!, text);
        controller.markSaved(
          null,
          uri: controller.contentUri,
          name: controller.displayName,
        );
      } else if (isIOS && !saveAs && controller.iosBookmark != null) {
        // 原地写回 Working Copy / iCloud 等文件提供方中的原文档。
        final bookmark = controller.iosBookmark!;
        await _iosFiles.write(bookmark, text);
        controller.markSaved(
          null,
          iosBookmark: bookmark,
          name: controller.displayName,
        );
      } else if (saveAs || controller.filePath == null) {
        if (isAndroid) {
          final saved = await _androidFiles.saveAs(
            fileName: 'main.bean',
            text: text,
          );
          if (saved == null) return;
          controller.markSaved(null, uri: saved.uri, name: saved.name);
        } else if (isIOS) {
          final saved = await _iosFiles.saveAs(
            fileName: 'main.bean',
            text: text,
          );
          if (saved == null) return;
          controller.markSaved(
            null,
            iosBookmark: saved.bookmark,
            name: saved.name,
          );
        } else {
          // file_picker v13：saveFile 直接写入字节内容，返回保存位置
          final uri = await FilePicker.saveFile(
            dialogTitle: context.tr('保存账本'),
            fileName: 'main.bean',
            bytes: Uint8List.fromList(utf8.encode(text)),
          );
          if (uri == null) return;
          controller.markSaved(uri.scheme == 'file' ? uri.toFilePath() : null);
        }
      } else {
        controller.save();
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(context.tr('已保存'))));
    } on Object catch (e) {
      _showError(context.tr('保存失败'), e);
    }
  }

  /// 交易页 FAB：AI 记账在左、主操作在右，横排不遮挡列表。
  Widget _entryFab(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.sizeOf(context).height < 700 ? AppSpacing.md : 0,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          FloatingActionButton.small(
            key: const Key('ai_entry'),
            heroTag: 'ai_entry',
            tooltip: context.tr('一句话记账（LLM）'),
            onPressed: _aiEntry,
            child: const Icon(Icons.auto_awesome),
          ),
          const SizedBox(width: AppSpacing.md),
          FloatingActionButton.extended(
            key: const Key('add_txn'),
            heroTag: 'add_txn',
            onPressed: _addTransaction,
            icon: const Icon(Icons.add),
            label: Text(context.tr('记账')),
          ),
        ],
      ),
    );
  }

  /// AppBar 标题：账本文件名（去掉目录）+ 未保存圆点，避免长路径挤爆一行。
  String _ledgerTitle() {
    final path = controller.filePath;
    if (path == null) {
      return controller.displayName ?? context.tr('未命名账本');
    }
    final name = path.replaceAll(r'\', '/').split('/').last;
    return name.isEmpty ? path : name;
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        // 响应式（UI-2026-12-06 §3）：compact 底部导航，medium+ 左侧 Rail。
        final compact = constraints.maxWidth < Breakpoints.compact;
        return ListenableBuilder(
          listenable: controller,
          builder: (context, _) {
            return PopScope<void>(
              canPop: _returnTab == null,
              onPopInvokedWithResult: (didPop, _) {
                if (!didPop) _returnToPreviousTab();
              },
              child: Scaffold(
                appBar: AppBar(
                  leading: _returnTab == null
                      ? null
                      : IconButton(
                          key: _backKey,
                          icon: const Icon(Icons.arrow_back),
                          tooltip: _backTooltip,
                          onPressed: _returnToPreviousTab,
                        ),
                  title: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Text(
                          _ledgerTitle(),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (controller.dirty)
                        Padding(
                          padding: const EdgeInsets.only(left: AppSpacing.xs),
                          child: Text(
                            '●',
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.primary,
                              fontSize: 11,
                            ),
                          ),
                        ),
                    ],
                  ),
                  actions: [
                    IconButton(
                      key: const Key('settings'),
                      icon: const Icon(Icons.settings_outlined),
                      tooltip: context.tr('设置'),
                      onPressed: _openSettings,
                    ),
                    PopupMenuButton<String>(
                      key: const Key('ledger_menu'),
                      tooltip: context.tr('账本操作'),
                      icon: const Icon(Icons.more_vert),
                      onSelected: (value) {
                        switch (value) {
                          case 'new':
                            controller.newLedger(
                              languageCode: context.dataLanguageCode,
                            );
                          case 'open':
                            _open();
                          case 'save':
                            _save();
                          case 'save_as':
                            _save(saveAs: true);
                        }
                      },
                      itemBuilder: (_) => [
                        PopupMenuItem(
                          key: Key('new_ledger'),
                          value: 'new',
                          child: ListTile(
                            leading: Icon(Icons.note_add_outlined),
                            title: Text(context.tr('新建账本')),
                            contentPadding: EdgeInsets.zero,
                          ),
                        ),
                        PopupMenuItem(
                          key: Key('open_ledger'),
                          value: 'open',
                          child: ListTile(
                            leading: Icon(Icons.folder_open_outlined),
                            title: Text(context.tr('打开账本')),
                            contentPadding: EdgeInsets.zero,
                          ),
                        ),
                        PopupMenuItem(
                          key: Key('save_ledger'),
                          value: 'save',
                          child: ListTile(
                            leading: Icon(Icons.save_outlined),
                            title: Text(context.tr('保存')),
                            contentPadding: EdgeInsets.zero,
                          ),
                        ),
                        PopupMenuItem(
                          key: Key('save_as_ledger'),
                          value: 'save_as',
                          child: ListTile(
                            leading: Icon(Icons.save_as_outlined),
                            title: Text(context.tr('另存为')),
                            contentPadding: EdgeInsets.zero,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                body: compact
                    ? _buildBody(context)
                    : Row(
                        children: [
                          NavigationRail(
                            selectedIndex: _tab,
                            onDestinationSelected: _selectTab,
                            labelType: NavigationRailLabelType.all,
                            destinations: [
                              NavigationRailDestination(
                                icon: Icon(Icons.receipt_long_outlined),
                                label: Text(context.tr('交易')),
                              ),
                              NavigationRailDestination(
                                icon: Icon(Icons.candlestick_chart_outlined),
                                label: Text(context.tr('投资')),
                              ),
                              NavigationRailDestination(
                                icon: Icon(Icons.bar_chart_outlined),
                                label: Text(context.tr('报表')),
                              ),
                              NavigationRailDestination(
                                icon: Icon(Icons.account_tree_outlined),
                                label: Text(context.tr('账户')),
                              ),
                            ],
                          ),
                          const VerticalDivider(width: 1),
                          Expanded(
                            child: constraints.maxWidth >= Breakpoints.medium
                                ? Center(
                                    child: ConstrainedBox(
                                      constraints: const BoxConstraints(
                                        maxWidth: 960,
                                      ),
                                      child: _buildBody(context),
                                    ),
                                  )
                                : _buildBody(context),
                          ),
                        ],
                      ),
                bottomNavigationBar: compact
                    ? NavigationBar(
                        selectedIndex: _tab,
                        onDestinationSelected: _selectTab,
                        destinations: [
                          NavigationDestination(
                            icon: Icon(Icons.receipt_long_outlined),
                            selectedIcon: Icon(Icons.receipt_long),
                            label: context.tr('交易'),
                          ),
                          NavigationDestination(
                            icon: Icon(Icons.candlestick_chart_outlined),
                            selectedIcon: Icon(Icons.candlestick_chart),
                            label: context.tr('投资'),
                          ),
                          NavigationDestination(
                            icon: Icon(Icons.bar_chart_outlined),
                            selectedIcon: Icon(Icons.bar_chart),
                            label: context.tr('报表'),
                          ),
                          NavigationDestination(
                            icon: Icon(Icons.account_tree_outlined),
                            selectedIcon: Icon(Icons.account_tree),
                            label: context.tr('账户'),
                          ),
                        ],
                      )
                    : null,
                // FAB 随 tab 切换：交易页=记账入口，账户页=添加账户。
                // 账户按钮同样放在 Row 内，避免 Scaffold 把直接传入的扩展 FAB
                // 识别成另一种切换动画，与交易 / 投资页的按钮组保持一致。
                floatingActionButton: switch (_tab) {
                  _tabTransactions => _entryFab(context),
                  _tabInvestments => Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (compact)
                        FloatingActionButton.small(
                          key: const Key('sell_investment'),
                          heroTag: 'sell_investment',
                          tooltip: context.tr('卖出证券'),
                          onPressed: () => _openInvestmentEditor(
                            InvestmentEditorAction.sell,
                          ),
                          child: const Icon(Icons.remove),
                        )
                      else
                        FloatingActionButton.extended(
                          key: const Key('sell_investment'),
                          heroTag: 'sell_investment',
                          tooltip: context.tr('卖出证券'),
                          onPressed: () => _openInvestmentEditor(
                            InvestmentEditorAction.sell,
                          ),
                          extendedTextStyle: const TextStyle(
                            fontWeight: FontWeight.w600,
                            letterSpacing: 0,
                          ),
                          icon: const Icon(Icons.remove),
                          label: Text(context.tr('卖出')),
                        ),
                      const SizedBox(width: AppSpacing.md),
                      if (compact)
                        FloatingActionButton.small(
                          key: const Key('dividend_investment'),
                          heroTag: 'dividend_investment',
                          tooltip: context.tr('记录分红'),
                          onPressed: () =>
                              _openDividendEditor(DividendEditorAction.cash),
                          child: const Icon(Icons.payments_outlined),
                        )
                      else
                        FloatingActionButton.extended(
                          key: const Key('dividend_investment'),
                          heroTag: 'dividend_investment',
                          tooltip: context.tr('记录分红'),
                          onPressed: () =>
                              _openDividendEditor(DividendEditorAction.cash),
                          extendedTextStyle: const TextStyle(
                            fontWeight: FontWeight.w600,
                            letterSpacing: 0,
                          ),
                          icon: const Icon(Icons.payments_outlined),
                          label: Text(context.tr('分红')),
                        ),
                      const SizedBox(width: AppSpacing.md),
                      FloatingActionButton.extended(
                        key: const Key('buy_investment'),
                        heroTag: 'buy_investment',
                        onPressed: () =>
                            _openInvestmentEditor(InvestmentEditorAction.buy),
                        extendedTextStyle: const TextStyle(
                          fontWeight: FontWeight.w600,
                          letterSpacing: 0,
                        ),
                        icon: const Icon(Icons.add),
                        label: Text(context.tr('买入')),
                      ),
                    ],
                  ),
                  _tabAccounts => Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      FloatingActionButton.extended(
                        key: const Key('add_account'),
                        heroTag: 'add_account',
                        onPressed: _addAccount,
                        icon: const Icon(Icons.add),
                        label: Text(context.tr('添加账户')),
                      ),
                    ],
                  ),
                  _ => null,
                },
              ),
            );
          },
        );
      },
    );
  }

  /// tab 内容：交易 / 投资 / 报表 / 账户。
  Widget _buildBody(BuildContext context) {
    return switch (_tab) {
      _tabTransactions => TransactionsPage(
        controller: controller,
        month: _month,
        rangeFrom: _txnFrom,
        rangeTo: _txnTo,
        query: _query,
        account: _account,
        // 手动选择月份时退出显式范围筛选。
        onMonthChanged: (m) => setState(() {
          _month = m;
          _txnFrom = null;
          _txnTo = null;
        }),
        onQueryChanged: (q) => setState(() => _query = q),
        onAccountChanged: (a) => setState(() => _account = a),
        onEdit: _editTransaction,
        onDelete: _deleteTransaction,
        onAdd: _addTransaction,
      ),
      _tabInvestments => InvestmentsPage(
        controller: controller,
        focusedBroker: _investmentFocusBroker,
        onClearFocus: () => setState(() => _investmentFocusBroker = null),
        onBuy: (holding) =>
            _openInvestmentEditor(InvestmentEditorAction.buy, holding: holding),
        onSell: (holding) => _openInvestmentEditor(
          InvestmentEditorAction.sell,
          holding: holding,
        ),
        onAdjust: _adjustHolding,
        onCashDividend: (holding) =>
            _openDividendEditor(DividendEditorAction.cash, holding: holding),
        onReinvestDividend: (holding) => _openDividendEditor(
          DividendEditorAction.reinvest,
          holding: holding,
        ),
        onUpdatePrices: _updatePrices,
        onOpenDetail: _openInvestmentDetail,
        onBasisChanged: controller.setValuationBasis,
      ),
      _tabReports => ReportPage(
        controller: controller,
        // 报表范围由上层持有：跳转交易页/切换 tab 再返回都不丢失。
        from: _reportFrom,
        to: _reportTo,
        onRangeChanged: (from, to) => setState(() {
          _reportFrom = from;
          _reportTo = to;
        }),
        initialTab: _reportSubTab,
        // 记住报表子页签，从收支跳转交易页后返回仍停在收支页。
        onTabChanged: (index) => _reportSubTab = index,
        onOpenAccount: _openTransactionsForAccount,
      ),
      _ => AccountsPage(
        controller: controller,
        onAdd: _addAccount,
        onEdit: _editAccount,
        onAdjustBalance: _adjustBalance,
        onClose: _closeAccount,
        onReopen: _reopenAccount,
        onOpenInvestments: _openBrokerInvestments,
        onManageBroker: _manageBroker,
      ),
    };
  }
}
