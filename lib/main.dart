import 'package:material_ui/material_ui.dart';

import 'ledger_controller.dart';
import 'ui/ledger_home_page.dart';

void main() {
  runApp(MasterBeanApp(controller: LedgerController()));
}

class MasterBeanApp extends StatelessWidget {
  final LedgerController controller;

  const MasterBeanApp({super.key, required this.controller});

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
      home: LedgerHomePage(controller: controller),
    );
  }
}
