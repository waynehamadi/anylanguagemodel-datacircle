# Datacircle tools for AnyLanguageModel

Find the best GTM APIs. We benchmark all the GTM APIs and we put the results on our website.

Website: https://datacircle.dev

This Swift package gives [AnyLanguageModel](https://github.com/huggingface/AnyLanguageModel) four tools on Datacircle's open API, https://api.datacircle.dev/v1. You need no key and no account.

| Tool | What the tool gives | Call |
| --- | --- | --- |
| `datacircle_list_apis` | Every GTM API on Datacircle, with the API's slug, number of plans, number of providers and best plan | `GET /apis` |
| `datacircle_best_plans` | One API's plans, sorted by score out of 100, best first. Each plan comes with a rank and a price per 1,000 calls | `GET /apis/{slug}/best` |
| `datacircle_search_plans` | Plans that match a provider or plan name, on all APIs or on one API. Sort by score, provider or price | `GET /plans` |
| `datacircle_provider` | The APIs a provider sells, and the provider's rank on each API | `GET /providers/{slug}` |

## Install

Add the package to your `Package.swift`:

```swift
dependencies: [
    .package(url: "https://github.com/waynehamadi/anylanguagemodel-datacircle.git", from: "0.1.0"),
],
targets: [
    .target(name: "YourApp", dependencies: [
        .product(name: "DatacircleAnyLanguageModel", package: "anylanguagemodel-datacircle"),
    ]),
]
```

In Xcode, choose File > Add Package Dependencies and enter `https://github.com/waynehamadi/anylanguagemodel-datacircle.git`.

The package works with AnyLanguageModel 1.0.0 and later, on Apple platforms and on Linux.

## Use

`Datacircle.tools()` gives the four tools for a `LanguageModelSession`. The session calls them when the model asks.

```swift
import AnyLanguageModel
import DatacircleAnyLanguageModel
import Foundation

let model = OllamaLanguageModel(
    baseURL: URL(string: "https://ollama.com")!,
    apiKey: ProcessInfo.processInfo.environment["OLLAMA_API_KEY"]!,
    model: "gpt-oss:120b"
)
let session = LanguageModelSession(model: model, tools: Datacircle.tools())
let response = try await session.respond(to: "Who are the 3 best providers for the email-finder API?")
print(response.content)
```

`Datacircle.tools()` works with each model of AnyLanguageModel: Apple's, MLX, llama.cpp, Ollama, OpenAI, Anthropic and Gemini.

Your own tools can go in the same session: `Datacircle.tools() + [WeatherTool()]`. You can also pick one tool, like `DatacircleBestPlansTool()`.

## Call a tool yourself

```swift
let tool = DatacircleBestPlansTool()
let json = try await tool.call(arguments: .init(slug: "email-finder", limit: 3))
```

Each tool gives back a JSON object as text. Each plan comes with a rank, provider, plan, score, price per 1,000 (`perThousand`, in dollars) and a page on datacircle.dev. That page lists every field. The slug arguments also take an API's or a provider's name.

For an unknown slug, the API gives no data. The tool then gives the model `{"error": "..."}`. The error holds the API's own words and the right value to send. The model can then call again. The tool also gives the model a network failure as `{"error": "..."}`. The tools throw only on a canceled task. A throw ends the model's whole response.

`Datacircle.tools(session:)` takes your own `URLSession`, for a timeout or a proxy. Each tool's `init` also takes a `URLSession`.

## Network

Each tool call makes HTTPS GET requests to https://api.datacircle.dev/v1 and nothing else. A request holds only the tool's own arguments: no key, no config, nothing from your chats. The API takes up to 60 calls a minute from one IP address. After a rate limit error from the API, the tool waits once, for a minute at most. The package depends on AnyLanguageModel alone. The package stores nothing.

## Links

- Datacircle: https://datacircle.dev
- The API: https://datacircle.dev/api
- The API's spec: https://api.datacircle.dev/v1/openapi.json
- The meaning of each key: https://datacircle.dev/fields

MIT license.
