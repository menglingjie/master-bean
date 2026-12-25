import 'dart:io';

import 'package:args/command_runner.dart';
import 'package:master_bean_core/master_bean_core.dart';

/// CLI 入口，返回进程退出码。所有账本逻辑委托 master_bean_core。
///
/// [errorLanguage] 默认中文以保持既有 CLI 行为；结构化 core 错误可按该语言
/// 输出，为后续 CLI 全面多语言（issue #23）预留入口。
Future<int> runMbean(
  List<String> args, {
  DataLanguage errorLanguage = DataLanguage.zh,
}) async {
  AppLogger.instance.configureFromConfig();
  AppLogger.instance.info('cli.run', {'args': args});
  final runner = CommandRunner<int>('mbean', 'MasterBean 命令行记账（beancount 兼容）')
    ..addCommand(AccountsCommand())
    ..addCommand(TxnsCommand())
    ..addCommand(AddCommand())
    ..addCommand(QuickCommand(errorLanguage: errorLanguage))
    ..addCommand(CheckCommand());
  try {
    return await runner.run(args) ?? 0;
  } on UsageException catch (e) {
    stderr.writeln(e.message);
    stderr.writeln(e.usage);
    return 64;
  } on ArgumentError catch (e) {
    final prefix = errorLanguage.isEnglish ? 'Invalid argument' : '参数错误';
    stderr.writeln('$prefix: ${formatCoreError(e, language: errorLanguage)}');
    return 64;
  } on StateError catch (e) {
    stderr.writeln(formatCoreError(e, language: errorLanguage));
    return 1;
  } on FormatException catch (e) {
    final prefix = errorLanguage.isEnglish ? 'Format error' : '格式错误';
    stderr.writeln('$prefix: ${formatCoreError(e, language: errorLanguage)}');
    return 64;
  } on PathNotFoundException {
    stderr.writeln('文件不存在: ${args.isEmpty ? '' : args.last}');
    return 66;
  }
}

/// 解析 `--posting` 参数：`"Account amount CUR"` 或 `"Account"`（留空待平衡）。
Posting parsePostingArg(String input) {
  final parts = input.trim().split(RegExp(r'\s+'));
  if (parts.length == 1 && parts.first.isNotEmpty) {
    return Posting(parts.first);
  }
  if (parts.length == 3) {
    final posting = Posting(
      parts[0],
      Amount(Decimal.parse(parts[1]), parts[2]),
    );
    final currencyError = postingAmountCurrencyCoreError(posting);
    if (currencyError != null) throw CodedFormatException(currencyError);
    return posting;
  }
  throw FormatException('posting 应为 "Account amount CUR" 或 "Account": $input');
}

String formatDate(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-'
    '${d.month.toString().padLeft(2, '0')}-'
    '${d.day.toString().padLeft(2, '0')}';

File _ledgerFile(Command<int> cmd) {
  final rest = cmd.argResults!.rest;
  if (rest.length != 1) {
    throw UsageException('需要指定账本文件路径', cmd.usage);
  }
  return File(rest.single);
}

LedgerDocument _read(File file) =>
    LedgerDocument.parse(file.readAsStringSync());

class AccountsCommand extends Command<int> {
  @override
  final name = 'accounts';
  @override
  final description = '列出账本中 open 的账户（标注已关闭）';

  @override
  Future<int> run() async {
    final doc = _read(_ledgerFile(this));
    final closed = {
      for (final e in doc.entries.whereType<CloseEntry>()) e.account: e.date,
    };
    final opens = doc.openDirectives.toList();
    if (opens.isEmpty) {
      print('（无账户）');
      return 0;
    }
    for (final e in opens) {
      final currencies = e.currencies.isEmpty
          ? ''
          : '  ${e.currencies.join(',')}';
      final closedMark = closed.containsKey(e.account)
          ? '  [已关闭 ${closed[e.account]}]'
          : '';
      print('${e.account}$currencies$closedMark');
    }
    return 0;
  }
}

class TxnsCommand extends Command<int> {
  @override
  final name = 'txns';
  @override
  final description = '列出账本中的交易';

  @override
  Future<int> run() async {
    final doc = _read(_ledgerFile(this));
    final txns = doc.transactions.toList();
    if (txns.isEmpty) {
      print('（无交易）');
      return 0;
    }
    for (final e in txns) {
      final t = e.txn;
      final payee = t.payee == null ? '' : '${t.payee} | ';
      final mark = e.hasComplexPostings ? '  [complex，跳过校验]' : '';
      print('${t.date}  $payee${t.narration}$mark');
      for (final p in t.postings) {
        print('  ${formatPosting(p)}');
      }
    }
    return 0;
  }
}

class AddCommand extends Command<int> {
  AddCommand() {
    argParser
      ..addOption('date', help: '交易日期 YYYY-MM-DD，默认今天')
      ..addOption('payee', help: '收款方/商户')
      ..addOption('narration', defaultsTo: '', help: '摘要')
      ..addMultiOption(
        'posting',
        help: '"Account amount CUR" 或 "Account"（留空自动平衡），至少两条',
      );
  }

  @override
  final name = 'add';
  @override
  final description = '追加一笔交易（文件不存在则创建新账本）';

  @override
  Future<int> run() async {
    final file = _ledgerFile(this);
    final args = argResults!;
    final postings = [
      for (final s in args['posting'] as List<String>) parsePostingArg(s),
    ];
    if (postings.length < 2) {
      throw UsageException('至少需要两条 --posting', usage);
    }
    final txn = Transaction(
      date: args['date'] as String? ?? formatDate(DateTime.now()),
      payee: args['payee'] as String?,
      narration: args['narration'] as String,
      postings: postings,
    );
    final isNew = !file.existsSync();
    final doc = isNew ? LedgerDocument.parse('') : _read(file);
    doc.appendTransaction(txn);
    file.writeAsStringSync(doc.toText());
    print('${isNew ? '已创建账本' : '已追加'}: ${file.path}');
    print(doc.transactions.last.rawLines.join('\n'));
    return 0;
  }
}

class QuickCommand extends Command<int> {
  final DataLanguage errorLanguage;

  QuickCommand({this.errorLanguage = DataLanguage.zh}) {
    argParser
      ..addFlag('yes', abbr: 'y', negatable: false, help: '跳过确认直接入账')
      ..addFlag(
        'allow-unmasked',
        negatable: false,
        help: '金额脱敏检查失败时，本次发送完整原始描述（隐私风险）',
      );
  }

  @override
  final name = 'quick';
  @override
  final description = '一句话记账（LLM）：mbean quick main.bean "午饭 35 元"';

  @override
  Future<int> run() async {
    final rest = argResults!.rest;
    if (rest.length < 2) {
      throw UsageException('用法: mbean quick <账本文件> <自然语言>', usage);
    }
    final file = File(rest.first);
    final input = rest.sublist(1).join(' ');
    final doc = file.existsSync() ? _read(file) : LedgerDocument.parse('');
    final accounts = doc.openDirectives.toList();
    if (accounts.isEmpty) {
      throw StateError('账本中没有 open 账户，请先添加账户（GUI 或手工编辑账本）');
    }
    final config = LlmConfig.load();
    if (config == null) {
      throw StateError(
        '未配置 LLM：请编辑 ~/.master_bean/config.json，'
        '或设置环境变量 MBEAN_LLM_BASE_URL / MBEAN_LLM_API_KEY / MBEAN_LLM_MODEL',
      );
    }
    final client = LlmClient(
      config,
      sessionId: LlmSessionId.forFeature(LlmSessionId.entryFeature),
    );
    final languageCode = errorLanguage.isEnglish ? 'en' : 'zh';
    Future<LlmEntryDraft> parse({required bool allowUnmasked}) =>
        client.parseEntryDraft(
          input,
          accounts: accounts,
          allowUnmaskedOnMaskFailure: allowUnmasked,
          languageCode: languageCode,
        );
    LlmEntryDraft draft;
    try {
      draft = await parse(allowUnmasked: false);
    } on LlmAmountMaskingException catch (e) {
      print('已暂停发送：以下内容无法安全脱敏。');
      for (final issue in e.issues) {
        print('  - ${issue.localizedMessage(errorLanguage)}');
      }
      print('你的描述尚未发送给 LLM。建议修改为标准金额格式后重试。');
      if (argResults!['allow-unmasked'] == true) {
        print('已通过 --allow-unmasked 允许本次发送完整原文。');
        draft = await parse(allowUnmasked: true);
      } else if (!stdin.hasTerminal) {
        print('未发送。请修改描述，或使用 --allow-unmasked 明确允许本次发送原文。');
        return 1;
      } else {
        stdout.write('仍要发送完整原文（包括所有金额）？[y/N] ');
        final answer = stdin.readLineSync()?.trim().toLowerCase();
        if (answer != 'y') {
          print('已取消，未发送。');
          return 1;
        }
        draft = await parse(allowUnmasked: true);
      }
    }
    final txn = draft.transaction;
    final newAccount = draft.newAccount;
    print('草稿（未入账）：');
    print(
      '${txn.date}  ${txn.narration}'
      '${txn.payee == null ? '' : '  收款方: ${txn.payee}'}',
    );
    for (final p in txn.postings) {
      print('  ${p.account}  ${p.amount ?? '（自动平衡）'}');
    }
    if (newAccount != null) {
      final alias = newAccount.name == null ? '' : '（${newAccount.name}）';
      print(
        '建议新增账户：${newAccount.account}$alias '
        '${newAccount.currency ?? 'CNY'}',
      );
    }
    if (argResults!['yes'] != true) {
      stdout.write(newAccount == null ? '确认入账？[y/N] ' : '确认新增账户并入账？[y/N] ');
      final answer = stdin.readLineSync()?.trim().toLowerCase();
      if (answer != 'y') {
        print('已取消');
        return 1;
      }
    }
    if (newAccount != null) {
      doc.appendOpen(
        date: txn.date,
        account: newAccount.account,
        currencies: [newAccount.currency ?? 'CNY'],
        name: newAccount.name,
      );
    }
    doc.appendTransaction(txn);
    file.writeAsStringSync(doc.toText());
    print('已入账: ${file.path}');
    return 0;
  }
}

class CheckCommand extends Command<int> {
  @override
  final name = 'check';
  @override
  final description = '校验交易复式平衡（complex 交易跳过）';

  @override
  Future<int> run() async {
    final doc = _read(_ledgerFile(this));
    var balanced = 0;
    var skipped = 0;
    final failures = <TransactionEntry>[];
    for (final e in doc.transactions) {
      if (e.hasComplexPostings) {
        skipped++;
        continue;
      }
      if (checkBalance(e.txn).balanced) {
        balanced++;
      } else {
        failures.add(e);
      }
    }
    for (final e in failures) {
      print('不平衡: ${e.rawLines.join('\n')}');
      print('  差额: ${checkBalance(e.txn).residuals}');
    }
    print(
      '共 ${balanced + skipped + failures.length} 笔交易：'
      '$balanced 笔平衡，${failures.length} 笔不平衡，$skipped 笔 complex 跳过',
    );
    return failures.isEmpty ? 0 : 1;
  }
}
