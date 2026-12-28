import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:master_bean_core/master_bean_core.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:pub_semver/pub_semver.dart';

/// 保留 [HttpException] 类型兼容性的结构化异常。
class CodedHttpException extends HttpException implements CoreStructuredError {
  @override
  final CoreError coreError;

  CodedHttpException(CoreError error, {super.uri})
    : coreError = error,
      super(error.zhMessage);

  @override
  String messageIn(DataLanguage language) => coreError.messageIn(language);
}

/// GitHub Release 中供更新提示使用的信息。
class AppRelease {
  final String tagName;
  final String title;
  final String notes;
  final Uri url;

  const AppRelease({
    required this.tagName,
    required this.title,
    required this.notes,
    required this.url,
  });
}

/// 一次检查发现的可用更新。
class UpdateCheckResult {
  final String currentVersion;
  final AppRelease release;

  const UpdateCheckResult({
    required this.currentVersion,
    required this.release,
  });
}

typedef HttpTextGetter = Future<String> Function(Uri uri);

/// 从 GitHub Releases 获取最新正式版，并与当前应用版本比较。
///
/// 网络请求和版本解析失败会向调用方抛出异常，由 UI 决定静默降级；
/// 测试可注入 [currentVersion] 与 [httpGet]，避免访问平台和网络。
class AppUpdateChecker {
  static final Uri defaultEndpoint = Uri.https(
    'api.github.com',
    '/repos/menglingjie/master-bean/releases/latest',
  );

  static final Uri releasesPage = Uri.https(
    'github.com',
    '/menglingjie/master-bean/releases',
  );

  /// 为空时通过 package_info_plus 读取打包后的真实版本号。
  final String? currentVersion;
  final Uri endpoint;
  final HttpTextGetter _httpGet;

  AppUpdateChecker({
    this.currentVersion,
    Uri? endpoint,
    HttpTextGetter? httpGet,
  }) : endpoint = endpoint ?? defaultEndpoint,
       _httpGet = httpGet ?? _httpGetText;

  /// 有新版本时返回更新信息；已是最新版或服务端版本更旧时返回 null。
  Future<UpdateCheckResult?> check() async {
    var current = currentVersion?.trim() ?? '';
    if (current.isEmpty) {
      current = (await PackageInfo.fromPlatform()).version.trim();
    }
    final currentSemver = _parseVersion(current);
    final decoded = jsonDecode(await _httpGet(endpoint));
    if (decoded is! Map<String, dynamic>) {
      throw CodedFormatException(
        const CoreError(CoreErrorCode.githubReleaseNotJsonObject),
      );
    }

    final rawTagName = decoded['tag_name'];
    final tagName = rawTagName is String ? rawTagName.trim() : '';
    if (tagName.isEmpty) {
      throw CodedFormatException(
        const CoreError(CoreErrorCode.githubReleaseMissingTagName),
      );
    }
    final latestSemver = _parseVersion(tagName);
    if (latestSemver.compareTo(currentSemver) <= 0) return null;

    final rawUrl = decoded['html_url'];
    final urlText = rawUrl is String ? rawUrl.trim() : '';
    final parsedUrl = Uri.tryParse(urlText);
    final url =
        parsedUrl != null &&
            parsedUrl.scheme == 'https' &&
            parsedUrl.hasAuthority
        ? parsedUrl
        : releasesPage;
    final rawTitle = decoded['name'];
    final title = rawTitle is String ? rawTitle.trim() : '';
    final rawBody = decoded['body'];
    return UpdateCheckResult(
      currentVersion: current,
      release: AppRelease(
        tagName: tagName,
        title: title.isEmpty ? tagName : title,
        notes: rawBody is String ? rawBody.trim() : '',
        url: url,
      ),
    );
  }

  static Version _parseVersion(String value) {
    final trimmed = value.trim();
    final normalized =
        trimmed.length > 1 &&
            (trimmed.startsWith('v') || trimmed.startsWith('V'))
        ? trimmed.substring(1)
        : trimmed;
    return Version.parse(normalized);
  }

  static Future<String> _httpGetText(Uri uri) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 10);
    try {
      final request = await client
          .getUrl(uri)
          .timeout(const Duration(seconds: 10));
      request.headers.set(
        HttpHeaders.acceptHeader,
        'application/vnd.github+json',
      );
      request.headers.set(
        HttpHeaders.userAgentHeader,
        'MasterBean-Update-Checker',
      );
      request.headers.set('X-GitHub-Api-Version', '2022-11-28');
      final response = await request.close().timeout(
        const Duration(seconds: 10),
      );
      final text = await response
          .transform(utf8.decoder)
          .join()
          .timeout(const Duration(seconds: 10));
      if (response.statusCode != HttpStatus.ok) {
        throw CodedHttpException(
          CoreError(CoreErrorCode.githubReleaseRequestFailed, {
            'statusCode': response.statusCode,
          }),
          uri: uri,
        );
      }
      return text;
    } finally {
      client.close(force: true);
    }
  }
}
