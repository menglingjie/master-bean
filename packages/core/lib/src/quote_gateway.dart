import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'app_config.dart';
import 'data_language.dart';
import 'decimal.dart';
import 'errors.dart';
import 'iso_date.dart';

/// 行情网关配置（可选）。
///
/// 配置保存在统一配置文件 `~/.master_bean/config.json` 的 `quoteGateway` 分区，
/// 同时兼容读取旧版独立文件 `quotes.json`。
/// `enabled=false` 或 endpoint 为空时保持纯手动更新价格。
final class QuoteGatewayConfig {
  final bool enabled;
  final String endpoint;
  final String apiKey;
  final int timeoutMs;

  const QuoteGatewayConfig({
    this.enabled = false,
    this.endpoint = '',
    this.apiKey = '',
    this.timeoutMs = 8000,
  });

  bool get isConfigured => enabled && endpoint.trim().isNotEmpty;

  /// 逐字段容错：单个字段类型错误只回退该字段，不影响其他配置。
  factory QuoteGatewayConfig.fromJson(Map<String, dynamic> json) {
    String stringField(String key) {
      final value = json[key];
      return value is String ? value.trim() : '';
    }

    final timeoutMs = json['timeoutMs'];
    return QuoteGatewayConfig(
      enabled: json['enabled'] is bool ? json['enabled'] as bool : false,
      endpoint: stringField('endpoint'),
      apiKey: stringField('apiKey'),
      timeoutMs: timeoutMs is num ? timeoutMs.toInt() : 8000,
    );
  }

  Map<String, dynamic> toJson() => {
    'enabled': enabled,
    'endpoint': endpoint,
    if (apiKey.isNotEmpty) 'apiKey': apiKey,
    'timeoutMs': timeoutMs,
  };

  /// 统一配置文件路径覆盖（兼容旧调用方；等价于 [AppConfig.configPathOverride]）。
  static String? get configPathOverride => AppConfig.configPathOverride;

  static set configPathOverride(String? value) =>
      AppConfig.configPathOverride = value;

  static String defaultConfigPath() => AppConfig.defaultConfigPath();

  /// 读取配置；文件不存在或损坏时返回默认（关闭）。
  static QuoteGatewayConfig load({String? path}) {
    final filePath = path ?? defaultConfigPath();
    final root = AppConfig.readFile(path: filePath);
    final section = root['quoteGateway'];
    if (section is Map) {
      try {
        return QuoteGatewayConfig.fromJson(Map<String, dynamic>.from(section));
      } on Object {
        return const QuoteGatewayConfig();
      }
    }

    // 兼容直接读取旧版 quotes.json（顶层 enabled/endpoint 等）。
    if (root['enabled'] is bool ||
        root.containsKey('endpoint') ||
        root.containsKey('timeoutMs')) {
      try {
        return QuoteGatewayConfig.fromJson(root);
      } on Object {
        return const QuoteGatewayConfig();
      }
    }

    final legacy = AppConfig.readLegacyFile(filePath, 'quotes.json');
    if (legacy != null) {
      try {
        return QuoteGatewayConfig.fromJson(legacy);
      } on Object {
        return const QuoteGatewayConfig();
      }
    }
    return const QuoteGatewayConfig();
  }

  void save({String? path}) {
    AppConfig.updateFile((root) {
      for (final key in const {'enabled', 'endpoint', 'apiKey', 'timeoutMs'}) {
        root.remove(key);
      }
      root['quoteGateway'] = toJson();
    }, path: path ?? defaultConfigPath());
  }

  String get normalizedEndpoint =>
      endpoint.trim().replaceAll(RegExp(r'/+$'), '');

  Uri quotesUri(Iterable<String> symbols) {
    if (!isConfigured) {
      throw const QuoteGatewayException.fromCore(
        CoreError(CoreErrorCode.quoteGatewayNotConfigured),
      );
    }
    return Uri.parse('$normalizedEndpoint/v1/quotes')
        .replace(queryParameters: {'symbols': symbols.join(',')});
  }
}

/// 网关返回的一条行情。`date` 是源数据日期，不是抓取日期。
final class GatewayQuote {
  final String symbol;
  final String name;
  final Decimal price;
  final String currency;
  final String date;
  final String source;
  final bool stale;
  final String? fetchedAt;

  const GatewayQuote({
    required this.symbol,
    required this.name,
    required this.price,
    required this.currency,
    required this.date,
    required this.source,
    this.stale = false,
    this.fetchedAt,
  });

  factory GatewayQuote.fromJson(Map<String, dynamic> json) {
    final symbol = (json['symbol'] as String? ?? '').trim();
    final priceText = (json['price']?.toString() ?? '').trim();
    final currency = (json['currency'] as String? ?? '').trim();
    final date = (json['date'] as String? ?? '').trim();
    if (symbol.isEmpty || priceText.isEmpty || currency.isEmpty) {
      throw CodedFormatException(
        const CoreError(CoreErrorCode.quoteMissingFields),
      );
    }
    if (!isValidIsoDate(date)) {
      throw CodedFormatException(
        CoreError(CoreErrorCode.quoteInvalidDate, {'date': date}),
      );
    }
    final price = Decimal.parse(priceText);
    if (price.compareTo(Decimal.fromInt(0)) <= 0) {
      throw CodedFormatException(
        CoreError(CoreErrorCode.quotePriceMustBePositive, {'price': priceText}),
      );
    }
    final fetchedAt = (json['fetchedAt'] as String? ?? '').trim();
    return GatewayQuote(
      symbol: symbol,
      name: (json['name'] as String? ?? symbol).trim(),
      price: price,
      currency: currency,
      date: date,
      source: (json['source'] as String? ?? 'gateway').trim(),
      stale: json['stale'] == true,
      fetchedAt: fetchedAt.isEmpty ? null : fetchedAt,
    );
  }
}

/// 一次批量查询结果：成功项与失败项分开，部分失败不影响其他证券。
///
/// 超过 50 个代码时客户端自动分批请求；多批场景中单批请求失败只把该批
/// symbol 记入 [errors]，其余批次的成功结果予以保留（见 ADR-0013）。
final class QuoteFetchResult {
  final String? asOf;
  final Map<String, GatewayQuote> quotes;
  final Map<String, String> errors;
  final int? latencyMs;

  const QuoteFetchResult({
    this.asOf,
    this.quotes = const {},
    this.errors = const {},
    this.latencyMs,
  });

  bool get isEmpty => quotes.isEmpty && errors.isEmpty;
}

final class QuoteGatewayException implements Exception, CoreStructuredError {
  final String? _rawMessage;
  final CoreError? _coreError;
  final int? statusCode;

  /// 兼容旧调用方：直接传入中文文案（未知/旧异常回退原文，不做正则翻译）。
  const QuoteGatewayException(String message, {this.statusCode})
    : _rawMessage = message,
      _coreError = null;

  /// 结构化错误：按错误码与参数在中英文间本地化。
  const QuoteGatewayException.fromCore(CoreError error, {this.statusCode})
    : _rawMessage = null,
      _coreError = error;

  @override
  CoreError get coreError =>
      _coreError ??
      CoreError(CoreErrorCode.rawMessage, {'message': _rawMessage ?? ''});

  String get message => _coreError?.zhMessage ?? _rawMessage ?? '';

  @override
  String messageIn(DataLanguage language) {
    final core = _coreError;
    final base = core != null ? core.messageIn(language) : (_rawMessage ?? '');
    return statusCode == null ? base : '$base (HTTP $statusCode)';
  }

  @override
  String toString() => messageIn(DataLanguage.zh);
}

typedef QuoteHttpGetter = Future<String> Function(
  Uri uri,
  Map<String, String> headers,
);

/// 把旧账本或用户输入中不合法的港股位数补齐为网关要求的 5 位，
/// 其他代码只做大小写/空白归一化。
String _normalizeGatewaySymbol(String symbol) {
  final normalized = symbol.trim().toUpperCase();
  final hk = RegExp(r'^HK-(\d{1,4})$').firstMatch(normalized);
  if (hk != null) return 'HK-${hk.group(1)!.padLeft(5, '0')}';
  return normalized;
}

/// 行情网关客户端：只负责取数与解析，不写入账本。
///
/// 契约见 docs/adr/0013：`GET /v1/quotes?symbols=A,B`，单批最多 50 个，
/// 超过时客户端自动分批并合并结果。
final class QuoteGatewayClient {
  final QuoteGatewayConfig config;
  final QuoteHttpGetter _httpGet;

  static const int batchSize = 50;

  QuoteGatewayClient({required this.config, QuoteHttpGetter? httpGet})
    : _httpGet = httpGet ?? _defaultGetter(config);

  /// 按本机配置构造；未配置时返回 null（调用方隐藏联网入口）。
  static QuoteGatewayClient? fromConfig({String? path}) {
    final config = QuoteGatewayConfig.load(path: path);
    if (!config.isConfigured) return null;
    return QuoteGatewayClient(config: config);
  }

  Future<QuoteFetchResult> fetch(Iterable<String> symbols) async {
    final list = symbols
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toSet()
        .toList();
    if (list.isEmpty) return const QuoteFetchResult();
    if (!config.isConfigured) {
      throw const QuoteGatewayException.fromCore(
        CoreError(CoreErrorCode.quoteGatewayNotConfigured),
      );
    }
    final quotes = <String, GatewayQuote>{};
    final errors = <String, String>{};
    String? asOf;
    var latency = 0;
    var hasLatency = false;
    final batches = <List<String>>[];
    for (var i = 0; i < list.length; i += batchSize) {
      final end = i + batchSize > list.length ? list.length : i + batchSize;
      batches.add(list.sublist(i, end));
    }
    // 单批失败时保持整体抛出（网关不可用）；多批时逐批隔离，
    // 失败批次的 symbol 记入 errors，已成功的批次结果予以保留。
    final isolateBatchFailures = batches.length > 1;
    for (final batch in batches) {
      final requestSymbols = <String>[];
      final originalsByRequest = <String, List<String>>{};
      for (final original in batch) {
        final requestSymbol = _normalizeGatewaySymbol(original);
        final originals = originalsByRequest.putIfAbsent(requestSymbol, () {
          requestSymbols.add(requestSymbol);
          return <String>[];
        });
        originals.add(original);
      }
      try {
        final partial = await _fetchBatch(requestSymbols);
        for (final entry in partial.quotes.entries) {
          final originals = originalsByRequest[entry.key] ?? [entry.key];
          for (final original in originals) {
            quotes[original] = entry.value;
          }
        }
        for (final entry in partial.errors.entries) {
          final originals = originalsByRequest[entry.key] ?? [entry.key];
          for (final original in originals) {
            errors[original] = entry.value;
          }
        }
        if (partial.latencyMs != null) {
          latency += partial.latencyMs!;
          hasLatency = true;
        }
        final partialAsOf = partial.asOf;
        if (partialAsOf != null &&
            (asOf == null || partialAsOf.compareTo(asOf) > 0)) {
          asOf = partialAsOf;
        }
      } on Object catch (e) {
        if (!isolateBatchFailures) rethrow;
        final reason = _batchFailureReason(e);
        for (final original in batch) {
          errors[original] = reason;
        }
      }
    }
    return QuoteFetchResult(
      asOf: asOf,
      quotes: quotes,
      errors: errors,
      latencyMs: hasLatency ? latency : null,
    );
  }

  /// 归一化单批请求失败的错误原因，写入失败批次的每个 symbol。
  String _batchFailureReason(Object error) {
    if (error is QuoteGatewayException && error.statusCode != null) {
      return 'request_failed_${error.statusCode}';
    }
    return 'request_failed';
  }

  Future<QuoteFetchResult> _fetchBatch(List<String> batch) async {
    final text = await _httpGet(config.quotesUri(batch), _headers());
    final Object? decoded;
    try {
      decoded = jsonDecode(text);
    } on FormatException {
      throw const QuoteGatewayException.fromCore(
        CoreError(CoreErrorCode.quoteResponseNotJsonObject),
      );
    }
    if (decoded is! Map<String, dynamic>) {
      throw const QuoteGatewayException.fromCore(
        CoreError(CoreErrorCode.quoteResponseNotJsonObject),
      );
    }
    final quotes = <String, GatewayQuote>{};
    final errors = <String, String>{};
    String? symbolOf(Object? item) {
      if (item is! Map) return null;
      final raw = item['symbol'];
      if (raw is! String) return null;
      final symbol = raw.trim();
      return symbol.isEmpty ? null : symbol;
    }

    final rawQuotes = decoded['quotes'];
    if (rawQuotes is List) {
      for (final item in rawQuotes) {
        if (item is! Map) continue;
        final map = Map<String, dynamic>.from(item);
        try {
          final quote = GatewayQuote.fromJson(map);
          quotes[quote.symbol] = quote;
        } on Object {
          // 单个坏数据只影响该证券，不拖垮整批。
          final symbol = symbolOf(item);
          if (symbol != null) errors[symbol] = 'parse_error';
        }
      }
    }
    final rawErrors = decoded['errors'];
    if (rawErrors is List) {
      for (final item in rawErrors) {
        final symbol = symbolOf(item);
        if (symbol == null) continue;
        final rawReason = (item as Map)['reason'];
        final reason = rawReason is String ? rawReason.trim() : 'unknown';
        errors[symbol] = reason.isEmpty ? 'unknown' : reason;
      }
    }
    final meta = decoded['meta'];
    final rawLatency = meta is Map ? meta['latencyMs'] : null;
    final latency = rawLatency is num ? rawLatency.toInt() : null;
    final rawAsOf = decoded['asOf'];
    final asOf = rawAsOf is String ? rawAsOf.trim() : '';
    return QuoteFetchResult(
      asOf: asOf.isEmpty ? null : asOf,
      quotes: quotes,
      errors: errors,
      latencyMs: latency,
    );
  }

  Map<String, String> _headers() => {
    HttpHeaders.acceptHeader: 'application/json',
    if (config.apiKey.isNotEmpty) 'X-Quote-Key': config.apiKey,
  };

  static QuoteHttpGetter _defaultGetter(QuoteGatewayConfig config) =>
      (uri, headers) => _httpGetText(config, uri, headers);

  static Future<String> _httpGetText(
    QuoteGatewayConfig config,
    Uri uri,
    Map<String, String> headers,
  ) async {
    final timeout = Duration(milliseconds: config.timeoutMs);
    final client = HttpClient()..connectionTimeout = timeout;
    try {
      final request = await client.getUrl(uri).timeout(timeout);
      request.headers.set(
        HttpHeaders.userAgentHeader,
        'MasterBean-Quote-Gateway/1',
      );
      headers.forEach(request.headers.set);
      final response = await request.close().timeout(timeout);
      final text = await response
          .transform(utf8.decoder)
          .join()
          .timeout(timeout);
      if (response.statusCode < 200 || response.statusCode >= 300) {
        var error = const CoreError(CoreErrorCode.quoteGatewayRequestFailed);
        try {
          final decoded = jsonDecode(text);
          if (decoded is Map) {
            final body = decoded['error'];
            final detail = body is Map ? body['message'] : null;
            if (detail is String && detail.trim().isNotEmpty) {
              error = CoreError(
                CoreErrorCode.quoteGatewayRequestFailedWithDetail,
                {'detail': detail.trim()},
              );
            }
          }
        } on Object {
          // 错误响应不是 JSON 时，仍保留状态码。
        }
        throw QuoteGatewayException.fromCore(
          error,
          statusCode: response.statusCode,
        );
      }
      return text;
    } finally {
      client.close(force: true);
    }
  }
}
