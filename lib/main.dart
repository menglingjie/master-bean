import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:master_bean_core/master_bean_core.dart';
import 'package:path_provider/path_provider.dart';

import 'ledger_controller.dart';
import 'ui/ledger_home_page.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // 移动端没有可靠的 HOME，配置文件放应用文档目录
  if (Platform.isAndroid || Platform.isIOS) {
    final dir = await getApplicationDocumentsDirectory();
    LlmConfig.configPathOverride = '${dir.path}/config.json';
  }
  runApp(MasterBeanApp(controller: LedgerController()));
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
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.teal),
        useMaterial3: true,
        // 不打包字体文件：中文直接使用各平台系统字体（雅黑/苹方/Noto CJK）
        fontFamilyFallback: const [
          'Microsoft YaHei',
          'PingFang SC',
          'Noto Sans CJK SC',
          'Source Han Sans SC',
          'WenQuanYi Micro Hei',
        ],
      ),
      home: LedgerHomePage(controller: controller, llmParser: llmParser),
    );
  }
}
