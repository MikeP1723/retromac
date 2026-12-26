// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import Testing
@testable import RetroTVCore
import RetromacCore

/// One session for the whole library, as in the app: these run one after another.
@Suite(.serialized) struct RetroTVBridgeTests {
    private func reply(_ request: [String: Any]) throws -> [String: Any] {
        let text = String(decoding: try JSONSerialization.data(withJSONObject: request), as: UTF8.self)
        return try #require(try JSONSerialization.jsonObject(with: Data(answer(text).utf8)) as? [String: Any])
    }

    @Test func startListsTheConsolesAndInstallFetchesOne() throws {
        let home = try makeTempDir()
        session.downloader = host
        defer { session.downloader = URLSessionDownloader(); session.service = nil }

        let library = home.appending(path: "Library")
        try FileManager.default.createDirectory(at: library.appending(path: "nes"), withIntermediateDirectories: true)
        try Data("rom".utf8).write(to: library.appending(path: "nes/Zelda.nes"))
        let started = try reply(["method": "start", "home": home.path, "abi": "x86_64", "library": library.path])
        #expect((started["games"] as? [Any])?.isEmpty == true)
        #expect(started["ok"] as? Bool == true)
        #expect(started["version"] as? String == RetroPC.version)
        let systems = try #require(started["systems"] as? [[String: Any]])
        #expect(systems.map { $0["id"] as? String } == ["nes", "snes", "genesis", "n64", "psx", "gc", "wii"])
        #expect(systems[5]["app"] as? String == "org.dolphinemu.dolphinemu" && systems[5]["core"] == nil)
        #expect(systems[0]["name"] as? String == "Nintendo Entertainment System")
        #expect(systems.allSatisfy { $0["installed"] as? Bool == false })

        // Nothing is served for the Genesis core, as when the box is offline.
        let failed = try reply(["method": "install", "system": "genesis"])
        #expect(failed["ok"] as? Bool == false)
        #expect(failed["error"] as? String == "Couldn't get the Sega Genesis emulator. Check the internet connection and try again.")

        let nes = try #require(session.service?.manifest.core(for: .nes))
        host.serve(try makeCoreZip(in: home, name: nes.file), at: nes.url)
        let installed = try reply(["method": "install", "system": "nes"])
        let after = try #require(installed["systems"] as? [[String: Any]])
        #expect(after[0]["installed"] as? Bool == true)
        #expect((after[0]["core"] as? String)?.hasSuffix("/cores/fceumm_libretro_android.so") == true)
        let games = try #require(installed["games"] as? [[String: Any]])
        #expect(games.count == 1 && games[0]["name"] as? String == "Zelda" && games[0]["system"] as? String == "nes")
        #expect((games[0]["path"] as? String)?.hasSuffix("/Library/nes/Zelda.nes") == true)
        #expect(games[0]["core"] as? String == after[0]["core"] as? String)
        // A drive is plugged in: the next request says so, and its games join the list.
        let usb = home.appending(path: "usb")
        try FileManager.default.createDirectory(at: usb.appending(path: "nes"), withIntermediateDirectories: true)
        try Data("rom".utf8).write(to: usb.appending(path: "nes/Metroid.nes"))
        let state = try reply(["method": "state", "volumes": [usb.path]])
        #expect((state["libraries"] as? [String])?.count == 1 && (state["libraries"] as? [String])?.first?.hasSuffix("/usb") == true)
        let plugged = try #require(state["games"] as? [[String: Any]])
        #expect(plugged.map { $0["name"] as? String } == ["Metroid", "Zelda"])
        #expect((try reply(["method": "state", "volumes": [String]()])["games"] as? [Any])?.count == 1)
        let again = try #require(try reply(["method": "state"])["systems"] as? [[String: Any]])
        #expect(again.map { $0["installed"] as? Bool } == [true, false, false, false, false, false, false])
        // The Android side says Dolphin is on the box.
        let withDolphin = try #require(try reply(["method": "state", "packages": ["org.dolphinemu.dolphinemu"]])["systems"] as? [[String: Any]])
        #expect(withDolphin.map { $0["installed"] as? Bool } == [true, false, false, false, false, true, true])
        #expect(try reply(["method": "fetch", "system": "nes"])["error"] as? String == "RetroTV doesn't know that console.")
        #expect(try reply(["method": "fetch", "system": "gc"])["error"] as? String == "Couldn't download Dolphin. Check the internet connection and try again.")
    }

    @Test func a32BitBoxIsToldSo() throws {
        defer { session.service = nil }
        let reply = try reply(["method": "start", "home": try makeTempDir().path, "abi": "armeabi-v7a"])
        #expect(reply["ok"] as? Bool == false)
        #expect(reply["error"] as? String == "RetroTV needs a 64-bit TV box. This one is 32-bit.")
    }

    @Test func anythingElseIsRefused() throws {
        #expect(try reply(["method": "nope"])["ok"] as? Bool == false)
        #expect(try reply(["method": "state"])["ok"] as? Bool == false)
        let garbled = try #require(try JSONSerialization.jsonObject(with: Data(answer("not json").utf8)) as? [String: Any])
        #expect(garbled["ok"] as? Bool == false)
        #expect(garbled["error"] as? String == "RetroTV could not do that.")
    }
}
