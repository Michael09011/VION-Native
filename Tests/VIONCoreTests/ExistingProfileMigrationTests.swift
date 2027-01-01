// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import Testing
@testable import VIONCore

struct ExistingProfileMigrationTests {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["VION_TEST_EXISTING_PROFILE"] != nil))
    func actualProfileRoundTripWithoutOriginalMutation() throws {
        let env=ProcessInfo.processInfo.environment
        let path=try #require(env["VION_TEST_EXISTING_PROFILE"])
        let original=URL(fileURLWithPath:path)
        let bytes=try BoundedData.read(original,limit:128*1024*1024)
        let directory=FileManager.default.temporaryDirectory.appendingPathComponent("vion-migration-"+UUID().uuidString,isDirectory:true)
        try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
        defer{try? FileManager.default.removeItem(at:directory)}
        let backup=directory.appendingPathComponent("legacy.json"),dest=directory.appendingPathComponent("current.json")
        try bytes.write(to:backup,options:.atomic)
        try FileManager.default.setAttributes([.posixPermissions:0o600],ofItemAtPath:backup.path)
        let store=LocalProfileStore(url:dest,legacyURL:backup)
        let initial=try store.load()
        try store.save(initial)
        let reloaded=try store.load()
        // Boolean assertions only: never disclose actual endpoints, headers or names.
        let same=initial==reloaded
        #expect(same)
        let preserved=try Data(contentsOf:backup)==bytes
        #expect(preserved)
        let unchanged=try Data(contentsOf:original)==bytes
        #expect(unchanged)
        print("PROFILE_ROUNDTRIP_OK playlists=\(initial.playlists.count) channels=\(initial.channels.count) favorites=\(initial.favorites.count) recent=\(initial.channels.filter{$0.watched != nil}.count)")
    }
}
