import Foundation

/// A profile *is* a folder under Profiles/. There is no registry to drift out of sync:
/// the list is whatever folders contain a readable profile.json.
public final class ProfileStore {
    public let paths: DeckPaths
    private let fm = FileManager.default

    public init(paths: DeckPaths) { self.paths = paths }

    public func list() -> [Profile] {
        guard let dirs = try? fm.contentsOfDirectory(at: paths.profilesDir, includingPropertiesForKeys: nil) else { return [] }
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        return dirs.compactMap { dir -> Profile? in
            guard let data = try? Data(contentsOf: dir.appendingPathComponent("profile.json")) else { return nil }
            guard var p = try? dec.decode(Profile.self, from: data) else { return nil }
            p.id = dir.lastPathComponent  // folder name is the source of truth
            return p
        }
        // createdAt is stored at 1 s resolution; tie-break on id so the order is stable.
        .sorted { ($0.createdAt, $0.id) < ($1.createdAt, $1.id) }
    }

    public func profile(matching key: String) -> Profile? {
        let k = key.lowercased()
        return list().first { $0.id == k || $0.name.lowercased() == k }
    }

    public func uniqueID(for name: String) throws -> String {
        let base = slugify(name)
        guard !base.isEmpty else { throw DeckError.invalidName }
        var id = base
        var n = 2
        while fm.fileExists(atPath: paths.profileDir(id).path) {
            id = "\(base)-\(n)"
            n += 1
        }
        return id
    }

    @discardableResult
    public func create(name: String, color: ProfileColor) throws -> Profile {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let id = try uniqueID(for: trimmed)
        let p = Profile(id: id, name: trimmed, color: color)
        try fm.createDirectory(at: paths.dataDir(id), withIntermediateDirectories: true)
        // Code config can hold tokens; keep it owner-only.
        try fm.createDirectory(at: paths.codeConfigDir(id), withIntermediateDirectories: true,
                               attributes: [.posixPermissions: 0o700])
        try save(p)
        return p
    }

    public func save(_ p: Profile) throws {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        enc.dateEncodingStrategy = .iso8601
        try enc.encode(p).write(to: paths.profileFile(p.id), options: .atomic)
    }

    /// Removes the clone and terminal command. With `trashData` the profile folder goes to
    /// the Trash (recoverable); otherwise only profile.json is removed and the data stays
    /// on disk, orphaned, so nothing is destroyed by accident.
    public func remove(_ p: Profile, trashData: Bool) throws {
        try? fm.removeItem(at: paths.cloneURL(p.id))
        LauncherApps(paths: paths).remove(for: p)
        if let cmd = p.codeCommand { try? CodeProfiles(paths: paths).removeCommand(cmd) }
        if trashData {
            try fm.trashItem(at: paths.profileDir(p.id), resultingItemURL: nil)
        } else {
            try fm.removeItem(at: paths.profileFile(p.id))
        }
    }
}
