// DatacircleAnyLanguageModel gives AnyLanguageModel (https://github.com/huggingface/AnyLanguageModel) four tools on
// Datacircle's open API: find the best GTM APIs. The API needs no key: https://api.datacircle.dev/v1 (its spec:
// https://api.datacircle.dev/v1/openapi.json). More at https://datacircle.dev

import AnyLanguageModel
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// The four tools, for a `LanguageModelSession`'s `tools` beside your own.
public enum Datacircle {
    /// The API's address.
    public static let baseURL = URL(string: "https://api.datacircle.dev/v1")!

    /// This package's version, sent in each call's User-Agent.
    public static let version = "0.1.0"

    /// The four tools' names, in the order `tools()` gives them.
    public static let names = [DatacircleListAPIsTool.toolName, DatacircleBestPlansTool.toolName,
                               DatacircleSearchPlansTool.toolName, DatacircleProviderTool.toolName]

    /// The four tools, calling `baseURL` through `session` (a timeout, a proxy: its configuration's).
    public static func tools(baseURL: URL = Datacircle.baseURL, session: URLSession = .shared) -> [any Tool] {
        [
            DatacircleListAPIsTool(baseURL: baseURL, session: session),
            DatacircleBestPlansTool(baseURL: baseURL, session: session),
            DatacircleSearchPlansTool(baseURL: baseURL, session: session),
            DatacircleProviderTool(baseURL: baseURL, session: session),
        ]
    }
}

/// `datacircle_list_apis`: the GTM APIs on Datacircle's sheet, `GET /apis`.
public struct DatacircleListAPIsTool: Tool {
    public static let toolName = "datacircle_list_apis"
    public let name = DatacircleListAPIsTool.toolName
    public let description = "Lists the GTM APIs on Datacircle's sheet (https://datacircle.dev), with each API's slug, how many plans and providers it has and its best plan. Call it for an API's slug you don't know: datacircle_best_plans takes a slug, like email-finder. A provider's plans are in datacircle_search_plans and datacircle_provider."

    @Generable
    public struct Arguments {
        @Guide(description: "Words of the API's name or slug, like email or linkedin profile: the APIs that hold the most of them come first. The sheet's order when left out")
        public var query: String?

        @Guide(description: "How many APIs to give, 1 to 200. 10 when left out: the sheet has about 150", .range(1...200))
        public var limit: Int?
    }

    private let client: Client

    public init(baseURL: URL = Datacircle.baseURL, session: URLSession = .shared) {
        client = Client(baseURL: baseURL, session: session)
    }

    /// The tool's JSON, or `{"error": ...}` with the API's words or the failure's.
    public func call(arguments: Arguments) async throws -> String {
        try await answer { try await listAPIs(client, query: arguments.query, limit: arguments.limit) }
    }
}

/// `datacircle_best_plans`: an API's plans, best first by score, `GET /apis/{slug}/best`.
public struct DatacircleBestPlansTool: Tool {
    public static let toolName = "datacircle_best_plans"
    public let name = DatacircleBestPlansTool.toolName
    public let description = "Gives an API's plans best first by their score out of 100 on Datacircle's benchmark (https://datacircle.dev), each with its rank, provider, plan, $ per 1,000 calls and its page. perThousand is a plan's price of 1,000 items in dollars, pay the plan's whole price in its currency."

    @Generable
    public struct Arguments {
        @Guide(description: "The API's slug, like email-finder or linkedin-profile, as datacircle_list_apis gives it")
        public var slug: String

        @Guide(description: "How many plans to give, 1 to 50. 10 when left out", .range(1...50))
        public var limit: Int?
    }

    private let client: Client

    public init(baseURL: URL = Datacircle.baseURL, session: URLSession = .shared) {
        client = Client(baseURL: baseURL, session: session)
    }

    /// The tool's JSON, or `{"error": ...}` with the API's words or the failure's.
    public func call(arguments: Arguments) async throws -> String {
        try await answer { try await bestPlans(client, slug: arguments.slug, limit: arguments.limit) }
    }
}

/// `datacircle_search_plans`: every plan, or an API's, by provider or plan name, `GET /plans`.
public struct DatacircleSearchPlansTool: Tool {
    public static let toolName = "datacircle_search_plans"
    public let name = DatacircleSearchPlansTool.toolName
    public let description = "Searches every plan on Datacircle's sheet (https://datacircle.dev), or one API's, by provider or plan name, sorted by score, provider or price. Gives how many were found and up to limit of them. perThousand is a plan's price of 1,000 items in dollars, pay the plan's whole price in its currency."

    @Generable
    public struct Arguments {
        @Guide(description: "Only this API's plans: its name or slug, like email-finder. A provider's name goes in query, never here. Every API when left out")
        public var api: String?

        @Guide(description: "Words that must all appear in the provider's or plan's name, like bright data")
        public var query: String?

        @Guide(description: "score (best first, the default), provider (A to Z) or price ($ per 1,000, lowest first)", .anyOf(["score", "provider", "price"]))
        public var sort: String?

        @Guide(description: "How many plans to give, 1 to 50. 10 when left out", .range(1...50))
        public var limit: Int?

        @Guide(description: "How many found plans to skip first. 0 when left out", .minimum(0))
        public var offset: Int?
    }

    private let client: Client

    public init(baseURL: URL = Datacircle.baseURL, session: URLSession = .shared) {
        client = Client(baseURL: baseURL, session: session)
    }

    /// The tool's JSON, or `{"error": ...}` with the API's words or the failure's.
    public func call(arguments: Arguments) async throws -> String {
        try await answer {
            try await searchPlans(client, api: arguments.api, query: arguments.query, sort: arguments.sort,
                                  limit: arguments.limit, offset: arguments.offset)
        }
    }
}

/// `datacircle_provider`: the APIs one provider sells and its rank on each, `GET /providers/{slug}`.
public struct DatacircleProviderTool: Tool {
    public static let toolName = "datacircle_provider"
    public let name = DatacircleProviderTool.toolName
    public let description = "Gives the APIs one provider sells and its rank on each on Datacircle's benchmark (https://datacircle.dev), with its best plan there, its best rank first. total counts the APIs it sells, ranked those where it has a rank (its place among the API's providers, 1 the best)."

    @Generable
    public struct Arguments {
        @Guide(description: "The provider's slug, like bright-data, or its name, like Bright Data: the name is made a slug")
        public var slug: String

        @Guide(description: "How many of its APIs to give, its best rank first, 1 to 200. 10 when left out", .range(1...200))
        public var limit: Int?
    }

    private let client: Client

    public init(baseURL: URL = Datacircle.baseURL, session: URLSession = .shared) {
        client = Client(baseURL: baseURL, session: session)
    }

    /// The tool's JSON, or `{"error": ...}` with the API's words or the failure's.
    public func call(arguments: Arguments) async throws -> String {
        try await answer { try await provider(client, slug: arguments.slug, limit: arguments.limit) }
    }
}
