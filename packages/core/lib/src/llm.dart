import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'account.dart';
import 'app_config.dart';
import 'amount.dart';
import 'data_language.dart';
import 'decimal.dart';
import 'entries.dart';
import 'errors.dart';
import 'iso_date.dart';
import 'llm_amount_mask.dart';
import 'logging.dart';
import 'transaction.dart';

/// LLM 配置：OpenAI 兼容 API（baseUrl 如 https://api.openai.com/v1
/// 或本地 http://localhost:11434/v1）。apiKey 可为空（本地模型）。
class LlmConfig {
  final String baseUrl;
  final String apiKey;
  final String model;

  /// 默认扣款账户（open 账户名）：一句话未指明付款账户时使用。
  final String? defaultPaymentAccount;

  /// 发送给 LLM 前是否隐藏输入中的金额（默认开启）。
  final bool maskAmounts;

  const LlmConfig({
    required this.baseUrl,
    required this.apiKey,
    required this.model,
    this.defaultPaymentAccount,
    this.maskAmounts = true,
  });

  bool get isConfigured => baseUrl.isNotEmpty && model.isNotEmpty;

  /// 逐字段容错：单个字段类型错误只回退该字段，不影响其他配置。
  factory LlmConfig.fromJson(Map<String, dynamic> json) {
    String stringField(String key) {
      final value = json[key];
      return value is String ? value.trim() : '';
    }

    final defaultPaymentAccount = stringField('defaultPaymentAccount');
    final maskAmounts = json['maskAmounts'];
    return LlmConfig(
      baseUrl: stringField('baseUrl'),
      apiKey: stringField('apiKey'),
      model: stringField('model'),
      defaultPaymentAccount: defaultPaymentAccount.isEmpty
          ? null
          : defaultPaymentAccount,
      maskAmounts: maskAmounts is bool ? maskAmounts : true,
    );
  }

  Map<String, dynamic> toJson() => {
    'baseUrl': baseUrl,
    'apiKey': apiKey,
    'model': model,
    if (defaultPaymentAccount != null)
      'defaultPaymentAccount': defaultPaymentAccount,
    'maskAmounts': maskAmounts,
  };

  /// 统一配置文件路径覆盖（兼容旧调用方；等价于 [AppConfig.configPathOverride]）。
  static String? get configPathOverride => AppConfig.configPathOverride;

  static set configPathOverride(String? value) =>
      AppConfig.configPathOverride = value;

  static String defaultConfigPath() => AppConfig.defaultConfigPath();

  /// 读取配置文件（`llm` 分区，兼容旧版顶层字段）并用环境变量覆盖
  /// （MBEAN_LLM_BASE_URL/API_KEY/MODEL）。
  /// 文件不存在时仅使用环境变量；完全无配置返回 null。
  static LlmConfig? load({String? path}) {
    var config = LlmConfig.fromJson(const {});
    final root = AppConfig.readFile(path: path ?? defaultConfigPath());
    final section = root['llm'];
    try {
      config = LlmConfig.fromJson(
        section is Map ? Map<String, dynamic>.from(section) : root,
      );
    } on Object {
      // 配置损坏时忽略文件，仅用环境变量
    }
    final env = Platform.environment;
    final merged = LlmConfig(
      baseUrl: env['MBEAN_LLM_BASE_URL']?.trim().isNotEmpty == true
          ? env['MBEAN_LLM_BASE_URL']!.trim()
          : config.baseUrl,
      apiKey: env['MBEAN_LLM_API_KEY']?.trim().isNotEmpty == true
          ? env['MBEAN_LLM_API_KEY']!.trim()
          : config.apiKey,
      model: env['MBEAN_LLM_MODEL']?.trim().isNotEmpty == true
          ? env['MBEAN_LLM_MODEL']!.trim()
          : config.model,
      defaultPaymentAccount: config.defaultPaymentAccount,
      maskAmounts: config.maskAmounts,
    );
    return merged.isConfigured ? merged : null;
  }

  void save({String? path}) {
    AppConfig.updateFile((root) {
      for (final key in const {
        'baseUrl',
        'apiKey',
        'model',
        'defaultPaymentAccount',
        'maskAmounts',
      }) {
        root.remove(key);
      }
      root['llm'] = toJson();
    }, path: path ?? defaultConfigPath());
  }
}

/// AI 账户命名建议。仅用于预填表单，调用方确认后才会修改账本。
class AccountNameSuggestion {
  final String account;
  final String? name;

  const AccountNameSuggestion({required this.account, this.name});
}

/// LLM 认为现有账户都不适合时建议新增的账户。
///
/// 仅用于预填“添加账户”界面；用户确认保存后才写入账本。
class NewAccountSuggestion {
  final String account;
  final String? name;
  final String? currency;

  const NewAccountSuggestion({required this.account, this.name, this.currency});
}

/// 一句话记账草稿：交易本身 + 可选的新账户建议。
class LlmEntryDraft {
  final Transaction transaction;
  final NewAccountSuggestion? newAccount;

  const LlmEntryDraft({required this.transaction, this.newAccount});
}

/// LLM 会话 ID 的持久化存储。
///
/// OpenCode Go 用 `x-opencode-session` 做路由亲和与提示词缓存复用；每个
/// LLM 功能使用独立且跨重启稳定的会话 ID，避免不同任务共用路由或会话状态。
/// ID 是随机 UUID v4，不包含用户身份信息。
class LlmSessionId {
  static const _section = 'llmSession';
  static const entryFeature = 'entry';
  static const accountNameFeature = 'account_name';
  static String? _fallbackDefault;
  static final Map<String, String> _fallbackFeatures = {};

  /// 生成一个 UUID v4 会话 ID。
  static String generate() {
    final random = Random.secure();
    final bytes = List<int>.generate(16, (_) => random.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
        '${hex.substring(12, 16)}-${hex.substring(16, 20)}-'
        '${hex.substring(20)}';
  }

  /// 读取统一配置中的默认持久会话 ID；不存在时生成并写回 `llmSession.id`。
  ///
  /// 配置目录不可写时退回进程内稳定的临时 ID，保证本次运行内仍不漂移；
  /// 不影响 LLM 请求主流程。
  static String loadOrCreate({String? path}) =>
      _loadOrCreate(path: path, feature: null);

  /// 读取指定功能的独立持久会话 ID；不存在时生成并写回
  /// `llmSession.features.<feature>`。
  static String forFeature(String feature, {String? path}) {
    final normalized = feature.trim();
    if (normalized.isEmpty) return loadOrCreate(path: path);
    return _loadOrCreate(path: path, feature: normalized);
  }

  static String _loadOrCreate({String? path, String? feature}) {
    final filePath = path ?? AppConfig.defaultConfigPath();
    final root = AppConfig.readFile(path: filePath);
    final section = root[_section];
    final sectionMap = section is Map ? section : const <String, dynamic>{};
    String? existing;
    if (feature == null) {
      final value = sectionMap['id'];
      if (value is String && value.trim().isNotEmpty) {
        existing = value.trim();
      }
    } else {
      final features = sectionMap['features'];
      if (features is Map) {
        final value = features[feature];
        if (value is String && value.trim().isNotEmpty) {
          existing = value.trim();
        }
      }
    }
    if (existing != null) return existing;

    final generated = generate();
    try {
      AppConfig.updateFile((root) {
        final current = root[_section];
        final next = <String, dynamic>{
          if (current is Map)
            for (final entry in current.entries)
              entry.key.toString(): entry.value,
        };
        if (feature == null) {
          next['id'] = generated;
        } else {
          final features = next['features'];
          final nextFeatures = <String, dynamic>{
            if (features is Map)
              for (final entry in features.entries)
                entry.key.toString(): entry.value,
          };
          nextFeatures[feature] = generated;
          next['features'] = nextFeatures;
        }
        root[_section] = next;
      }, path: filePath);
      return generated;
    } on Object {
      if (feature == null) return _fallbackDefault ??= generated;
      return _fallbackFeatures.putIfAbsent(feature, () => generated);
    }
  }
}

/// 自然语言 → 交易草稿。只负责"填表单"，入账校验由调用方走正常流程。
class LlmClient {
  final LlmConfig config;

  /// 日志写入器；默认使用全局 [AppLogger.instance]（未启用时为空操作）。
  final AppLogger logger;

  /// 发送给 OpenCode Go 等网关的会话 ID（`x-opencode-session`）。
  ///
  /// 默认读取统一配置 `llmSession.id` 中持久化的 UUID v4，首次使用时生成；
  /// 同一安装跨重启保持不变，便于网关固定路由并复用提示词缓存。如需真正的
  /// 多轮对话，可由调用方按对话传入不同的 ID。
  final String? _sessionIdOverride;
  String? _sessionIdCache;

  String get sessionId =>
      _sessionIdCache ??= _sessionIdOverride ?? LlmSessionId.loadOrCreate();

  /// 是否为 OpenCode 网关地址（`opencode.ai` 及其子域名）。
  ///
  /// 只有 OpenCode Go 要求 `x-opencode-session`；其他 OpenAI 兼容服务不发送
  /// 这两个专属头，避免把会话标识发给无关服务或触发严格校验。
  static bool isOpenCodeBaseUrl(String baseUrl) {
    final host = Uri.tryParse(baseUrl.trim())?.host.toLowerCase() ?? '';
    return host == 'opencode.ai' || host.endsWith('.opencode.ai');
  }

  /// 构造 OpenCode 网关专属请求头；非 OpenCode 地址返回空 Map。
  static Map<String, String> openCodeHeaders(
    String baseUrl,
    String sessionId,
  ) => isOpenCodeBaseUrl(baseUrl)
      ? {'x-opencode-client': 'master-bean', 'x-opencode-session': sessionId}
      : const {};

  LlmClient(this.config, {AppLogger? logger, String? sessionId})
    : logger = logger ?? AppLogger.instance,
      _sessionIdOverride = sessionId != null && sessionId.trim().isNotEmpty
          ? sessionId.trim()
          : null;

  Future<Transaction> parseEntry(
    String input, {
    required List<OpenEntry> accounts,
    String currency = 'CNY',
    DateTime? now,

    /// 用户已明确同意：本次脱敏检查失败时发送完整原始描述。
    ///
    /// 仅供 GUI/CLI 在用户确认后传入；默认必须为 `false`。
    bool allowUnmaskedOnMaskFailure = false,

    /// 有效界面语言代码（`zh` / `en` 或带地区后缀），决定 LLM system prompt
    /// 的语言变体；默认中文以保持既有调用方行为。
    String languageCode = 'zh',
  }) async {
    final draft = await parseEntryDraft(
      input,
      accounts: accounts,
      currency: currency,
      now: now,
      allowUnmaskedOnMaskFailure: allowUnmaskedOnMaskFailure,
      languageCode: languageCode,
    );
    return draft.transaction;
  }

  /// 解析一句话输入为交易草稿，并保留 LLM 可选的新账户建议。
  Future<LlmEntryDraft> parseEntryDraft(
    String input, {
    required List<OpenEntry> accounts,
    String currency = 'CNY',
    DateTime? now,
    bool allowUnmaskedOnMaskFailure = false,
    String languageCode = 'zh',
  }) async {
    final today = _fmtDate(now ?? DateTime.now());
    final language = DataLanguage.fromCode(languageCode);
    var masked = config.maskAmounts
        ? LlmAmountMasker.mask(input)
        : LlmMaskedInput.raw(input);
    var maskingBypassed = !config.maskAmounts;
    if (masked.hasIssues) {
      if (!allowUnmaskedOnMaskFailure) {
        logger.info('llm.mask_blocked', {
          'issueCount': masked.issues.length,
          'kinds': [for (final issue in masked.issues) issue.kind.name],
        });
        throw LlmAmountMaskingException(masked.issues);
      }
      // 用户只授权本次请求；不修改全局配置，也不做部分脱敏。
      logger.info('llm.mask_bypassed', {
        'issueCount': masked.issues.length,
        'kinds': [for (final issue in masked.issues) issue.kind.name],
      });
      masked = LlmMaskedInput.raw(input);
      maskingBypassed = true;
    }
    final system = _systemPrompt(
      today,
      accounts,
      currency,
      language: language,
      defaultPaymentAccount: config.defaultPaymentAccount,
      hasMaskedAmounts: masked.hasMaskedAmounts,
    );
    try {
      final content = await _requestCompletion(
        system: system,
        input: masked.text,
        requestLog: {
          'currency': currency,
          'today': today,
          'language': language.name,
          'amountsMasked': masked.hasMaskedAmounts,
          if (maskingBypassed) 'maskingBypassed': true,
        },
      );
      final draft = parseDraftDetailed(
        masked.restore(content),
        accounts: accounts,
        currency: currency,
        today: today,
      );
      logger.info('llm.draft', _draftLog(draft));
      return draft;
    } on SocketException catch (e, st) {
      logger.error('llm.error', e, stackTrace: st);
      throw CodedStateError(
        CoreError(CoreErrorCode.llmConnectionFailed, {'detail': e.message}),
      );
    } on TimeoutException catch (e, st) {
      logger.error('llm.error', e, stackTrace: st);
      throw CodedStateError(const CoreError(CoreErrorCode.llmRequestTimeout));
    } on Object catch (e, st) {
      logger.error('llm.error', e, stackTrace: st);
      rethrow;
    }
  }

  /// 自然语言 → 分级账户名建议。建议仅预填 GUI，不能直接写入账本。
  Future<AccountNameSuggestion> suggestAccountName(
    String input, {
    List<OpenEntry> accounts = const [],
    String languageCode = 'zh',
  }) async {
    if (input.trim().isEmpty) {
      throw CodedArgumentError(
        const CoreError(CoreErrorCode.accountPurposeCannotBeEmpty),
      );
    }
    final language = DataLanguage.fromCode(languageCode);
    final existing = accounts.isEmpty
        ? (language.isEnglish ? '(none)' : '（暂无）')
        : accounts.map((account) => '- ${account.account}').join('\n');
    // 固定说明与输出格式在前、动态账户列表在末尾，保证多次命名建议之间
    // 有尽可能长的相同前缀，便于网关/模型复用 prompt cache。
    final system = language.isEnglish
        ? '''
You are a beancount account naming assistant. Based on the user's description, suggest one concise, maintainable account path.
The root level must be Assets, Liabilities, Equity, Income, or Expenses; do not invent other root types.
Prefer common categories at the second level (Cash, Bank, CreditCard, Food, Transport, Housing, Salary, etc.).
Third and deeper levels may hold institutions or purposes, e.g. CMB, Alipay, Coffee; do not force extra levels.
Each level must start with an uppercase English letter or digit and contain only English letters, digits, and hyphens; use at least two levels joined by English colons.
Avoid Chinese characters, spaces, lowercase starts, and temporary names tied to balances or dates.

Output only a JSON object, without explanation or markdown: {"account":"Liabilities:CreditCard:CMB","name":"China Merchants Bank credit card"}
`name` is a concise English alias; use null when uncertain.

Existing accounts in the ledger (do not suggest duplicate paths):
$existing
'''
        : '''
你是 beancount 账户命名助手。根据用户描述建议一个简洁、可长期维护的账户路径。
一级只能是 Assets、Liabilities、Equity、Income、Expenses，不得创造其他一级类型。
二级优先使用常见分类（Cash、Bank、CreditCard、Food、Transport、Housing、Salary 等）。
三级及更深层级可放机构或用途，例如 CMB、Alipay、Coffee，不必强行增加层级。
每一级必须以大写英文字母或数字开头，只含英文字母、数字和短横线；至少两级，使用英文冒号连接。
避免使用中文、空格、小写字母开头，以及与具体余额、日期相关的临时名称。

只输出 JSON 对象，不要解释或 markdown：{"account":"Liabilities:CreditCard:CMB","name":"招商银行信用卡"}
name 是简洁中文别名；无法确定时使用 null。

以下是账本已有账户，不要建议重复路径：
$existing
''';
    try {
      final content = await _requestCompletion(
        system: system,
        input: input.trim(),
        requestLog: {
          'operation': 'account_name',
          'language': language.name,
        },
      );
      final suggestion = parseAccountNameDraft(content);
      logger.info('llm.account_draft', {
        'account': suggestion.account,
        'name': suggestion.name,
      });
      return suggestion;
    } on SocketException catch (e, st) {
      logger.error('llm.error', e, stackTrace: st);
      throw CodedStateError(
        CoreError(CoreErrorCode.llmConnectionFailed, {'detail': e.message}),
      );
    } on TimeoutException catch (e, st) {
      logger.error('llm.error', e, stackTrace: st);
      throw CodedStateError(const CoreError(CoreErrorCode.llmRequestTimeout));
    } on Object catch (e, st) {
      logger.error('llm.error', e, stackTrace: st);
      rethrow;
    }
  }

  /// 解析并校验账户命名建议，容忍模型在 JSON 外包裹 markdown。
  static AccountNameSuggestion parseAccountNameDraft(String content) {
    final start = content.indexOf('{');
    final end = content.lastIndexOf('}');
    if (start < 0 || end <= start) {
      throw CodedFormatException(
        const CoreError(CoreErrorCode.llmNoJsonObject),
      );
    }
    final decoded = jsonDecode(content.substring(start, end + 1));
    if (decoded is! Map<String, dynamic>) {
      throw CodedFormatException(
        const CoreError(CoreErrorCode.llmAccountSuggestionMustBeJsonObject),
      );
    }
    final rawAccount = decoded['account'];
    if (rawAccount is! String || !Account.isValid(rawAccount.trim())) {
      throw CodedFormatException(
        const CoreError(CoreErrorCode.llmInvalidAccountPath),
      );
    }
    final rawName = decoded['name'];
    if (rawName != null && rawName is! String) {
      throw CodedFormatException(
        const CoreError(CoreErrorCode.llmAccountAliasMustBeStringOrNull),
      );
    }
    final name = rawName?.trim();
    return AccountNameSuggestion(
      account: rawAccount.trim(),
      name: name == null || name.isEmpty ? null : name,
    );
  }

  Future<String> _requestCompletion({
    required String system,
    required String input,
    Map<String, Object?> requestLog = const {},
  }) async {
    final body = jsonEncode({
      'model': config.model,
      'temperature': 0,
      'messages': [
        {'role': 'system', 'content': system},
        {'role': 'user', 'content': input},
      ],
    });

    // 不记录 apiKey；交易请求只记录已经脱敏的输入。
    logger.info('llm.request', {
      'baseUrl': config.baseUrl,
      'model': config.model,
      'input': input,
      'systemPrompt': system,
      ...requestLog,
    });

    final client = HttpClient();
    try {
      final base = config.baseUrl.endsWith('/')
          ? config.baseUrl.substring(0, config.baseUrl.length - 1)
          : config.baseUrl;
      final request = await client
          .postUrl(Uri.parse('$base/chat/completions'))
          .timeout(const Duration(seconds: 60));
      request.headers.contentType = ContentType.json;
      request.headers.set(HttpHeaders.userAgentHeader, 'MasterBean/1.0');
      if (isOpenCodeBaseUrl(config.baseUrl)) {
        openCodeHeaders(config.baseUrl, sessionId).forEach(request.headers.set);
      }
      if (config.apiKey.isNotEmpty) {
        request.headers.add('Authorization', 'Bearer ${config.apiKey}');
      }
      request.write(body);
      final response = await request.close().timeout(
        const Duration(seconds: 60),
      );
      final text = await response.transform(utf8.decoder).join();
      logger.info('llm.response', {
        'statusCode': response.statusCode,
        'body': text,
      });
      if (response.statusCode != 200) {
        throw CodedStateError(
          CoreError(CoreErrorCode.llmRequestFailed, {
            'statusCode': response.statusCode,
            'body': text,
          }),
        );
      }
      final decoded = jsonDecode(text) as Map<String, dynamic>;
      return decoded['choices'][0]['message']['content'] as String;
    } finally {
      client.close();
    }
  }

  static Map<String, Object?> _draftLog(LlmEntryDraft draft) {
    final txn = draft.transaction;
    final newAccount = draft.newAccount;
    return {
      'date': txn.date,
      'payee': txn.payee,
      'narration': txn.narration,
      'postings': [
        for (final p in txn.postings)
          {
            'account': p.account,
            'amount': p.amount?.number.toPlainString(),
            'currency': p.amount?.currency,
          },
      ],
      if (newAccount != null)
        'newAccount': {
          'account': newAccount.account,
          'name': newAccount.name,
          'currency': newAccount.currency,
        },
    };
  }

  /// 解析 LLM 输出的 JSON 草稿并校验（账户必须已 open、金额/日期合法）。
  /// 独立出来便于无网络测试。
  static Transaction parseDraft(
    String content, {
    required List<OpenEntry> accounts,
    required String currency,
    required String today,
  }) => parseDraftDetailed(
    content,
    accounts: accounts,
    currency: currency,
    today: today,
  ).transaction;

  /// 解析 LLM 草稿并保留可选的 `newAccount` 建议。
  ///
  /// posting 只能引用已有账户或 `newAccount` 建议的新增账户；建议路径必须
  /// 合法且未被 open。若模型返回了未被 posting 使用或已存在的建议，则忽略该
  /// 建议，不影响交易草稿本身。
  static LlmEntryDraft parseDraftDetailed(
    String content, {
    required List<OpenEntry> accounts,
    required String currency,
    required String today,
  }) {
    final start = content.indexOf('{');
    final end = content.lastIndexOf('}');
    if (start < 0 || end <= start) {
      throw CodedFormatException(
        const CoreError(CoreErrorCode.llmNoJsonObject),
      );
    }
    final decoded = jsonDecode(content.substring(start, end + 1));
    if (decoded is! Map<String, dynamic>) {
      throw CodedFormatException(
        const CoreError(CoreErrorCode.llmDraftMustBeJsonObject),
      );
    }
    final draft = decoded;
    final validAccounts = {for (final a in accounts) a.account};
    NewAccountSuggestion? newAccount;
    final rawNewAccount = draft['newAccount'] ?? draft['new_account'];
    if (rawNewAccount != null) {
      if (rawNewAccount is! Map) {
        throw CodedFormatException(
          const CoreError(CoreErrorCode.llmNewAccountMustBeJsonObjectOrNull),
        );
      }
      final map = Map<String, dynamic>.from(rawNewAccount);
      final rawAccount = map['account'];
      if (rawAccount is! String || !Account.isValid(rawAccount.trim())) {
        throw CodedFormatException(
          CoreError(CoreErrorCode.llmSuggestedNewAccountPathInvalid, {
            'account': '$rawAccount',
          }),
        );
      }
      final account = rawAccount.trim();
      final rawName = map['name'];
      if (rawName != null && rawName is! String) {
        throw CodedFormatException(
          const CoreError(CoreErrorCode.llmNewAccountAliasMustBeStringOrNull),
        );
      }
      final rawCurrency = map['currency'];
      if (rawCurrency != null && rawCurrency is! String) {
        throw CodedFormatException(
          const CoreError(
            CoreErrorCode.llmNewAccountCurrencyMustBeStringOrNull,
          ),
        );
      }
      final normalizedCurrency = rawCurrency?.trim();
      if (normalizedCurrency != null &&
          normalizedCurrency.isNotEmpty &&
          !Amount.isValidCurrency(normalizedCurrency)) {
        throw CodedFormatException(
          CoreError(CoreErrorCode.llmNewAccountCurrencyInvalid, {
            'currency': normalizedCurrency,
          }),
        );
      }
      final name = rawName?.trim();
      if (!validAccounts.contains(account)) {
        newAccount = NewAccountSuggestion(
          account: account,
          name: name == null || name.isEmpty ? null : name,
          currency: normalizedCurrency == null || normalizedCurrency.isEmpty
              ? null
              : normalizedCurrency,
        );
      }
    }
    final allowedAccounts = {
      ...validAccounts,
      if (newAccount != null) newAccount.account,
    };
    final rawPostingsValue = draft['postings'];
    final rawPostings = rawPostingsValue is List
        ? rawPostingsValue
        : const <dynamic>[];
    if (rawPostings.length < 2) {
      throw CodedFormatException(
        const CoreError(CoreErrorCode.llmDraftNeedsTwoPostings),
      );
    }
    final postings = <Posting>[];
    for (final raw in rawPostings) {
      if (raw is! Map) {
        throw CodedFormatException(
          const CoreError(CoreErrorCode.llmDraftPostingMustBeJsonObject),
        );
      }
      final p = Map<String, dynamic>.from(raw);
      final rawAccount = p['account'];
      final account = (rawAccount is String ? rawAccount : '').trim();
      if (!allowedAccounts.contains(account)) {
        throw CodedFormatException(
          CoreError(CoreErrorCode.llmAccountNotOpen, {'account': account}),
        );
      }
      final amountText = p['amount']?.toString().trim() ?? '';
      final rawCurrency = p['currency'];
      final postingCurrency = (rawCurrency is String ? rawCurrency : currency)
          .trim();
      final posting = Posting(
        account,
        amountText.isEmpty
            ? null
            : Amount(Decimal.parse(amountText), postingCurrency),
      );
      final currencyError = postingAmountCurrencyCoreError(posting);
      if (currencyError != null) throw CodedFormatException(currencyError);
      postings.add(posting);
    }
    final rawDate = draft['date'];
    final date = rawDate == null
        ? today
        : rawDate is String
        ? rawDate.trim()
        : '$rawDate';
    final resolvedDate = date.isEmpty ? today : date;
    if (!isValidIsoDate(resolvedDate)) {
      throw CodedFormatException(
        CoreError(CoreErrorCode.llmInvalidDate, {'date': resolvedDate}),
      );
    }
    final rawPayee = draft['payee'];
    final payee = rawPayee is String ? rawPayee.trim() : '';
    final rawNarration = draft['narration'];
    final narration = rawNarration is String ? rawNarration.trim() : '';
    final txn = Transaction(
      date: resolvedDate,
      payee: payee.isEmpty ? null : payee,
      narration: narration,
      postings: postings,
    );
    if (newAccount != null &&
        !postings.any((p) => p.account == newAccount!.account)) {
      newAccount = null;
    }
    return LlmEntryDraft(transaction: txn, newAccount: newAccount);
  }

  static String _fmtDate(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';

  static String _systemPrompt(
    String today,
    List<OpenEntry> accounts,
    String currency, {
    required DataLanguage language,
    String? defaultPaymentAccount,
    required bool hasMaskedAmounts,
  }) {
    // 保持缓存友好的顺序：固定规则和账户列表在前，日期/默认账户/脱敏规则
    // 等易变上下文放最后，避免日期变化导致整段 system prompt 前缀失效。
    // 中文与英文 prompt 为独立模板，同一语言下跨日/跨输入共享稳定前缀。
    return language.isEnglish
        ? _englishSystemPrompt(
            today,
            accounts,
            currency,
            defaultPaymentAccount: defaultPaymentAccount,
            hasMaskedAmounts: hasMaskedAmounts,
          )
        : _chineseSystemPrompt(
            today,
            accounts,
            currency,
            defaultPaymentAccount: defaultPaymentAccount,
            hasMaskedAmounts: hasMaskedAmounts,
          );
  }

  static String _chineseSystemPrompt(
    String today,
    List<OpenEntry> accounts,
    String currency, {
    String? defaultPaymentAccount,
    required bool hasMaskedAmounts,
  }) {
    final accountLines = [
      for (final a in accounts)
        '- ${a.account}${a.name == null ? '' : '（别名：${a.name}）'}',
    ];
    final paymentRule = defaultPaymentAccount != null
        ? '用户未指明付款账户时，一律使用默认扣款账户：$defaultPaymentAccount。'
        : '用户未指明付款账户时优先使用银行卡，其次现金。';
    final maskRule = hasMaskedAmounts
        ? '\n11. 输入中的 __MB_AMOUNT_N__ 是金额占位符。posting 金额来自该金额时，'
              '必须原样输出占位符（可前置负号），不要猜测、计算、改写或编造占位符。'
        : '';
    return '''
你是复式记账（beancount）助手，根据用户的中文输入生成一笔交易。

规则：
1. 只输出一个 JSON 对象，不要输出任何解释或 markdown 标记。
2. JSON 格式：{"date":"YYYY-MM-DD","narration":"摘要","payee":null,"postings":[{"account":"账户名","amount":"金额字符串或null","currency":"币种"}],"newAccount":null}
3. 至少两条 posting。金额用字符串，例如 "35.5"；其中一条金额可为 null，表示由程序自动平衡。
4. 支出：费用类账户（Expenses:*）金额为正，付款账户（Assets:*/Liabilities:*）金额留 null。
5. 收入：收入类账户（Income:*）金额为负，收款资产账户金额留 null。
6. 用户未指明日期时使用当前日期。
7. 费用/收入与付款账户优先从下方已有账户中选择最匹配的；同类有多个候选时选最通用（层级最浅）的。若已有账户无法准确表达这笔交易的分类或用途，可根据语义判断是否需要新增账户；已有合适账户时不要重复新建。
8. 需要新增账户时，把 newAccount 设为 {"account":"合法账户路径","name":"简洁中文别名或null","currency":"币种"}，并在 postings 中使用该路径；最多建议一个新账户，不需要时 newAccount 为 null。
9. 新账户路径规则：一级只能是 Assets、Liabilities、Equity、Income、Expenses；每级以大写英文字母或数字开头，只含英文字母、数字和短横线；至少两级，用英文冒号连接；不要建议 Assets:Investments 开头的投资平台或证券账户。
10. narration 用简洁中文摘要；payee 无法确定时为 null。

已有账户（posting 只能使用这些账户或 newAccount 建议的新账户，不得编造其他账户）：
${accountLines.join('\n')}

本次上下文：
当前日期：$today。默认货币：$currency。
$paymentRule
用户在文本中明确提到的付款账户（如"用现金""刷招行信用卡"）优先于默认扣款账户。$maskRule
''';
  }

  static String _englishSystemPrompt(
    String today,
    List<OpenEntry> accounts,
    String currency, {
    String? defaultPaymentAccount,
    required bool hasMaskedAmounts,
  }) {
    final accountLines = [
      for (final a in accounts)
        '- ${a.account}${a.name == null ? '' : ' (alias: ${a.name})'}',
    ];
    final paymentRule = defaultPaymentAccount != null
        ? 'When the user does not specify a payment account, always use the default payment account: $defaultPaymentAccount.'
        : 'When the user does not specify a payment account, prefer a bank card first, then cash.';
    final maskRule = hasMaskedAmounts
        ? '\n11. __MB_AMOUNT_N__ in the input is an amount placeholder. When a posting amount comes from that amount, '
              'output the placeholder exactly as-is (a leading minus sign is allowed); do not guess, calculate, rewrite, or invent placeholder values.'
        : '';
    return '''
You are a double-entry bookkeeping (beancount) assistant. Generate one transaction from the user's natural-language input (English or Chinese), for example "lunch 35", "taxi yesterday 12.5", or "salary 2000 USD".

Rules:
1. Output exactly one JSON object, with no explanation or markdown formatting.
2. JSON format: {"date":"YYYY-MM-DD","narration":"summary","payee":null,"postings":[{"account":"Account","amount":"amount string or null","currency":"CUR"}],"newAccount":null}
3. At least two postings. Amounts must be strings, for example "35.5"; one posting amount may be null and will be auto-balanced by the program.
4. Expense: expense accounts (Expenses:*) have a positive amount; payment accounts (Assets:*/Liabilities:*) keep amount null.
5. Income: income accounts (Income:*) have a negative amount; receiving asset accounts keep amount null.
6. If the user does not specify a date, use the current date. Resolve relative dates such as today, yesterday, tomorrow, and weekdays against the current date.
7. Prefer the most suitable existing accounts listed below for expenses/income and payment accounts; when several candidates exist, choose the most general (shallowest) one. If no existing account accurately expresses the category or purpose, decide from the meaning whether a new account is needed; do not duplicate an existing suitable account.
8. When a new account is needed, set newAccount to {"account":"Valid:Account:Path","name":"short English alias or null","currency":"CUR"} and use that path in postings; suggest at most one new account, otherwise newAccount is null.
9. New account path rules: root level must be Assets, Liabilities, Equity, Income, or Expenses; each level starts with an uppercase English letter or digit and contains only English letters, digits, and hyphens; at least two levels joined by English colons; do not suggest investment platform or security accounts under Assets:Investments.
10. Write narration as a concise English summary (for Chinese input, summarize the meaning in English); set payee to null when unknown. Use the currency stated in the input (for example "2000 USD"), or the default currency when unspecified.

Existing accounts (postings may only use these accounts or the newAccount path; do not invent other accounts):
${accountLines.join('\n')}

Context:
Current date: $today. Default currency: $currency.
$paymentRule
An explicit payment account mentioned in the input (such as "cash" or "credit card") takes priority over the default payment account.$maskRule
''';
  }
}
