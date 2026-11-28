import Foundation

/// Mi health data endpoints on top of the encrypted transport.
struct MiDirectApi {
    let client: MiDataClient

    private func rows(_ element: Any) -> (JSON?, [RawFitnessEntry]) {
        let result = (element as? JSON)?.obj("result")
        let list = (result?.arr("data_list") ?? []).compactMap { $0 as? JSON }.map {
            RawFitnessEntry(key: $0.str("key"), time: $0.int64("time") ?? 0, value: $0.str("value") ?? "")
        }
        return (result, list)
    }

    private func byTime(_ path: String, key: String, from: Int64, to: Int64, nextKey: String?) async throws -> FitnessPage? {
        var payload: [String: Any] = ["key": key, "start_time": from, "end_time": to, "reverse": true]
        if let nextKey, !nextKey.isEmpty { payload["next_key"] = nextKey }
        let (result, list) = rows(try await client.post(path: path, payload: payload))
        guard let result else { return nil }
        return FitnessPage(dataList: list, hasMore: (result["has_more"] as? Bool) ?? false, nextKey: result.str("next_key"))
    }

    /// All pages of a by-time key (newest first), capped at `maxPages`.
    func fetchAll(_ key: String, from: Int64, to: Int64, medical: Bool = false, maxPages: Int = 60) async throws -> [RawFitnessEntry] {
        let path = medical ? "/app/v1/data/get_medical_data_by_time" : "/app/v1/data/get_fitness_data_by_time"
        var all: [RawFitnessEntry] = [], next: String?
        for _ in 0..<maxPages {
            guard let page = try await byTime(path, key: key, from: from, to: to, nextKey: next) else { break }
            all += page.dataList
            guard page.hasMore, let n = page.nextKey, !n.isEmpty else { break }
            next = n
        }
        return all
    }

    /// Latest N rows for comma-separated keys.
    func latest(_ keys: String, limit: Int = 10, medical: Bool = false) async throws -> [RawFitnessEntry] {
        let params = keys.split(separator: ",").map { ["key": $0.trimmingCharacters(in: .whitespaces), "limit": limit] as [String: Any] }
        let path = medical ? "/app/v1/data/get_latest_medical_data" : "/app/v1/data/get_latest_fitness_data"
        return rows(try await client.post(path: path, payload: ["params": params])).1
    }

    func sportRecords(from: Int64, to: Int64, maxPages: Int = 40) async throws -> [SportRecordEntry] {
        var all: [SportRecordEntry] = [], next: String?
        for _ in 0..<maxPages {
            var payload: [String: Any] = ["start_time": from, "end_time": to, "limit": 50]
            if let next { payload["next_key"] = next }
            guard let result = (try await client.post(path: "/app/v1/data/get_sport_records_by_time", payload: payload) as? JSON)?.obj("result")
            else { break }
            for case let o as JSON in result.arr("sport_records") ?? [] {
                // `value` is usually a JSON string; serialize objects back to text.
                let value: String
                if let s = o["value"] as? String { value = s } else if let v = o["value"], JSONSerialization.isValidJSONObject(v),
                    let d = try? JSONSerialization.data(withJSONObject: v) { value = String(decoding: d, as: UTF8.self) } else { value = o.str("value") ?? "" }
                all.append(SportRecordEntry(key: o.str("key"), time: o.int64("time") ?? 0, value: value, category: o.str("category")))
            }
            guard (result["has_more"] as? Bool) == true, let n = result.str("next_key"), !n.isEmpty else { break }
            next = n
        }
        return all
    }

    /// Downloads FDS GPS / record / recover files and merges them in; every file is optional.
    func enrichWorkoutDetails(_ base: WorkoutSession) async -> WorkoutSession {
        guard let sid = base.gpsDeviceSid, let ts = base.gpsTimestampSec, let tz = base.gpsTzIn15Min ?? base.tzIn15Min,
              let proto = base.gpsProtoType else { return base }
        let fds = FdsClient(dataClient: client)
        func file(_ type: Int) async -> Data? {
            try? await fds.downloadSportFile(.init(sid: sid, timeSec: ts, tzIn15Min: tz, protoType: proto, fileType: type))
        }
        func timed(_ v: [SportRecordBinary.TimedValue]) -> [WorkoutTimedSample] { v.map { WorkoutTimedSample(timeSec: $0.timeSec, value: $0.value) } }
        func denser(_ a: [WorkoutTimedSample], _ b: [WorkoutTimedSample]) -> [WorkoutTimedSample] { b.count > a.count ? b : a }

        var out = base
        if let gps = await file(FdsKeys.fileTypeGps) {
            let points = SportGpsBinary.parsePoints(gps).map {
                WorkoutRoutePoint(timeSec: $0.timeSec, latitude: $0.latitude, longitude: $0.longitude,
                                  altitudeMeters: $0.altitude.map(Double.init), horizontalAccuracyMeters: $0.accuracy.map(Double.init))
            }
            if points.count >= 2 { out.route = points }
        }
        // Skip the record download when cloud HR is already dense.
        if out.heartRateSeries.count < 60, let rec = await file(FdsKeys.fileTypeRecord) {
            let s = SportRecordBinary.parseSeries(rec, sessionStartHint: base.startTime)
            out.heartRateSeries = denser(out.heartRateSeries, timed(s.heartRate))
            out.paceSeries = denser(out.paceSeries, timed(s.paceSecPerKm))
            out.cadenceSeries = denser(out.cadenceSeries, timed(s.cadenceSpm))
            out.speedSeries = denser(out.speedSeries, timed(s.speedMps))
            out.elevationSeries = denser(out.elevationSeries, timed(s.elevationM))
            if !s.kmSplits.isEmpty { out.kmSplits = s.kmSplits.map { WorkoutKmSplit(kilometer: $0.kilometer, timeSec: $0.timeSec) } }
        }
        if let rec = await file(FdsKeys.fileTypeRecoverRate) {
            let recover = timed(SportRecordBinary.parseRecoverHr(rec, recoverStartSec: base.endTime))
            if !recover.isEmpty { out.recoverHeartRateSeries = recover }
        }
        return out
    }

    /// Uploads one weight to Mi (`up_fitness_data`, APK `uploadFitnessData` shape).
    func uploadWeight(_ m: WeightMeasurement) async throws -> Bool {
        var value = "{\"weight\":\(m.weightKg),\"time\":\(m.timestamp)"
        if let tz = m.tzIn15Min { value += ",\"timezone\":\(tz)" }
        value += "}"
        let item: [String: Any] = ["sid": "xiaomiwear_app_manually", "key": "weight", "time": m.timestamp, "value": value,
                                   "zone_offset": MiTimezone.offsetSeconds(m.tzIn15Min) ?? 0, "zone_name": ""]
        let r = try await client.post(path: "/app/v1/data/up_fitness_data", payload: ["phone_id": client.phoneId, "data_list": [item]]) as? JSON
        let code = r?.str("code").flatMap { Int($0) }
        return code == nil || code == 0
    }

    func profile() async throws -> UserProfile {
        let r = try await client.encryptedPost(host: client.healthHost, path: "/healthapp/user/get_miot_user_profile",
                                               signPath: "/user/get_miot_user_profile", payload: "{}") as? JSON
        return UserProfile(name: r?.obj("result")?.str("name"))
    }
}

/// Probes every Mi health shard and picks the one holding the newest samples.
enum MiRegionDiscovery {
    static func discover(_ c: MiCredentials) async -> MiRegion.DiscoveryResult {
        let probes = await withTaskGroup(of: MiRegion.RegionProbe.self) { group in
            for region in MiRegion.allRegions { group.addTask { await probe(c, region) } }
            return await group.reduce(into: []) { $0.append($1) }
        }
        return MiRegion.pickWinner(probes, loginRegion: c.region.nonBlank)
    }

    private static func probe(_ c: MiCredentials, _ region: String) async -> MiRegion.RegionProbe {
        var creds = c
        creds.region = region
        let client = MiDataClient(credentials: creds)
        let params = ["heart_rate", "steps", "sleep"].map { ["key": $0, "limit": 1] as [String: Any] }
        do {
            // shortcut: 12s timeout via racing task group, matching the Kotlin withTimeout.
            let element = try await withThrowingTaskGroup(of: Any.self) { group in
                group.addTask { try await client.post(path: "/app/v1/data/get_latest_fitness_data", payload: ["params": params]) }
                group.addTask { try await Task.sleep(nanoseconds: 12_000_000_000); throw MiApiError.network("timeout") }
                defer { group.cancelAll() }
                return try await group.next()!
            }
            return MiRegion.RegionProbe(region: region, reachable: true, latestEpochSec: maxTime(element))
        } catch {
            return MiRegion.RegionProbe(region: region, reachable: false)
        }
    }

    /// Max `time` anywhere in the JSON tree.
    static func maxTime(_ e: Any) -> Int64? {
        var best: Int64 = 0
        func walk(_ x: Any) {
            if let o = x as? JSON {
                if let t = o.int64("time") { best = max(best, t) }
                o.values.forEach(walk)
            } else if let a = x as? [Any] { a.forEach(walk) }
        }
        walk(e)
        return best > 0 ? best : nil
    }
}
