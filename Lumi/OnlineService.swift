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

private struct TimePayload: Decodable {
    let year: Int
    let month: Int
    let day: Int
    let hour: Int
    let minute: Int
    let seconds: Int
    let milliSeconds: Double?
    let timeZone: String?
}

/// The three optional online abilities of Lumi. Only generic GET requests are
/// sent; no journal entries, settings, or personal identifiers are included.
enum OnlineService {
    private static let quoteBase = "https://v1.hitokoto.cn/?encode=json&c=i&min_length=8&max_length=32"
    private static let timeBase = "https://timeapi.io/api/Time/current/zone?timeZone=Asia%2FShanghai"
    private static let hotSources = ["https://60s.crystelf.top/v2/weibo", "https://60s.7se.cn/v2/weibo"]
    private static let gentleGuard: Set<Character> = Set("杀戳血尸鬼死病穷哭泪悲哀愁恨苦战乱饥灾亡墓棺狱刑囚淫毒赌枪炮叹涕".map { $0 })

    static func isGentle(_ text: String) -> Bool {
        text.count >= 4 && !text.contains(where: { gentleGuard.contains($0) })
    }

    private static func get(_ url: URL, timeout: TimeInterval = 10) async throws -> Data {
        var request = URLRequest(url: url)
        request.timeoutInterval = timeout
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("application/json", forHTTPHeaderField: "Accept")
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

    static func fetchTime() async throws -> Date {
        var lastError: Error?
        for attempt in 0..<2 {
            do {
                let stamp = Int(Date().timeIntervalSince1970 * 1000)
                guard let url = URL(string: "\(timeBase)&_=\(stamp)\(attempt)") else { throw OnlineServiceError.unavailable }
                let data = try await get(url)
                let value = try JSONDecoder().decode(TimePayload.self, from: data)
                guard value.timeZone == "Asia/Shanghai" else { throw OnlineServiceError.invalidTime }
                var gregorian = Calendar(identifier: .gregorian)
                guard let zone = TimeZone(identifier: "Asia/Shanghai") else { throw OnlineServiceError.invalidTime }
                gregorian.timeZone = zone
                var components = DateComponents()
                components.year = value.year
                components.month = value.month
                components.day = value.day
                components.hour = value.hour
                components.minute = value.minute
                components.second = value.seconds
                let millis = min(999, max(0, Int(value.milliSeconds ?? 0)))
                components.nanosecond = millis * 1_000_000
                guard let date = gregorian.date(from: components) else { throw OnlineServiceError.invalidTime }
                return date
            } catch {
                lastError = error
                if attempt == 0 { try? await Task.sleep(nanoseconds: 550_000_000) }
            }
        }
        throw lastError ?? OnlineServiceError.unavailable
    }

    static func fetchHot(feed: LumiHotFeed = .weibo) async throws -> (items: [HotItem], source: String) {
        var lastError: Error?
        let sources = feed == .weibo ? hotSources : ["https://60s.crystelf.top/v2/rednote"]
        for source in sources {
            do {
                let stamp = Int(Date().timeIntervalSince1970 * 1000)
                guard let url = URL(string: "\(source)?_=\(stamp)") else { throw OnlineServiceError.unavailable }
                let data = try await get(url)
                guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let rows = object["data"] as? [[String: Any]] else {
                    throw OnlineServiceError.empty
                }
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
