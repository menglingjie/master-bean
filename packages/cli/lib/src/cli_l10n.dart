import 'package:master_bean_core/master_bean_core.dart';

import 'cli_language.dart';

/// CLI 用户可见文案目录（纯 Dart，不依赖 Flutter）。
///
/// 中文文案为默认且保持既有输出逐字不变；英文提供完整译文。新增 CLI 文案时
/// 在此类中同时补充中英文（见 ADR-0025）。
class CliL10n {
  final DataLanguage language;

  const CliL10n(this.language);

  bool get isEnglish => language.isEnglish;

  String pick({required String zh, required String en}) =>
      language.pick(zh: zh, en: en);

  // 入口与全局选项
  String get runnerDescription => pick(
    zh: 'MasterBean 命令行记账（beancount 兼容）',
    en: 'MasterBean command-line bookkeeping (beancount compatible)',
  );

  String get langOptionHelp => pick(
    zh: '输出语言：zh、en 或 system（默认依次读取 MBEAN_LANG、配置 locale，否则中文）',
    en: 'Output language: zh, en, or system (defaults to MBEAN_LANG, then config locale, then Chinese)',
  );

  String languageError(CliLanguageError error) {
    final value = error.value ?? '';
    return switch (error.kind) {
      CliLanguageErrorKind.missingOptionValue => pick(
        zh: '--lang 缺少参数值（可选值：zh、en、system）',
        en: 'Missing value for --lang (supported values: zh, en, system)',
      ),
      CliLanguageErrorKind.invalidOptionValue => pick(
        zh: '无效的 --lang 值：$value（可选值：zh、en、system）',
        en: 'Invalid --lang value: $value (supported values: zh, en, system)',
      ),
      CliLanguageErrorKind.invalidEnvironmentValue => pick(
        zh: '无效的 MBEAN_LANG 值：$value（可选值：zh、en、system）',
        en: 'Invalid MBEAN_LANG value: $value (supported values: zh, en, system)',
      ),
    };
  }

  // 通用错误
  String get ledgerPathRequired =>
      pick(zh: '需要指定账本文件路径', en: 'Ledger file path is required');

  String get invalidArgumentPrefix => pick(zh: '参数错误', en: 'Invalid argument');

  String get formatErrorPrefix => pick(zh: '格式错误', en: 'Format error');

  String fileNotFound(String path) =>
      pick(zh: '文件不存在: $path', en: 'File not found: $path');

  // posting 解析
  String postingFormatError(String input) => pick(
    zh: 'posting 应为 "Account amount CUR" 或 "Account": $input',
    en: 'posting must be "Account amount CUR" or "Account": $input',
  );

  // accounts
  String get accountsDescription => pick(
    zh: '列出账本中 open 的账户（标注已关闭）',
    en: 'List open accounts in the ledger (marking closed accounts)',
  );

  String get noAccounts => pick(zh: '（无账户）', en: '(no accounts)');

  String closedMark(String date) =>
      pick(zh: '  [已关闭 $date]', en: '  [closed $date]');

  // txns
  String get txnsDescription =>
      pick(zh: '列出账本中的交易', en: 'List transactions in the ledger');

  String get noTransactions => pick(zh: '（无交易）', en: '(no transactions)');

  String get complexSkipMark =>
      pick(zh: '  [complex，跳过校验]', en: '  [complex, balance check skipped]');

  // add
  String get addDescription => pick(
    zh: '追加一笔交易（文件不存在则创建新账本）',
    en: 'Append a transaction (creates a new ledger if the file does not exist)',
  );

  String get dateOptionHelp => pick(
    zh: '交易日期 YYYY-MM-DD，默认今天',
    en: 'Transaction date YYYY-MM-DD, defaults to today',
  );

  String get payeeOptionHelp => pick(zh: '收款方/商户', en: 'Payee/merchant');

  String get narrationOptionHelp => pick(zh: '摘要', en: 'Narration');

  String get postingOptionHelp => pick(
    zh: '"Account amount CUR" 或 "Account"（留空自动平衡），至少两条',
    en: '"Account amount CUR" or "Account" (leave amount empty to auto-balance), at least two',
  );

  String get atLeastTwoPostings => pick(
    zh: '至少需要两条 --posting',
    en: 'At least two --posting values are required',
  );

  String ledgerCreated(String path) =>
      pick(zh: '已创建账本: $path', en: 'Created ledger: $path');

  String ledgerAppended(String path) =>
      pick(zh: '已追加: $path', en: 'Appended: $path');

  // quick
  String get quickDescription => pick(
    zh: '一句话记账（LLM）：mbean quick main.bean "午饭 35 元"',
    en: 'Quick entry (LLM): mbean quick main.bean "lunch 35"',
  );

  String get quickYesOptionHelp =>
      pick(zh: '跳过确认直接入账', en: 'Skip confirmation and post immediately');

  String get quickAllowUnmaskedOptionHelp => pick(
    zh: '金额脱敏检查失败时，本次发送完整原始描述（隐私风险）',
    en: 'Send the full raw description for this request when amount masking fails (privacy risk)',
  );

  String get quickUsage => pick(
    zh: '用法: mbean quick <账本文件> <自然语言>',
    en: 'Usage: mbean quick <ledger-file> <natural-language>',
  );

  String get noOpenAccounts => pick(
    zh: '账本中没有 open 账户，请先添加账户（GUI 或手工编辑账本）',
    en: 'No open accounts in the ledger. Add an account first (in the GUI or by editing the ledger manually).',
  );

  String get llmNotConfigured => pick(
    zh:
        '未配置 LLM：请编辑 ~/.master_bean/config.json，'
        '或设置环境变量 MBEAN_LLM_BASE_URL / MBEAN_LLM_API_KEY / MBEAN_LLM_MODEL',
    en:
        'LLM is not configured: edit ~/.master_bean/config.json, '
        'or set the MBEAN_LLM_BASE_URL / MBEAN_LLM_API_KEY / MBEAN_LLM_MODEL environment variables',
  );

  String get maskPaused => pick(
    zh: '已暂停发送：以下内容无法安全脱敏。',
    en: 'Paused: some content could not be masked safely.',
  );

  String get descriptionNotSent => pick(
    zh: '你的描述尚未发送给 LLM。建议修改为标准金额格式后重试。',
    en: 'Your description has not been sent to the LLM. Rewrite amounts in a standard format and try again.',
  );

  String get allowedUnmaskedNotice => pick(
    zh: '已通过 --allow-unmasked 允许本次发送完整原文。',
    en: '--allow-unmasked allows sending the full raw text for this request.',
  );

  String get notSentUnmaskedHint => pick(
    zh: '未发送。请修改描述，或使用 --allow-unmasked 明确允许本次发送原文。',
    en: 'Not sent. Edit the description, or use --allow-unmasked to explicitly allow sending the raw text for this request.',
  );

  String get sendRawConfirmPrompt => pick(
    zh: '仍要发送完整原文（包括所有金额）？[y/N] ',
    en: 'Send the full raw text (including all amounts) anyway? [y/N] ',
  );

  String get cancelledNotSent =>
      pick(zh: '已取消，未发送。', en: 'Cancelled; nothing was sent.');

  String get draftTitle => pick(zh: '草稿（未入账）：', en: 'Draft (not posted):');

  String payeeSuffix(String payee) =>
      pick(zh: '  收款方: $payee', en: '  Payee: $payee');

  String get autoBalanceText => pick(zh: '（自动平衡）', en: '(auto-balance)');

  String suggestedNewAccount(String account, String? name, String currency) {
    final zhAlias = name == null ? '' : '（$name）';
    final enAlias = name == null ? '' : ' ($name)';
    return pick(
      zh: '建议新增账户：$account$zhAlias $currency',
      en: 'Suggested new account: $account$enAlias $currency',
    );
  }

  String get confirmPostPrompt =>
      pick(zh: '确认入账？[y/N] ', en: 'Post this transaction? [y/N] ');

  String get confirmNewAccountPostPrompt => pick(
    zh: '确认新增账户并入账？[y/N] ',
    en: 'Create the new account and post this transaction? [y/N] ',
  );

  String get cancelled => pick(zh: '已取消', en: 'Cancelled');

  String posted(String path) => pick(zh: '已入账: $path', en: 'Posted: $path');

  // check
  String get checkDescription => pick(
    zh: '校验交易复式平衡（complex 交易跳过）',
    en: 'Check double-entry balance of transactions (complex transactions skipped)',
  );

  String unbalanced(String raw) =>
      pick(zh: '不平衡: $raw', en: 'Unbalanced: $raw');

  String difference(String residuals) =>
      pick(zh: '  差额: $residuals', en: '  Difference: $residuals');

  String checkSummary({
    required int total,
    required int balanced,
    required int unbalanced,
    required int skipped,
  }) => pick(
    zh: '共 $total 笔交易：$balanced 笔平衡，$unbalanced 笔不平衡，$skipped 笔 complex 跳过',
    en: 'Total $total transactions: $balanced balanced, $unbalanced unbalanced, $skipped complex skipped',
  );
}
