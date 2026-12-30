import FileProvider
import Foundation

/// Why a step on the folder failed. The codes are those of `AutoExportError`
/// in Dart.
enum AutoExportFolderError: String, Error {
  case accessLost = "access_lost"
  case folderMissing = "folder_missing"
  case storageFull = "storage_full"
  case noFolderPicker = "no_folder_picker"
  case unsupportedFolder = "unsupported_folder"
  case writeFailed = "write_failed"

  init(_ error: Error) {
    if let known = error as? AutoExportFolderError {
      self = known
    } else if error.isStorageFull {
      self = .storageFull
    } else if error.isAccessGone {
      self = .accessLost
    } else {
      self = .writeFailed
    }
  }
}

/// The folders the automatic export writes to (#1356): the user picks one in
/// the system's picker, and a security-scoped bookmark keeps the access to
/// that folder alone.
///
/// Dart knows a folder by a random id; the bookmark stays here, so that it
/// can be renewed without Dart storing anything new. The ids do not survive
/// removing the app, and neither do the settings that hold them.
///
/// Deliberately the same small steps as on Android (list, create, rename,
/// delete): the order that keeps the last good file safe lives in Dart
/// (`AutoExportFileWriter`). Only names Dart asks about are ever looked up.
///
/// Every method blocks and may take long, so none belongs on the main thread.
final class AutoExportFolderAccess {
  private let bookmarks: URL
  private let patience: TimeInterval
  private let accessors = OperationQueue()

  /// `patience` is how long another app, or a cloud folder that is offline,
  /// may hold up one step. Shorter than what Dart waits, so that a step Dart
  /// has given up on does not run later.
  init(bookmarks: URL, patience: TimeInterval = 90) {
    self.bookmarks = bookmarks
    self.patience = patience
  }

  // MARK: The folder

  /// Keeps the access to a folder the picker returned.
  func keep(_ folder: URL) throws -> (id: String, name: String) {
    guard folder.startAccessingSecurityScopedResource() else {
      throw AutoExportFolderError.accessLost
    }
    defer { folder.stopAccessingSecurityScopedResource() }
    guard let bookmark = try? folder.bookmarkData() else {
      throw AutoExportFolderError.unsupportedFolder
    }
    var directory = bookmarks
    try FileManager.default.createDirectory(
      at: directory,
      withIntermediateDirectories: true
    )
    // Like the settings that refer to them (see AppDelegate).
    var values = URLResourceValues()
    values.isExcludedFromBackup = true
    try? directory.setResourceValues(values)

    let id = UUID()
    try bookmark.write(to: bookmarkFile(id), options: .atomic)
    return (id.uuidString, displayName(folder))
  }

  /// Gives up the access `keep` kept. Files stay as they are.
  func release(_ id: String) throws {
    guard let id = UUID(uuidString: id) else { return }
    do {
      try FileManager.default.removeItem(at: bookmarkFile(id))
    } catch where error.isMissingFile {
      // Already given up.
    }
  }

  /// What the folder is called now: a bookmark follows a renamed folder.
  func name(_ id: String) throws -> String {
    try withFolder(id, displayName)
  }

  // MARK: Its files

  func list(_ id: String, names: [String]) throws -> [String] {
    try withFolder(id) { folder in
      let read = NSFileAccessIntent.readingIntent(
        with: folder,
        options: .immediatelyAvailableMetadataOnly
      )
      return try coordinate([read]) { _ in
        try names.filter { try self.exists(read.url.appendingPathComponent($0)) }
      }
    }
  }

  /// Fails rather than replacing a file, and returns once all of `bytes` is
  /// stored.
  func create(_ id: String, name: String, bytes: Data) throws {
    try withFolder(id) { folder in
      let write = NSFileAccessIntent.writingIntent(
        with: folder.appendingPathComponent(name),
        options: .forReplacing
      )
      try coordinate([write]) { _ in
        let descriptor = open(write.url.path, O_WRONLY | O_CREAT | O_EXCL, 0o644)
        guard descriptor >= 0 else { throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno)) }
        let file = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        do {
          try file.write(contentsOf: bytes)
          do {
            try file.synchronize()
          } catch where !error.isStorageFull {
            // Not every server or drive can do this. The check below still
            // has to pass.
          }
          try file.close()
          guard try Data(contentsOf: write.url) == bytes else {
            throw AutoExportFolderError.writeFailed
          }
        } catch {
          // Made a few lines up, so it is ours to remove. If this fails too,
          // Dart removes it by name before the next export.
          try? FileManager.default.removeItem(at: write.url)
          throw error
        }
      }
    }
  }

  /// Fails rather than replacing a file already called `target`.
  func rename(_ id: String, from source: String, to target: String) throws {
    try withFolder(id) { folder in
      let from = NSFileAccessIntent.writingIntent(
        with: folder.appendingPathComponent(source),
        options: .forMoving
      )
      let to = NSFileAccessIntent.writingIntent(
        with: folder.appendingPathComponent(target),
        options: .forReplacing
      )
      try coordinate([from, to]) { coordinator in
        guard try !self.exists(to.url) else { throw AutoExportFolderError.writeFailed }
        try FileManager.default.moveItem(at: from.url, to: to.url)
        coordinator.item(at: from.url, didMoveTo: to.url)
      }
    }
  }

  /// Does nothing when the file is not there.
  func delete(_ id: String, name: String) throws {
    try withFolder(id) { folder in
      let write = NSFileAccessIntent.writingIntent(
        with: folder.appendingPathComponent(name),
        options: .forDeleting
      )
      try coordinate([write]) { _ in
        guard try self.exists(write.url) else { return }
        try FileManager.default.removeItem(at: write.url)
      }
    }
  }

  // MARK: Helpers

  private func bookmarkFile(_ id: UUID) -> URL {
    bookmarks.appendingPathComponent(id.uuidString)
  }

  /// Runs `work` with the folder behind `id`, once it is certain that the app
  /// may use it and that it is still there.
  private func withFolder<T>(_ id: String, _ work: (URL) throws -> T) throws -> T {
    guard let id = UUID(uuidString: id) else { throw AutoExportFolderError.accessLost }
    let bookmark: Data
    do {
      bookmark = try Data(contentsOf: bookmarkFile(id))
    } catch where error.isMissingFile {
      throw AutoExportFolderError.accessLost
    }

    var isStale = false
    let folder: URL
    do {
      folder = try URL(
        resolvingBookmarkData: bookmark,
        options: [.withoutUI, .withoutImplicitStartAccessing],
        relativeTo: nil,
        bookmarkDataIsStale: &isStale
      )
    } catch where error.isMissingFile {
      throw AutoExportFolderError.folderMissing
    } catch where error.isBrokenBookmark {
      throw AutoExportFolderError.accessLost
    }

    guard folder.startAccessingSecurityScopedResource() else {
      throw AutoExportFolderError.accessLost
    }
    defer { folder.stopAccessingSecurityScopedResource() }
    // The bookmark also follows a folder that was deleted in Files, which
    // only moves it to Recently Deleted.
    guard !folder.pathComponents.contains(".Trash") else {
      throw AutoExportFolderError.folderMissing
    }
    do {
      let values = try folder.promisedItemResourceValues(forKeys: [.isDirectoryKey])
      guard values.isDirectory == true else { throw AutoExportFolderError.folderMissing }
    } catch where error.isMissingFile {
      throw AutoExportFolderError.folderMissing
    }

    // The old bookmark still worked just now, so failing to renew it is no
    // reason to fail the step.
    if isStale, let renewed = try? folder.bookmarkData() {
      try? renewed.write(to: bookmarkFile(id), options: .atomic)
    }
    return try work(folder)
  }

  /// Runs `work` while no other app, the one that syncs the folder included,
  /// reads or writes the files behind `intents`.
  private func coordinate<T>(
    _ intents: [NSFileAccessIntent],
    _ work: @escaping (NSFileCoordinator) throws -> T
  ) throws -> T {
    let coordinator = NSFileCoordinator()
    let done = DispatchSemaphore(value: 0)
    var outcome: Result<T, Error> = .failure(AutoExportFolderError.writeFailed)
    coordinator.coordinate(with: intents, queue: accessors) { error in
      outcome = Result {
        if let error = error { throw error }
        return try work(coordinator)
      }
      done.signal()
    }
    if done.wait(timeout: .now() + patience) == .timedOut {
      // Ends the wait with an error, unless `work` has begun: then it may
      // finish, because a file cut off half-way helps nobody.
      coordinator.cancel()
      done.wait()
    }
    return try outcome.get()
  }

  /// Also true for a cloud file whose content is not on this device. Any
  /// answer other than "not there" is a failure: reading it as an empty
  /// folder would start a second file next to the first.
  private func exists(_ file: URL) throws -> Bool {
    do {
      return try file.checkPromisedItemIsReachable()
    } catch where error.isMissingFile {
      return false
    }
  }

  private func displayName(_ folder: URL) -> String {
    let values = try? folder.resourceValues(forKeys: [.localizedNameKey])
    return values?.localizedName ?? folder.lastPathComponent
  }
}

extension Error {
  fileprivate var isMissingFile: Bool {
    has(NSPOSIXErrorDomain, [Int(ENOENT)])
      || has(NSCocoaErrorDomain, [NSFileNoSuchFileError, NSFileReadNoSuchFileError])
      || has(NSFileProviderErrorDomain, [NSFileProviderError.noSuchItem.rawValue])
  }

  fileprivate var isStorageFull: Bool {
    has(NSPOSIXErrorDomain, [Int(ENOSPC), Int(EDQUOT)])
      || has(NSCocoaErrorDomain, [NSFileWriteOutOfSpaceError])
      || has(NSFileProviderErrorDomain, [NSFileProviderError.insufficientQuota.rawValue])
  }

  /// Only what choosing the folder again can solve. Everything unknown may
  /// pass, such as a server that is offline, and is tried again instead.
  fileprivate var isAccessGone: Bool {
    has(NSPOSIXErrorDomain, [Int(EACCES), Int(EPERM), Int(EROFS)])
      || has(
        NSCocoaErrorDomain,
        [
          NSFileReadNoPermissionError, NSFileWriteNoPermissionError,
          NSFileWriteVolumeReadOnlyError,
        ]
      )
      // The folder's app was removed or switched off: providerNotFound,
      // domainDisabled, providerDomainNotFound, applicationExtensionNotFound.
      // As numbers, because the names need a newer iOS than the app does.
      || has(NSFileProviderErrorDomain, [-2001, -2011, -2013, -2014])
  }

  fileprivate var isBrokenBookmark: Bool {
    has(NSCocoaErrorDomain, [NSFileReadCorruptFileError])
  }

  private func has(_ domain: String, _ codes: [Int]) -> Bool {
    causes.contains { $0.domain == domain && codes.contains($0.code) }
  }

  /// This error and the ones behind it.
  private var causes: [NSError] {
    var all = [self as NSError]
    while let next = all.last?.userInfo[NSUnderlyingErrorKey] as? NSError, all.count < 10 {
      all.append(next)
    }
    return all
  }
}
