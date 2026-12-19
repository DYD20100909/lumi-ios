import Foundation

/// Versioned full backup envelope. The old raw-AppState JSON stays readable so
/// backups made before 1.5.33 still import.
struct LumiBackupPackage: Codable {
    static let formatName = "lumi-ios-full-backup"
    static let currentVersion = 1
    /// Keep backup decoding bounded: a backup is loaded into memory and its
    /// photo dictionary is base64 encoded inside the JSON envelope.
    static let maximumFileBytes = 200 * 1024 * 1024
    static let maximumPhotoBytes = 40 * 1024 * 1024

    var format: String
    var version: Int
    var exportedAt: Date
    var appVersion: String?
    var state: AppState
    /// Local photo copies from `Application Support/Lumi/Photos`. System
    /// Photos originals never live inside Lumi and are not part of a backup.
    var photos: [String: Data]
    /// Chat history and AI-side preferences live outside AppState.
    var ai: LumiBackupAISidecar?
}

struct LumiBackupAISidecar: Codable {
    var messages: [AIMessage]?
    var mode: String?
    var shareEvents: Bool?
    var shareTodos: Bool?
    var sharePhotoNotes: Bool?
    var shareSettings: Bool?
}

/// A validated, normalized backup waiting for the person's confirmation.
/// `state` has already had references to unavailable system photos removed.
struct LumiBackupImport {
    var state: AppState
    var photos: [String: Data]
    var ai: LumiBackupAISidecar?
    var skippedPhotoNotes: Int
}
