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
      ),
      home: LedgerHomePage(controller: controller),
    );
  }
}
