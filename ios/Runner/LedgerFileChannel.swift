import Flutter
import UIKit
import UniformTypeIdentifiers

/// iOS 账本文档的原地读写通道。
///
/// file_picker 在 iOS 默认 `asCopy=true`，选中的文件会被复制到应用临时目录，
/// 保存只会改副本，Working Copy 等文件提供方中的原文件不会变化。这里使用
/// UIDocumentPicker 原地打开，保存 security-scoped bookmark，并通过
/// NSFileCoordinator 读写原文档。
final class LedgerFileChannel: NSObject, UIDocumentPickerDelegate {
  private static let channelName = "io.github.menglingjie.master_bean/ledger_file"
  private static let defaultFileName = "main.bean"

  private enum PendingKind {
    case open
    case saveAs
  }

  private let channel: FlutterMethodChannel
  private var pendingKind: PendingKind?
  private var pendingResult: FlutterResult?
  private var pendingExportDirectory: URL?

  init(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(
      name: Self.channelName,
      binaryMessenger: messenger
    )
    super.init()
    channel.setMethodCallHandler { [weak self] call, result in
      self?.handle(call, result: result)
    }
  }

  private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "open":
      presentOpenPicker(result: result)
    case "read":
      readBookmark(call.arguments, result: result)
    case "saveAs":
      presentSavePicker(call.arguments, result: result)
    case "write":
      writeBookmark(call.arguments, result: result)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func arguments(_ raw: Any?) -> [String: Any] {
    return raw as? [String: Any] ?? [:]
  }

  private func presentOpenPicker(result: @escaping FlutterResult) {
    guard pendingResult == nil else {
      result(FlutterError(code: "busy", message: "已有文件选择正在进行", details: nil))
      return
    }
    guard let presenter = topViewController() else {
      result(FlutterError(code: "unavailable", message: "无法展示文件选择器", details: nil))
      return
    }
    let picker = UIDocumentPickerViewController(
      forOpeningContentTypes: [.data],
      asCopy: false
    )
    picker.delegate = self
    picker.allowsMultipleSelection = false
    pendingKind = .open
    pendingResult = result
    presenter.present(picker, animated: true)
  }

  private func presentSavePicker(_ rawArguments: Any?, result: @escaping FlutterResult) {
    guard pendingResult == nil else {
      result(FlutterError(code: "busy", message: "已有文件选择正在进行", details: nil))
      return
    }
    let args = arguments(rawArguments)
    guard let typedData = args["bytes"] as? FlutterStandardTypedData else {
      result(FlutterError(code: "bad_args", message: "缺少要保存的内容", details: nil))
      return
    }
    guard let presenter = topViewController() else {
      result(FlutterError(code: "unavailable", message: "无法展示文件选择器", details: nil))
      return
    }
    let requestedName = (args["fileName"] as? String) ?? Self.defaultFileName
    let fileName = sanitizedFileName(requestedName)
    let tempDirectory = FileManager.default.temporaryDirectory
      .appendingPathComponent("master-bean-export-\(UUID().uuidString)", isDirectory: true)
    let tempFile = tempDirectory.appendingPathComponent(fileName)
    do {
      try FileManager.default.createDirectory(
        at: tempDirectory,
        withIntermediateDirectories: true
      )
      try typedData.data.write(to: tempFile, options: .atomic)
    } catch {
      try? FileManager.default.removeItem(at: tempDirectory)
      result(FlutterError(code: "save_failed", message: error.localizedDescription, details: nil))
      return
    }
    let picker = UIDocumentPickerViewController(forExporting: [tempFile], asCopy: true)
    picker.delegate = self
    pendingKind = .saveAs
    pendingResult = result
    pendingExportDirectory = tempDirectory
    presenter.present(picker, animated: true)
  }

  private func readBookmark(_ rawArguments: Any?, result: @escaping FlutterResult) {
    let args = arguments(rawArguments)
    guard
      let bookmarkString = args["bookmark"] as? String,
      let bookmarkData = Data(base64Encoded: bookmarkString)
    else {
      result(FlutterError(code: "bad_args", message: "缺少书签", details: nil))
      return
    }
    do {
      result(try readDocument(bookmarkData: bookmarkData))
    } catch {
      result(FlutterError(code: "read_failed", message: error.localizedDescription, details: nil))
    }
  }

  private func writeBookmark(_ rawArguments: Any?, result: @escaping FlutterResult) {
    let args = arguments(rawArguments)
    guard
      let bookmarkString = args["bookmark"] as? String,
      let bookmarkData = Data(base64Encoded: bookmarkString),
      let typedData = args["bytes"] as? FlutterStandardTypedData
    else {
      result(FlutterError(code: "bad_args", message: "缺少书签或内容", details: nil))
      return
    }
    do {
      try writeDocument(bookmarkData: bookmarkData, data: typedData.data)
      result(nil)
    } catch {
      result(FlutterError(code: "write_failed", message: error.localizedDescription, details: nil))
    }
  }

  private func readDocument(bookmarkData: Data) throws -> [String: Any] {
    var isStale = false
    let url = try URL(
      resolvingBookmarkData: bookmarkData,
      options: [],
      relativeTo: nil,
      bookmarkDataIsStale: &isStale
    )
    let didStart = url.startAccessingSecurityScopedResource()
    defer {
      if didStart {
        url.stopAccessingSecurityScopedResource()
      }
    }
    let data = try coordinatedRead(url)
    let bookmark = isStale ? try makeBookmark(url) : bookmarkData
    return [
      "bookmark": bookmark.base64EncodedString(),
      "name": displayName(for: url),
      "bytes": FlutterStandardTypedData(bytes: data),
    ]
  }

  private func writeDocument(bookmarkData: Data, data: Data) throws {
    var isStale = false
    let url = try URL(
      resolvingBookmarkData: bookmarkData,
      options: [],
      relativeTo: nil,
      bookmarkDataIsStale: &isStale
    )
    let didStart = url.startAccessingSecurityScopedResource()
    defer {
      if didStart {
        url.stopAccessingSecurityScopedResource()
      }
    }
    try coordinatedWrite(url, data: data)
  }

  private func openDocument(at url: URL) throws -> [String: Any] {
    let didStart = url.startAccessingSecurityScopedResource()
    defer {
      if didStart {
        url.stopAccessingSecurityScopedResource()
      }
    }
    let data = try coordinatedRead(url)
    let bookmark = try makeBookmark(url)
    return [
      "bookmark": bookmark.base64EncodedString(),
      "name": displayName(for: url),
      "bytes": FlutterStandardTypedData(bytes: data),
    ]
  }

  private func bookmarkPayload(for url: URL) throws -> [String: Any] {
    let didStart = url.startAccessingSecurityScopedResource()
    defer {
      if didStart {
        url.stopAccessingSecurityScopedResource()
      }
    }
    let bookmark = try makeBookmark(url)
    return [
      "bookmark": bookmark.base64EncodedString(),
      "name": displayName(for: url),
    ]
  }

  private func makeBookmark(_ url: URL) throws -> Data {
    return try url.bookmarkData(
      options: .minimalBookmark,
      includingResourceValuesForKeys: nil,
      relativeTo: nil
    )
  }

  private func coordinatedRead(_ url: URL) throws -> Data {
    let coordinator = NSFileCoordinator(filePresenter: nil)
    var coordinatorError: NSError?
    var readError: Error?
    var data: Data?
    coordinator.coordinate(
      readingItemAt: url,
      options: [],
      error: &coordinatorError
    ) { readURL in
      do {
        data = try Data(contentsOf: readURL)
      } catch {
        readError = error
      }
    }
    if let coordinatorError = coordinatorError {
      throw coordinatorError
    }
    if let readError = readError {
      throw readError
    }
    guard let data = data else {
      throw NSError(
        domain: "MasterBean",
        code: 1,
        userInfo: [NSLocalizedDescriptionKey: "无法读取所选文件"]
      )
    }
    return data
  }

  private func coordinatedWrite(_ url: URL, data: Data) throws {
    let coordinator = NSFileCoordinator(filePresenter: nil)
    var coordinatorError: NSError?
    var writeError: Error?
    coordinator.coordinate(
      writingItemAt: url,
      options: .forReplacing,
      error: &coordinatorError
    ) { writeURL in
      do {
        try data.write(to: writeURL, options: .atomic)
      } catch {
        writeError = error
      }
    }
    if let coordinatorError = coordinatorError {
      throw coordinatorError
    }
    if let writeError = writeError {
      throw writeError
    }
  }

  private func displayName(for url: URL) -> String {
    let name = url.lastPathComponent
    return name.isEmpty ? Self.defaultFileName : name
  }

  private func sanitizedFileName(_ name: String) -> String {
    let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
    if trimmed.isEmpty {
      return Self.defaultFileName
    }
    let last = URL(fileURLWithPath: trimmed).lastPathComponent
    return last.isEmpty ? Self.defaultFileName : last
  }

  private func topViewController() -> UIViewController? {
    let windows = UIApplication.shared.connectedScenes
      .compactMap { $0 as? UIWindowScene }
      .flatMap { $0.windows }
    let window = windows.first { $0.isKeyWindow } ?? windows.first
    var controller = window?.rootViewController
    while let presented = controller?.presentedViewController {
      controller = presented
    }
    return controller
  }

  func documentPicker(
    _ controller: UIDocumentPickerViewController,
    didPickDocumentsAt urls: [URL]
  ) {
    guard let kind = pendingKind, let result = pendingResult else {
      return
    }
    let exportDirectory = pendingExportDirectory
    pendingKind = nil
    pendingResult = nil
    pendingExportDirectory = nil
    defer {
      if let exportDirectory = exportDirectory {
        try? FileManager.default.removeItem(at: exportDirectory)
      }
    }
    guard let url = urls.first else {
      result(nil)
      return
    }
    switch kind {
    case .open:
      do {
        result(try openDocument(at: url))
      } catch {
        result(FlutterError(code: "read_failed", message: error.localizedDescription, details: nil))
      }
    case .saveAs:
      do {
        result(try bookmarkPayload(for: url))
      } catch {
        result(FlutterError(code: "save_failed", message: error.localizedDescription, details: nil))
      }
    }
  }

  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
    let result = pendingResult
    let exportDirectory = pendingExportDirectory
    pendingKind = nil
    pendingResult = nil
    pendingExportDirectory = nil
    if let exportDirectory = exportDirectory {
      try? FileManager.default.removeItem(at: exportDirectory)
    }
    result?(nil)
  }
}
