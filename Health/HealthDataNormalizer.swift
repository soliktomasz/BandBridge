import Foundation

/// HealthKit absolute-time rules: never write samples in the future (small skew allowed).
enum HealthTimePolicy {
    static let clockSkew: Int64 = 120
    static func now() -> Int64 { Int64(Date().timeIntervalSince1970) }
    static func isNotFuture(_ t: Int64, _ now: Int64) -> Bool { t <= now + clockSkew }

    /// Clamps an open interval's end to now+skew; nil when start is future or the interval is empty.
    static func clampInterval(_ start: Int64, _ end: Int64, _ now: Int64) -> (Int64, Int64)? {
        let maxAllowed = now + clockSkew
        guard start <= maxAllowed else { return nil }
        let e = min(end, maxAllowed)
        return e > start ? (start, e) : nil
    }
}

/// Stable HealthKit sync identifiers (`mifit-` prefix kept for records written by the KMP app).
enum HealthRecordIds {
    /// Added to versions of hourly records reduced by workout-overlap subtraction so the lower value wins.
    static let workoutAdjustmentBump: Int64 = 1_000_000_000_000

    static func id(_ kind: String, _ t: Int64) -> String { "mifit-\(kind)-\(t)" }

    /// FNV-1a 64 content fingerprint → positive Int64 (identical inputs → identical version).
    static func version(_ parts: Any?...) -> Int64 { version(of: parts) }

    static func version(of parts: [Any?]) -> Int64 {
        var h: UInt64 = 0xcbf29ce484222325
        let prime: UInt64 = 0x100000001b3
        for part in parts {
            let s = part.map { "\($0)" } ?? "null"
            for ch in s.utf16 { h = (h ^ UInt64(ch)) &* prime }
            h = (h ^ 0x9e) &* prime
        }
        let signed = Int64(bitPattern: h & 0x7FFF_FFFF_FFFF_FFFF)
        return signed == 0 ? 1 : signed
    }

    /// Version that grows with a natural counter so larger mid-day values win.
    static func counterVersion(_ counter: Int64, _ salt: Any?...) -> Int64 {
        let base = max(counter, 0)
        let (combined, overflow) = base.multipliedReportingOverflow(by: 1_000_000)
        let total = combined + version(of: salt) % 1_000_000
        return !overflow && total > 0 ? total : version(of: [base] + salt)
    }
}

/// Sanitizes + dedupes Mi samples before HealthKit writes (last write wins per logical key).
enum HealthDataNormalizer {
    /// Mi sometimes sends ms; HealthKit wants seconds.
    static func toEpochSeconds(_ raw: Int64) -> Int64 { raw > 10_000_000_000 ? raw / 1000 : raw }
    static func isPlausible(_ s: Int64) -> Bool { (946_684_800...4_102_444_800).contains(s) }
    private static func usable(_ t: Int64, _ now: Int64) -> Bool { isPlausible(t) && HealthTimePolicy.isNotFuture(t, now) }

    /// Keyed last-wins dedupe, sorted by key.
    private static func dedupe<T>(_ items: [T], key: (T) -> Int64) -> [T] {
        var map: [Int64: T] = [:]
        for i in items { map[key(i)] = i }
        return map.keys.sorted().map { map[$0]! }
    }

    /// Keeps the max-valued item per key.
    private static func keepMax<T>(_ items: [T], key: (T) -> Int64, value: (T) -> Double) -> [T] {
        var map: [Int64: T] = [:]
        for i in items where map[key(i)].map({ value($0) < value(i) }) ?? true { map[key(i)] = i }
        return map.keys.sorted().map { map[$0]! }
    }

    static func normalizeHeartRate(_ s: [HeartRateSample], now: Int64 = HealthTimePolicy.now()) -> [HeartRateSample] {
        dedupe(s.compactMap { x in
            let t = toEpochSeconds(x.timestamp)
            return usable(t, now) && (20...250).contains(x.bpm) ? HeartRateSample(timestamp: t, bpm: x.bpm, tzIn15Min: x.tzIn15Min) : nil
        }, key: \.timestamp)
    }

    static func normalizeSpO2(_ s: [SpO2Sample], now: Int64 = HealthTimePolicy.now()) -> [SpO2Sample] {
        dedupe(s.compactMap { x in
            let t = toEpochSeconds(x.timestamp)
            return usable(t, now) && (50...100).contains(x.percentage) ? SpO2Sample(timestamp: t, percentage: x.percentage, tzIn15Min: x.tzIn15Min) : nil
        }, key: \.timestamp)
    }

    static func normalizeSteps(_ r: [StepsRecord], now: Int64 = HealthTimePolicy.now()) -> [StepsRecord] {
        keepMax(r.compactMap { x in
            let t = toEpochSeconds(x.hourStart)
            guard usable(t, now), (1...200_000).contains(x.steps) else { return nil }
            return StepsRecord(hourStart: t, steps: x.steps, tzIn15Min: x.tzIn15Min, workoutAdjusted: x.workoutAdjusted)
        }, key: \.hourStart, value: { Double($0.steps) })
    }

    // MARK: Workout overlap (issue #51): hourly streams already contain workout-period values.

    /// Subtracts each workout's amount from overlapping buckets, proportionally to overlapped seconds.
    private static func allocate(starts: [Int64], ends: [Int64], values: inout [Double], adjusted: inout [Bool],
                                 workouts: [WorkoutSession], amount: (WorkoutSession) -> Double?) {
        for w in workouts {
            guard let a = amount(w), a > 0 else { continue }
            let s = toEpochSeconds(w.startTime), e = toEpochSeconds(w.endTime)
            guard e > s else { continue }
            for i in starts.indices {
                let overlap = min(e, ends[i]) - max(s, starts[i])
                guard overlap > 0 else { continue }
                values[i] -= a * Double(overlap) / Double(e - s)
                adjusted[i] = true
            }
        }
    }

    static func subtractWorkoutSteps(_ r: [StepsRecord], _ workouts: [WorkoutSession]) -> [StepsRecord] {
        guard !r.isEmpty, !workouts.isEmpty else { return r }
        let starts = r.map { toEpochSeconds($0.hourStart) }
        var values = r.map { Double($0.steps) }, adjusted = Array(repeating: false, count: r.count)
        allocate(starts: starts, ends: starts.map { $0 + 3600 }, values: &values, adjusted: &adjusted, workouts: workouts) {
            $0.totalSteps.map(Double.init)
        }
        return r.indices.map { i in
            guard adjusted[i] else { return r[i] }
            var x = r[i]
            x.steps = max(Int(values[i].rounded()), 1)
            x.workoutAdjusted = true
            return x
        }
    }

    static func subtractWorkoutDistance(_ s: [DistanceSample], _ workouts: [WorkoutSession]) -> [DistanceSample] {
        guard !s.isEmpty, !workouts.isEmpty else { return s }
        var values = s.map(\.meters), adjusted = Array(repeating: false, count: s.count)
        allocate(starts: s.map { toEpochSeconds($0.startTime) }, ends: s.map { toEpochSeconds($0.endTime) + 1 },
                 values: &values, adjusted: &adjusted, workouts: workouts) { $0.distanceMeters }
        return s.indices.map { i in
            guard adjusted[i] else { return s[i] }
            var x = s[i]
            x.meters = max(values[i], 0.01)
            x.workoutAdjusted = true
            return x
        }
    }

    static func subtractWorkoutCalories(_ s: [ActiveCaloriesSample], _ workouts: [WorkoutSession]) -> [ActiveCaloriesSample] {
        guard !s.isEmpty, !workouts.isEmpty else { return s }
        var values = s.map(\.kilocalories), adjusted = Array(repeating: false, count: s.count)
        allocate(starts: s.map { toEpochSeconds($0.startTime) }, ends: s.map { toEpochSeconds($0.endTime) + 1 },
                 values: &values, adjusted: &adjusted, workouts: workouts) { $0.caloriesKcal }
        return s.indices.map { i in
            guard adjusted[i] else { return s[i] }
            var x = s[i]
            x.kilocalories = max(values[i], 0.01)
            x.workoutAdjusted = true
            return x
        }
    }

    // MARK: Sleep

    static func normalizeSleep(_ sessions: [SleepSession], now: Int64 = HealthTimePolicy.now()) -> [SleepSession] {
        var byStart: [Int64: SleepSession] = [:]
        for s in sessions {
            guard let c = cleanSleep(s, now) else { continue }
            byStart[c.startTime] = byStart[c.startTime].map { mergeSleep($0, c) } ?? c
        }
        return byStart.keys.sorted().map { byStart[$0]! }
    }

    private static func cleanSleep(_ s: SleepSession, _ now: Int64) -> SleepSession? {
        let start = toEpochSeconds(s.startTime)
        guard isPlausible(start), let (cStart, end) = HealthTimePolicy.clampInterval(start, toEpochSeconds(s.endTime), now) else { return nil }
        // Trim invalid stages; drop the session only when nothing valid remains.
        let stages = dedupe(s.stages.compactMap { st -> SleepStage? in
            let a = toEpochSeconds(st.startTime), b = toEpochSeconds(st.endTime)
            guard b > a, a >= cStart, b <= end, HealthTimePolicy.isNotFuture(b, now) else { return nil }
            return SleepStage(startTime: a, endTime: b, stage: st.stage)
        }, key: \.startTime)
        guard !stages.isEmpty else { return nil }
        let inBedStart = { let t = toEpochSeconds(s.inBedStart); return isPlausible(t) && t <= end ? t : cStart }()
        let inBedEnd = { let t = toEpochSeconds(s.inBedEnd); return isPlausible(t) ? min(t, end) : end }()
        func hrv(_ v: Int?) -> Int? { v.flatMap { (5...300).contains($0) ? $0 : nil } }
        return SleepSession(startTime: cStart, endTime: end, inBedStart: inBedStart, inBedEnd: max(inBedStart + 1, inBedEnd),
                            stages: stages, avgHrvMs: hrv(s.avgHrvMs), minHrvMs: hrv(s.minHrvMs), maxHrvMs: hrv(s.maxHrvMs),
                            hrvAnalysisTimeSec: s.hrvAnalysisTimeSec.map(toEpochSeconds).flatMap { usable($0, now) ? $0 : nil },
                            tzIn15Min: s.tzIn15Min)
    }

    /// Unions two sessions sharing a start (full `sleep` row + first-block legacy watch report).
    static func mergeSleep(_ a: SleepSession, _ b: SleepSession) -> SleepSession {
        let inBedStart = min(a.inBedStart, b.inBedStart)
        return SleepSession(startTime: a.startTime, endTime: max(a.endTime, b.endTime), inBedStart: inBedStart,
                            inBedEnd: max(inBedStart + 1, max(a.inBedEnd, b.inBedEnd)),
                            stages: dedupe(a.stages + b.stages, key: \.startTime),
                            avgHrvMs: a.avgHrvMs ?? b.avgHrvMs, minHrvMs: a.minHrvMs ?? b.minHrvMs, maxHrvMs: a.maxHrvMs ?? b.maxHrvMs,
                            hrvAnalysisTimeSec: a.hrvAnalysisTimeSec ?? b.hrvAnalysisTimeSec, tzIn15Min: a.tzIn15Min ?? b.tzIn15Min)
    }

    static func normalizeHrv(_ s: [HrvSample], now: Int64 = HealthTimePolicy.now()) -> [HrvSample] {
        dedupe(s.compactMap { x in
            let t = toEpochSeconds(x.timestamp)
            return usable(t, now) && (5...300).contains(x.hrvMs) ? HrvSample(timestamp: t, hrvMs: x.hrvMs, tzIn15Min: x.tzIn15Min) : nil
        }, key: \.timestamp)
    }

    static func normalizeDistance(_ s: [DistanceSample], now: Int64 = HealthTimePolicy.now()) -> [DistanceSample] {
        keepMax(s.compactMap { x in
            guard let (a, b) = HealthTimePolicy.clampInterval(toEpochSeconds(x.startTime), toEpochSeconds(x.endTime), now),
                  x.meters > 0, x.meters <= 500_000 else { return nil }
            return DistanceSample(startTime: a, endTime: b, meters: x.meters, tzIn15Min: x.tzIn15Min, workoutAdjusted: x.workoutAdjusted)
        }, key: \.startTime, value: \.meters)
    }

    static func normalizeActiveCalories(_ s: [ActiveCaloriesSample], now: Int64 = HealthTimePolicy.now()) -> [ActiveCaloriesSample] {
        keepMax(s.compactMap { x in
            guard let (a, b) = HealthTimePolicy.clampInterval(toEpochSeconds(x.startTime), toEpochSeconds(x.endTime), now),
                  x.kilocalories > 0, x.kilocalories <= 50_000 else { return nil }
            return ActiveCaloriesSample(startTime: a, endTime: b, kilocalories: x.kilocalories, tzIn15Min: x.tzIn15Min, workoutAdjusted: x.workoutAdjusted)
        }, key: \.startTime, value: \.kilocalories)
    }

    static func normalizeWeight(_ m: [WeightMeasurement], now: Int64 = HealthTimePolicy.now()) -> [WeightMeasurement] {
        func within(_ v: Double?, _ r: ClosedRange<Double>) -> Double? { v.flatMap { r.contains($0) ? $0 : nil } }
        return dedupe(m.compactMap { x in
            let t = toEpochSeconds(x.timestamp)
            guard usable(t, now), (1...500).contains(x.weightKg) else { return nil }
            return WeightMeasurement(timestamp: t, weightKg: x.weightKg, bodyFatPercent: within(x.bodyFatPercent, 1...70),
                                     muscleMassKg: within(x.muscleMassKg, 1...200), boneMassKg: within(x.boneMassKg, 0.1...50),
                                     basalMetabolismKcal: within(x.basalMetabolismKcal, 200...10_000), tzIn15Min: x.tzIn15Min)
        }, key: \.timestamp)
    }

    static func normalizeBloodPressure(_ s: [BloodPressureSample], now: Int64 = HealthTimePolicy.now()) -> [BloodPressureSample] {
        dedupe(s.compactMap { x in
            let t = toEpochSeconds(x.timestamp)
            guard usable(t, now), (60...250).contains(x.systolicMmhg), (30...150).contains(x.diastolicMmhg),
                  x.diastolicMmhg < x.systolicMmhg else { return nil }
            return BloodPressureSample(timestamp: t, systolicMmhg: x.systolicMmhg, diastolicMmhg: x.diastolicMmhg,
                                       pulseBpm: x.pulseBpm.flatMap { (20...250).contains($0) ? $0 : nil }, tzIn15Min: x.tzIn15Min)
        }, key: \.timestamp)
    }

    static func normalizeTemperature(_ s: [TemperatureSample], now: Int64 = HealthTimePolicy.now()) -> [TemperatureSample] {
        dedupe(s.compactMap { x in
            let t = toEpochSeconds(x.timestamp)
            let body = x.bodyCelsius.flatMap { (30...45).contains($0) ? $0 : nil }
            let skin = x.skinCelsius.flatMap { (20...45).contains($0) ? $0 : nil }
            guard usable(t, now), body != nil || skin != nil else { return nil }
            return TemperatureSample(timestamp: t, bodyCelsius: body, skinCelsius: skin, tzIn15Min: x.tzIn15Min)
        }, key: \.timestamp)
    }

    static func normalizeVo2Max(_ s: [Vo2MaxSample], now: Int64 = HealthTimePolicy.now()) -> [Vo2MaxSample] {
        dedupe(s.compactMap { x in
            let t = toEpochSeconds(x.timestamp)
            return usable(t, now) && (5...100).contains(x.mlPerKgMin) ? Vo2MaxSample(timestamp: t, mlPerKgMin: x.mlPerKgMin, tzIn15Min: x.tzIn15Min) : nil
        }, key: \.timestamp)
    }

    // MARK: Workouts

    static func normalizeWorkouts(_ sessions: [WorkoutSession], now: Int64 = HealthTimePolicy.now()) -> [WorkoutSession] {
        func r<T: Comparable>(_ v: T?, _ range: ClosedRange<T>) -> T? { v.flatMap { range.contains($0) ? $0 : nil } }
        func pos<T: Comparable & Numeric>(_ v: T?) -> T? { v.flatMap { $0 > 0 ? $0 : nil } }
        func nonNeg<T: Comparable & Numeric>(_ v: T?) -> T? { v.flatMap { $0 >= 0 ? $0 : nil } }

        var byStart: [Int64: WorkoutSession] = [:]
        for w in sessions {
            let start = toEpochSeconds(w.startTime)
            guard let (s, end) = HealthTimePolicy.clampInterval(start, toEpochSeconds(w.endTime), now), end - start <= 24 * 3600 else { continue }
            var c = w
            c.startTime = s
            c.endTime = end
            c.activityType = w.activityType.isBlank ? "workout" : w.activityType
            c.distanceMeters = pos(w.distanceMeters)
            c.caloriesKcal = pos(w.caloriesKcal)
            c.avgHeartRateBpm = r(w.avgHeartRateBpm, 20...250)
            c.maxHeartRateBpm = r(w.maxHeartRateBpm, 20...250)
            c.minHeartRateBpm = r(w.minHeartRateBpm, 20...250)
            c.totalSteps = pos(w.totalSteps)
            c.avgPaceSecPerKm = r(w.avgPaceSecPerKm, 60...3600)
            c.maxPaceSecPerKm = r(w.maxPaceSecPerKm, 60...3600)
            c.minPaceSecPerKm = r(w.minPaceSecPerKm, 60...3600)
            c.avgCadenceSpm = r(w.avgCadenceSpm, 20...300)
            c.maxCadenceSpm = r(w.maxCadenceSpm, 20...300)
            c.maxSpeedMps = r(w.maxSpeedMps, 0.1...30)
            c.avgStrideCm = r(w.avgStrideCm, 20...250)
            c.avgPowerWatts = r(w.avgPowerWatts, 20...2000)
            c.maxPowerWatts = r(w.maxPowerWatts, 20...2000)
            c.avgGroundContactMs = r(w.avgGroundContactMs, 50...500)
            c.avgVerticalOscillationCm = r(w.avgVerticalOscillationCm, 1...30)
            c.elevationGainM = r(w.elevationGainM, 0...15_000)
            c.elevationLossM = r(w.elevationLossM, 0...15_000)
            c.hrZoneWarmupSec = nonNeg(w.hrZoneWarmupSec)
            c.hrZoneFatBurnSec = nonNeg(w.hrZoneFatBurnSec)
            c.hrZoneAerobicSec = nonNeg(w.hrZoneAerobicSec)
            c.hrZoneAnaerobicSec = nonNeg(w.hrZoneAnaerobicSec)
            c.hrZoneExtremeSec = nonNeg(w.hrZoneExtremeSec)
            c.trainEffect = r(w.trainEffect, 0...10)
            c.trainLoad = nonNeg(w.trainLoad)
            c.recoverMinutes = r(w.recoverMinutes, 0...10_000)
            c.vo2Max = r(w.vo2Max, 10...100)
            c.route = normalizeRoute(w.route, start, end)
            c.heartRateSeries = timed(w.heartRateSeries, start, end, 30...250)
            c.paceSeries = timed(w.paceSeries, start, end, 60...3600)
            c.cadenceSeries = timed(w.cadenceSeries, start, end, 20...300)
            c.speedSeries = timed(w.speedSeries, start, end, 0.1...30)
            c.elevationSeries = timed(w.elevationSeries, start - 60, end + 60, -500...9000)
            c.strideMetersSeries = timed(w.strideMetersSeries, start, end, 0.2...2.5)
            c.powerWattsSeries = timed(w.powerWattsSeries, start, end, 20...2000)
            c.groundContactMsSeries = timed(w.groundContactMsSeries, start, end, 50...500)
            c.verticalOscillationCmSeries = timed(w.verticalOscillationCmSeries, start, end, 1...30)
            c.kmSplits = w.kmSplits.filter { $0.kilometer > 0 && (start...(end + 120)).contains($0.timeSec) }
            c.recoverHeartRateSeries = timed(w.recoverHeartRateSeries, end, end + 3600, 30...250)
            byStart[s] = WorkoutRunningMetrics.enrich(c)
        }
        return byStart.keys.sorted().map { byStart[$0]! }
    }

    private static func timed(_ s: [WorkoutTimedSample], _ start: Int64, _ end: Int64, _ range: ClosedRange<Double>) -> [WorkoutTimedSample] {
        dedupe(s.compactMap { x in
            let t = toEpochSeconds(x.timeSec)
            return (start...end).contains(t) && range.contains(x.value) ? WorkoutTimedSample(timeSec: t, value: x.value) : nil
        }, key: \.timeSec)
    }

    /// Drops invalid coords, clamps to the session window ±60s, de-dupes per second.
    static func normalizeRoute(_ points: [WorkoutRoutePoint], _ start: Int64, _ end: Int64) -> [WorkoutRoutePoint] {
        dedupe(points.compactMap { p in
            let t = toEpochSeconds(p.timeSec)
            guard isPlausible(t), ((start - 60)...(end + 60)).contains(t), (-90...90).contains(p.latitude),
                  (-180...180).contains(p.longitude), p.latitude != 0 || p.longitude != 0 else { return nil }
            return WorkoutRoutePoint(timeSec: t, latitude: p.latitude, longitude: p.longitude,
                                     altitudeMeters: p.altitudeMeters.flatMap { (-500...9000).contains($0) ? $0 : nil },
                                     horizontalAccuracyMeters: p.horizontalAccuracyMeters.flatMap { (0...5000).contains($0) ? $0 : nil })
        }, key: \.timeSec)
    }
}

/// Fills empty running-form series from Mi summaries + GPS (never invents power/GCT/VO).
enum WorkoutRunningMetrics {
    static let step: Int64 = 15

    static func enrich(_ s: WorkoutSession) -> WorkoutSession {
        let start = s.startTime, end = s.endTime
        guard end > start else { return s }
        var o = s
        let paceMps = s.avgPaceSecPerKm.flatMap { (60...3600).contains($0) ? 1000 / $0 : nil }
        let summaryMps = s.maxSpeedMps.flatMap { $0 > 0.3 ? $0 : nil } ?? paceMps
        func flat(_ v: Double?) -> [WorkoutTimedSample]? { v.map { flatSeries(start, end, $0) } }
        func inRange(_ v: Double?, _ r: ClosedRange<Double>) -> Double? { v.flatMap { r.contains($0) ? $0 : nil } }

        if o.speedSeries.count < 2 && s.route.count >= 3 { o.speedSeries = speedFromRoute(s.route) }
        if o.paceSeries.count < 2 && o.speedSeries.count >= 2 {
            o.paceSeries = o.speedSeries.compactMap { $0.value > 0.05 ? WorkoutTimedSample(timeSec: $0.timeSec, value: 1000 / $0.value) : nil }
        }
        if o.speedSeries.count < 2, let f = flat(summaryMps) { o.speedSeries = f }
        if o.paceSeries.count < 2, let f = flat(inRange(s.avgPaceSecPerKm, 60...3600)) { o.paceSeries = f }
        if o.cadenceSeries.count < 2, let f = flat(inRange(s.avgCadenceSpm, 40...250)) { o.cadenceSeries = f }
        if o.strideMetersSeries.count < 2, let f = flat(inRange(s.avgStrideCm, 20...250).map { $0 / 100 }) { o.strideMetersSeries = f }
        if o.strideMetersSeries.count < 2, let cad = inRange(s.avgCadenceSpm, 40...250),
           let mps = o.speedSeries.first?.value ?? summaryMps, let f = flat(inRange(mps / (cad / 60), 0.2...2.5)) {
            o.strideMetersSeries = f
        }
        if o.powerWattsSeries.count < 2, let f = flat(inRange(s.avgPowerWatts, 20...2000)) { o.powerWattsSeries = f }
        if o.groundContactMsSeries.count < 2, let f = flat(inRange(s.avgGroundContactMs, 50...500)) { o.groundContactMsSeries = f }
        if o.verticalOscillationCmSeries.count < 2, let f = flat(inRange(s.avgVerticalOscillationCm, 1...30)) { o.verticalOscillationCmSeries = f }
        return o
    }

    static func flatSeries(_ start: Int64, _ end: Int64, _ v: Double) -> [WorkoutTimedSample] {
        guard end > start else { return [] }
        var out = stride(from: start, through: end, by: Int(step)).map { WorkoutTimedSample(timeSec: $0, value: v) }
        if out.last?.timeSec != end { out.append(WorkoutTimedSample(timeSec: end, value: v)) }
        return out
    }

    static func speedFromRoute(_ route: [WorkoutRoutePoint]) -> [WorkoutTimedSample] {
        let sorted = route.sorted { $0.timeSec < $1.timeSec }
        guard sorted.count >= 2 else { return [] }
        var out: [WorkoutTimedSample] = []
        for i in 1..<sorted.count {
            let a = sorted[i - 1], b = sorted[i]
            let dt = Double(b.timeSec - a.timeSec)
            guard dt > 0 else { continue }
            let mps = haversine(a.latitude, a.longitude, b.latitude, b.longitude) / dt
            if (0.3...12).contains(mps) { out.append(WorkoutTimedSample(timeSec: b.timeSec, value: mps)) }
        }
        guard out.count > 2 else { return out }
        // Downsample dense GPS to ~15s for HealthKit write size.
        var ds: [WorkoutTimedSample] = []
        var next = out[0].timeSec
        for s in out where s.timeSec >= next || ds.isEmpty {
            ds.append(s)
            next = s.timeSec + step
        }
        if ds.last!.timeSec != out.last!.timeSec { ds.append(out.last!) }
        return ds
    }

    private static func haversine(_ lat1: Double, _ lon1: Double, _ lat2: Double, _ lon2: Double) -> Double {
        let p1 = lat1 * .pi / 180, p2 = lat2 * .pi / 180
        let dp = (lat2 - lat1) * .pi / 180, dl = (lon2 - lon1) * .pi / 180
        let a = sin(dp / 2) * sin(dp / 2) + cos(p1) * cos(p2) * sin(dl / 2) * sin(dl / 2)
        return 2 * 6_371_000 * asin(min(1, a.squareRoot()))
    }
}

enum WorkoutMetricFamily {
    case running, walking, cycling, swimming, other

    static func classify(_ activity: String) -> WorkoutMetricFamily {
        let a = activity.lowercased()
        func has(_ p: String...) -> Bool { p.contains { a.contains($0) } }
        if has("swim", "pool", "open_water") { return .swimming }
        if has("cycl", "riding", "bike", "spinning", "biking") { return .cycling }
        if has("walk", "hik", "stroll") { return .walking }
        if has("run", "jog", "treadmill", "trail", "marathon") { return .running }
        return .other
    }
}

/// Health-writer helpers that resolve form series without inventing values.
enum WorkoutFormSeries {
    static func speed(_ s: WorkoutSession) -> [WorkoutTimedSample] {
        if s.speedSeries.count >= 2 { return s.speedSeries }
        guard let mps = s.maxSpeedMps.flatMap({ $0 > 0.3 ? $0 : nil })
            ?? s.avgPaceSecPerKm.flatMap({ (60...3600).contains($0) ? 1000 / $0 : nil }) else { return [] }
        return WorkoutRunningMetrics.flatSeries(s.startTime, s.endTime, mps)
    }

    static func strideMeters(_ s: WorkoutSession) -> [WorkoutTimedSample] {
        if s.strideMetersSeries.count >= 2 { return s.strideMetersSeries }
        guard let cm = s.avgStrideCm, (20...250).contains(cm) else { return [] }
        return WorkoutRunningMetrics.flatSeries(s.startTime, s.endTime, cm / 100)
    }

    static func cadence(_ s: WorkoutSession) -> [WorkoutTimedSample] {
        if s.cadenceSeries.count >= 2 { return s.cadenceSeries }
        guard let spm = s.avgCadenceSpm, (40...250).contains(spm) else { return [] }
        return WorkoutRunningMetrics.flatSeries(s.startTime, s.endTime, spm)
    }

    /// HR ~1 minute after workout end (HeartRateRecoveryOneMinute).
    static func recoverOneMinuteBpm(_ s: WorkoutSession) -> Double? {
        let target = s.endTime + 60
        guard let n = s.recoverHeartRateSeries.min(by: { abs($0.timeSec - target) < abs($1.timeSec - target) }),
              abs(n.timeSec - target) <= 90, (30...250).contains(n.value) else { return nil }
        return n.value
    }

    static func contentVersion(_ s: WorkoutSession, _ extra: Any?...) -> Int64 {
        let base: [Any?] = [s.startTime, s.endTime, s.activityType, s.distanceMeters, s.caloriesKcal, s.route.count,
                            s.heartRateSeries.count, s.avgPaceSecPerKm, s.avgCadenceSpm, s.trainLoad, s.speedSeries.count,
                            s.cadenceSeries.count, s.strideMetersSeries.count, s.powerWattsSeries.count,
                            s.groundContactMsSeries.count, s.verticalOscillationCmSeries.count]
        return HealthRecordIds.version(of: base + extra)
    }
}

/// Human-readable workout summary for HealthKit metadata notes.
enum WorkoutNotes {
    static func build(_ s: WorkoutSession) -> String? {
        var parts: [String] = []
        if let p = s.avgPaceSecPerKm { parts.append("avg pace \(formatPace(p))/km") }
        if let c = s.avgCadenceSpm { parts.append("cadence \(Int(c)) \(WorkoutMetricFamily.classify(s.activityType) == .cycling ? "rpm" : "spm")") }
        if let st = s.avgStrideCm { parts.append("stride \(Int(st)) cm") } else if let f = s.strideMetersSeries.first {
            parts.append("stride \(Int(f.value * 100)) cm")
        }
        if let v = s.maxSpeedMps { parts.append("max \(Double(Int(v * 36)) / 10) km/h") }
        if let p = s.avgPowerWatts { parts.append("power \(Int(p)) W") }
        if let g = s.avgGroundContactMs { parts.append("GCT \(Int(g)) ms") }
        if let vo = s.avgVerticalOscillationCm { parts.append("VO \(Double(Int(vo * 10)) / 10) cm") }
        if let te = s.trainEffect { parts.append("TE \(te)") }
        if let l = s.trainLoad { parts.append("load \(Int(l))") }
        if let r = s.recoverMinutes { parts.append("recover \(r)m") }
        if let v = s.vo2Max { parts.append("VO2 \(v)") }
        let zones = [("WU", s.hrZoneWarmupSec), ("FB", s.hrZoneFatBurnSec), ("AE", s.hrZoneAerobicSec),
                     ("AN", s.hrZoneAnaerobicSec), ("EX", s.hrZoneExtremeSec)].compactMap { k, v in v.map { "\(k)\($0)s" } }
        if !zones.isEmpty { parts.append(zones.joined(separator: "/")) }
        if !s.kmSplits.isEmpty { parts.append("\(s.kmSplits.count) km splits") }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    static func formatPace(_ secPerKm: Double) -> String {
        let s = max(Int(secPerKm), 0)
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}
