import 'dart:io';

import 'package:master_bean_cli/runner.dart';

Future<void> main(List<String> args) async {
  exit(await runMbean(args));
}
