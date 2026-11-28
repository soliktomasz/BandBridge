import Foundation

/// Pure Mi API JSON → domain sample converters.
enum MiFitnessParsers {
    private static let hrvRange = 5...300
    private static let sleepKeys: Set<String> = ["sleep", "watch_night_sleep", "watch_daytime_sleep"]

    private static func obj(_ e: RawFitnessEntry) -> JSON? { parseJSONObject(e.value) }

    static func parseHeartRateSamples(_ entries: [RawFitnessEntry]) -> [HeartRateSample] {
        entries.compactMap { e in
            guard let o = obj(e), let bpm = o.int("bpm") ?? o.int("hr") else { return nil }
            return HeartRateSample(timestamp: o.int64("time") ?? e.time, bpm: bpm, tzIn15Min: o.int("timezone"))
        }
    }

    /// Resting HR comes from the latest endpoint; payload uses `date_time`.
    static func parseRestingHeartRateSamples(_ entries: [RawFitnessEntry]) -> [HeartRateSample] {
        entries.compactMap { e in
            guard let o = obj(e), let bpm = o.int("bpm") else { return nil }
            return HeartRateSample(timestamp: o.int64("date_time") ?? e.time, bpm: bpm, tzIn15Min: o.int("timezone"))
        }
    }

    static func parseSpO2Samples(_ entries: [RawFitnessEntry]) -> [SpO2Sample] {
        entries.compactMap { e in
            guard let o = obj(e), let pct = o.int("spo2") else { return nil }
            return SpO2Sample(timestamp: o.int64("time") ?? o.int64("date_time") ?? e.time, percentage: pct, tzIn15Min: o.int("timezone"))
        }
    }

    /// Hour buckets of a per-minute field: (hourStart → sum, hourStart → first timezone).
    private static func hourly(_ entries: [RawFitnessEntry], field: String, fallbackTime: Bool)
        -> (sums: [Int64: Double], tz: [Int64: Int]) {
        var sums: [Int64: Double] = [:], tz: [Int64: Int] = [:]
        for e in entries {
            guard let o = obj(e), let t = o.int64("time") ?? (fallbackTime ? e.time : nil),
                  let v = o.double(field), v > 0 else { continue }
            let hour = (t / 3600) * 3600
            sums[hour, default: 0] += v
            if tz[hour] == nil, let z = o.int("timezone") { tz[hour] = z }
        }
        return (sums, tz)
    }

    /// Per-minute step deltas bucketed into hourly records (matches Mi Fitness UI).
    static func parseHourlySteps(_ entries: [RawFitnessEntry]) -> [StepsRecord] {
        let (sums, tz) = hourly(entries, field: "steps", fallbackTime: false)
        return sums.map { StepsRecord(hourStart: $0.key, steps: Int($0.value), tzIn15Min: tz[$0.key]) }
    }

    /// Distance rides on the per-minute `steps` stream (`distance`, meters).
    static func parseHourlyDistanceFromSteps(_ entries: [RawFitnessEntry]) -> [DistanceSample] {
        let (sums, tz) = hourly(entries, field: "distance", fallbackTime: false)
        return sums.map { DistanceSample(startTime: $0.key, endTime: $0.key + 3599, meters: $0.value, tzIn15Min: tz[$0.key]) }
    }

    static func parseHourlyActiveCalories(_ entries: [RawFitnessEntry]) -> [ActiveCaloriesSample] {
        let (sums, tz) = hourly(entries, field: "calories", fallbackTime: true)
        return sums.map { ActiveCaloriesSample(startTime: $0.key, endTime: $0.key + 3599, kilocalories: $0.value, tzIn15Min: tz[$0.key]) }
    }

    static func parseWeightMeasurements(_ entries: [RawFitnessEntry]) -> [WeightMeasurement] {
        entries.compactMap { e in
            guard let o = obj(e), let kg = o.double("weight"), kg > 0, kg <= 500 else { return nil }
            return WeightMeasurement(timestamp: e.time > 0 ? e.time : (o.int64("time") ?? 0), weightKg: kg,
                                     bodyFatPercent: o.double("body_fat_rate"),
                                     muscleMassKg: o.double("muscle_rate").flatMap { (1...200).contains($0) ? $0 : nil },
                                     boneMassKg: o.double("bone_mass"), basalMetabolismKcal: o.double("basal_metabolism"),
                                     tzIn15Min: o.int("timezone"))
        }
    }

    static func parseBloodPressureSamples(_ entries: [RawFitnessEntry]) -> [BloodPressureSample] {
        entries.compactMap { e in
            guard let o = obj(e),
                  let sys = o.int("systolic_pressure") ?? o.int("high_pressure"),
                  let dia = o.int("diastolic_pressure") ?? o.int("low_pressure"),
                  let ts = o.int64("time") ?? (e.time > 0 ? e.time : nil) else { return nil }
            return BloodPressureSample(timestamp: ts, systolicMmhg: sys, diastolicMmhg: dia, pulseBpm: o.int("pulse"), tzIn15Min: o.int("timezone"))
        }
    }

    static func parseTemperatureSamples(_ entries: [RawFitnessEntry]) -> [TemperatureSample] {
        entries.compactMap { e in
            guard let o = obj(e) else { return nil }
            let body = o.double("body_temperature"), skin = o.double("skin_temperature")
            guard body != nil || skin != nil, let ts = o.int64("time") ?? (e.time > 0 ? e.time : nil) else { return nil }
            return TemperatureSample(timestamp: ts, bodyCelsius: body, skinCelsius: skin, tzIn15Min: o.int("timezone"))
        }
    }

    static func parseVo2MaxSamples(_ entries: [RawFitnessEntry]) -> [Vo2MaxSample] {
        entries.compactMap { e in
            guard let o = obj(e), let vo2 = o.double("vo2_max") ?? o.double("vo2Max"), vo2 > 0, vo2 <= 100,
                  let ts = o.int64("time") ?? (e.time > 0 ? e.time : nil) else { return nil }
            return Vo2MaxSample(timestamp: ts, mlPerKgMin: vo2, tzIn15Min: o.int("timezone"))
        }
    }

    static func parseWorkouts(_ entries: [SportRecordEntry]) -> [WorkoutSession] { entries.compactMap(parseWorkout) }

    static func parseWorkout(_ entry: SportRecordEntry) -> WorkoutSession? {
        guard let p = parseJSONObject(entry.value),
              let start = p.int64("start_time") ?? (entry.time > 0 ? entry.time : nil) else { return nil }
        let duration = p.int64("duration") ?? 0
        guard let end = p.int64("end_time") ?? (duration > 0 ? start + duration : nil), end > start else { return nil }

        let sportTypeStr = p.str("sport_type").flatMap { !$0.isBlank && Int($0) == nil ? $0 : nil }
        let activity = entry.category?.nonBlank
            ?? entry.key.flatMap { !$0.isBlank && $0 != "sport" ? $0 : nil }
            ?? sportTypeStr ?? p.str("type") ?? p.str("sport_name") ?? "workout"
        let version = p.int("version") ?? 0
        let protoType = p.int("proto_type") ?? p.int("sport_type")
        let did = p.str("did")?.nonBlank
        let tz = p.int("timezone")
        // FDS files exist when report version > 0 (Mi FitnessFDSDataGetter).
        let canFetchFds = version > 0 && did != nil && protoType != nil && tz != nil
        let maxH = p.double("max_height"), minH = p.double("min_height"), avgH = p.double("avg_height")
        func nonZero(_ v: Double?) -> Double? { v == 0 ? nil : v }

        var w = WorkoutSession(startTime: start, endTime: end, activityType: activity)
        w.distanceMeters = p.double("distance") ?? p.double("corrected_distance")
        w.caloriesKcal = p.double("calories") ?? p.double("total_cal")
        w.avgHeartRateBpm = p.int("avg_hrm")
        w.maxHeartRateBpm = p.int("max_hrm")
        w.minHeartRateBpm = p.int("min_hrm")
        w.totalSteps = p.int("steps") ?? p.int("total_steps")
        w.avgPaceSecPerKm = p.double("avg_pace")
        w.maxPaceSecPerKm = p.double("max_pace")
        w.minPaceSecPerKm = p.double("min_pace")
        w.avgCadenceSpm = p.double("avg_cadence")
        w.maxCadenceSpm = p.double("max_cadence")
        w.maxSpeedMps = p.double("max_speed")
        w.avgStrideCm = p.double("avg_stride")
        w.avgPowerWatts = p.double("avg_power") ?? p.double("running_power") ?? p.double("power")
        w.maxPowerWatts = p.double("max_power")
        w.avgGroundContactMs = p.double("avg_touchdown_time") ?? p.double("touchdown_time") ?? p.double("ground_contact_time")
        w.avgVerticalOscillationCm = p.double("avg_vertical_amplitude") ?? p.double("vertical_amplitude") ?? p.double("vertical_oscillation")
        w.maxElevationM = nonZero(maxH)
        w.minElevationM = nonZero(minH)
        w.avgElevationM = nonZero(avgH)
        if let minH, let maxH, maxH > minH, maxH != 0 { w.elevationGainM = maxH - minH }
        w.hrZoneWarmupSec = p.int("hrm_warm_up_duration")
        w.hrZoneFatBurnSec = p.int("hrm_fat_burning_duration")
        w.hrZoneAerobicSec = p.int("hrm_aerobic_duration")
        w.hrZoneAnaerobicSec = p.int("hrm_anaerobic_duration")
        w.hrZoneExtremeSec = p.int("hrm_extreme_duration")
        w.trainEffect = p.double("train_effect")
        w.trainLoad = p.double("train_load")
        w.recoverMinutes = p.int("recover_time")
        w.vo2Max = p.double("vo2_max").flatMap { $0 > 0 ? $0 : nil }
        w.tzIn15Min = tz
        if canFetchFds {
            w.gpsDeviceSid = did
            w.gpsTimestampSec = p.int64("time") ?? start
            w.gpsTzIn15Min = tz
            w.gpsProtoType = protoType
        }
        return w
    }

    /// Cloud HR samples inside a workout window, deduplicated by second.
    static func heartRateInWindow(_ samples: [HeartRateSample], start: Int64, end: Int64) -> [WorkoutTimedSample] {
        var seen = Set<Int64>()
        return samples.filter { (start...end).contains($0.timestamp) && (30...250).contains($0.bpm) }
            .sorted { $0.timestamp < $1.timestamp }
            .filter { seen.insert($0.timestamp).inserted }
            .map { WorkoutTimedSample(timeSec: $0.timestamp, value: Double($0.bpm)) }
    }

    /// Daily-report envelopes expand to one session per `segment_details[]` entry (night + naps).
    static func parseSleepSessions(_ entries: [RawFitnessEntry]) -> [SleepSession] {
        entries.filter { $0.key.map(sleepKeys.contains) ?? false }.flatMap { e -> [SleepSession] in
            guard let root = obj(e) else { return [] }
            let fallbackDuration = root.int64("total_duration") ?? 0
            let segments = (root.arr("segment_details") ?? []).compactMap { $0 as? JSON }
            // Legacy flat rows carry bedtime/wake_up_time/items at the top level.
            return (segments.isEmpty ? [root] : segments).compactMap { parseSegment($0, e, fallbackDuration) }
        }
    }

    /// `DayNightSleepReport.isValidSleep`.
    private static func isValidSleep(_ o: JSON, _ fallbackDuration: Int64) -> Bool {
        let bed = o.int64("bedtime") ?? 0, wake = o.int64("wake_up_time") ?? 0
        if bed > 0 && wake > 0 && wake > bed { return true }
        if bed > 0 && wake > 0 && (o.int64("duration") ?? fallbackDuration) > 0 { return true }
        return !(o.arr("items") ?? []).isEmpty
    }

    private static func parseSegment(_ o: JSON, _ e: RawFitnessEntry, _ fallbackDuration: Int64) -> SleepSession? {
        guard isValidSleep(o, fallbackDuration) else { return nil }
        let raw = (o.arr("items") ?? []).compactMap { $0 as? JSON }.map {
            SleepStage(startTime: $0.int64("start_time") ?? 0, endTime: $0.int64("end_time") ?? 0, stage: $0.int("state") ?? 0)
        }.sorted { $0.startTime < $1.startTime }
        var stages = fillAwakeGaps(raw)
        let awakeMinutes = o.int64("sleep_awake_duration") ?? 0
        let wake = o.int64("wake_up_time") ?? e.time
        if !stages.contains(where: { $0.stage == 5 }) && awakeMinutes > 0 && !stages.isEmpty {
            stages.append(SleepStage(startTime: wake - awakeMinutes * 60, endTime: wake, stage: 5))
        }
        return SleepSession(startTime: o.int64("bedtime") ?? e.time, endTime: wake,
                            inBedStart: o.int64("bed_timestamp") ?? o.int64("bedtime") ?? e.time,
                            inBedEnd: o.int64("out_bed_timestamp") ?? o.int64("wake_up_time") ?? e.time,
                            stages: stages,
                            avgHrvMs: o.int("avg_hrv") ?? o.int("avgHrv"),
                            minHrvMs: o.int("min_hrv") ?? o.int("minHrv"),
                            maxHrvMs: o.int("max_hrv") ?? o.int("maxHrv"),
                            hrvAnalysisTimeSec: o.int64("hrv_analysis_timestamp") ?? o.int64("hrvAnalysisTimestamp"),
                            tzIn15Min: o.int("timezone"))
    }

    /// Overnight HRV from sleep payloads; devices without HRV yield nothing.
    static func parseHrvSamples(_ entries: [RawFitnessEntry]) -> [HrvSample] { hrvSamples(parseSleepSessions(entries)) }

    static func hrvSamples(_ sessions: [SleepSession]) -> [HrvSample] {
        sessions.compactMap { s in
            guard let ms = s.avgHrvMs, hrvRange.contains(ms),
                  let t = s.hrvAnalysisTimeSec.flatMap({ $0 > 0 ? $0 : nil }) ?? (s.endTime > 0 ? s.endTime : nil) else { return nil }
            return HrvSample(timestamp: t, hrvMs: Double(ms), tzIn15Min: s.tzIn15Min)
        }
    }

    /// Explicit awake stages for gaps ≥ 60s between reported stages.
    static func fillAwakeGaps(_ raw: [SleepStage]) -> [SleepStage] {
        var out: [SleepStage] = []
        for (i, s) in raw.enumerated() {
            if i > 0, s.startTime - raw[i - 1].endTime >= 60 {
                out.append(SleepStage(startTime: raw[i - 1].endTime, endTime: s.startTime, stage: 5))
            }
            out.append(s)
        }
        return out
    }
}
