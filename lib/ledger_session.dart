import 'dart:convert';
import 'dart:io';

import 'package:master_bean_core/master_bean_core.dart';

import 'ledger_controller.dart';

/// 上次使用的账本位置。
///
/// 桌面端使用本地 [path]；Android SAF 账本使用 [uri]（系统会保留可持久化的
/// 文件访问授权）；iOS 原地账本使用 [iosBookmark]（security-scoped bookmark）。
/// 都为空表示当前没有可恢复的账本。
class LastLedgerLocation {
  final String? path;
  final Uri? uri;
  final String? iosBookmark;
  final String? displayName;

  const LastLedgerLocation({
    this.path,
    this.uri,
    this.iosBookmark,
    this.displayName,
  });

  bool get isEmpty => path == null && uri == null && iosBookmark == null;

  factory LastLedgerLocation.fromJson(Map<String, dynamic> json) {
    final rawPath = json['path'];
    final rawUri = json['uri'];
    final rawBookmark = json['iosBookmark'];
    final rawName = json['displayName'];
    final path = rawPath is String && rawPath.isNotEmpty ? rawPath : null;
    final uri = rawUri is String && rawUri.isNotEmpty
        ? Uri.tryParse(rawUri)
        : null;
    final iosBookmark = rawBookmark is String && rawBookmark.isNotEmpty
        ? rawBookmark
        : null;
    final displayName = rawName is String && rawName.trim().isNotEmpty
        ? rawName.trim()
        : null;
    return LastLedgerLocation(
      path: path,
      uri: uri,
      iosBookmark: iosBookmark,
      displayName: displayName,
    );
  }

  Map<String, dynamic> toJson() => {
    'version': 1,
    if (path != null) 'path': path,
    if (uri != null) 'uri': uri.toString(),
    if (iosBookmark != null) 'iosBookmark': iosBookmark,
    if (displayName != null) 'displayName': displayName,
  };

  /// 从当前控制器状态生成位置快照。
  factory LastLedgerLocation.fromController(LedgerController controller) {
    return LastLedgerLocation(
      path: controller.filePath,
      uri: controller.contentUri,
      iosBookmark: controller.iosBookmark,
      displayName: controller.displayName,
    );
  }

  /// 两个位置是否指向同一个账本目标。
  bool hasSameTarget(LastLedgerLocation other) =>
      path == other.path &&
      uri == other.uri &&
      iosBookmark == other.iosBookmark &&
      displayName == other.displayName;
}

/// 上次账本状态的本地存储。
///
/// 默认文件：`$HOME/.master_bean/last_ledger.json`
/// （Windows 为 `%USERPROFILE%\.master_bean\last_ledger.json`）；
/// 移动端由 GUI 通过 [pathOverride] 指向应用文档目录。
class LastLedgerStore {
  final File file;

  LastLedgerStore({File? file, String? path})
    : file = file ?? File(path ?? defaultPath());

  /// 移动端（Android/iOS）由 GUI 用 path_provider 设置覆盖路径。
  static String? pathOverride;

  static String defaultPath() {
    final override = pathOverride;
    if (override != null) return override;
    final home =
        Platform.environment['HOME'] ??
        Platform.environment['USERPROFILE'] ??
        '.';
    return '$home/.master_bean/last_ledger.json';
  }

  /// 读取上次账本；文件不存在或损坏时返回空位置。
  LastLedgerLocation load() {
    if (!file.existsSync()) return const LastLedgerLocation();
    try {
      final decoded = jsonDecode(file.readAsStringSync());
      if (decoded is! Map<String, dynamic>) {
        return const LastLedgerLocation();
      }
      return LastLedgerLocation.fromJson(decoded);
    } on Object catch (e, st) {
      AppLogger.instance.error(
        'ledger.session_load_failed',
        e,
        data: {'path': file.path},
        stackTrace: st,
      );
      return const LastLedgerLocation();
    }
  }

  /// 保存上次账本；写入失败只记日志，不影响记账主流程。
  void save(LastLedgerLocation location) {
    try {
      file.parent.createSync(recursive: true);
      file.writeAsStringSync(
        '${const JsonEncoder.withIndent('  ').convert(location.toJson())}\n',
        flush: true,
      );
    } on Object catch (e, st) {
      AppLogger.instance.error(
        'ledger.session_save_failed',
        e,
        data: {'path': file.path},
        stackTrace: st,
      );
    }
  }
}

/// 读取 URI 账本的平台适配器；返回账本文本与显示名。
typedef LedgerUriReader = Future<({String text, String name})> Function(
  Uri uri,
);

/// 读取 iOS 书签账本的平台适配器；返回账本文本、显示名与（可能刷新的）书签。
typedef LedgerBookmarkReader =
    Future<({String text, String name, String bookmark})> Function(
      String bookmark,
    );

/// 账本会话：记住当前账本位置，并在下次启动时自动恢复。
class LedgerSession {
  final LedgerController controller;
  final LastLedgerStore store;
  final LedgerUriReader? readUri;
  final LedgerBookmarkReader? readBookmark;

  LastLedgerLocation _lastLocation = const LastLedgerLocation();

  LedgerSession({
    required this.controller,
    required this.store,
    this.readUri,
    this.readBookmark,
  }) {
    controller.addListener(_handleControllerChanged);
  }

  void _handleControllerChanged() {
    final location = LastLedgerLocation.fromController(controller);
    if (location.hasSameTarget(_lastLocation)) return;
    store.save(location);
    _lastLocation = location;
  }

  /// 尝试恢复上次账本；返回 null 表示成功，否则返回失败原因。
  Future<Object?> restore() async {
    final location = store.load();
    _lastLocation = location;
    if (location.isEmpty) return null;

    try {
      final path = location.path;
      if (path != null) {
        controller.open(path);
        return null;
      }

      final uri = location.uri;
      if (uri != null) {
        final reader = readUri;
        if (reader == null) {
          throw CodedUnsupportedError(
            const CoreError(CoreErrorCode.unsupportedUriLedgerRestore),
          );
        }
        final document = await reader(uri);
        controller.openText(
          document.text,
          null,
          uri: uri,
          name: document.name.isNotEmpty ? document.name : location.displayName,
        );
        return null;
      }

      final bookmark = location.iosBookmark;
      if (bookmark == null) return null;
      final reader = readBookmark;
      if (reader == null) {
        throw CodedUnsupportedError(
          const CoreError(CoreErrorCode.unsupportedIosBookmarkLedgerRestore),
        );
      }
      final document = await reader(bookmark);
      controller.openText(
        document.text,
        null,
        iosBookmark: document.bookmark.isNotEmpty
            ? document.bookmark
            : bookmark,
        name: document.name.isNotEmpty ? document.name : location.displayName,
      );
      return null;
    } on Object catch (e, st) {
      controller.logger.error(
        'ledger.restore_failed',
        e,
        data: {
          'path': location.path,
          'uri': location.uri?.toString(),
          'hasIosBookmark': location.iosBookmark != null,
        },
        stackTrace: st,
      );
      return e;
    }
  }

  void dispose() {
    controller.removeListener(_handleControllerChanged);
  }
}
