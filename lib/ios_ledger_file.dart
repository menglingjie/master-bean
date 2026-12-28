import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:master_bean_core/master_bean_core.dart';

/// iOS 原地账本文档：安全作用域书签、显示名与解码后的文本。
class IosLedgerFile {
  const IosLedgerFile({
    required this.bookmark,
    required this.name,
    required this.text,
  });

  final String bookmark;
  final String name;
  final String text;
}

/// 通过原生通道读写 iOS 文档（open-in-place）。
///
/// file_picker 在 iOS 默认 `asCopy: true`，选中的文件会被复制到应用临时目录，
/// 写入该副本不会更新原文件。这里使用 UIDocumentPicker 原地打开并保存
/// security-scoped bookmark，所有读写都针对用户选中的原文档（如 Working Copy
/// 仓库中的账本），便于通过 Git 同步。
class IosLedgerFileChannel {
  const IosLedgerFileChannel();

  static const _channel = MethodChannel(
    'io.github.menglingjie.master_bean/ledger_file',
  );

  /// 让用户原地选择一个账本并读取内容；取消时返回 null。
  Future<IosLedgerFile?> open() async {
    final map = await _channel.invokeMapMethod<String, Object?>('open');
    if (map == null) return null;
    return _decodeFile(map);
  }

  /// 通过书签重新读取文档（启动恢复、回前台刷新用），可能返回刷新后的书签。
  Future<IosLedgerFile> read(String bookmark) async {
    final map = await _channel.invokeMapMethod<String, Object?>('read', {
      'bookmark': bookmark,
    });
    if (map == null) {
      throw CodedStateError(const CoreError(CoreErrorCode.iosFileNoContent));
    }
    return _decodeFile(map);
  }

  /// 弹出系统导出对话框保存新文档，返回新位置书签；取消时返回 null。
  Future<IosLedgerFile?> saveAs({
    required String fileName,
    required String text,
  }) async {
    final map = await _channel.invokeMapMethod<String, Object?>('saveAs', {
      'fileName': fileName,
      'bytes': Uint8List.fromList(utf8.encode(text)),
    });
    if (map == null) return null;
    final target = _decodeTarget(map);
    return IosLedgerFile(
      bookmark: target.bookmark,
      name: target.name,
      text: '',
    );
  }

  /// 把内容原地写回书签指向的文档。
  Future<void> write(String bookmark, String text) async {
    await _channel.invokeMethod<void>('write', {
      'bookmark': bookmark,
      'bytes': Uint8List.fromList(utf8.encode(text)),
    });
  }

  static IosLedgerFile _decodeFile(Map<String, Object?> map) {
    final target = _decodeTarget(map);
    final bytes = map['bytes'];
    if (bytes is! Uint8List) {
      throw CodedStateError(const CoreError(CoreErrorCode.iosFileNoContent));
    }
    return IosLedgerFile(
      bookmark: target.bookmark,
      name: target.name,
      text: utf8.decode(bytes),
    );
  }

  static ({String bookmark, String name}) _decodeTarget(
    Map<String, Object?> map,
  ) {
    final bookmark = map['bookmark'];
    final name = map['name'];
    if (bookmark is! String || bookmark.isEmpty || name is! String) {
      throw CodedStateError(
        const CoreError(CoreErrorCode.iosFileIncompleteLocation),
      );
    }
    return (bookmark: bookmark, name: name);
  }
}
