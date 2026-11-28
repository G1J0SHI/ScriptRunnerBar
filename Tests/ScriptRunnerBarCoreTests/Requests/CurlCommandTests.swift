@testable import ScriptRunnerBarCore
import XCTest

final class ShellWordsTests: XCTestCase {
    func testSplitsLikeAShellWithoutRunningAnything() throws {
        XCTAssertEqual(try ShellWords.split("curl  -s\thttps://x.dev"), ["curl", "-s", "https://x.dev"])
        XCTAssertEqual(try ShellWords.split("a 'b c' \"d e\" f\\ g"), ["a", "b c", "d e", "f g"])
        XCTAssertEqual(try ShellWords.split("a '' b"), ["a", "", "b"], "an empty quoted word is still a word")
        XCTAssertEqual(try ShellWords.split("say' it'\"s\""), ["say its"], "adjacent quoted parts join")
    }

    func testDoubleQuotesOnlyEscapeWhatAShellEscapes() throws {
        XCTAssertEqual(try ShellWords.split(#""a \"b\" \\ \$HOME \n""#), [#"a "b" \ $HOME \n"#])
    }

    func testVariablesAreSentAsWritten() throws {
        XCTAssertEqual(try ShellWords.split("-H \"Authorization: Bearer $TOKEN\" $HOME"), ["-H", "Authorization: Bearer $TOKEN", "$HOME"])
    }

    func testLineContinuationsAndCommentsFromCopiedCommands() throws {
        let copied = """
        # fetch the user
        curl 'https://x.dev' \\
          -H 'Accept: application/json' \\\r
          --compressed
        """
        XCTAssertEqual(try ShellWords.split(copied), ["curl", "https://x.dev", "-H", "Accept: application/json", "--compressed"])
        XCTAssertEqual(try ShellWords.split("a#b"), ["a#b"], "# only starts a comment at the start of a word")
    }

    /// Chrome's "Copy as cURL" uses $'…' for bodies with quotes or newlines.
    func testAnsiCQuotingFromChrome() throws {
        XCTAssertEqual(try ShellWords.split(#"$'{"a":"it\'s"}\n' $'\x41\u00e9\101\t'"#), [#"{"a":"it's"}"# + "\n", "A\u{e9}A\t"])
    }

    func testRefusesAnythingThatWouldRunAnotherCommand() {
        for (text, syntax) in [("curl x | jq .", "|"), ("curl x; rm y", ";"), ("curl x > out", ">"), ("curl $(whoami)", "$(\u{2026})"),
                               ("curl `id`", "`\u{2026}`"), ("curl \"$(id)\"", "$(\u{2026})")]
        {
            XCTAssertThrowsError(try ShellWords.split(text), text) { error in
                XCTAssertEqual(error as? ShellWords.SplitError, .unsupported(syntax), text)
            }
        }
        XCTAssertEqual(try ShellWords.split("curl 'a | b; c > d $(e)'"), ["curl", "a | b; c > d $(e)"], "quoted, it's just text")
        XCTAssertEqual(try ShellWords.split("curl http://x?a=1&b=2"), ["curl", "http://x?a=1&b=2"], "a bare & in a URL is kept")
    }

    func testUnclosedQuotesAreReported() {
        for text in ["curl 'abc", "curl \"abc", "curl $'abc"] {
            XCTAssertThrowsError(try ShellWords.split(text)) { XCTAssertEqual($0 as? ShellWords.SplitError, .unterminatedQuote) }
        }
    }
}

final class CurlCommandTests: XCTestCase {
    func testReadsMethodURLHeadersAndBody() throws {
        let curl = try CurlCommand(parsing: """
        curl -X post 'https://api.example.com/v1/items?draft=1' -H 'Content-Type: application/json' \\
          -H "Authorization: Bearer abc" --data-raw '{"name":"x"}' --compressed
        """)

        XCTAssertEqual(curl.method, "POST")
        XCTAssertEqual(curl.url, "https://api.example.com/v1/items?draft=1")
        XCTAssertEqual(curl.headers, [.init(name: "Content-Type", value: "application/json"), .init(name: "Authorization", value: "Bearer abc")])
        XCTAssertEqual(curl.body, #"{"name":"x"}"#)
        XCTAssertEqual(curl.summary, "POST api.example.com/v1/items")
        XCTAssertEqual(curl.host, "api.example.com")
    }

    func testInfersTheMethodTheWayCurlDoes() throws {
        XCTAssertEqual(try CurlCommand(parsing: "curl x.dev").method, "GET")
        XCTAssertEqual(try CurlCommand(parsing: "curl -d a=1 x.dev").method, "POST")
        XCTAssertEqual(try CurlCommand(parsing: "curl -F f=@a.png x.dev").method, "POST")
        XCTAssertEqual(try CurlCommand(parsing: "curl --json '{}' x.dev").method, "POST")
        XCTAssertEqual(try CurlCommand(parsing: "curl -G -d q=1 x.dev").method, "GET")
        XCTAssertEqual(try CurlCommand(parsing: "curl -I x.dev").method, "HEAD")
        XCTAssertEqual(try CurlCommand(parsing: "curl -T file x.dev").method, "PUT")
        XCTAssertEqual(try CurlCommand(parsing: "curl -XDELETE x.dev").method, "DELETE", "a value can be attached")
        XCTAssertEqual(try CurlCommand(parsing: "curl -sSLX PATCH x.dev").method, "PATCH", "…or end a cluster")
    }

    func testURLsWithoutASchemeAndFromTheUrlOption() throws {
        XCTAssertEqual(try CurlCommand(parsing: "curl localhost:3000/api/health").summary, "GET localhost:3000/api/health", "the port stays: it tells local servers apart")
        XCTAssertEqual(try CurlCommand(parsing: "curl 'x.dev/items/{{1}}'").summary, "GET x.dev/items/{{1}}", "placeholders read as typed")
        XCTAssertEqual(try CurlCommand(parsing: "curl --url https://x.dev/a -s").url, "https://x.dev/a")
        XCTAssertEqual(try CurlCommand(parsing: "$ curl https://x.dev").url, "https://x.dev", "a pasted prompt is ignored")
        XCTAssertEqual(try CurlCommand(parsing: "/usr/bin/curl https://x.dev").url, "https://x.dev")
    }

    func testOtherWaysOfSendingHeadersAreShown() throws {
        let curl = try CurlCommand(parsing: "curl -u me:secret -A agent -b 'a=1' -b jar.txt -e https://ref x.dev")
        XCTAssertEqual(curl.headers.map(\.name), ["Authorization", "User-Agent", "Cookie", "Referer"])
        XCTAssertEqual(curl.headers.first?.value, "Basic (me)", "the password isn't shown")
    }

    func testExplainsWhatIsWrong() {
        let cases: [(String, CurlCommand.ParseError)] = [
            ("", .empty), ("   \n", .empty),
            ("wget https://x.dev", .notCurl("wget")),
            ("curl -H 'A: b'", .noURL),
            ("curl -d {\"a\": 1} x.dev", .severalURLs("1}", "x.dev")),
            ("curl x.dev -H", .missingValue("-H")),
            ("curl 'x.dev", .unterminatedQuote),
            ("curl x.dev | jq", .unsupported("|")),
        ]
        for (text, expected) in cases {
            XCTAssertThrowsError(try CurlCommand(parsing: text), text) { XCTAssertEqual($0 as? CurlCommand.ParseError, expected, text) }
        }
        XCTAssertNotNil(CurlCommand.ParseError.severalURLs("a", "b").errorDescription?.contains("quotes"))
    }

    /// The app shows the response itself, so options that would redirect or hide it are dropped.
    func testRunArgumentsDropOnlyTheOptionsThatTakeOverTheOutput() throws {
        let curl = try CurlCommand(parsing: "curl -sSLo out.json -w '%{http_code}' -i --fail -H 'A: b' -D h.txt -k https://x.dev -v")
        XCTAssertEqual(curl.runArguments, ["-L", "-H", "A: b", "-k", "https://x.dev", "-v"])
    }

    func testRunArgumentsKeepEverythingElseExactly() throws {
        let curl = try CurlCommand(parsing: #"curl https://x.dev --data-binary $'line1\nline2' --resolve x.dev:443:127.0.0.1 --http1.1"#)
        XCTAssertEqual(curl.runArguments, ["https://x.dev", "--data-binary", "line1\nline2", "--resolve", "x.dev:443:127.0.0.1", "--http1.1"])
    }
}

@MainActor
final class RequestLibraryTests: XCTestCase {
    private func makeLibrary() -> (RequestLibrary, PreferenceStore) {
        let defaults = UserDefaults(suiteName: "RequestLibraryTests-\(UUID().uuidString)")!
        let preferences = PreferenceStore(defaults: defaults)
        return (RequestLibrary(preferences: preferences), preferences)
    }

    func testSavesUpdatesDuplicatesAndRemovesAndPersistsEachChange() throws {
        let (library, preferences) = makeLibrary()
        var changes = 0
        library.onChange = { changes += 1 }

        let request = SavedRequest(name: "Health", command: "curl localhost:3000/health")
        library.save(request)
        library.save(SavedRequest(id: request.id, name: "Health check", command: request.command))
        let copy = try XCTUnwrap(library.duplicate(id: request.id))

        XCTAssertEqual(library.requests.map(\.name), ["Health check", "Health check copy"])
        XCTAssertNotEqual(copy.id, request.id)
        XCTAssertEqual(RequestLibrary(preferences: preferences).requests, library.requests, "survives a relaunch")

        library.remove(id: request.id)
        XCTAssertEqual(library.requests.map(\.id), [copy.id])
        XCTAssertEqual(changes, 4)
    }

    func testARequestBecomesARunnableScript() throws {
        let (library, _) = makeLibrary()
        let request = SavedRequest(name: "Octocat", command: "curl -H 'Accept: application/json' https://api.github.com/users/octocat")
        library.save(request)
        let cache = try ScriptFixture()

        let script = try XCTUnwrap(library.scripts(cachedIn: cache.directory).first)

        XCTAssertEqual(script.id, "request:\(request.id.uuidString)")
        XCTAssertTrue(script.isRequest)
        XCTAssertFalse(script.isBuiltIn)
        XCTAssertFalse(script.isUserFile)
        XCTAssertEqual(script.displayName, "Octocat")
        XCTAssertEqual(script.subtitle, "GET api.github.com/users/octocat")
        XCTAssertTrue(script.matches(filter: "github"), "the URL is searchable")
        XCTAssertEqual(script.workingDirectory, FileManager.default.homeDirectoryForCurrentUser)

        try script.prepareToRun()
        XCTAssertTrue(FileManager.default.isExecutableFile(atPath: script.url.path))
        XCTAssertTrue(script.url.path.hasPrefix(cache.directory.path), "only ever written to the cache")
    }

    /// The pasted arguments reach curl exactly, quoted so the shell expands nothing in them.
    func testTheCommandQuotesEveryPastedArgument() {
        let request = SavedRequest(name: "It's", command: "curl -H 'X: $(rm -rf ~)' 'https://x.dev/?a=1&b=$HOME'")
        let script = Script(request: request, cachedIn: URL(fileURLWithPath: "/tmp/cache"))

        let command = ShellCommand.command(for: script, arguments: "-v")

        XCTAssertEqual(command, #"'/tmp/cache/send-request.zsh' 'It'\''s' '-H' 'X: $(rm -rf ~)' 'https://x.dev/?a=1&b=$HOME' -v"#)
    }
}
