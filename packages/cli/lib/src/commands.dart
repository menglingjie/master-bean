import 'dart:io';

import 'package:args/command_runner.dart';
import 'package:master_bean_core/master_bean_core.dart';

import 'cli_l10n.dart';
import 'cli_language.dart';

/// CLI 入口，返回进程退出码。所有账本逻辑委托 master_bean_core。
///
/// 语言解析优先级（见 ADR-0025）：`--lang` 命令行选项 > 显式
/// [errorLanguage] 参数（兼容既有调用方）> `MBEAN_LANG` 环境变量 > 统一配置
/// `locale.language` > 默认中文。默认中文保持既有 CLI 输出、错误文案与退出码
/// 行为不变。
///
/// [environment]、[configPath]、[platformLocale]、[errorOutput] 用于测试注入
/// 确定性的环境与输出；默认使用进程环境、统一配置路径、系统 locale 与 stderr。
Future<int> runMbean(
  List<String> args, {
  DataLanguage? errorLanguage,
  Map<String, String>? environment,
  String? configPath,
  String? platformLocale,
  StringSink? errorOutput,
}) async {
  AppLogger.instance.configureFromConfig();
  AppLogger.instance.info('cli.run', {'args': args});
  final resolution = resolveCliLanguage(
    args,
    environment: environment,
    configPath: configPath,
    platformLocale: platformLocale,
    legacyLanguage: errorLanguage,
  );
  final l10n = CliL10n(resolution.language);
  final err = errorOutput ?? stderr;
  final runner = _buildRunner(l10n);
  if (resolution.error != null) {
    err.writeln(l10n.languageError(resolution.error!));
    err.writeln(runner.usage);
    return 64;
  }
  try {
    return await runner.run(args) ?? 0;
  } on UsageException catch (e) {
    err.writeln(e.message);
    err.writeln(e.usage);
    return 64;
  } on ArgumentError catch (e) {
    err.writeln(
      '${l10n.invalidArgumentPrefix}: '
      '${formatCoreError(e, language: l10n.language)}',
    );
    return 64;
  } on StateError catch (e) {
    err.writeln(formatCoreError(e, language: l10n.language));
    return 1;
  } on FormatException catch (e) {
    err.writeln(
      '${l10n.formatErrorPrefix}: '
      '${formatCoreError(e, language: l10n.language)}',
    );
    return 64;
  } on PathNotFoundException catch (e) {
    final path = (e.path != null && e.path!.isNotEmpty)
        ? e.path!
        : (args.isEmpty ? '' : args.last);
    err.writeln(l10n.fileNotFound(path));
    return 66;
  }
}

CommandRunner<int> _buildRunner(CliL10n l10n) {
  final language = l10n.language;
  return CommandRunner<int>('mbean', l10n.runnerDescription)
    ..argParser.addOption('lang', help: l10n.langOptionHelp, valueHelp: 'LANG')
    ..addCommand(AccountsCommand(language: language))
    ..addCommand(TxnsCommand(language: language))
    ..addCommand(AddCommand(language: language))
    ..addCommand(QuickCommand(language: language))
    ..addCommand(CheckCommand(language: language));
}

/// 解析 `--posting` 参数：`"Account amount CUR"` 或 `"Account"`（留空待平衡）。
Posting parsePostingArg(
  String input, {
  DataLanguage language = DataLanguage.zh,
}) {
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
  throw FormatException(CliL10n(language).postingFormatError(input));
}

String formatDate(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-'
    '${d.month.toString().padLeft(2, '0')}-'
    '${d.day.toString().padLeft(2, '0')}';

File _ledgerFile(Command<int> cmd, CliL10n l10n) {
  final rest = cmd.argResults!.rest;
  if (rest.length != 1) {
    throw UsageException(l10n.ledgerPathRequired, cmd.usage);
  }
  return File(rest.single);
}

LedgerDocument _read(File file) =>
    LedgerDocument.parse(file.readAsStringSync());

class AccountsCommand extends Command<int> {
  final DataLanguage language;
  final CliL10n l10n;

  AccountsCommand({DataLanguage language = DataLanguage.zh})
    : language = language,
      l10n = CliL10n(language);

  @override
  final name = 'accounts';
  @override
  String get description => l10n.accountsDescription;

  @override
  Future<int> run() async {
    final doc = _read(_ledgerFile(this, l10n));
    final closed = {
      for (final e in doc.entries.whereType<CloseEntry>()) e.account: e.date,
    };
    final opens = doc.openDirectives.toList();
    if (opens.isEmpty) {
      print(l10n.noAccounts);
      return 0;
    }
    for (final e in opens) {
      final currencies = e.currencies.isEmpty
          ? ''
          : '  ${e.currencies.join(',')}';
      final closedMark = closed.containsKey(e.account)
          ? l10n.closedMark(closed[e.account]!)
          : '';
      print('${e.account}$currencies$closedMark');
    }
    return 0;
  }
}

class TxnsCommand extends Command<int> {
  final DataLanguage language;
  final CliL10n l10n;

  TxnsCommand({DataLanguage language = DataLanguage.zh})
    : language = language,
      l10n = CliL10n(language);

  @override
  final name = 'txns';
  @override
  String get description => l10n.txnsDescription;

  @override
  Future<int> run() async {
    final doc = _read(_ledgerFile(this, l10n));
    final txns = doc.transactions.toList();
    if (txns.isEmpty) {
      print(l10n.noTransactions);
      return 0;
    }
    for (final e in txns) {
      final t = e.txn;
      final payee = t.payee == null ? '' : '${t.payee} | ';
      final mark = e.hasComplexPostings ? l10n.complexSkipMark : '';
      print('${t.date}  $payee${t.narration}$mark');
      for (final p in t.postings) {
        print('  ${formatPosting(p)}');
      }
    }
    return 0;
  }
}

class AddCommand extends Command<int> {
  final DataLanguage language;
  final CliL10n l10n;

  AddCommand({DataLanguage language = DataLanguage.zh})
    : language = language,
      l10n = CliL10n(language) {
    argParser
      ..addOption('date', help: l10n.dateOptionHelp)
      ..addOption('payee', help: l10n.payeeOptionHelp)
      ..addOption('narration', defaultsTo: '', help: l10n.narrationOptionHelp)
      ..addMultiOption('posting', help: l10n.postingOptionHelp);
  }

  @override
  final name = 'add';
  @override
  String get description => l10n.addDescription;

  @override
  Future<int> run() async {
    final file = _ledgerFile(this, l10n);
    final args = argResults!;
    final postings = [
      for (final s in args['posting'] as List<String>)
        parsePostingArg(s, language: language),
    ];
    if (postings.length < 2) {
      throw UsageException(l10n.atLeastTwoPostings, usage);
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
    print(
      isNew ? l10n.ledgerCreated(file.path) : l10n.ledgerAppended(file.path),
    );
    print(doc.transactions.last.rawLines.join('\n'));
    return 0;
  }
}

class QuickCommand extends Command<int> {
  final DataLanguage language;
  final CliL10n l10n;

  QuickCommand({DataLanguage? language, DataLanguage? errorLanguage})
    : this._withLanguage(language ?? errorLanguage ?? DataLanguage.zh);

  QuickCommand._withLanguage(this.language) : l10n = CliL10n(language) {
    argParser
      ..addFlag(
        'yes',
        abbr: 'y',
        negatable: false,
        help: l10n.quickYesOptionHelp,
      )
      ..addFlag(
        'allow-unmasked',
        negatable: false,
        help: l10n.quickAllowUnmaskedOptionHelp,
      );
  }

  /// 兼容旧调用方的语言 getter。
  DataLanguage get errorLanguage => language;

  @override
  final name = 'quick';
  @override
  String get description => l10n.quickDescription;

  @override
  Future<int> run() async {
    final rest = argResults!.rest;
    if (rest.length < 2) {
      throw UsageException(l10n.quickUsage, usage);
    }
    final file = File(rest.first);
    final input = rest.sublist(1).join(' ');
    final doc = file.existsSync() ? _read(file) : LedgerDocument.parse('');
    final accounts = doc.openDirectives.toList();
    if (accounts.isEmpty) {
      throw StateError(l10n.noOpenAccounts);
    }
    final config = LlmConfig.load();
    if (config == null) {
      throw StateError(l10n.llmNotConfigured);
    }
    final client = LlmClient(
      config,
      sessionId: LlmSessionId.forFeature(LlmSessionId.entryFeature),
    );
    final languageCode = language.isEnglish ? 'en' : 'zh';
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
      print(l10n.maskPaused);
      for (final issue in e.issues) {
        print('  - ${issue.localizedMessage(language)}');
      }
      print(l10n.descriptionNotSent);
      if (argResults!['allow-unmasked'] == true) {
        print(l10n.allowedUnmaskedNotice);
        draft = await parse(allowUnmasked: true);
      } else if (!stdin.hasTerminal) {
        print(l10n.notSentUnmaskedHint);
        return 1;
      } else {
        stdout.write(l10n.sendRawConfirmPrompt);
        final answer = stdin.readLineSync()?.trim().toLowerCase();
        if (answer != 'y') {
          print(l10n.cancelledNotSent);
          return 1;
        }
        draft = await parse(allowUnmasked: true);
      }
    }
    final txn = draft.transaction;
    final newAccount = draft.newAccount;
    print(l10n.draftTitle);
    print(
      '${txn.date}  ${txn.narration}'
      '${txn.payee == null ? '' : l10n.payeeSuffix(txn.payee!)}',
    );
    for (final p in txn.postings) {
      print('  ${p.account}  ${p.amount ?? l10n.autoBalanceText}');
    }
    if (newAccount != null) {
      print(
        l10n.suggestedNewAccount(
          newAccount.account,
          newAccount.name,
          newAccount.currency ?? 'CNY',
        ),
      );
    }
    if (argResults!['yes'] != true) {
      stdout.write(
        newAccount == null
            ? l10n.confirmPostPrompt
            : l10n.confirmNewAccountPostPrompt,
      );
      final answer = stdin.readLineSync()?.trim().toLowerCase();
      if (answer != 'y') {
        print(l10n.cancelled);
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
    print(l10n.posted(file.path));
    return 0;
  }
}

class CheckCommand extends Command<int> {
  final DataLanguage language;
  final CliL10n l10n;

  CheckCommand({DataLanguage language = DataLanguage.zh})
    : language = language,
      l10n = CliL10n(language);

  @override
  final name = 'check';
  @override
  String get description => l10n.checkDescription;

  @override
  Future<int> run() async {
    final doc = _read(_ledgerFile(this, l10n));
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
      print(l10n.unbalanced(e.rawLines.join('\n')));
      print(l10n.difference('${checkBalance(e.txn).residuals}'));
    }
    print(
      l10n.checkSummary(
        total: balanced + skipped + failures.length,
        balanced: balanced,
        unbalanced: failures.length,
        skipped: skipped,
      ),
    );
    return failures.isEmpty ? 0 : 1;
  }
}
