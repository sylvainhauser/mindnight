import Foundation
import SwiftData

enum FolderExportError: LocalizedError {
    case noFolder
    case staleBookmark
    case accessDenied
    case writeFailed

    var errorDescription: String? {
        switch self {
        case .noFolder:
            return "Choose a folder first. Mindnight creates a Midnight folder there for exports."
        case .staleBookmark:
            return "The saved folder is no longer available. Choose it again."
        case .accessDenied:
            return "Mindnight cannot write to that folder. Choose it again."
        case .writeFailed:
            return "The folder export did not finish. Your previous files were left in place."
        }
    }
}

enum FolderExportService {
    @MainActor
    static func storeBookmark(for url: URL, settings: AppSettings) throws {
        let accessed = url.startAccessingSecurityScopedResource()
        defer {
            if accessed { url.stopAccessingSecurityScopedResource() }
        }
        let data = try url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
        settings.folderBookmark = data
    }

    @MainActor
    static func resolveFolder(settings: AppSettings) throws -> URL {
        guard let data = settings.folderBookmark else { throw FolderExportError.noFolder }
        var stale = false
        let url = try URL(resolvingBookmarkData: data, options: [], relativeTo: nil, bookmarkDataIsStale: &stale)
        if stale {
            settings.folderBookmark = nil
            throw FolderExportError.staleBookmark
        }
        return url
    }

    @MainActor
    static func exportFullLog(context: ModelContext, settings: AppSettings) throws {
        let folder = try resolveFolder(settings: settings)
        let accessed = folder.startAccessingSecurityScopedResource()
        defer {
            if accessed { folder.stopAccessingSecurityScopedResource() }
        }
        guard accessed || folder.isFileURL else { throw FolderExportError.accessDenied }

        let options = ExportOptions(
            includeCustomLabel: settings.shouldIncludeCustomLabelInExport,
            customLabelName: settings.normalizedCustomLabelName,
            timeZone: .current,
            strengthMappings: settings.medicationStrengthMappings
        )
        let package = try ExportService.build(from: context, options: options)
        let exportFolder = try midnightDirectory(in: folder)
        try writeAtomically(package.json, named: "health_log.json", in: exportFolder)
        try writeAtomically(package.csv, named: "health_log.csv", in: exportFolder)
        try writeAtomically(package.metadata, named: "export_metadata.json", in: exportFolder)
        settings.lastFolderExportAt = Date()
        settings.lastExportAt = Date()
    }

    private static func midnightDirectory(in folder: URL) throws -> URL {
        if folder.lastPathComponent.caseInsensitiveCompare(MindnightTheme.midnightFolderName) == .orderedSame {
            return folder
        }
        let midnight = folder.appendingPathComponent(MindnightTheme.midnightFolderName, isDirectory: true)
        try FileManager.default.createDirectory(at: midnight, withIntermediateDirectories: true)
        return midnight
    }

    private static func writeAtomically(_ data: Foundation.Data, named name: String, in folder: URL) throws {
        let destination = folder.appendingPathComponent(name)
        let temporary = folder.appendingPathComponent(".\(name).tmp")
        let coordinator = NSFileCoordinator()
        var coordinatorError: NSError?
        var writeError: Error?

        coordinator.coordinate(writingItemAt: destination, options: .forReplacing, error: &coordinatorError) { url in
            do {
                try data.write(to: temporary, options: .atomic)
                if FileManager.default.fileExists(atPath: url.path) {
                    _ = try FileManager.default.replaceItemAt(url, withItemAt: temporary)
                } else {
                    try FileManager.default.moveItem(at: temporary, to: url)
                }
            } catch {
                writeError = error
                try? FileManager.default.removeItem(at: temporary)
            }
        }

        if coordinatorError != nil || writeError != nil {
            throw FolderExportError.writeFailed
        }
    }
}
