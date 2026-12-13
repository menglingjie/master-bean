import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'decimal.dart';

/// 行情网关配置（可选）。
///
/// 独立文件 `~/.master_bean/quotes.json`，避免被 LLM 配置覆盖写盘。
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

  factory QuoteGatewayConfig.fromJson(Map<String, dynamic> json) =>
      QuoteGatewayConfig(
        enabled: json['enabled'] == true,
        endpoint: (json['endpoint'] as String? ?? '').trim(),
        apiKey: (json['apiKey'] as String? ?? '').trim(),
        timeoutMs: (json['timeoutMs'] as num?)?.toInt() ?? 8000,
      );

  Map<String, dynamic> toJson() => {
    'enabled': enabled,
    'endpoint': endpoint,
    if (apiKey.isNotEmpty) 'apiKey': apiKey,
    'timeoutMs': timeoutMs,
  };

  /// 移动端（Android/iOS）由 GUI 用 path_provider 设置覆盖路径。
  static String? configPathOverride;

  static String defaultConfigPath() {
    final override = configPathOverride;
    if (override != null) return override;
    final home =
        Platform.environment['HOME'] ?? Platform.environment['USERPROFILE'] ?? '.';
    return '$home/.master_bean/quotes.json';
  }

  /// 读取配置；文件不存在或损坏时返回默认（关闭）。
  static QuoteGatewayConfig load({String? path}) {
    final file = File(path ?? defaultConfigPath());
    if (!file.existsSync()) return const QuoteGatewayConfig();
    try {
      return QuoteGatewayConfig.fromJson(
        jsonDecode(file.readAsStringSync()) as Map<String, dynamic>,
      );
    } on Object {
      return const QuoteGatewayConfig();
    }
  }

  void save({String? path}) {
    final file = File(path ?? defaultConfigPath());
    file.createSync(recursive: true);
    file.writeAsStringSync(
      '${const JsonEncoder.withIndent('  ').convert(toJson())}\n',
    );
  }

  String get normalizedEndpoint => endpoint.trim().replaceAll(RegExp(r'/+$'), '');

  Uri quotesUri(Iterable<String> symbols) {
    if (!isConfigured) {
      throw const QuoteGatewayException('行情网关未配置或已关闭');
    }
    return Uri.parse('$normalizedEndpoint/v1/quotes').replace(
      queryParameters: {'symbols': symbols.join(',')},
    );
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
      throw const FormatException('quote 缺少 symbol/price/currency');
    }
    if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(date)) {
      throw FormatException('quote 日期非法: $date');
    }
    final price = Decimal.parse(priceText);
    if (price.compareTo(Decimal.fromInt(0)) <= 0) {
      throw FormatException('quote 价格必须大于零: $priceText');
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

final class QuoteGatewayException implements Exception {
  final String message;
  final int? statusCode;

  const QuoteGatewayException(this.message, {this.statusCode});

  @override
  String toString() =>
      statusCode == null ? message : '$message (HTTP $statusCode)';
}

typedef QuoteHttpGetter =
    Future<String> Function(Uri uri, Map<String, String> headers);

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
      throw const QuoteGatewayException('行情网关未配置或已关闭');
    }
    final quotes = <String, GatewayQuote>{};
    final errors = <String, String>{};
    String? asOf;
    var latency = 0;
    var hasLatency = false;
    for (var i = 0; i < list.length; i += batchSize) {
      final end = i + batchSize > list.length ? list.length : i + batchSize;
      final partial = await _fetchBatch(list.sublist(i, end));
      quotes.addAll(partial.quotes);
      errors.addAll(partial.errors);
      if (partial.latencyMs != null) {
        latency += partial.latencyMs!;
        hasLatency = true;
      }
      final partialAsOf = partial.asOf;
      if (partialAsOf != null &&
          (asOf == null || partialAsOf.compareTo(asOf) > 0)) {
        asOf = partialAsOf;
      }
    }
    return QuoteFetchResult(
      asOf: asOf,
      quotes: quotes,
      errors: errors,
      latencyMs: hasLatency ? latency : null,
    );
  }

  Future<QuoteFetchResult> _fetchBatch(List<String> batch) async {
    final text = await _httpGet(config.quotesUri(batch), _headers());
    final decoded = jsonDecode(text);
    if (decoded is! Map<String, dynamic>) {
      throw const QuoteGatewayException('行情网关响应不是 JSON 对象');
    }
    final quotes = <String, GatewayQuote>{};
    final errors = <String, String>{};
    final rawQuotes = decoded['quotes'];
    if (rawQuotes is List) {
      for (final item in rawQuotes) {
        if (item is! Map<String, dynamic>) continue;
        try {
          final quote = GatewayQuote.fromJson(item);
          quotes[quote.symbol] = quote;
        } on Object {
          // 单个坏数据只影响该证券，不拖垮整批。
          final symbol = (item['symbol'] as String? ?? '').trim();
          if (symbol.isNotEmpty) errors[symbol] = 'parse_error';
        }
      }
    }
    final rawErrors = decoded['errors'];
    if (rawErrors is List) {
      for (final item in rawErrors) {
        if (item is! Map<String, dynamic>) continue;
        final symbol = (item['symbol'] as String? ?? '').trim();
        if (symbol.isEmpty) continue;
        errors[symbol] = (item['reason'] as String? ?? 'unknown').trim();
      }
    }
    final meta = decoded['meta'];
    final latency = meta is Map<String, dynamic>
        ? (meta['latencyMs'] as num?)?.toInt()
        : null;
    final asOf = (decoded['asOf'] as String? ?? '').trim();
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
        throw QuoteGatewayException(
          '行情网关请求失败',
          statusCode: response.statusCode,
        );
      }
      return text;
    } finally {
      client.close(force: true);
    }
  }
}
