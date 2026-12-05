import XCTest

/// The real `srb mcp` binary, speaking the protocol over its pipes.
final class CLIMCPTests: XCTestCase {
    private func lines(_ messages: [String]) -> String { messages.joined(separator: "\n") + "\n" }

    private func replies(_ output: CLIFixture.Output) throws -> [[String: Any]] {
        try output.out.split(separator: "\n").map {
            try XCTUnwrap(JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any], "every stdout line is a JSON message: \($0)")
        }
    }

    private func toolNames(_ reply: [String: Any]) -> [String] {
        ((reply["result"] as? [String: Any])?["tools"] as? [[String: Any]])?.compactMap { $0["name"] as? String } ?? []
    }

    private func callMessage(_ tool: String, _ arguments: String = "{}", id: Int = 2) -> String {
        #"{"jsonrpc":"2.0","id":\#(id),"method":"tools/call","params":{"name":"\#(tool)","arguments":\#(arguments)}}"#
    }

    private let list = #"{"jsonrpc":"2.0","id":1,"method":"tools/list"}"#

    func testOnlyScriptsMarkedForAssistantsAreOffered() throws {
        let fixture = try CLIFixture()
        try fixture.script("shared.sh", "#!/bin/zsh\n# @mcp\n# @name: Shared\necho shared\n")
        try fixture.script("private.sh", "#!/bin/zsh\n# @name: Private\necho private\n")
        let output = try fixture.run(["mcp"], stdin: lines([list]))
        XCTAssertEqual(output.code, 0)
        XCTAssertEqual(try toolNames(XCTUnwrap(replies(output).first)), ["shared"])
    }

    func testConfigPrintsSettingsThatRunSrbMcp() throws {
        let output = try CLIFixture().run(["mcp", "--config"])
        XCTAssertEqual(output.code, 0)
        let config = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(output.out.utf8)) as? [String: Any])
        let server = try XCTUnwrap((config["mcpServers"] as? [String: Any])?["scriptrunnerbar"] as? [String: Any])
        XCTAssertEqual(server["args"] as? [String], ["mcp"])
        XCTAssertTrue((server["command"] as? String)?.hasPrefix("/") == true, "an absolute path, for assistants without your PATH")
    }

    func testAllAndOnlyWidenTheList() throws {
        let fixture = try CLIFixture()
        try fixture.script("a.sh", "#!/bin/zsh\necho a\n")
        try fixture.script("b.sh", "#!/bin/zsh\necho b\n")
        try fixture.script("c.sh", "#!/bin/zsh\necho c\n")
        XCTAssertEqual(try toolNames(XCTUnwrap(replies(fixture.run(["mcp"], stdin: lines([list]))).first)), [], "nothing is marked")
        XCTAssertEqual(try toolNames(XCTUnwrap(replies(fixture.run(["mcp", "--all"], stdin: lines([list]))).first)), ["a", "b", "c"])
        XCTAssertEqual(try toolNames(XCTUnwrap(replies(fixture.run(["mcp", "--only", "b.sh,C"], stdin: lines([list]))).first)), ["b", "c"])
    }

    func testAnAssistantCanRunAScriptWithTypedInput() throws {
        let fixture = try CLIFixture()
        try fixture.script("greet.sh", "#!/bin/zsh\n# @mcp\n# @arg mode: hello|bye = hello\necho \"mode=${1:-none}\"\n")
        let output = try fixture.run(["mcp"], stdin: lines([callMessage("greet", #"{"mode":"bye"}"#)]))
        let reply = try XCTUnwrap(replies(output).first)
        let result = try XCTUnwrap(reply["result"] as? [String: Any])
        let text = ((result["content"] as? [[String: Any]])?.first?["text"] as? String) ?? ""
        XCTAssertTrue(text.contains("mode=bye"), text)
        XCTAssertEqual(result["isError"] as? Bool, false)
    }

    func testAFailingScriptIsReportedAsAnErrorWithItsExitCode() throws {
        let fixture = try CLIFixture()
        try fixture.script("fail.sh", "#!/bin/zsh\n# @mcp\necho oops >&2\nexit 7\n")
        let reply = try XCTUnwrap(replies(fixture.run(["mcp"], stdin: lines([callMessage("fail")]))).first)
        let result = try XCTUnwrap(reply["result"] as? [String: Any])
        let text = ((result["content"] as? [[String: Any]])?.first?["text"] as? String) ?? ""
        XCTAssertEqual(result["isError"] as? Bool, true)
        XCTAssertTrue(text.contains("oops") && text.contains("[exit 7"), text)
    }

    func testShellTrickeryInArgumentsStaysText() throws {
        let fixture = try CLIFixture()
        try fixture.script("count.sh", "#!/bin/zsh\n# @mcp\necho \"count=$#\"\nprint -r -- \"$@\"\n")
        let message = callMessage("count", #"{"arguments":["a b","; touch HACKED","$(touch HACKED2)"]}"#)
        let reply = try XCTUnwrap(replies(fixture.run(["mcp"], stdin: lines([message]))).first)
        let text = ((((reply["result"] as? [String: Any])?["content"]) as? [[String: Any]])?.first?["text"] as? String) ?? ""
        XCTAssertTrue(text.contains("count=3"), text)
        XCTAssertFalse(fixture.exists("HACKED") || fixture.exists("HACKED2"), "nothing was executed")
    }

    func testAScriptThatConfirmsIsRefusedAndNeverRuns() throws {
        let fixture = try CLIFixture()
        try fixture.script("danger.sh", "#!/bin/zsh\n# @mcp\n# @confirm: Really?\ntouch RAN\n")
        let reply = try XCTUnwrap(replies(fixture.run(["mcp"], stdin: lines([callMessage("danger")]))).first)
        XCTAssertEqual((reply["result"] as? [String: Any])?["isError"] as? Bool, true)
        XCTAssertFalse(fixture.exists("RAN"))
    }

    func testAMissingRequiredToolIsExplainedInsteadOfFailingCryptically() throws {
        let fixture = try CLIFixture()
        try fixture.script("needs.sh", "#!/bin/zsh\n# @mcp\n# @requires definitely-not-a-real-tool-xyz\ntouch RAN\n")
        let reply = try XCTUnwrap(replies(fixture.run(["mcp"], stdin: lines([callMessage("needs")]))).first)
        let text = ((((reply["result"] as? [String: Any])?["content"]) as? [[String: Any]])?.first?["text"] as? String) ?? ""
        XCTAssertTrue(text.contains("definitely-not-a-real-tool-xyz") && text.contains("isn\u{2019}t installed"), text)
        XCTAssertFalse(fixture.exists("RAN"))
    }

    func testARunawayScriptIsStopped() throws {
        let fixture = try CLIFixture()
        try fixture.script("slow.sh", "#!/bin/zsh\n# @mcp\nsleep 30\n")
        let started = Date()
        let reply = try XCTUnwrap(replies(fixture.run(["mcp", "--timeout", "1"], stdin: lines([callMessage("slow")]))).first)
        XCTAssertLessThan(Date().timeIntervalSince(started), 15)
        let text = ((((reply["result"] as? [String: Any])?["content"]) as? [[String: Any]])?.first?["text"] as? String) ?? ""
        XCTAssertTrue(text.contains("Stopped after 1 seconds"), text)
    }

    func testTheWholeConversationInOrder() throws {
        let fixture = try CLIFixture()
        try fixture.script("a.sh", "#!/bin/zsh\n# @mcp\necho hi\n")
        let conversation = lines([
            #"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18","capabilities":{}}}"#,
            #"{"jsonrpc":"2.0","method":"notifications/initialized"}"#,
            #"{"jsonrpc":"2.0","id":2,"method":"tools/list"}"#,
            "",
            callMessage("a", id: 3),
        ])
        let output = try fixture.run(["mcp"], stdin: conversation)
        let all = try replies(output)
        XCTAssertEqual(all.compactMap { $0["id"] as? Int }, [1, 2, 3], "the notification and the blank line got no reply")
    }
}
