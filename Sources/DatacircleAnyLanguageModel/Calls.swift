import Foundation

/// A plan holds about 90 keys (its terms of use, its aggregators...); these choose a plan, the rest is on its page: 10
/// plans of these keys take about 2,500 bytes of a model's context.
private let planKeys = ["api", "rank", "provider", "plan", "score", "perThousand", "notFoundPerThousand", "billing", "pay",
                        "currency", "page"]

private func brief(_ item: [String: JSON], _ keys: [String]) -> [String: JSON] {
    var kept: [String: JSON] = [:]
    for key in keys {
        if let value = item[key], value != .null { kept[key] = value }
    }
    return kept
}

private func briefPlans(_ plans: JSON?) -> JSON {
    .array((plans?.objects ?? []).map { .object(brief($0, planKeys)) })
}

private func quoted(_ s: String) -> String { JSON.string(s).text }

private func trimmed(_ s: String?) -> String { (s ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }

/// Tells a model that sent a provider's name to an API's tool where a provider's plans are.
private let forProvider = "A provider's plans: datacircle_search_plans with its name as query, like bright data, or datacircle_provider."

func listAPIs(_ client: Client, query: String?, limit limitAsked: Int?) async throws -> JSON {
    let query = trimmed(query)
    let apis = try await client.get("/apis")
    let words = query.lowercased().replacingOccurrences(of: "-", with: " ").split(whereSeparator: { $0.isWhitespace }).map(String.init)
    var found: [(matched: Int, api: [String: JSON])] = []
    for api in apis.objects {
        let name = ((api["api"]?.string ?? "") + " " + (api["slug"]?.string ?? "").replacingOccurrences(of: "-", with: " ")).lowercased()
        let matched = words.filter { name.contains($0) }.count
        if matched > 0 || words.isEmpty {
            found.append((matched, brief(api, ["api", "slug", "plans", "providers", "best", "bestPage"])))
        }
    }
    // The most words matched first, the sheet's order within each.
    found = found.enumerated().sorted { $0.element.matched != $1.element.matched ? $0.element.matched > $1.element.matched : $0.offset < $1.offset }.map { $0.element }
    let limit = (limitAsked ?? 0) > 0 ? clamp(limitAsked ?? 0, 1, 200) : 10
    var out: [String: JSON] = ["total": .int(found.count), "apis": .array(found.prefix(limit).map { .object($0.api) })]
    if !words.isEmpty && (found.isEmpty || found[0].matched < words.count) {
        // A provider's name sent as an API's, like Bright Data, whose data matches many APIs: where its plans are.
        out["note"] = .string("No API's name holds every word of \(quoted(query)). A provider's plans: datacircle_search_plans with its name as query, or datacircle_provider.")
    }
    return .object(out)
}

func bestPlans(_ client: Client, slug: String?, limit: Int?) async throws -> JSON {
    let slug = slugify(trimmed(slug))
    guard !slug.isEmpty else {
        throw DatacircleError("Give an API's slug, like email-finder: datacircle_list_apis gives every slug. " + forProvider)
    }
    var query: [(String, String)] = []
    if let limit = limit, limit > 0 { query.append(("limit", String(clamp(limit, 1, 50)))) }
    let answer: JSON
    do {
        answer = try await client.get("/apis/\(slug)/best", query)
    } catch let e as DatacircleError where e.status == 404 {
        // A provider's name sent as the API's slug: the API's words, and where a provider's plans are.
        throw DatacircleError(e.message + ". datacircle_list_apis gives every API's slug. " + forProvider, status: 404)
    }
    guard case .object(var out) = answer else { return answer }
    out["plans"] = briefPlans(out["plans"])
    return .object(out)
}

func searchPlans(_ client: Client, api: String?, query: String?, sort: String?, limit: Int?, offset: Int?) async throws -> JSON {
    var api = trimmed(api)
    var query = trimmed(query)
    let sort = trimmed(sort).lowercased()
    let limit = limit ?? 0
    let offset = offset ?? 0
    var note = ""
    var answer: JSON
    do {
        answer = try await search(client, api, query, sort, limit, offset)
    } catch let e as DatacircleError where e.status == 400 && e.message.contains("api must be") {
        if !query.isEmpty {
            // The API's answer names all 150 APIs: where they are instead.
            throw DatacircleError("No API is named \(quoted(api)). datacircle_list_apis gives every API's name and slug.", status: 400)
        }
        // A provider's name sent as the API: the plans whose provider or plan name holds it.
        (api, query) = ("", api)
        answer = try await search(client, api, query, sort, limit, offset)
        note = "No API is named \(quoted(query)): these are the plans whose provider or plan name holds it."
    }
    if answer["total"]?.number == 0 && query.contains("-") {
        // A slug sent as a name, like bright-data, which no name holds: its words, like bright data. A name with a
        // hyphen, like A-Leads, is found as it is first.
        let words = query.replacingOccurrences(of: "-", with: " ").split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        if let again = try? await search(client, api, words, sort, limit, offset) {
            answer = again
            note = (note + " No provider's or plan's name holds \(quoted(query)): these are the plans whose name holds \(quoted(words)).")
                .trimmingCharacters(in: .whitespaces)
        }
    }
    guard case .object(var out) = answer else { return answer }
    if !note.isEmpty { out["note"] = .string(note) }
    out["plans"] = briefPlans(out["plans"])
    return .object(out)
}

private func search(_ client: Client, _ api: String, _ query: String, _ sort: String, _ limit: Int, _ offset: Int) async throws -> JSON {
    var q: [(String, String)] = []
    if !api.isEmpty { q.append(("api", api)) }
    if !query.isEmpty { q.append(("query", query)) }
    if ["score", "provider", "price"].contains(sort) { q.append(("sort", sort)) }
    if limit > 0 { q.append(("limit", String(clamp(limit, 1, 50)))) }
    if offset > 0 { q.append(("offset", String(offset))) }
    return try await client.get("/plans", q)
}

func provider(_ client: Client, slug: String?, limit limitAsked: Int?) async throws -> JSON {
    let slug = slugify(trimmed(slug))
    guard !slug.isEmpty else {
        throw DatacircleError("Give a provider's slug or name, like bright-data or Bright Data")
    }
    let answer: JSON
    do {
        answer = try await client.get("/providers/\(slug)")
    } catch let e as DatacircleError where e.status == 404 {
        // The API's words name its own address: the tool that finds a provider's name instead.
        throw DatacircleError(e.message + ". datacircle_search_plans with words of its name as query gives each plan's provider.", status: 404)
    }
    guard case .object(var out) = answer else { return answer }
    var apis: [[String: JSON]] = []
    for entry in out["apis"]?.objects ?? [] {
        let plans = entry["plans"]?.objects ?? []
        var kept = brief(entry, ["api", "slug", "rank", "bestPage"])
        kept["plans"] = .int(plans.count)
        if let best = bestPlan(plans) {
            kept["best"] = .object(brief(best, ["plan", "score", "perThousand", "page"]))
        }
        apis.append(kept)
    }
    // Its best rank first, the APIs where it has none last, in the API's order.
    apis = apis.enumerated().sorted { a, b in
        switch (a.element["rank"]?.number, b.element["rank"]?.number) {
        case let (x?, y?) where x != y: return x < y
        case (_?, nil): return true
        case (nil, _?): return false
        default: return a.offset < b.offset
        }
    }.map { $0.element }
    let ranked = apis.filter { $0["rank"]?.number != nil }
    let bestRank = ranked.first?["rank"]
    let bestAt = ranked.filter { $0["rank"] == bestRank }.map { $0["api"]?.string ?? "" }
    let limit = (limitAsked ?? 0) > 0 ? clamp(limitAsked ?? 0, 1, 200) : 10
    out["total"] = .int(apis.count)
    out["ranked"] = .int(ranked.count)
    // The counts in words, first of the answer's keys: gpt-oss:120b read total, after 63 APIs, as where it is ranked.
    let name = out["provider"]?.string ?? slug
    var about = "\(name) has plans on \(apis.count) APIs on Datacircle and a rank on \(ranked.count) of them (1 is the best)."
    if let rank = bestRank {
        about += " Its best rank: \(rank.text), on \(bestAt.joined(separator: ", "))."
    }
    out["about"] = .string(about)
    out["apis"] = .array(apis.prefix(limit).map { .object($0) })
    return .object(out)
}

/// A provider's best plan on an API: its lowest rank, a plan with no rank having none.
private func bestPlan(_ plans: [[String: JSON]]) -> [String: JSON]? {
    var best: [String: JSON]?
    var low = 0.0
    for plan in plans {
        if let rank = plan["rank"]?.number, best == nil || rank < low {
            best = plan
            low = rank
        }
    }
    return best ?? plans.first
}

/// Runs one call into what the model reads: its JSON, or `{"error": its words}`, which it can call again on. Only a
/// canceled call throws: a tool that throws fails the whole response, and the model never reads why.
func answer(_ call: () async throws -> JSON) async throws -> String {
    do {
        return try await call().text
    } catch let error as DatacircleError {
        return JSON.object(["error": .string(error.message)]).text
    } catch let error as CancellationError {
        throw error
    } catch let error as URLError where error.code == .cancelled {
        throw CancellationError()
    } catch {
        if Task.isCancelled { throw CancellationError() }
        return JSON.object(["error": .string("The Datacircle API can't be reached: \(error.localizedDescription)")]).text
    }
}
