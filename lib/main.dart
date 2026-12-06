import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:master_bean_core/master_bean_core.dart';
import 'package:path_provider/path_provider.dart';

import 'ledger_controller.dart';
import 'ui/ledger_home_page.dart';
import 'ui/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // 移动端没有可靠的 HOME，配置与日志放应用文档目录
  if (Platform.isAndroid || Platform.isIOS) {
    final dir = await getApplicationDocumentsDirectory();
    LlmConfig.configPathOverride = '${dir.path}/config.json';
    LogConfig.configPathOverride = '${dir.path}/logging.json';
    LogConfig.directoryOverride = '${dir.path}/logs';
  }
  AppLogger.instance.configureFromConfig();
  // 自动保存默认开启，开关持久化在 save.json（设置页可改）。
  final controller = LedgerController()
    ..autoSave = AutoSaveConfig.load().enabled;
  runApp(MasterBeanApp(controller: controller));
}

class MasterBeanApp extends StatelessWidget {
  final LedgerController controller;

  /// 测试注入用：替代真实 LLM 调用的解析函数。
  final Future<Transaction> Function(String input)? llmParser;

  const MasterBeanApp({super.key, required this.controller, this.llmParser});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'MasterBean',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      darkTheme: AppTheme.dark,
      themeMode: ThemeMode.system,
      home: LedgerHomePage(controller: controller, llmParser: llmParser),
    );
  }
}
