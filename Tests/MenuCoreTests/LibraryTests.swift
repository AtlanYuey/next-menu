import Foundation
import Testing
@testable import MenuCore

@Suite struct LibraryTests {
    @Test func newerWinsAndTiesAgree() {
        let older = sampleWeek(updatedAt: Date(timeIntervalSince1970: 1_000))
        var newer = sampleWeek(updatedAt: Date(timeIntervalSince1970: 2_000))
        newer.days.removeLast()
        var a = MenuLibrary(weeks: [older])
        #expect(a.merge([newer]) == MenuLibrary.MergeResult(added: 0, updated: 1, unchanged: 0))
        #expect(a.week(day("2026-12-07"))?.days.count == 4)
        #expect(a.merge([older]).changed == false)

        // Two devices merging the same pair in either order end up equal.
        var tieA = sampleWeek(updatedAt: Date(timeIntervalSince1970: 3_000))
        var tieB = tieA
        tieA.id = UUID()
        tieB.id = UUID()
        tieB.source = "other"
        var left = MenuLibrary(weeks: [tieA]), right = MenuLibrary(weeks: [tieB])
        left.merge([tieB])
        right.merge([tieA])
        #expect(left == right)
    }

    @Test func deletionsPropagate() {
        var phone = MenuLibrary(weeks: [sampleWeek()])
        var pad = phone
        phone.delete(day("2026-12-07"), now: Date(timeIntervalSince1970: 5_000))
        #expect(phone.visible.isEmpty)
        pad.merge(phone.weeks)
        #expect(pad.visible.isEmpty)
        // The stale copy does not bring it back.
        phone.merge([sampleWeek()])
        #expect(phone.visible.isEmpty)
        // Saving again does.
        phone.save(sampleWeek(), now: Date(timeIntervalSince1970: 6_000))
        #expect(phone.visible.count == 1)
    }

    @Test func importCanOverride() {
        var library = MenuLibrary(weeks: [sampleWeek(updatedAt: Date(timeIntervalSince1970: 9_000))])
        var incoming = sampleWeek(updatedAt: Date(timeIntervalSince1970: 1))
        incoming.days.removeFirst()
        #expect(library.merge([incoming]).changed == false)
        let result = library.merge([incoming], policy: .incomingWins(now: Date(timeIntervalSince1970: 10_000)))
        #expect(result.updated == 1)
        #expect(library.week(day("2026-12-07"))?.days.count == 4)
        #expect(library.week(day("2026-12-07"))!.updatedAt > Date(timeIntervalSince1970: 9_000))
    }

    @Test func skipStopsNagsAndPruneForgets() {
        var library = MenuLibrary()
        library.skip(day("2026-12-14"))
        #expect(library.week(day("2026-12-14"))?.coversWeek == true)
        library.save(sampleWeek("2025-01-06"))
        library.save(sampleWeek())
        library.delete(day("2026-12-07"), now: Date(timeIntervalSince1970: 0))
        library.prune(now: at("2027-03-01", 12), calendar: madrid)
        #expect(library.weeks.map(\.weekStart) == [day("2026-12-14")])
    }

    @Test func archiveRoundTrip() throws {
        var preferences = MenuPreferences()
        preferences.lockScreenOutside = .nextMeal
        let week = sampleWeek()
        let archive = MenuArchive(weeks: [week], preferences: preferences, services: .starter, exportedAt: Date(timeIntervalSince1970: 1_234))
        let data = try archive.encoded()
        let decoded = try MenuArchive.decode(data)
        #expect(decoded.weeks == [week.normalized()])
        #expect(decoded.preferences?.lockScreenOutside == .nextMeal)
        #expect(decoded.services?.services.map(\.preset) == [.anthropic, .appleOnDevice])
        #expect(decoded.isFullBackup)
        #expect(!String(decoding: data, as: UTF8.self).lowercased().contains("\"apikey\""))
        #expect(MenuArchive(weeks: [sampleWeek()]).suggestedFileName(calendar: madrid) == "菜单 2026-12-07.nextmenu")
    }

    @Test func archiveAcceptsBareWeeksAndRejectsJunk() throws {
        let bare = try MenuCoding.encoder().encode(sampleWeek())
        #expect(try MenuArchive.decode(bare).weeks.count == 1)
        #expect(throws: MenuArchive.ArchiveError.notAnArchive) { try MenuArchive.decode(Data("hello".utf8)) }
        let future = #"{"format": "next-menu", "version": 99, "exportedAt": 0, "weeks": []}"#
        #expect(throws: MenuArchive.ArchiveError.newerVersion) { try MenuArchive.decode(Data(future.utf8)) }
    }

    @Test func cloudKeys() throws {
        #expect(CloudKeys.key(for: day("2026-12-07")) == "w.2026-12-07")
        #expect(CloudKeys.week(fromKey: "w.2026-12-07") == day("2026-12-07"))
        #expect(CloudKeys.week(fromKey: "prefs") == nil)
        let week = sampleWeek()
        let library = MenuLibrary(weeks: [week, sampleWeek("2025-01-06")])
        let entries = CloudKeys.weeksToSync(library, now: at("2026-12-09", 12), calendar: madrid)
        #expect(entries.map(\.key) == ["w.2026-12-07"])
        let back = CloudKeys.decode(WeekMenu.self, from: entries.first?.data)
        #expect(back == week)
    }

    @Test func plainText() {
        let text = MenuText.week(sampleWeek(), calendar: madrid, showOriginal: true)
        #expect(text.hasPrefix("菜单 12.07–12.13"))
        #expect(text.contains("主菜：比斯开式鳕鱼（Bacalao a la vizcaína） / 肉酱千层面（Lasaña de carne）"))
    }
}
