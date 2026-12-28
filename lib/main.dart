import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:master_bean_core/master_bean_core.dart';
import 'package:path_provider/path_provider.dart';

import 'android_ledger_file.dart';
import 'app_update.dart';
import 'ios_ledger_file.dart';
import 'l10n/app_localizations.dart';
import 'l10n/error_l10n.dart';
import 'ledger_controller.dart';
import 'ledger_session.dart';
import 'locale_controller.dart';
import 'ui/ledger_home_page.dart';
import 'ui/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // 移动端没有可靠的 HOME，配置与日志放应用文档目录
  if (Platform.isAndroid || Platform.isIOS) {
    final dir = await getApplicationDocumentsDirectory();
    AppConfig.configPathOverride = '${dir.path}/config.json';
    LogConfig.directoryOverride = '${dir.path}/logs';
    LastLedgerStore.pathOverride = '${dir.path}/last_ledger.json';
  }
  // 把旧版独立配置文件（save.json/logging.json/investment.json/quotes.json）
  // 合并进统一配置文件 config.json。
  Object? migrationError;
  try {
    AppConfig.migrateLegacy();
  } on Object catch (e) {
    migrationError = e;
  }
  AppLogger.instance.configureFromConfig();
  if (migrationError != null) {
    AppLogger.instance.error('config.migrate_failed', migrationError);
  }
  // 自动保存默认开启，开关与其余设置统一持久化在 config.json（设置页可改）。
  final controller = LedgerController()
    ..autoSave = AutoSaveConfig.load().enabled
    ..valuationBasis = InvestmentConfig.load().basis
    ..persistInvestmentConfig = true;
  final session = LedgerSession(
    controller: controller,
    store: LastLedgerStore(),
    readUri: Platform.isAndroid ? _readAndroidLedger : null,
    readBookmark: Platform.isIOS ? _readIosLedgerBookmark : null,
  );
  final restoreError = await session.restore();

  final messengerKey = GlobalKey<ScaffoldMessengerState>();
  runApp(
    MasterBeanApp(
      controller: controller,
      scaffoldMessengerKey: messengerKey,
      updateChecker: AppUpdateChecker(),
    ),
  );
  if (restoreError != null) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final context = messengerKey.currentContext;
      if (context == null) return;
      messengerKey.currentState?.showSnackBar(
        SnackBar(
          content: Text(
            '${context.tr('无法打开上次账本：')}'
            '${context.localizeError(restoreError)}',
          ),
        ),
      );
    });
  }
}

/// 读取已获持久授权的 Android SAF 账本，用于启动时恢复上次账本。
Future<({String text, String name})> _readAndroidLedger(Uri uri) async {
  final file = await const AndroidLedgerFileChannel().read(uri);
  return (text: file.text, name: file.name);
}

/// 通过 security-scoped bookmark 读取 iOS 原地账本，用于启动时恢复。
Future<({String text, String name, String bookmark})> _readIosLedgerBookmark(
  String bookmark,
) async {
  final file = await const IosLedgerFileChannel().read(bookmark);
  return (text: file.text, name: file.name, bookmark: file.bookmark);
}

class MasterBeanApp extends StatefulWidget {
  final LedgerController controller;

  /// 测试注入用：替代真实 LLM 调用的解析函数。
  final Future<LlmEntryDraft> Function(String input)? llmParser;

  /// 启动恢复失败时用于显示提示。
  final GlobalKey<ScaffoldMessengerState>? scaffoldMessengerKey;

  /// 启动后自动检查更新；测试中传 null 可避免网络请求。
  final AppUpdateChecker? updateChecker;

  /// 行情网关（批量更新净值/价格）；未配置时隐藏“从网络获取”入口。
  final QuoteGatewayClient? quoteGateway;

  /// 固定界面语言（测试/预览用）：不读取也不改动用户配置。
  final Locale? locale;

  /// 语言控制器（由应用入口注入以支持设置页切换）；缺省自动创建。
  final LocaleController? localeController;

  const MasterBeanApp({
    super.key,
    required this.controller,
    this.llmParser,
    this.scaffoldMessengerKey,
    this.updateChecker,
    this.quoteGateway,
    this.locale,
    this.localeController,
  });

  @override
  State<MasterBeanApp> createState() => _MasterBeanAppState();
}

class _MasterBeanAppState extends State<MasterBeanApp> {
  late final LocaleController _localeController;
  late final bool _ownsLocaleController;

  @override
  void initState() {
    super.initState();
    _ownsLocaleController =
        widget.locale == null && widget.localeController == null;
    _localeController = widget.locale != null
        ? LocaleController.fixed(widget.locale!)
        : (widget.localeController ?? LocaleController());
  }

  @override
  void dispose() {
    if (_ownsLocaleController) _localeController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _localeController,
      builder: (context, _) => MaterialApp(
        title: 'MasterBean',
        scaffoldMessengerKey: widget.scaffoldMessengerKey,
        debugShowCheckedModeBanner: false,
        locale: _localeController.locale,
        localizationsDelegates: [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        theme: AppTheme.light,
        darkTheme: AppTheme.dark,
        themeMode: ThemeMode.system,
        home: LocaleScope(
          controller: _localeController,
          child: LedgerHomePage(
            controller: widget.controller,
            llmParser: widget.llmParser,
            updateChecker: widget.updateChecker,
            quoteGateway: widget.quoteGateway,
            localeController: _localeController,
          ),
        ),
      ),
    );
  }
}
