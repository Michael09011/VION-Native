// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif
import VIONCore

/// The exact user-selected XMLTV source. No discovery, fallback URLs or external AI.
public struct EPGSource: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, CaseIterable, Sendable { case remote, file }
    public let kind: Kind
    public let location: String

    private init(kind: Kind, location: String) {
        self.kind = kind
        self.location = location
    }

    public static func remote(_ url: String) throws -> EPGSource {
        let address = PlaylistParser.address(url, webOnly: true)
        guard !address.isEmpty else { throw VIONError.denied }
        return EPGSource(kind: .remote, location: address)
    }

    public static func file(_ url: URL) throws -> EPGSource {
        guard url.isFileURL, url.host == nil || url.host == "" || url.host == "localhost",
              url.path.hasPrefix("/"), url.path != "/" else { throw VIONError.denied }
        return EPGSource(kind: .file, location: url.standardizedFileURL.path)
    }

    public var isValid: Bool {
        switch kind {
        case .remote: !PlaylistParser.address(location, webOnly: true).isEmpty
        case .file: location.hasPrefix("/") && location != "/" && !location.contains("\u{0}")
        }
    }
}

/// Only records scheduling state. The actual refresh is explicitly orchestrated
/// by the app; a disabled configuration performs no background fetches.
public struct EPGRefreshConfiguration: Codable, Equatable, Sendable {
    public private(set) var source: EPGSource?
    public var autoEnabled: Bool
    public var intervalHours: Int {
        didSet { intervalHours = Self.clampedHours(intervalHours) }
    }
    public private(set) var lastSuccess: Date?
    public private(set) var lastAttempt: Date?
    public private(set) var consecutiveFailures: Int

    public init(source: EPGSource? = nil, autoEnabled: Bool = true, intervalHours: Int = 12) {
        self.source = source
        self.autoEnabled = autoEnabled
        self.intervalHours = Self.clampedHours(intervalHours)
        self.lastSuccess = nil
        self.lastAttempt = nil
        self.consecutiveFailures = 0
    }

    private static func clampedHours(_ value: Int) -> Int { max(1, min(168, value)) }

    private enum CodingKeys: String, CodingKey {
        case source, autoEnabled, intervalHours, lastSuccess, lastAttempt, consecutiveFailures
    }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        source = try values.decodeIfPresent(EPGSource.self, forKey: .source)
        autoEnabled = try values.decodeIfPresent(Bool.self, forKey: .autoEnabled) ?? true
        intervalHours = Self.clampedHours(try values.decodeIfPresent(Int.self, forKey: .intervalHours) ?? 12)
        lastSuccess = try values.decodeIfPresent(Date.self, forKey: .lastSuccess)
        lastAttempt = try values.decodeIfPresent(Date.self, forKey: .lastAttempt)
        consecutiveFailures = max(0, min(10, try values.decodeIfPresent(Int.self, forKey: .consecutiveFailures) ?? 0))
        if let source, !source.isValid { throw VIONError.denied }
    }

    public mutating func setSource(_ newSource: EPGSource?) {
        guard source != newSource else { return }
        source = newSource
        lastSuccess = nil
        lastAttempt = nil
        consecutiveFailures = 0
    }

    /// Call only after the validated new guide has been saved atomically.
    public mutating func recordSuccess(at now: Date = Date()) {
        lastSuccess = now
        lastAttempt = now
        consecutiveFailures = 0
    }

    /// Back off after failures without forgetting the last good guide's age.
    public mutating func recordFailure(at now: Date = Date()) {
        lastAttempt = now
        consecutiveFailures = min(10, consecutiveFailures + 1)
    }

    public func nextRefresh(at now: Date = Date()) -> Date? {
        guard autoEnabled, let source, source.isValid else { return nil }
        let regular = Double(intervalHours) * 3600
        let delay: TimeInterval
        let anchor: Date?
        if consecutiveFailures > 0 {
            // 15, 30, 60, 120 minutes, never slower than regular refresh.
            delay = min(regular, min(7200, 900 * pow(2.0, Double(consecutiveFailures - 1))))
            anchor = lastAttempt ?? lastSuccess
        } else {
            delay = regular
            anchor = lastSuccess ?? lastAttempt
        }
        // Recover safely when the system clock moved backwards.
        guard let anchor, anchor <= now else { return now }
        return anchor.addingTimeInterval(delay)
    }

    public func isDue(at now: Date = Date()) -> Bool {
        nextRefresh(at: now).map { $0 <= now } ?? false
    }
}

/// Store in the application's private local data directory, not in the repository.
public struct EPGRefreshStore: Sendable {
    public let url: URL
    public init(url: URL) { self.url = url }

    public func load() throws -> EPGRefreshConfiguration {
        guard url.isFileURL else { throw VIONError.denied }
        guard FileManager.default.fileExists(atPath: url.path) else {
            return EPGRefreshConfiguration()
        }
        return try JSONDecoder().decode(EPGRefreshConfiguration.self,
            from: BoundedData.read(url, limit: 1_048_576))
    }

    public func save(_ configuration: EPGRefreshConfiguration) throws {
        guard url.isFileURL, configuration.source?.isValid ?? true else { throw VIONError.denied }
        let fm = FileManager.default
        try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true,
                               attributes: [.posixPermissions: 0o700])
        let data = try JSONEncoder().encode(configuration)
        try data.write(to: url, options: .atomic)
        try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }
}

public enum EPGRefresh {
    public static let inputLimit = 30_000_000

    /// Fetch exactly one registered source. No mutation if download or validation fails.
    /// A channel-only or empty schedule is not accepted as a successful replacement.
    public static func fetch(_ source: EPGSource, preservingMappingFrom previous: Guide? = nil) async throws -> Guide {
        guard source.isValid else { throw VIONError.denied }
        try Task.checkCancellation()
        let bytes: Data
        switch source.kind {
        case .remote:
            guard let url = URL(string: source.location) else { throw VIONError.denied }
            (bytes, _) = try await LimitedDownload(limit: inputLimit).fetch(url)
        case .file:
            bytes = try BoundedData.read(URL(fileURLWithPath: source.location), limit: inputLimit)
        }
        try Task.checkCancellation()
        var guide = try XMLTV.parse(bytes)
        guard !guide.programmes.isEmpty else { throw VIONError.empty }
        if let previous { guide.mapping = previous.mapping }
        try Task.checkCancellation()
        return guide
    }
}

/// Stable identifier and scheduling state for one user-registered feed.
public struct EPGSourceEntry: Codable, Equatable, Sendable, Identifiable {
    public let id: UUID
    public var name: String
    public var configuration: EPGRefreshConfiguration
    /// Commit pointer to a generation-specific raw cache. Older config files omit this.
    public fileprivate(set) var cacheRevision: UUID?
    /// Applied exactly once to the raw cached source, when building the aggregate.
    public var offsetMinutes: Int {
        didSet { offsetMinutes = Self.clampedOffset(offsetMinutes) }
    }

    public init(id: UUID = UUID(), name: String,
                configuration: EPGRefreshConfiguration, offsetMinutes: Int = 0) {
        self.id = id
        self.name = name
        self.configuration = configuration
        self.cacheRevision = nil
        self.offsetMinutes = Self.clampedOffset(offsetMinutes)
    }

    private static func clampedOffset(_ value: Int) -> Int { max(-1440, min(1440, value)) }

    private enum CodingKeys: String, CodingKey { case id, name, configuration, offsetMinutes, cacheRevision }
    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(UUID.self, forKey: .id)
        name = try values.decode(String.self, forKey: .name)
        configuration = try values.decode(EPGRefreshConfiguration.self, forKey: .configuration)
        cacheRevision = try values.decodeIfPresent(UUID.self, forKey: .cacheRevision)
        offsetMinutes = Self.clampedOffset(try values.decodeIfPresent(Int.self, forKey: .offsetMinutes) ?? 0)
    }
}

/// User mappings are independent of downloaded guides, so a refresh never
/// throws them away. Caches are raw (unshifted/unqualified) and stored separately.
public struct EPGSourceLibrary: Codable, Equatable, Sendable {
    public static let maxSources = 8
    public static let maxProgrammes = 500_000
    public var sources: [EPGSourceEntry]
    public var mapping: [String:String]

    public init(sources: [EPGSourceEntry] = [], mapping: [String:String] = [:]) {
        self.sources = sources
        self.mapping = mapping
    }

    private enum CodingKeys: String, CodingKey { case sources, mapping }
    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        sources = try values.decodeIfPresent([EPGSourceEntry].self, forKey: .sources) ?? []
        mapping = try values.decodeIfPresent([String:String].self, forKey: .mapping) ?? [:]
        try validate()
    }

    fileprivate func validate() throws {
        guard sources.count <= Self.maxSources, mapping.count <= 100_000 else { throw VIONError.tooLarge }
        guard Set(sources.map(\.id)).count == sources.count,
              sources.allSatisfy({ $0.configuration.source?.isValid == true }) else { throw VIONError.denied }
    }

    public static func stationID(sourceID: UUID, station: String) -> String {
        sourceID.uuidString.lowercased() + ":" + station
    }

    /// Combines last valid raw caches only. A failed refresh can leave its old
    /// cache in this dictionary. Duplicate XMLTV IDs remain source-isolated.
    /// Recent history is retained for timelines; older ended rows are omitted.
    /// The aggregate is bounded; exceeding its limit is an error, not truncation.
    public func combine(caches: [UUID:Guide], at now: Date = Date(),
                        retainPastHours: Int = 24) throws -> Guide {
        try validate()
        let cutoff = now.addingTimeInterval(-Double(max(0, min(168, retainPastHours))) * 3600)
        var result = Guide(mapping: mapping)
        for entry in sources {
            guard let raw = caches[entry.id] else { continue }
            let offset = Double(entry.offsetMinutes) * 60
            for (key, names) in raw.stations {
                result.stations[Self.stationID(sourceID: entry.id, station: key)] = names
            }
            guard result.stations.count <= 100_000 else { throw VIONError.tooLarge }
            for rawProgramme in raw.programmes where rawProgramme.stop.addingTimeInterval(offset) > cutoff {
                guard raw.stations[rawProgramme.station] != nil else { continue }
                guard result.programmes.count < Self.maxProgrammes else { throw VIONError.tooLarge }
                var programme = rawProgramme
                programme.station = Self.stationID(sourceID: entry.id, station: programme.station)
                programme.start = programme.start.addingTimeInterval(offset)
                programme.stop = programme.stop.addingTimeInterval(offset)
                result.programmes.append(programme)
            }
        }
        result.programmes.sort { $0.start < $1.start }
        return result
    }
}

/// Separate metadata and per-source caches. A source removed from metadata is
/// excluded immediately but its recoverable cache is not silently deleted.
public struct EPGSourceLibraryStore: Sendable {
    public let directory: URL
    public init(directory: URL) { self.directory = directory }

    private var configURL: URL { directory.appendingPathComponent("epg-sources.json") }
    private func cacheURL(_ id: UUID, revision: UUID? = nil) -> URL {
        let generation = revision.map { "-" + $0.uuidString.lowercased() } ?? ""
        return directory.appendingPathComponent("epg-cache-" + id.uuidString.lowercased() + generation + ".json")
    }

    public func load() throws -> EPGSourceLibrary {
        guard directory.isFileURL else { throw VIONError.denied }
        guard FileManager.default.fileExists(atPath: configURL.path) else { return EPGSourceLibrary() }
        return try JSONDecoder().decode(EPGSourceLibrary.self,
            from: BoundedData.read(configURL, limit: 16 * 1024 * 1024))
    }

    public func save(_ library: EPGSourceLibrary) throws {
        try library.validate()
        let data = try JSONEncoder().encode(library)
        try saveBytes(data, to: configURL, limit: 16 * 1024 * 1024)
    }

    public func loadGuide(for id: UUID) throws -> Guide? {
        if let entry = try load().sources.first(where: { $0.id == id }) { return try loadGuide(for: entry) }
        return try loadRawGuide(cacheURL(id))
    }

    public func loadGuide(for entry: EPGSourceEntry) throws -> Guide? {
        try loadRawGuide(cacheURL(entry.id, revision: entry.cacheRevision))
    }

    private func loadRawGuide(_ file: URL) throws -> Guide? {
        guard directory.isFileURL else { throw VIONError.denied }
        guard FileManager.default.fileExists(atPath: file.path) else { return nil }
        let guide = try JSONDecoder().decode(Guide.self,
            from: BoundedData.read(file, limit: 128 * 1024 * 1024))
        guard !guide.stations.isEmpty, !guide.programmes.isEmpty else { throw VIONError.empty }
        return guide
    }

    /// Compatibility helper for initial raw caches with no generation pointer.
    /// Use commitRefresh for normal refreshes so metadata and cache agree.
    public func saveGuide(_ guide: Guide, for id: UUID) throws {
        try saveBytes(rawGuideData(guide), to: cacheURL(id), limit: 128 * 1024 * 1024)
    }

    private func rawGuideData(_ guide: Guide) throws -> Data {
        guard !guide.stations.isEmpty, !guide.programmes.isEmpty,
              guide.stations.count <= 100_000, guide.programmes.count <= EPGSourceLibrary.maxProgrammes else {
            throw VIONError.invalid("Empty or oversized EPG cache")
        }
        var raw = guide
        raw.mapping = [:] // user choices live exclusively in EPGSourceLibrary.mapping
        return try JSONEncoder().encode(raw)
    }

    /// A generation file is written first; the metadata's cache pointer is the
    /// atomic commit point. Never replace the last good cache before commit.
    /// The caller serializes metadata and refresh operations and should validate
    /// the proposed combined guide before invoking this method.
    public func commitRefresh(_ guide: Guide, for sourceID: UUID,
                              updating library: EPGSourceLibrary) throws -> EPGSourceLibrary {
        try library.validate()
        guard let i = library.sources.firstIndex(where: { $0.id == sourceID }) else { throw VIONError.denied }
        let newRevision = UUID()
        let oldRevision = library.sources[i].cacheRevision
        let file = cacheURL(sourceID, revision: newRevision)
        var updated = library
        updated.sources[i].cacheRevision = newRevision
        try saveBytes(rawGuideData(guide), to: file, limit: 128 * 1024 * 1024)
        do {
            try save(updated) // publish pointer only when data is durable
        } catch {
            // This generation was never published. Leave old metadata/cache intact.
            try? FileManager.default.removeItem(at: file)
            throw error
        }
        // Only after successful commit: retire the superseded app-managed generation.
        // Legacy raw caches and other sources remain untouched.
        if let oldRevision {
            try? FileManager.default.removeItem(at: cacheURL(sourceID, revision: oldRevision))
        }
        return updated
    }

    private func saveBytes(_ data: Data, to file: URL, limit: Int) throws {
        guard directory.isFileURL, data.count <= limit else { throw VIONError.tooLarge }
        let fm = FileManager.default
        try fm.createDirectory(at: directory, withIntermediateDirectories: true,
                              attributes: [.posixPermissions: 0o700])
        try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)
        let temporary = directory.appendingPathComponent(".epg-write-" + UUID().uuidString)
        defer { try? fm.removeItem(at: temporary) }
        try data.write(to: temporary, options: .withoutOverwriting)
        try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: temporary.path)
        // Same-directory POSIX rename is an atomic replacement; no error-prone
        // chmod or other operation follows the metadata commit point.
        let status = temporary.path.withCString { from in file.path.withCString { to in rename(from,to) } }
        guard status == 0 else { throw VIONError.denied }
    }
}
