import Foundation

enum OnlineServiceError: Error {
    case unavailable
    case empty
    case invalidTime
}

private struct HitokotoPayload: Decodable {
    let hitokoto: String
    let from: String?
    let from_who: String?
}

struct TimeSyncResult {
    let offset: TimeInterval
    let roundTrip: TimeInterval
    let uncertainty: TimeInterval
    let source: String
    let sampleCount: Int
}

private struct TimeSample {
    let offset: TimeInterval
    let roundTrip: TimeInterval
    let uncertainty: TimeInterval
    let source: String
}

/// The three optional online abilities of Lumi. Only generic GET requests are
/// sent; no journal entries, settings, or personal identifiers are included.
enum OnlineService {
    private static let quoteBase = "https://v1.hitokoto.cn/?encode=json&c=i&min_length=8&max_length=32"
    private static let hotSources = ["https://60s.crystelf.top/v2/weibo", "https://60s.7se.cn/v2/weibo"]
    /// The official rednote route has been returning 500 when Xiaohongshu
    /// rejects its upstream crawl. Keep several independent 60s deployments so
    /// one broken source cannot make the whole card fail; the first verified
    /// public instance is tried first and every later one is a fallback.
    private static let rednoteSources = [
        "https://60s.mizhoubaobei.top/v2/rednote",
        "https://uapis.cn/api/v1/misc/hotboard?type=xiaohongshu",
        "https://60s.viki.moe/v2/rednote",
        "https://60s-api.viki.moe/v2/rednote",
        "https://60s.crystelf.top/v2/rednote",
    ]
    private static let gentleGuard: Set<Character> = Set("杀戳血尸鬼死病穷哭泪悲哀愁恨苦战乱饥灾亡墓棺狱刑囚淫毒赌枪炮叹涕".map { $0 })
    private static let timeSession: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        configuration.timeoutIntervalForRequest = 2.3
        configuration.timeoutIntervalForResource = 2.7
        configuration.waitsForConnectivity = false
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil
        return URLSession(configuration: configuration)
    }()

    private enum TimeSource: String {
        case suning
        case cloudflare
        case icloud
        case baidu
        case qq
    }

    static func isGentle(_ text: String) -> Bool {
        text.count >= 4 && !text.contains(where: { gentleGuard.contains($0) })
    }

    private static func get(_ url: URL, timeout: TimeInterval = 10) async throws -> Data {
        var request = URLRequest(url: url)
        request.timeoutInterval = timeout
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("Lumi/1.5.27 (iPhone; iOS)", forHTTPHeaderField: "User-Agent")
        request.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw OnlineServiceError.unavailable
        }
        return data
    }

    static func fetchQuote() async throws -> OnlineQuote {
        var lastError: Error?
        for attempt in 0..<3 {
            do {
                let stamp = Int(Date().timeIntervalSince1970 * 1000)
                guard let url = URL(string: "\(quoteBase)&_=\(stamp)\(attempt)") else { throw OnlineServiceError.unavailable }
                let data = try await get(url)
                let value = try JSONDecoder().decode(HitokotoPayload.self, from: data)
                let text = value.hitokoto.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !text.isEmpty else { throw OnlineServiceError.empty }
                if !isGentle(text) && attempt < 2 { continue }
                return OnlineQuote(
                    text: String(text.prefix(120)),
                    source: String((value.from ?? "").prefix(60)),
                    author: String((value.from_who ?? "").prefix(60)),
                    origin: "hitokoto.cn",
                    fetchedAt: Date()
                )
            } catch {
                lastError = error
            }
        }
        throw lastError ?? OnlineServiceError.unavailable
    }

    /// Fast, system-clock-first check: five public time sources are probed in
    /// parallel (millisecond JSON where available, HTTP Date otherwise). All
    /// requests share a ~2.3s timeout so the clock never waits for a slow
    /// timezone API; the median rejects stale/outlier servers and the lowest
    /// latency samples are combined with RTT-midpoint compensation.
    static func syncTime() async throws -> TimeSyncResult {
        let nonce = String(Int(Date().timeIntervalSince1970 * 1000))
        let samples: [TimeSample] = await withTaskGroup(of: TimeSample?.self) { group in
            for source in [TimeSource.suning, .cloudflare, .icloud, .baidu, .qq] {
                for attempt in 0..<2 {
                    group.addTask {
                        try? await probeTime(source, nonce: "\(nonce)-\(attempt)")
                    }
                }
            }
            var found: [TimeSample] = []
            for await sample in group {
                if let sample { found.append(sample) }
            }
            return found
        }

        let plausible = samples.filter { abs($0.offset) <= 86_400 }
        guard !plausible.isEmpty else { throw OnlineServiceError.invalidTime }
        let ordered = plausible.map(\.offset).sorted()
        let median = ordered[ordered.count / 2]
        let coherent = plausible.filter { abs($0.offset - median) <= 1.5 }
        guard !coherent.isEmpty else { throw OnlineServiceError.invalidTime }
        let bestUncertainty = coherent.map(\.uncertainty).min() ?? 0.5
        let elite = coherent.filter { $0.uncertainty <= max(bestUncertainty * 2.5, bestUncertainty + 0.12) }
        guard !elite.isEmpty else { throw OnlineServiceError.invalidTime }

        let totalWeight = elite.reduce(0.0) { $0 + 1.0 / max(0.02, $1.uncertainty * $1.uncertainty) }
        let offset = elite.reduce(0.0) { partial, sample in
            let weight = 1.0 / max(0.02, sample.uncertainty * sample.uncertainty)
            return partial + sample.offset * weight
        } / max(0.0001, totalWeight)
        let rms = sqrt(elite.reduce(0.0) { $0 + $1.uncertainty * $1.uncertainty } / Double(elite.count))
        let sources = Array(Set(elite.map(\.source))).sorted().joined(separator: " + ")
        let roundTrip = elite.map(\.roundTrip).min() ?? 0
        return TimeSyncResult(
            offset: max(-86_400, min(86_400, offset)),
            roundTrip: roundTrip,
            uncertainty: max(0.03, min(1.0, rms)),
            source: sources,
            sampleCount: elite.count
        )
    }

    private static func durationSeconds(_ duration: Duration) -> TimeInterval {
        let parts = duration.components
        return Double(parts.seconds) + Double(parts.attoseconds) / 1_000_000_000_000_000_000
    }

    private static func timedRequest(_ url: URL, method: String = "GET") async throws -> (data: Data, response: HTTPURLResponse, midpoint: TimeInterval, rtt: TimeInterval) {
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.timeoutInterval = 2.3
        request.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        request.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
        request.setValue("*/*", forHTTPHeaderField: "Accept")
        let monoStart = ContinuousClock.now
        let systemStart = Date().timeIntervalSince1970
        let (data, response) = try await timeSession.data(for: request)
        let rtt = max(0, durationSeconds(monoStart.duration(to: ContinuousClock.now)))
        guard let http = response as? HTTPURLResponse, (200..<400).contains(http.statusCode) else {
            throw OnlineServiceError.unavailable
        }
        return (data, http, systemStart + rtt / 2, rtt)
    }

    private static func probeTime(_ source: TimeSource, nonce: String) async throws -> TimeSample {
        switch source {
        case .suning:
            guard let url = URL(string: "https://f.m.suning.com/api/ct.do?_=\(nonce)") else { throw OnlineServiceError.unavailable }
            let result = try await timedRequest(url)
            guard let object = try JSONSerialization.jsonObject(with: result.data) as? [String: Any],
                  let raw = object["currentTime"],
                  let millis = Double("\(raw)"),
                  millis > 1_500_000_000_000 else { throw OnlineServiceError.invalidTime }
            return TimeSample(
                offset: millis / 1000 - result.midpoint,
                roundTrip: result.rtt,
                uncertainty: result.rtt / 2 + 0.01,
                source: "苏宁授时"
            )
        case .cloudflare:
            guard let url = URL(string: "https://www.cloudflare.com/cdn-cgi/trace?_=\(nonce)") else { throw OnlineServiceError.unavailable }
            let result = try await timedRequest(url)
            let text = String(data: result.data, encoding: .utf8) ?? ""
            let line = text.split(separator: "\n").first { $0.hasPrefix("ts=") }
            let raw = line.map { String($0.dropFirst(3)) } ?? ""
            guard let epoch = Double(raw), epoch > 1_500_000_000 else { throw OnlineServiceError.invalidTime }
            return TimeSample(
                offset: epoch - result.midpoint,
                roundTrip: result.rtt,
                uncertainty: result.rtt / 2 + 0.5,
                source: "Cloudflare"
            )
        case .icloud, .baidu, .qq:
            let address: String
            let name: String
            switch source {
            case .icloud: address = "https://www.icloud.com/"; name = "iCloud"
            case .baidu: address = "https://www.baidu.com/"; name = "百度"
            default: address = "https://www.qq.com/"; name = "腾讯"
            }
            guard let url = URL(string: address + "?_=\(nonce)") else { throw OnlineServiceError.unavailable }
            let result = try await timedRequest(url, method: "HEAD")
            guard let raw = result.response.value(forHTTPHeaderField: "Date") else { throw OnlineServiceError.invalidTime }
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.timeZone = TimeZone(secondsFromGMT: 0)
            formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss 'GMT'"
            guard let date = formatter.date(from: raw) else { throw OnlineServiceError.invalidTime }
            return TimeSample(
                offset: date.timeIntervalSince1970 - result.midpoint,
                roundTrip: result.rtt,
                uncertainty: result.rtt / 2 + 0.5,
                source: name
            )
        }
    }

    static func fetchHot(feed: LumiHotFeed = .weibo) async throws -> (items: [HotItem], source: String) {
        var lastError: Error?
        let sources = feed == .weibo ? hotSources : rednoteSources
        for source in sources {
            do {
                let stamp = Int(Date().timeIntervalSince1970 * 1000)
                // The public rednote mirror treats a cache-buster query as an
                // invalid route and returns 500; the weibo deployments accept it.
                let cacheBusted = feed == .weibo ? "?_=\(stamp)" : ""
                guard let url = URL(string: source + cacheBusted) else { throw OnlineServiceError.unavailable }
                let data = try await get(url)
                guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                    throw OnlineServiceError.empty
                }
                // 60s deployments use `data`; the independent uapis fallback
                // uses `list`. Accept both so one upstream shape change cannot
                // make the whole card look offline.
                let rows = (object["data"] as? [[String: Any]]) ?? (object["list"] as? [[String: Any]]) ?? []
                guard !rows.isEmpty else { throw OnlineServiceError.empty }
                var items: [HotItem] = []
                for row in rows.prefix(30) {
                    guard let title = (row["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                          !title.isEmpty else { continue }
                    let rawLink = (row["link"] as? String) ?? (row["url"] as? String) ?? ""
                    let link = feed == .weibo ? validWeiboLink(rawLink) : validRednoteLink(rawLink)
                    let h = hotNumber(row["hot_value"] ?? row["hot"] ?? row["num"] ?? row["score"] ?? 0)
                    items.append(HotItem(title: String(title.prefix(120)), url: link, hot: max(0, h)))
                    if items.count >= 12 { break }
                }
                if items.isEmpty { throw OnlineServiceError.empty }
                return (items, feed == .weibo ? "微博热搜 · 60s API" : "小红书热点 · 60s API")
            } catch {
                lastError = error
            }
        }
        throw lastError ?? OnlineServiceError.unavailable
    }

    private static func validWeiboLink(_ raw: String) -> String {
        guard let url = URL(string: raw),
              url.scheme?.lowercased() == "https",
              let host = url.host?.lowercased(),
              host == "s.weibo.com" || host.hasSuffix(".weibo.com") else { return "" }
        return url.absoluteString
    }

    private static func validRednoteLink(_ raw: String) -> String {
        guard let url = URL(string: raw),
              url.scheme?.lowercased() == "https",
              let host = url.host?.lowercased(),
              host == "xiaohongshu.com" || host.hasSuffix(".xiaohongshu.com") else { return "" }
        return url.absoluteString
    }

    private static func hotNumber(_ value: Any) -> Int {
        if let number = value as? NSNumber { return number.intValue }
        let text = "\(value)".trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        var multiplier = 1.0
        var numberPart = text
        if numberPart.hasSuffix("w") || numberPart.hasSuffix("万") {
            multiplier = 10_000
            numberPart.removeLast()
        } else if numberPart.hasSuffix("k") {
            multiplier = 1_000
            numberPart.removeLast()
        }
        return Int((Double(numberPart.filter { "0123456789.".contains($0) }) ?? 0) * multiplier)
    }
}
