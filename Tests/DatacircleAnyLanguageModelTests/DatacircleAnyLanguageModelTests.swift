import AnyLanguageModel
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import XCTest
@testable import DatacircleAnyLanguageModel

/// Answers each request of a session from `answer`, as the API would: its status, headers and body.
final class Stub: URLProtocol {
    nonisolated(unsafe) static var answer: (URLRequest) -> (Int, [String: String], String) = { _ in (500, [:], "") }
    nonisolated(unsafe) static var seen: [URL] = []

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        Stub.seen.append(request.url!)
        let (status, headers, body) = Stub.answer(request)
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    static func session() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [Stub.self]
        return URLSession(configuration: configuration)
    }
}

func decoded(_ text: String) throws -> [String: Any] {
    try XCTUnwrap(JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any])
}

/// Calls a tool as a session does: its Arguments made of the model's JSON, then its call.
func called<T: Tool>(_ tool: T, _ json: String) async throws -> String where T.Output == String {
    try await tool.call(arguments: T.Arguments(GeneratedContent(json: json)))
}

final class OfflineTests: XCTestCase {
    func testSlugify() {
        XCTAssertEqual(slugify("Bright Data"), "bright-data")
        XCTAssertEqual(slugify("  Email Finder "), "email-finder")
        XCTAssertEqual(slugify("Société Générale"), "societe-generale")
        XCTAssertEqual(slugify("A-Leads"), "a-leads")
        XCTAssertEqual(slugify("---"), "")
    }

    func testToolsAsTheModelReadsThem() throws {
        let tools = Datacircle.tools()
        XCTAssertEqual(tools.map(\.name), Datacircle.names)
        XCTAssertEqual(Set(Datacircle.names).count, 4)
        for tool in tools {
            XCTAssertTrue(tool.description.contains("https://datacircle.dev"), tool.name)
            XCTAssertTrue(tool.includesSchemaInInstructions)
        }
        // Each schema is a $ref to its Arguments in $defs, which the session resolves before it sends the tool.
        let schemas = try tools.map { tool -> [String: Any] in
            let schema = try decoded(String(decoding: JSONEncoder().encode(tool.parameters), as: UTF8.self))
            let ref = try XCTUnwrap(schema["$ref"] as? String)
            return try XCTUnwrap((schema["$defs"] as? [String: Any])?[String(ref.dropFirst("#/$defs/".count))] as? [String: Any])
        }
        XCTAssertEqual(schemas[0]["type"] as? String, "object")
        XCTAssertEqual(Set(schemas[0]["required"] as? [String] ?? []), [])
        XCTAssertEqual(schemas[1]["required"] as? [String], ["slug"])
        XCTAssertEqual(schemas[3]["required"] as? [String], ["slug"])
        let limit = try XCTUnwrap((schemas[1]["properties"] as? [String: Any])?["limit"] as? [String: Any])
        XCTAssertEqual(limit["maximum"] as? Int, 50)
        XCTAssertEqual(limit["minimum"] as? Int, 1)
        let sort = try XCTUnwrap((schemas[2]["properties"] as? [String: Any])?["sort"] as? [String: Any])
        XCTAssertEqual(sort["enum"] as? [String], ["score", "provider", "price"])
        XCTAssertEqual(Set((schemas[2]["properties"] as? [String: Any] ?? [:]).keys), ["api", "query", "sort", "limit", "offset"])
    }

    func testArgumentsAsAModelSendsThem() throws {
        let best = try DatacircleBestPlansTool.Arguments(GeneratedContent(json: #"{"slug":"email-finder","limit":"3"}"#))
        XCTAssertEqual(best.slug, "email-finder")
        XCTAssertEqual(best.limit, 3)
        let none = try DatacircleBestPlansTool.Arguments(GeneratedContent(json: #"{"slug":"x","limit":null}"#))
        XCTAssertNil(none.limit)
        let search = try DatacircleSearchPlansTool.Arguments(GeneratedContent(json: "{}"))
        XCTAssertNil(search.api)
        XCTAssertNil(search.query)
        XCTAssertNil(search.offset)
    }

    func testNoSlugIsAdvice() async throws {
        // AnyLanguageModel 1.4 refuses arguments with no slug; 1.0 makes it empty, which the tool answers with words.
        guard let args = try? DatacircleProviderTool.Arguments(GeneratedContent(json: "{}")) else { return }
        let out = try decoded(try await DatacircleProviderTool().call(arguments: args))
        XCTAssertEqual(out["error"] as? String, "Give a provider's slug or name, like bright-data or Bright Data")
    }
}

final class StubbedAPITests: XCTestCase {
    override func setUp() {
        Stub.seen = []
    }

    func testBestPlansBrief() async throws {
        Stub.answer = { request in
            XCTAssertEqual(request.value(forHTTPHeaderField: "User-Agent"), "anylanguagemodel-datacircle/\(Datacircle.version)")
            return (200, [:], #"{"api":"Email finder","slug":"email-finder","plans":[{"rank":1,"provider":"A","plan":"Pro","score":91.5,"perThousand":2.5,"page":"https://datacircle.dev/x","terms":"long","aggregators":[1,2]}]}"#)
        }
        let tool = DatacircleBestPlansTool(session: Stub.session())
        let out = try decoded(try await called(tool, #"{"slug":"Email Finder","limit":99}"#))
        let plan = try XCTUnwrap((out["plans"] as? [[String: Any]])?.first)
        XCTAssertEqual(Set(plan.keys), ["rank", "provider", "plan", "score", "perThousand", "page"])
        XCTAssertEqual(plan["score"] as? Double, 91.5)
        XCTAssertEqual(Stub.seen.map(\.absoluteString), ["https://api.datacircle.dev/v1/apis/email-finder/best?limit=50"])
    }

    func testSearchQuery() async throws {
        Stub.answer = { _ in (200, [:], #"{"total":0,"plans":[]}"#) }
        let tool = DatacircleSearchPlansTool(session: Stub.session())
        _ = try await called(tool, #"{"api":"email-finder","query":"A+B co","sort":"Price","limit":0,"offset":20}"#)
        XCTAssertEqual(Stub.seen.map(\.absoluteString), ["https://api.datacircle.dev/v1/plans?api=email-finder&query=A%2BB%20co&sort=price&offset=20"])
    }

    func testNotFoundIsAdvice() async throws {
        Stub.answer = { _ in (404, [:], #"{"error":"No API has the slug bright-data"}"#) }
        let out = try decoded(try await called(DatacircleBestPlansTool(session: Stub.session()), #"{"slug":"Bright Data"}"#))
        let words = try XCTUnwrap(out["error"] as? String)
        XCTAssertTrue(words.hasPrefix("No API has the slug bright-data. datacircle_list_apis gives every API's slug."), words)
        let empty = try decoded(try await called(DatacircleBestPlansTool(session: Stub.session()), #"{"slug":" "}"#))
        XCTAssertTrue((empty["error"] as? String ?? "").hasPrefix("Give an API's slug"))
    }

    func testRateLimitWaitsOnce() async throws {
        nonisolated(unsafe) var calls = 0
        Stub.answer = { _ in
            calls += 1
            return calls == 1 ? (429, ["Retry-After": "1"], #"{"error":"slow down"}"#) : (200, [:], "[]")
        }
        let started = Date()
        let out = try decoded(try await called(DatacircleListAPIsTool(session: Stub.session()), "{}"))
        XCTAssertEqual(out["total"] as? Int, 0)
        XCTAssertEqual(calls, 2)
        XCTAssertGreaterThanOrEqual(Date().timeIntervalSince(started), 0.9)
    }

    func testServerErrorAndDownAreErrorOutputs() async throws {
        Stub.answer = { _ in (502, [:], "<html>bad gateway</html>") }
        var out = try decoded(try await called(DatacircleProviderTool(session: Stub.session()), #"{"slug":"x"}"#))
        XCTAssertEqual(out["error"] as? String, "The Datacircle API answered 502. Try again later")

        let down = DatacircleProviderTool(baseURL: URL(string: "http://127.0.0.1:1/v1")!)
        out = try decoded(try await called(down, #"{"slug":"x"}"#))
        let words = try XCTUnwrap(out["error"] as? String)
        XCTAssertTrue(words.hasPrefix("The Datacircle API can't be reached: "), words)
    }

    func testCancel() async throws {
        Stub.answer = { _ in (429, ["Retry-After": "30"], "{}") }
        let tool = DatacircleListAPIsTool(session: Stub.session())
        let task = Task { try await called(tool, "{}") }
        try await Task.sleep(nanoseconds: 300_000_000)
        task.cancel()
        do {
            _ = try await task.value
            XCTFail("not canceled")
        } catch {
            XCTAssertTrue(error is CancellationError, "\(error)")
        }
    }
}

/// Each tool called on the live API: DATACIRCLE_LIVE=1 swift test.
final class LiveTests: XCTestCase {
    override func setUpWithError() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["DATACIRCLE_LIVE"] == "1", "DATACIRCLE_LIVE=1 for the live calls")
    }

    func testListAPIs() async throws {
        let tool = DatacircleListAPIsTool()
        let out = try decoded(try await called(tool, #"{"query":"email finder","limit":3}"#))
        let apis = try XCTUnwrap(out["apis"] as? [[String: Any]])
        XCTAssertEqual(apis.first?["slug"] as? String, "email-finder")
        XCTAssertLessThanOrEqual(apis.count, 3)
        let all = try decoded(try await called(tool, "{}"))
        XCTAssertGreaterThan(all["total"] as? Int ?? 0, 100)
        let provider = try decoded(try await called(tool, #"{"query":"Bright Data"}"#))
        XCTAssertNotNil(provider["note"])
    }

    func testBestPlans() async throws {
        let tool = DatacircleBestPlansTool()
        let out = try decoded(try await called(tool, #"{"slug":"email-finder","limit":3}"#))
        let plans = try XCTUnwrap(out["plans"] as? [[String: Any]])
        XCTAssertEqual(plans.count, 3)
        XCTAssertEqual(plans.first?["rank"] as? Int, 1)
        XCTAssertTrue((plans.first?["page"] as? String ?? "").hasPrefix("https://datacircle.dev/"))
        let provider = try decoded(try await called(tool, #"{"slug":"Bright Data"}"#))
        XCTAssertTrue((provider["error"] as? String ?? "").contains("datacircle_search_plans"), "\(provider)")
    }

    func testSearchPlans() async throws {
        let tool = DatacircleSearchPlansTool()
        let out = try decoded(try await called(tool, #"{"query":"bright data","sort":"price","limit":2}"#))
        XCTAssertGreaterThan(out["total"] as? Int ?? 0, 0)
        XCTAssertEqual((out["plans"] as? [[String: Any]])?.count, 2)
        let asAPI = try decoded(try await called(tool, #"{"api":"Bright Data"}"#))
        XCTAssertTrue((asAPI["note"] as? String ?? "").hasPrefix("No API is named \"Bright Data\""), "\(asAPI)")
        let slug = try decoded(try await called(tool, #"{"query":"bright-data","limit":1}"#))
        XCTAssertGreaterThan(slug["total"] as? Int ?? 0, 0)
    }

    func testProvider() async throws {
        let tool = DatacircleProviderTool()
        let out = try decoded(try await called(tool, #"{"slug":"Bright Data","limit":2}"#))
        XCTAssertTrue((out["about"] as? String ?? "").hasPrefix("Bright Data has plans on"), "\(out)")
        XCTAssertLessThanOrEqual((out["apis"] as? [[String: Any]])?.count ?? 9, 2)
        let unknown = try decoded(try await called(tool, #"{"slug":"no-such-provider-xyz"}"#))
        XCTAssertNotNil(unknown["error"])
    }
}
