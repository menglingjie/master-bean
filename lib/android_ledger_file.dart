import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:master_bean_core/master_bean_core.dart';

/// Android SAF 账本文档：content:// URI、显示名与解码后的文本。
class AndroidLedgerFile {
  const AndroidLedgerFile({
    required this.uri,
    required this.name,
    required this.text,
  });

  final Uri uri;
  final String name;
  final String text;
}

/// 通过原生通道读写 Android SAF 文档。
///
/// file_picker 默认把选中的文件复制到应用缓存并返回缓存路径，直接写该路径
/// 只会改缓存副本，原文件（content://）不会变化。这里用 ACTION_OPEN_DOCUMENT
/// 申请可持久化的读写授权，所有保存都写回用户选中的原文档。
class AndroidLedgerFileChannel {
  const AndroidLedgerFileChannel();

  static const _channel = MethodChannel(
    'io.github.menglingjie.master_bean/ledger_file',
  );

  /// 让用户选择一个账本并读取内容；取消时返回 null。
  Future<AndroidLedgerFile?> open() async {
    final map = await _channel.invokeMapMethod<String, Object?>('open');
    if (map == null) return null;
    return _decodeFile(map);
  }

  /// 读取已获持久授权的 content:// 文档（启动时恢复上次账本用）。
  Future<AndroidLedgerFile> read(Uri uri) async {
    final map = await _channel.invokeMapMethod<String, Object?>('read', {
      'uri': uri.toString(),
    });
    if (map == null) {
      throw CodedStateError(
        const CoreError(CoreErrorCode.androidFileNoContent),
      );
    }
    return _decodeFile(map);
  }

  /// 弹出系统“新建文档”对话框，写入内容并返回新位置；取消时返回 null。
  Future<AndroidLedgerFile?> saveAs({
    required String fileName,
    required String text,
  }) async {
    final map = await _channel.invokeMapMethod<String, Object?>('saveAs', {
      'fileName': fileName,
      'bytes': Uint8List.fromList(utf8.encode(text)),
    });
    if (map == null) return null;
    final target = _decodeTarget(map);
    return AndroidLedgerFile(uri: target.uri, name: target.name, text: '');
  }

  /// 覆盖写入已打开的 content:// 文档。
  Future<void> write(Uri uri, String text) async {
    await _channel.invokeMethod<void>('write', {
      'uri': uri.toString(),
      'bytes': Uint8List.fromList(utf8.encode(text)),
    });
  }

  static AndroidLedgerFile _decodeFile(Map<String, Object?> map) {
    final target = _decodeTarget(map);
    final bytes = map['bytes'];
    if (bytes is! Uint8List) {
      throw CodedStateError(
        const CoreError(CoreErrorCode.androidFileNoContent),
      );
    }
    return AndroidLedgerFile(
      uri: target.uri,
      name: target.name,
      text: utf8.decode(bytes),
    );
  }

  static ({Uri uri, String name}) _decodeTarget(Map<String, Object?> map) {
    final uri = map['uri'];
    final name = map['name'];
    if (uri is! String || name is! String) {
      throw CodedStateError(
        const CoreError(CoreErrorCode.androidFileIncompleteLocation),
      );
    }
    return (uri: Uri.parse(uri), name: name);
  }
}
