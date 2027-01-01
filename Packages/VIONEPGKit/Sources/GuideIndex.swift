// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import VIONCore

/// An immutable index for repeated EPG lookups. Build once per guide update,
/// not once per channel card. Ambiguous station identifiers never pick a guess.
public struct GuideIndex: Sendable {
    private enum Match: Sendable {
        case unique(String), ambiguous

        static func merged(_ lhs: Match?, _ rhs: Match) -> Match {
            guard let lhs else { return rhs }
            switch (lhs, rhs) {
            case (.unique(let a), .unique(let b)) where a == b: return .unique(a)
            default: return .ambiguous
            }
        }

        var singleID: String? { if case let .unique(id) = self { return id }; return nil }
    }

    private struct StationProgrammes: Sendable {
        let rows: [Programme]
        let maxStopThrough: [Date]

        init(_ programmes: [Programme]) {
            let sorted = programmes.sorted { $0.start < $1.start }
            rows = sorted
            var latest = Date.distantPast
            maxStopThrough = sorted.map { row in
                latest = max(latest, row.stop)
                return latest
            }
        }

        /// First row for which a monotonically increasing predicate is true.
        private func lowerBound(_ predicate: (Int) -> Bool) -> Int {
            var left = 0, right = rows.count
            while left < right {
                let mid = left + (right-left)/2
                if predicate(mid) { right = mid } else { left = mid+1 }
            }
            return left
        }

        func current(at now: Date) -> Programme? {
            let first = lowerBound { maxStopThrough[$0] > now }
            guard first < rows.count, rows[first].start <= now else { return nil }
            return rows[first]
        }

        func next(at now: Date) -> Programme? {
            let first = lowerBound { rows[$0].start > now }
            return first < rows.count ? rows[first] : nil
        }

        func schedule(from: Date, to: Date) -> [Programme] {
            guard from < to else { return [] }
            let first = lowerBound { maxStopThrough[$0] > from }
            let end = lowerBound { rows[$0].start >= to }
            guard first < end else { return [] }
            // Overlapping programmes may make the prefix maximum exceed from
            // although some individual rows have already ended.
            return rows[first..<end].filter { $0.stop > from }
        }
    }

    private let stationIDs: Set<String>
    private let mapping: [String:String]
    private let suffixes: [String:Match]
    private let unusualIDs: [String]
    private let names: [String:Match]
    private let aliases: [String:Match]
    private let stationProgrammes: [String:StationProgrammes]

    public init(_ guide: Guide) {
        stationIDs = Set(guide.stations.keys)
        mapping = guide.mapping
        var suffixes: [String:Match] = [:], unusualIDs: [String] = []
        var names: [String:Match] = [:], aliases: [String:Match] = [:]
        for (station, labels) in guide.stations {
            let separators = station.indices.filter { station[$0] == ":" }
            // Normal source UUIDs and XMLTV identifiers need only one or a few
            // suffix entries. Pathological IDs are checked on demand instead.
            if station.utf8.count <= 1024 && separators.count <= 16 {
                for index in separators {
                    let suffix = String(station[station.index(after:index)...])
                    suffixes[suffix] = Match.merged(suffixes[suffix], .unique(station))
                }
            } else if !separators.isEmpty {
                unusualIDs.append(station)
            }
            for label in labels {
                let normalized = normalize(label)
                names[normalized] = Match.merged(names[normalized], .unique(station))
                if let alias = aliasIndex[normalized] {
                    aliases[alias] = Match.merged(aliases[alias], .unique(station))
                }
            }
        }
        self.suffixes = suffixes
        self.unusualIDs = unusualIDs
        self.names = names
        self.aliases = aliases
        stationProgrammes = Dictionary(grouping: guide.programmes, by: \.station).mapValues(StationProgrammes.init)
    }

    private func qualified(_ id: String) -> Match? {
        var match = suffixes[id]
        for station in unusualIDs where station.hasSuffix(":" + id) {
            match = Match.merged(match, .unique(station))
            if case .ambiguous? = match { break }
        }
        return match
    }

    public func resolve(_ ch: Channel) -> String? {
        if let manual = mapping[ch.id], stationIDs.contains(manual) { return manual }
        for id in [ch.epgID,ch.tvgID] where !id.isEmpty {
            if stationIDs.contains(id) { return id }
            if let inferred = qualified(id)?.singleID { return inferred }
        }
        var match: Match?
        for label in Set(([ch.name] + ch.aliases).map(normalize)) {
            if let candidate = names[label] { match = Match.merged(match, candidate) }
            if case .ambiguous? = match { return nil }
        }
        if let match { return match.singleID }
        guard let alias = aliasIndex[normalize(ch.name)] else { return nil }
        return aliases[alias]?.singleID
    }

    public func current(_ ch: Channel, at now: Date = Date()) -> Programme? {
        resolve(ch).flatMap { stationProgrammes[$0]?.current(at: now) }
    }

    public func next(_ ch: Channel, at now: Date = Date()) -> Programme? {
        resolve(ch).flatMap { stationProgrammes[$0]?.next(at: now) }
    }

    public func currentAndNext(_ ch: Channel, at now: Date = Date()) -> (current: Programme?, next: Programme?) {
        guard let id = resolve(ch), let rows = stationProgrammes[id] else { return (nil,nil) }
        return (rows.current(at: now), rows.next(at: now))
    }

    public func schedule(_ ch: Channel, from: Date, to: Date) -> [Programme] {
        resolve(ch).map { stationProgrammes[$0]?.schedule(from: from, to: to) ?? [] } ?? []
    }
}
