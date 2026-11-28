import Foundation

// MARK: - String helpers (Kotlin substringAfter/Before, isNotBlank, encodeURLParameter)

extension String {
    var nonBlank: String? { trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : self }
    var isBlank: Bool { nonBlank == nil }
    func after(_ s: String) -> String { range(of: s).map { String(self[$0.upperBound...]) } ?? self }
    func before(_ s: String) -> String { range(of: s).map { String(self[..<$0.lowerBound]) } ?? self }

    private static let unreserved = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
    var urlParam: String { addingPercentEncoding(withAllowedCharacters: Self.unreserved) ?? self }
}

func formEncode(_ params: [(String, String)]) -> String {
    params.map { "\($0.0.urlParam)=\($0.1.urlParam)" }.joined(separator: "&")
}

func queryParams(_ url: String) -> [String: String] {
    var out: [String: String] = [:]
    for item in URLComponents(string: url)?.queryItems ?? [] where out[item.name] == nil {
        out[item.name] = item.value ?? ""
    }
    return out
}

// MARK: - JSON (kotlinx JsonObject → [String: Any])

typealias JSON = [String: Any]

func parseJSONObject(_ text: String) -> JSON? {
    (try? JSONSerialization.jsonObject(with: Data(text.utf8), options: [.fragmentsAllowed])) as? JSON
}

extension Dictionary where Key == String, Value == Any {
    /// Kotlin `jsonPrimitive.content`: strings as-is, numbers/bools stringified, null/objects → nil.
    func str(_ key: String) -> String? {
        switch self[key] {
        case let s as String: return s
        case let n as NSNumber: return n.stringValue
        default: return nil
        }
    }
    func int(_ key: String) -> Int? {
        switch self[key] {
        case let n as NSNumber: return n.intValue
        case let s as String: return Int(s)
        default: return nil
        }
    }
    func int64(_ key: String) -> Int64? {
        switch self[key] {
        case let n as NSNumber: return n.int64Value
        case let s as String: return Int64(s) ?? Double(s).map { Int64($0) }
        default: return nil
        }
    }
    func double(_ key: String) -> Double? {
        switch self[key] {
        case let n as NSNumber: return n.doubleValue
        case let s as String: return Double(s)
        default: return nil
        }
    }
    func obj(_ key: String) -> JSON? { self[key] as? JSON }
    func arr(_ key: String) -> [Any]? { self[key] as? [Any] }
}

// MARK: - Errors

struct MiAuthError: LocalizedError {
    enum Kind { case generic, invalidCredential, needsVerification, missingDeviceId, missingPassToken, stsFailed }
    let message: String
    var kind: Kind = .generic
    var notificationUrl: String?
    var businessCode: Int?
    var errorDescription: String? { message }
}

enum MiApiError: LocalizedError {
    case authExpired(String = "Mi session expired")
    case network(String)
    case rateLimited(String = "Mi cloud rate limited the request")
    case server(code: Int, String)
    case unexpected(String)

    var errorDescription: String? {
        switch self {
        case .authExpired(let m), .network(let m), .rateLimited(let m), .server(_, let m), .unexpected(let m): return m
        }
    }

    var isRetryable: Bool {
        switch self {
        case .authExpired: return false
        case .server(let code, _): return code >= 500 || code == 0
        default: return true
        }
    }

    static func isAuthBusinessCode(_ code: Int) -> Bool { [3, 401, 403, 1002, 10017, 70016].contains(code) }

    static func looksLikeAuthMessage(_ message: String?) -> Bool {
        guard let m = message?.nonBlank?.lowercased() else { return false }
        return ["login", "log in", "token", "unauth", "not auth", "expired", "session",
                "invalid user", "please login", "re-login", "relogin"].contains { m.contains($0) }
    }

    /// Maps URLSession failures to typed errors (Ktor transport mapping parity).
    static func from(_ error: Error) -> MiApiError {
        if let e = error as? MiApiError { return e }
        if (error as? URLError) != nil { return .network(error.localizedDescription) }
        return .unexpected(error.localizedDescription)
    }
}

// MARK: - HTTP

struct HTTPResult {
    let status: Int
    let response: HTTPURLResponse
    let data: Data
    var text: String { String(decoding: data, as: UTF8.self) }
    func header(_ name: String) -> String? { response.value(forHTTPHeaderField: name) }

    /// One synthesized `name=value[; Max-Age=0]` entry per Set-Cookie (URLSession merges the raw headers).
    var setCookies: [String] {
        guard let url = response.url, let fields = response.allHeaderFields as? [String: String] else { return [] }
        return HTTPCookie.cookies(withResponseHeaderFields: fields, for: url).map { c in
            let dead = c.expiresDate.map { $0 <= Date() } ?? false
            return "\(c.name)=\(c.value)" + (dead ? "; Max-Age=0" : "")
        }
    }
}

/// Cookie-jar HTTP session with redirects disabled (Ktor `followRedirects = false` + HttpCookies).
final class PassportHTTP: NSObject, URLSessionTaskDelegate {
    let cookies: HTTPCookieStorage
    private var session: URLSession!
    let userAgent: String
    let followRedirects: Bool

    init(userAgent: String = PassportAuthUtils.defaultUserAgent, followRedirects: Bool = false) {
        let config = URLSessionConfiguration.ephemeral // private in-memory cookie jar per session
        config.httpCookieAcceptPolicy = .always
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 60
        config.allowsCellularAccess = true
        cookies = config.httpCookieStorage!
        self.userAgent = userAgent
        self.followRedirects = followRedirects
        super.init()
        session = URLSession(configuration: config, delegate: self, delegateQueue: nil)
    }

    deinit { session.invalidateAndCancel() }

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(followRedirects ? request : nil)
    }

    func get(_ url: String, headers: [String: String] = [:], handleCookies: Bool = true) async throws -> HTTPResult {
        try await send(url, method: "GET", body: nil, headers: headers, handleCookies: handleCookies)
    }

    func postForm(_ url: String, _ params: [(String, String)], headers: [String: String] = [:]) async throws -> HTTPResult {
        var h = headers
        h["Content-Type"] = "application/x-www-form-urlencoded"
        return try await send(url, method: "POST", body: Data(formEncode(params).utf8), headers: h, handleCookies: true)
    }

    func send(_ url: String, method: String, body: Data?, headers: [String: String], handleCookies: Bool) async throws -> HTTPResult {
        guard let u = URL(string: url) else { throw MiAuthError(message: "Bad URL: \(url)") }
        var req = URLRequest(url: u)
        req.httpMethod = method
        req.httpBody = body
        req.httpShouldHandleCookies = handleCookies
        req.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        for (k, v) in headers { req.setValue(v, forHTTPHeaderField: k) }
        let (data, resp) = try await session.data(for: req)
        guard let http = resp as? HTTPURLResponse else { throw MiApiError.unexpected("Non-HTTP response") }
        let result = HTTPResult(status: http.statusCode, response: http, data: data)
        if !handleCookies, let fields = http.allHeaderFields as? [String: String] {
            // Ktor stores response cookies even when the request carried a manual Cookie header.
            cookies.setCookies(HTTPCookie.cookies(withResponseHeaderFields: fields, for: u), for: u, mainDocumentURL: nil)
        }
        return result
    }

    func setCookie(_ name: String, _ value: String, domain: String = ".xiaomi.com") {
        if let c = HTTPCookie(properties: [.name: name, .value: value, .domain: domain, .path: "/"]) {
            cookies.setCookie(c)
        }
    }

    func cookie(_ name: String, for url: String) -> String? {
        URL(string: url).flatMap { cookies.cookies(for: $0) }?.first { $0.name == name }?.value
    }

    func seedDeviceId(_ deviceId: String) {
        guard !deviceId.isEmpty else { return }
        for domain in [".xiaomi.com", "sts-hlth.io.mi.com"] {
            setCookie("deviceId", deviceId, domain: domain)
            setCookie("PassportDeviceId", deviceId, domain: domain)
        }
    }
}

// MARK: - Passport helpers

enum PassportAuthUtils {
    static let defaultSid = "miothealth"
    static let defaultStsCallback = "https://sts-hlth.io.mi.com/healthapp/sts"
    static let accountDomain = "https://account.xiaomi.com"
    static let defaultUserAgent = "APP/com.xiaomi.miwatch.pro APPV/3.49.1 iosPassportSDK/4.2.64 iOS/18.7.8 "
        + "MK/aVBob25lMTQsMw== DEVT/aVBob25l DEVS/aU9T BRA/QXBwbGU= L/en_US miHSTS"

    static func stripJsonPrefix(_ body: String) -> String {
        (body.hasPrefix("&&&START&&&") ? String(body.dropFirst(11)) : body).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func absUrl(_ url: String) -> String {
        url.isEmpty ? "" : (url.hasPrefix("http") ? url : accountDomain + url)
    }

    static func isPictureCaptchaType(_ type: String) -> Bool {
        type.isBlank || ["captcha", "captchaView", "manMachine"].contains(type)
    }

    static func resolveRegion(_ countryCode: String) -> String {
        switch countryCode.uppercased() {
        case "CN": return "cn"
        case "IN": return "i2"
        case "RU": return "ru"
        case "US", "BR", "CA", "MX": return "us"
        case "DE", "GB", "FR", "IT", "ES", "NL", "PL", "SE", "NO", "DK", "FI", "AT", "CH", "BE": return "de"
        default: return "sg"
        }
    }

    static func inferMaskedEmail(_ email: String) -> String {
        let parts = email.split(separator: "@", omittingEmptySubsequences: false)
        guard parts.count == 2, parts[0].count >= 3 else { return email }
        return "\(parts[0].prefix(3))***@\(parts[1])"
    }

    /// Only 70016 means the passToken is dead; anything else is transient.
    static func passTokenRefreshFailureKind(_ code: Int) -> MiAuthError.Kind {
        code == 70016 ? .invalidCredential : .stsFailed
    }

    static func friendlyLoginError(_ code: Int, _ desc: String) -> String {
        switch code {
        case 70016: return "Incorrect email or password, or too many attempts. Wait a few minutes and try again."
        case 70022: return "Login rate-limited by Xiaomi. Wait a few minutes, or use browser login."
        case 81003: return "Captcha required — use the browser login flow instead."
        case 87001: return "Two-factor authentication required — use the browser login flow."
        default: return "Login failed (code \(code)): \(desc)"
        }
    }

    static func friendlySendOtpError(_ code: Int, _ desc: String) -> String {
        code == 70022 ? "Email OTP is rate-limited by Xiaomi. Wait a while or use browser login."
            : "Could not send verification email (code \(code)): \(desc)"
    }

    static func friendlyCaptchaError(_ code: Int, _ desc: String) -> String {
        switch code {
        case 87001: return "That code did not match the picture — a fresh picture is shown, try again."
        case 70022: return "Captcha is rate-limited by Xiaomi. Wait a few minutes, or use browser login."
        default: return "Captcha check failed (code \(code)): \(desc)"
        }
    }

    private static let deadCookieValues: Set<String> = ["", "-", "expired", "deleted", "null"]

    /// Strict Set-Cookie lookup by name, skipping deletion cookies.
    static func setCookieValue(_ headers: [String], _ name: String) -> String? {
        for header in headers {
            let pair = header.before(";").trimmingCharacters(in: .whitespaces)
            guard let eq = pair.firstIndex(of: "="), eq != pair.startIndex,
                  pair[..<eq].trimmingCharacters(in: .whitespaces).caseInsensitiveCompare(name) == .orderedSame else { continue }
            if header.range(of: #"max-age\s*=\s*0(\D|$)"#, options: [.regularExpression, .caseInsensitive]) != nil { continue }
            let value = pair[pair.index(after: eq)...].trimmingCharacters(in: .whitespaces).trimmingCharacters(in: CharacterSet(charactersIn: "\""))
            if deadCookieValues.contains(value.lowercased()) { continue }
            return value
        }
        return nil
    }

    static func parseJsonField(_ json: String, _ field: String) -> String { parseJSONObject(json)?.str(field) ?? "" }

    static func jsonUserId(_ obj: JSON) -> String { obj.str("userId") ?? "" }

    /// Mi browser `d=` style id: wb_ + 32 hex chars.
    static func generateDeviceId() -> String {
        "wb_" + String((0..<32).map { _ in "0123456789abcdef".randomElement()! })
    }

    static func parseContext(_ url: String) -> String {
        guard let r = url.range(of: #"[?&]context=([^&]+)"#, options: .regularExpression) else { return "" }
        return String(url[r]).after("context=")
    }
}

// MARK: - Regions

enum MiRegion {
    static let defaultRegion = "sg"
    static let allRegions = ["cn", "sg", "us", "de", "ru", "i2"]
    static let labels = ["cn": "China", "sg": "Singapore", "us": "United States", "de": "Europe", "ru": "Russia", "i2": "India"]

    enum DiscoverySource: String, Codable { case fromData, fromLogin, defaultRegion }

    struct RegionProbe { let region: String; let reachable: Bool; var latestEpochSec: Int64? }

    struct DiscoveryResult {
        let region: String
        let source: DiscoverySource
        var latestEpochSec: Int64?
        var probes: [RegionProbe] = []
    }

    static func normalize(_ code: String?) -> String {
        let c = code?.trimmingCharacters(in: .whitespaces).lowercased() ?? ""
        if c.isEmpty { return defaultRegion }
        if allRegions.contains(c) { return c }
        let resolved = PassportAuthUtils.resolveRegion(c)
        return allRegions.contains(resolved) ? resolved : defaultRegion
    }

    static func healthHost(_ region: String) -> String {
        let r = normalize(region)
        return r == "cn" ? "hlth.io.mi.com" : "\(r).hlth.io.mi.com"
    }

    static func label(_ region: String) -> String { labels[normalize(region)] ?? normalize(region) }

    static func pickWinner(_ probes: [RegionProbe], loginRegion: String?) -> DiscoveryResult {
        let login = loginRegion?.nonBlank.map { normalize($0) }
        let reachable = probes.filter(\.reachable)
        let loginSource: DiscoverySource = login != nil ? .fromLogin : .defaultRegion
        if reachable.isEmpty {
            return DiscoveryResult(region: login ?? defaultRegion, source: loginSource, probes: probes)
        }
        let withData = reachable.filter { ($0.latestEpochSec ?? 0) > 0 }
        if let maxTs = withData.compactMap(\.latestEpochSec).max() {
            let tied = withData.filter { $0.latestEpochSec == maxTs }.map { normalize($0.region) }
            return DiscoveryResult(region: selectAmong(tied, login), source: .fromData, latestEpochSec: maxTs, probes: probes)
        }
        let winner = login.flatMap { l in reachable.contains { normalize($0.region) == l } ? l : nil }
            ?? selectAmong(reachable.map { normalize($0.region) }, login)
        return DiscoveryResult(region: winner, source: loginSource, probes: probes)
    }

    private static func selectAmong(_ candidates: [String], _ login: String?) -> String {
        let set = candidates.map { normalize($0) }
        if let login, set.contains(login) { return login }
        return allRegions.first { set.contains($0) } ?? set.first ?? defaultRegion
    }
}
