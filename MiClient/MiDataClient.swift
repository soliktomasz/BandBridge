import Foundation

/// Encrypted transport for Mi Fitness data endpoints (sign + RC4, decrypt response).
final class MiDataClient {
    private static let authKey = "rwelJuWBFJxmbMKD"
    let credentials: MiCredentials
    let healthHost: String
    private let http = PassportHTTP(followRedirects: true)

    init(credentials: MiCredentials) {
        self.credentials = credentials
        healthHost = MiRegion.healthHost(credentials.region)
    }

    var phoneId: String { credentials.deviceId.nonBlank ?? "xiaomiwear_app_manually" }

    func post(path: String, signPath: String? = nil, payload: [String: Any], host: String? = nil) async throws -> Any {
        let body = try JSONSerialization.data(withJSONObject: payload)
        return try await encryptedPost(host: host ?? healthHost, path: path, signPath: signPath ?? path,
                                       payload: String(decoding: body, as: UTF8.self))
    }

    func encryptedPost(host: String, path: String, signPath: String, payload: String) async throws -> Any {
        if DemoAccount.isDemo(credentials) { return try DemoAccount.response(path: path, payload: payload) }
        let enc = MiCloudSigner.buildEncryptedRequest(path: signPath, ssecurity: credentials.ssecurity, plaintext: payload)
        let form = formEncode([("_nonce", enc.nonce), ("data", enc.data), ("rc4_hash__", enc.rc4Hash), ("signature", enc.signature)])
        let identity = credentials.cUserId.isBlank ? "userId=\(credentials.userId)" : "cUserId=\(credentials.cUserId)"
        let cookie = ["serviceToken=\(credentials.serviceToken)", identity, "PassportDeviceId=\(credentials.deviceId)",
                      "locale=en", "auth_key=\(Self.authKey)"].joined(separator: "; ")
        let r: HTTPResult
        do {
            r = try await http.send("https://\(host)\(path)", method: "POST", body: Data(form.utf8),
                                    headers: ["Content-Type": "application/x-www-form-urlencoded", "Cookie": cookie],
                                    handleCookies: false)
        } catch { throw MiApiError.from(error) }

        let text = r.text.trimmingCharacters(in: .whitespacesAndNewlines)
        switch r.status {
        case 401, 403: throw MiApiError.authExpired("Mi cloud rejected session (HTTP \(r.status))")
        case 429: throw MiApiError.rateLimited("Mi cloud rate limited (HTTP 429)")
        case 200...299: break
        default: throw MiApiError.server(code: r.status, "Mi cloud HTTP \(r.status): \(text.prefix(160))")
        }

        let decrypted: Data
        do { decrypted = try MiCloudSigner.decryptResponse(signedNonce: enc.signedNonce, responseBase64: text) } catch {
            // Expired sessions often return HTML login pages instead of RC4 payloads.
            if text.hasPrefix("<") || text.range(of: "login", options: .caseInsensitive) != nil {
                throw MiApiError.authExpired("Mi cloud returned undecryptable body (session may be expired)")
            }
            throw MiApiError.unexpected("Failed to decrypt Mi response")
        }
        guard let element = try? JSONSerialization.jsonObject(with: decrypted, options: [.fragmentsAllowed]) else {
            throw MiApiError.unexpected("Invalid JSON from Mi cloud")
        }
        if let obj = element as? JSON {
            let code = obj.str("code").flatMap { Int($0) }
            let message = obj.str("message") ?? obj.str("msg") ?? obj.str("description")
            if let code, code != 0 {
                if MiApiError.isAuthBusinessCode(code) || MiApiError.looksLikeAuthMessage(message) {
                    throw MiApiError.authExpired(message?.nonBlank ?? "Mi auth error (code \(code))")
                }
            } else if let message, MiApiError.looksLikeAuthMessage(message) {
                throw MiApiError.authExpired(message)
            }
        }
        return element
    }
}

/// Downloads + decrypts Mi Fitness FDS objects (sport GPS, records).
struct FdsClient {
    let dataClient: MiDataClient

    struct SportFileRequest {
        let sid: String
        let timeSec: Int64
        let tzIn15Min: Int
        let protoType: Int
        var fileType: Int = FdsKeys.fileTypeGps
    }

    func downloadSportFile(_ req: SportFileRequest) async throws -> Data {
        let suffix = FdsKeys.suffixForSportFile(sid: req.sid, timeSec: req.timeSec, tzIn15Min: req.tzIn15Min,
                                                protoType: req.protoType, fileType: req.fileType)
        let payload: [String: Any] = ["did": req.sid, "items": [["timestamp": req.timeSec, "suffix": suffix]]]
        let root = try await dataClient.post(path: "/healthapp/service/gen_download_url", signPath: "/service/gen_download_url",
                                             payload: payload) as? JSON ?? [:]
        if let code = root.str("code").flatMap({ Int($0) }), code != 0 {
            throw MiApiError.server(code: code, root.str("message") ?? root.str("msg") ?? "gen_download_url failed")
        }
        guard let result = root.obj("result") else { throw MiApiError.unexpected("gen_download_url missing result") }
        let key = FdsKeys.serverKey(suffix: suffix, timeSec: req.timeSec)
        guard let entry = result.obj(key) ?? result.values.first as? JSON else {
            throw MiApiError.unexpected("gen_download_url: no entry for \(key)")
        }
        guard let url = entry.str("url").flatMap(URL.init(string:)) else { throw MiApiError.unexpected("gen_download_url: missing url") }
        guard let objectKey = entry.str("obj_key") else { throw MiApiError.unexpected("gen_download_url: missing obj_key") }

        let body: String
        do { body = String(decoding: try await URLSession.shared.data(from: url).0, as: UTF8.self) } catch { throw MiApiError.from(error) }
        if body.isBlank { throw MiApiError.unexpected("FDS download empty body") }
        return try FdsAes.decryptBase64Ciphertext(objectKey: objectKey, base64Ciphertext: body)
    }
}

/// Offline account: `MiDataClient` answers from generated data instead of the Mi cloud,
/// so the real parsers, sync engine and HealthKit writes all run without a Xiaomi login.
/// Debug builds show a button for it; App Review reaches it in Release with `reviewEmail` + `reviewPassword`.
enum DemoAccount {
    static let reviewEmail = "review@bandbridge.demo"
    static let reviewPassword = "BB-54385f7f5e49"
    /// Password-gated so a real user can never stumble into writing fake data to their Health app.
    static func isReviewLogin(email: String, password: String) -> Bool {
        email.trimmingCharacters(in: .whitespaces).caseInsensitiveCompare(reviewEmail) == .orderedSame && password == reviewPassword
    }

    static let credentials = MiCredentials(userId: "demo", ssecurity: "demo", serviceToken: "demo", passToken: "demo",
                                           deviceId: "demo-device", region: "de")
    static func isDemo(_ c: MiCredentials) -> Bool { c.userId == credentials.userId }

    private static let days = 30
    private static var now: Int64 { Int64(Date().timeIntervalSince1970) }
    private static var today: Int64 { Int64(Calendar.current.startOfDay(for: Date()).timeIntervalSince1970) }
    private static var tz: Int { TimeZone.current.secondsFromGMT() / 900 }

    /// Fake decrypted Mi body for `path` + JSON `payload`, shaped like the real endpoints.
    /// Launch with `-DemoFailMetric <mi key>` (e.g. blood_pressure) to make that key's fetch fail like a server error.
    static func response(path: String, payload: String) throws -> Any {
        let p = parseJSONObject(payload) ?? [:]
        if let failing = UserDefaults.standard.string(forKey: "DemoFailMetric"), p.str("key") == failing {
            throw MiApiError.server(code: 503, "Demo: simulated Mi cloud error for \(failing)")
        }
        let from = p.int64("start_time") ?? 0, to = p.int64("end_time") ?? now
        if path.hasSuffix("get_miot_user_profile") { return ["code": 0, "result": ["name": "Demo User"]] }
        if path.hasSuffix("get_sport_records_by_time") {
            return ["code": 0, "result": ["sport_records": workouts(from, to), "has_more": false]]
        }
        if path.contains("_by_time"), let key = p.str("key") {
            return ["code": 0, "result": ["data_list": rows(key, from, to), "has_more": false]]
        }
        if path.contains("get_latest_") {
            let list = (p.arr("params") ?? []).compactMap { $0 as? JSON }.flatMap { q -> [JSON] in
                q.str("key").map { Array(rows($0, 0, now).prefix(q.int("limit") ?? 10)) } ?? []
            }
            return ["code": 0, "result": ["data_list": list]]
        }
        return ["code": 0, "result": [String: Any]()] // uploads and anything else just succeed
    }

    /// Deterministic 0..<1 noise: repeated syncs return identical values, so HealthKit dedup ids stay stable.
    private static func noise(_ t: Int64, _ salt: Int64 = 0) -> Double {
        var x = UInt64(bitPattern: t &* 6_364_136_223_846_793_005 &+ (salt + 1) &* 1_442_695_040_888_963_407)
        x ^= x >> 33; x &*= 0xff51_afd7_ed55_8ccd; x ^= x >> 33
        return Double(x % 10_000) / 10_000
    }

    private static func jsonString(_ o: JSON) -> String {
        (try? JSONSerialization.data(withJSONObject: o)).map { String(decoding: $0, as: UTF8.self) } ?? "{}"
    }

    /// Newest-first rows for one Mi key inside [from, to], never in the future.
    private static func rows(_ key: String, _ from: Int64, _ to: Int64) -> [JSON] {
        samples(key).filter { $0.0 >= from && $0.0 <= min(to, now) }.sorted { $0.0 > $1.0 }.map { t, v in
            var v = v
            v["timezone"] = tz
            return ["key": key, "time": t, "value": jsonString(v)]
        }
    }

    // shortcut: days are 86_400 s from local midnight, so DST days drift by an hour; fine for demo data.
    private static func samples(_ key: String) -> [(Int64, JSON)] {
        var out: [(Int64, JSON)] = []
        for d in 0..<days {
            let mid = today - Int64(d) * 86_400
            func at(_ h: Double) -> Int64 { mid + Int64(h * 3600) }
            switch key {
            case "heart_rate":
                for t in stride(from: mid, to: mid + 86_400, by: 600) {
                    out.append((t, ["time": t, "bpm": (t - mid < 7 * 3600 ? 52 : 68) + Int(noise(t) * 20)]))
                }
            case "resting_heart_rate":
                out.append((at(8), ["date_time": at(8), "bpm": 54 + Int(noise(mid) * 8)]))
            case "steps":
                for t in stride(from: at(7), to: at(22), by: 600) {
                    let steps = Int(noise(t) * 280)
                    out.append((t, ["time": t, "steps": steps, "distance": Double(steps) * 0.75]))
                }
            case "calories":
                for t in stride(from: at(7), to: at(22), by: 600) { out.append((t, ["time": t, "calories": 2 + Int(noise(t, 1) * 12)])) }
            case "spo2":
                for h in [1.0, 3.0, 5.0] { out.append((at(h), ["time": at(h), "spo2": 94 + Int(noise(at(h)) * 5)])) }
            case "watch_night_sleep":
                let bed = at(-1.5) + Int64(noise(mid) * 1800), wake = at(7) + Int64(noise(mid, 1) * 1800)
                var items: [JSON] = [], t = bed, i = 0
                while t < wake { // 30-min light → deep → light → REM cycle
                    let end = min(t + 1800, wake)
                    items.append(["start_time": t, "end_time": end, "state": [3, 2, 3, 4][i % 4]])
                    t = end; i += 1
                }
                out.append((wake, ["bedtime": bed, "wake_up_time": wake, "items": items,
                                   "avg_hrv": 38 + Int(noise(mid, 2) * 20), "hrv_analysis_timestamp": wake]))
            case "weight" where d % 3 == 0:
                out.append((at(7.5), ["time": at(7.5), "weight": 78 + (noise(mid) * 15).rounded() / 10]))
            case "blood_pressure":
                out.append((at(9), ["time": at(9), "systolic_pressure": 112 + Int(noise(mid) * 15),
                                    "diastolic_pressure": 72 + Int(noise(mid, 1) * 10), "pulse": 64 + Int(noise(mid, 2) * 10)]))
            case "temperature_characteristic":
                out.append((at(4), ["time": at(4), "skin_temperature": 33.5 + (noise(mid) * 15).rounded() / 10]))
            case "vo2_max" where d % 7 == 0:
                out.append((at(19), ["time": at(19), "vo2_max": 44 + Int(noise(mid) * 4)]))
            default: break
            }
        }
        return out
    }

    /// A ~5:30/km evening run every other day (no FDS version, so no GPS download is attempted).
    private static func workouts(_ from: Int64, _ to: Int64) -> [JSON] {
        (0..<days).filter { $0 % 2 == 1 }.compactMap { d -> JSON? in
            let start = today - Int64(d) * 86_400 + 18 * 3600, dur = 1800 + Int64(noise(start) * 1800)
            guard start >= from, start + dur <= min(to, now) else { return nil }
            let km = Double(dur) / 330
            let v: JSON = ["start_time": start, "end_time": start + dur, "duration": dur, "distance": (km * 1000).rounded(),
                           "calories": (km * 65).rounded(), "avg_hrm": 148 + Int(noise(start, 1) * 12),
                           "max_hrm": 172 + Int(noise(start, 2) * 10), "steps": Int(Double(dur) * 2.8), "avg_pace": 330, "timezone": tz]
            return ["key": "outdoor_running", "time": start, "value": jsonString(v)]
        }
    }
}
