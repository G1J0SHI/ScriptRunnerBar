@testable import ScriptRunnerBarCore
import XCTest

final class MCPServerTests: XCTestCase {
    private var calls: [(script: String, commandLine: String)] = []
    private var result = MCPRunResult(exitCode: 0, output: "done\n", errors: "", duration: 0.5)

    private func script(_ file: String, _ header: String, in folder: String = "/s") -> Script {
        Script(url: URL(fileURLWithPath: "\(folder)/\(file)"), metadata: ScriptMetadataParser.parse(header))
    }

    private func server(_ scripts: [Script]) -> MCPServer {
        MCPServer(version: "9.9", scripts: { scripts }, run: { [unowned self] script, line in
            calls.append((script.filename, line))
            return result
        })
    }

    private func send(_ server: MCPServer, _ request: [String: Any]) throws -> [String: Any] {
        let line = try String(decoding: JSONSerialization.data(withJSONObject: request), as: UTF8.self)
        let reply = try XCTUnwrap(server.handle(line: line), "expected a reply to \(request)")
        XCTAssertFalse(reply.contains("\n"), "one message per line")
        return try XCTUnwrap(JSONSerialization.jsonObject(with: Data(reply.utf8)) as? [String: Any])
    }

    private func rpc(_ method: String, _ params: [String: Any] = [:], id: Any = 1) -> [String: Any] {
        ["jsonrpc": "2.0", "id": id, "method": method, "params": params]
    }

    private func call(_ server: MCPServer, _ tool: String, _ arguments: Any? = nil) throws -> [String: Any] {
        var params: [String: Any] = ["name": tool]
        params["arguments"] = arguments
        return try send(server, rpc("tools/call", params))
    }

    private func text(_ response: [String: Any]) -> String {
        let content = (response["result"] as? [String: Any])?["content"] as? [[String: Any]]
        return content?.first?["text"] as? String ?? ""
    }

    private func isError(_ response: [String: Any]) -> Bool { (response["result"] as? [String: Any])?["isError"] as? Bool ?? false }

    // MARK: - Handshake

    func testInitializeAnswersWithTheClientsVersionWhenSupported() throws {
        let server = server([])
        for version in MCPServer.supportedVersions {
            let reply = try send(server, rpc("initialize", ["protocolVersion": version]))
            let result = try XCTUnwrap(reply["result"] as? [String: Any])
            XCTAssertEqual(result["protocolVersion"] as? String, version)
            XCTAssertEqual((result["serverInfo"] as? [String: Any])?["version"] as? String, "9.9")
            XCTAssertNotNil((result["capabilities"] as? [String: Any])?["tools"])
        }
        let unknown = try send(server, rpc("initialize", ["protocolVersion": "1999-01-01"]))
        XCTAssertEqual((unknown["result"] as? [String: Any])?["protocolVersion"] as? String, MCPServer.supportedVersions[0], "offers its newest")
    }

    func testRequestIdsComeBackExactly() throws {
        let server = server([])
        XCTAssertEqual(try send(server, rpc("ping", id: 42))["id"] as? Int, 42)
        XCTAssertEqual(try send(server, rpc("ping", id: "abc-1"))["id"] as? String, "abc-1")
        XCTAssertEqual(try send(server, rpc("ping", id: 0))["id"] as? Int, 0)
    }

    func testNotificationsGetNoReply() {
        XCTAssertNil(server([]).handle(line: #"{"jsonrpc":"2.0","method":"notifications/initialized"}"#))
        XCTAssertNil(server([]).handle(line: #"{"jsonrpc":"2.0","method":"notifications/cancelled","params":{"requestId":1}}"#))
    }

    func testBrokenMessagesGetStandardErrors() throws {
        let server = server([])
        func code(_ line: String) throws -> Int? {
            let reply = try XCTUnwrap(server.handle(line: line))
            return try ((JSONSerialization.jsonObject(with: Data(reply.utf8)) as? [String: Any])?["error"] as? [String: Any])?["code"] as? Int
        }
        XCTAssertEqual(try code("{ not json"), -32700)
        XCTAssertEqual(try code("[1,2]"), -32600, "batches aren't part of the stdio protocol")
        XCTAssertEqual(try code(#"{"id":1,"method":"ping"}"#), -32600, "no jsonrpc version")
        XCTAssertEqual(try code(#"{"jsonrpc":"2.0","id":1}"#), -32600, "no method")
        XCTAssertEqual(try code(#"{"jsonrpc":"2.0","id":1,"method":"resources/list"}"#), -32601)
    }

    // MARK: - tools/list

    func testEachScriptBecomesATool() throws {
        let server = server([
            script("build.sh", "# @name: Build\n# @description: Build the project\n"),
            script("Weird Name!.sh", "# @name: Weird\n"),
        ])
        let tools = try XCTUnwrap(try (send(server, rpc("tools/list"))["result"] as? [String: Any])?["tools"] as? [[String: Any]])
        XCTAssertEqual(tools.compactMap { $0["name"] as? String }, ["build", "weird_name_"])
        XCTAssertEqual(tools.first?["description"] as? String, "Build: Build the project")
        for tool in tools {
            let name = try XCTUnwrap(tool["name"] as? String)
            XCTAssertNotNil(name.range(of: "^[a-zA-Z0-9_-]{1,64}$", options: .regularExpression), "valid MCP tool name: \(name)")
        }
    }

    func testTwoScriptsWithTheSameNameStayDistinct() {
        let names = server([script("build.sh", "", in: "/a"), script("build.sh", "", in: "/b")]).tools().map(\.name)
        XCTAssertEqual(names, ["build", "build_2"])
    }

    func testTypedArgumentsBecomeASchema() throws {
        let server = server([script("standup.sh", """
        # @name: Standup
        # @arg mode: today|yesterday|week = today -- Which day
        # @arg count: number -- How many
        # @arg verbose: flag
        # @arg token: secret
        """)])
        let tools = try XCTUnwrap(try (send(server, rpc("tools/list"))["result"] as? [String: Any])?["tools"] as? [[String: Any]])
        let schema = try XCTUnwrap(tools.first?["inputSchema"] as? [String: Any])
        let properties = try XCTUnwrap(schema["properties"] as? [String: [String: Any]])
        XCTAssertEqual(schema["type"] as? String, "object")
        XCTAssertNil(properties["token"], "a secret is never offered as an input")
        XCTAssertEqual(properties["verbose"]?["type"] as? String, "boolean")
        XCTAssertEqual(properties["count"]?["type"] as? String, "number")
        XCTAssertEqual(properties["mode"]?["type"] as? String, "string")
        XCTAssertEqual(properties["mode"]?["enum"] as? [String], ["today", "yesterday", "week"])
        XCTAssertEqual(properties["mode"]?["default"] as? String, "today")
        XCTAssertNil(properties["arguments"], "typed scripts don't also take free words")
        let required = schema["required"] as? [String] ?? []
        XCTAssertEqual(properties["mode"]?["description"] as? String, "Which day")
        XCTAssertEqual(required, ["count"], "only what has neither a default nor an off state")
        XCTAssertFalse(required.contains("mode"), "has a default")
        XCTAssertFalse(required.contains("verbose"), "a flag is optional")
    }

    func testAPlainScriptTakesAListOfWords() throws {
        let tools = try XCTUnwrap(try (send(server([script("a.sh", "")]), rpc("tools/list"))["result"] as? [String: Any])?["tools"] as? [[String: Any]])
        let properties = (tools.first?["inputSchema"] as? [String: Any])?["properties"] as? [String: [String: Any]]
        XCTAssertEqual(properties?["arguments"]?["type"] as? String, "array")
    }

    func testAScriptThatConfirmsSaysSoInItsDescription() throws {
        let server = server([script("rm.sh", "# @confirm: Sure?\n")])
        let tools = try XCTUnwrap(try (send(server, rpc("tools/list"))["result"] as? [String: Any])?["tools"] as? [[String: Any]])
        XCTAssertTrue((tools.first?["description"] as? String)?.contains("confirmation") == true)
    }

    // MARK: - tools/call

    func testASuccessfulCallReturnsTheOutput() throws {
        let server = server([script("a.sh", "")])
        let reply = try call(server, "a")
        XCTAssertEqual(text(reply), "done\n[exit 0, 0.5s]")
        XCTAssertFalse(isError(reply))
        XCTAssertEqual(calls.map(\.script), ["a.sh"])
    }

    func testAFailureIsFlaggedAndKeepsItsErrors() throws {
        result = MCPRunResult(exitCode: 2, output: "partial", errors: "boom", duration: 1)
        let reply = try call(server([script("a.sh", "")]), "a")
        XCTAssertTrue(isError(reply))
        XCTAssertTrue(text(reply).contains("[stderr]\nboom"), text(reply))
        XCTAssertTrue(text(reply).contains("[exit 2"), text(reply))
    }

    func testTypedValuesAreCheckedAndPassedOn() throws {
        let server = server([script("s.sh", "# @arg mode: today|week = today\n# @arg verbose: flag\n")])
        _ = try call(server, "s", ["mode": "week", "verbose": true])
        XCTAssertTrue(calls[0].commandLine.contains("week"), calls[0].commandLine)

        calls.removeAll()
        let bad = try call(server, "s", ["mode": "decade"])
        XCTAssertTrue(isError(bad), "not one of the choices")
        XCTAssertTrue(calls.isEmpty, "a bad value never reaches the script")

        let unknown = try call(server, "s", ["nope": "x"])
        XCTAssertTrue(isError(unknown))
        XCTAssertTrue(calls.isEmpty)
    }

    func testASecretCannotBePassedThroughAnAssistant() throws {
        let server = server([script("s.sh", "# @arg token: secret\n")])
        let reply = try call(server, "s", ["token": "hunter2"])
        XCTAssertTrue(isError(reply))
        XCTAssertTrue(calls.isEmpty)
        XCTAssertFalse(text(reply).contains("hunter2"), "and it isn't echoed back")
    }

    func testAScriptThatConfirmsIsNeverRun() throws {
        let reply = try call(server([script("rm.sh", "# @confirm: Delete everything?\n")]), "rm")
        XCTAssertTrue(isError(reply))
        XCTAssertTrue(text(reply).contains("ScriptRunnerBar"), text(reply))
        XCTAssertTrue(calls.isEmpty)
    }

    func testUnknownToolsAndMissingNamesAreProtocolErrors() throws {
        let server = server([script("a.sh", "")])
        let unknown = try call(server, "nope")
        XCTAssertEqual((unknown["error"] as? [String: Any])?["code"] as? Int, -32602)
        let missing = try send(server, rpc("tools/call", [:]))
        XCTAssertEqual((missing["error"] as? [String: Any])?["code"] as? Int, -32602)
        XCTAssertTrue(calls.isEmpty)
    }

    func testPlainArgumentsAreHandedOverAsWords() throws {
        _ = try call(server([script("a.sh", "")]), "a", ["arguments": ["one", "two words"]])
        XCTAssertEqual(calls.first?.commandLine, "'one' 'two words'", "every word quoted")
    }

    func testHugeOutputIsCutOff() throws {
        result = MCPRunResult(exitCode: 0, output: String(repeating: "x", count: 300_000), errors: "", duration: 1)
        let reply = try call(server([script("a.sh", "")]), "a")
        XCTAssertTrue(text(reply).contains("[output cut off]"))
        XCTAssertLessThan(text(reply).utf8.count, 101_000)
    }
}

final class PreflightTests: XCTestCase {
    private func script(_ header: String) -> Script {
        Script(url: URL(fileURLWithPath: "/s/Deploy.sh"), metadata: ScriptMetadataParser.parse(header))
    }

    func testAMissingToolIsNamed() {
        let problem = Preflight.problem(for: script("# @requires pod\n"), findTool: { _ in nil })
        XCTAssertTrue(problem?.contains("\u{201C}pod\u{201D}") == true, problem ?? "")
    }

    func testAScriptWithNoNeedsPasses() {
        XCTAssertNil(Preflight.problem(for: script("# @name: Plain\n"), findTool: { _ in nil }))
        XCTAssertNil(Preflight.problem(for: script("# @requires git\n"), findTool: { $0 }))
    }
}

final class AssistantDirectiveTests: XCTestCase {
    private func exposes(_ header: String) -> Bool {
        Script(url: URL(fileURLWithPath: "/s/a.sh"), metadata: ScriptMetadataParser.parse(header)).exposesToAssistants
    }

    func testTheMarker() {
        XCTAssertTrue(exposes("# @mcp\n"))
        XCTAssertTrue(exposes("# @MCP\n"))
        XCTAssertTrue(exposes("# @mcp: yes\n"))
        XCTAssertTrue(exposes("# @name: A\n# @mcp\n"))
    }

    func testOnlyTheExactDirective() {
        XCTAssertFalse(exposes("# @mcpx\n"))
        XCTAssertFalse(exposes("# mcp\n"))
        XCTAssertFalse(exposes("echo hi\n# @mcp\n"), "after the header it is just a comment")
        XCTAssertFalse(exposes(""))
    }
}

final class TerminalDirectiveTests: XCTestCase {
    private func wants(_ header: String) -> Bool {
        Script(url: URL(fileURLWithPath: "/s/a.sh"), metadata: ScriptMetadataParser.parse(header)).wantsTerminal
    }

    func testTheMarkerIsTheExactWordInTheHeaderOnly() {
        XCTAssertTrue(wants("# @terminal\n"))
        XCTAssertTrue(wants("#!/bin/zsh\n# @name: Top\n# @TERMINAL\n"))
        XCTAssertFalse(wants("# @terminals\n"))
        XCTAssertFalse(wants("# terminal\n"))
        XCTAssertFalse(wants("echo hi\n# @terminal\n"), "after the header it is just a comment")
        XCTAssertFalse(wants(""))
    }

    func testItIsIndependentOfTheOtherMarkers() {
        let script = Script(url: URL(fileURLWithPath: "/s/a.sh"), metadata: ScriptMetadataParser.parse("# @mcp\n# @terminal\n"))
        XCTAssertTrue(script.exposesToAssistants && script.wantsTerminal)
    }
}

final class MCPSetupTests: XCTestCase {
    func testAStableLinkWinsOverTheCopyInsideTheApp() {
        let bundled = "/Applications/ScriptRunnerBar.app/Contents/MacOS/srb"
        XCTAssertEqual(MCPSetup.commandPath(bundled: bundled, home: "/Users/me", isExecutable: { $0 == "/opt/homebrew/bin/srb" }), "/opt/homebrew/bin/srb")
        XCTAssertEqual(MCPSetup.commandPath(bundled: bundled, home: "/Users/me", isExecutable: { _ in true }), "/Users/me/.local/bin/srb")
        XCTAssertEqual(MCPSetup.commandPath(bundled: bundled, home: "/Users/me", isExecutable: { _ in false }), bundled)
    }

    func testTheConfigRunsSrbMcp() throws {
        let json = MCPSetup.configJSON(command: "/opt/homebrew/bin/srb")
        let config = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: [String: [String: Any]]])
        XCTAssertEqual(config["mcpServers"]?["scriptrunnerbar"]?["command"] as? String, "/opt/homebrew/bin/srb")
        XCTAssertEqual(config["mcpServers"]?["scriptrunnerbar"]?["args"] as? [String], ["mcp"])
        XCTAssertFalse(json.contains("\\/"), "paths stay readable")
    }
}
