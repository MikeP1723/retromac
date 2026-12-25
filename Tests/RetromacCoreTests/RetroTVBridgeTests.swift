// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import Testing
@testable import RetroTVCore
import RetromacCore

@Suite struct RetroTVBridgeTests {
    private func reply(_ request: String) throws -> [String: Any] {
        try #require(try JSONSerialization.jsonObject(with: Data(answer(request).utf8)) as? [String: Any])
    }

    @Test func startReportsTheVersionAndFindsTheRules() throws {
        let reply = try reply(#"{"method":"start"}"#)
        #expect(reply["ok"] as? Bool == true)
        #expect(reply["version"] as? String == RetroPC.version)
        #expect(reply["rules"] as? Bool == true)
    }

    @Test func anythingElseIsRefused() throws {
        #expect(try reply(#"{"method":"nope"}"#)["ok"] as? Bool == false)
        #expect(try reply("not json")["ok"] as? Bool == false)
    }
}
