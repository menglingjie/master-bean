import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:master_bean_core/master_bean_core.dart';
import 'package:path_provider/path_provider.dart';

import 'android_ledger_file.dart';
import 'app_update.dart';
import 'ledger_controller.dart';
import 'ledger_session.dart';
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
      messengerKey.currentState?.showSnackBar(
        SnackBar(content: Text('无法打开上次账本：$restoreError')),
      );
    });
  }
}

/// 读取已获持久授权的 Android SAF 账本，用于启动时恢复上次账本。
Future<({String text, String name})> _readAndroidLedger(Uri uri) async {
  final file = await const AndroidLedgerFileChannel().read(uri);
  return (text: file.text, name: file.name);
}

class MasterBeanApp extends StatelessWidget {
  final LedgerController controller;

  /// 测试注入用：替代真实 LLM 调用的解析函数。
  final Future<LlmEntryDraft> Function(String input)? llmParser;

  /// 启动恢复失败时用于显示提示。
  final GlobalKey<ScaffoldMessengerState>? scaffoldMessengerKey;

  /// 启动后自动检查更新；测试中传 null 可避免网络请求。
  final AppUpdateChecker? updateChecker;

  /// 行情网关（批量更新净值/价格）；未配置时隐藏“从网络获取”入口。
  final QuoteGatewayClient? quoteGateway;

  const MasterBeanApp({
    super.key,
    required this.controller,
    this.llmParser,
    this.scaffoldMessengerKey,
    this.updateChecker,
    this.quoteGateway,
  });

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'MasterBean',
      scaffoldMessengerKey: scaffoldMessengerKey,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      darkTheme: AppTheme.dark,
      themeMode: ThemeMode.system,
      home: LedgerHomePage(
        controller: controller,
        llmParser: llmParser,
        updateChecker: updateChecker,
        quoteGateway: quoteGateway,
      ),
    );
  }
}
