import Foundation

/// Raw row from Mi list/latest endpoints (`value` is a JSON string).
struct RawFitnessEntry: Equatable {
    var key: String?
    var time: Int64 = 0
    var value: String = ""
}

struct SportRecordEntry: Equatable {
    var key: String?
    var time: Int64 = 0
    var value: String = ""
    var category: String?
}

struct FitnessPage {
    var dataList: [RawFitnessEntry] = []
    var hasMore = false
    var nextKey: String?
}

struct UserProfile { var name: String? }

/// Every sample carries Mi `timezone`: offset in units of 15 minutes (28 → UTC+7).
struct HeartRateSample: Equatable { let timestamp: Int64; let bpm: Int; var tzIn15Min: Int? }

struct SleepStage: Equatable {
    let startTime: Int64
    let endTime: Int64
    let stage: Int // 2=deep, 3=light/core, 4=REM, 5=awake
}

struct SleepSession: Equatable {
    let startTime: Int64
    let endTime: Int64
    var inBedStart: Int64 = 0
    var inBedEnd: Int64 = 0
    var stages: [SleepStage] = []
    var avgHrvMs: Int?
    var minHrvMs: Int?
    var maxHrvMs: Int?
    var hrvAnalysisTimeSec: Int64?
    var tzIn15Min: Int?
}

struct HrvSample: Equatable { let timestamp: Int64; let hrvMs: Double; var tzIn15Min: Int? }

struct StepsRecord: Equatable {
    let hourStart: Int64
    var steps: Int
    var tzIn15Min: Int?
    /// True when workout-overlap steps were subtracted (bumps record version on write).
    var workoutAdjusted = false
}

struct SpO2Sample: Equatable { let timestamp: Int64; let percentage: Int; var tzIn15Min: Int? }

struct DistanceSample: Equatable {
    let startTime: Int64
    let endTime: Int64
    var meters: Double
    var tzIn15Min: Int?
    var workoutAdjusted = false
}

struct ActiveCaloriesSample: Equatable {
    let startTime: Int64
    let endTime: Int64
    var kilocalories: Double
    var tzIn15Min: Int?
    var workoutAdjusted = false
}

struct WeightMeasurement: Equatable {
    let timestamp: Int64
    let weightKg: Double
    var bodyFatPercent: Double?
    var muscleMassKg: Double?
    var boneMassKg: Double?
    var basalMetabolismKcal: Double?
    var tzIn15Min: Int?
}

struct BloodPressureSample: Equatable {
    let timestamp: Int64
    let systolicMmhg: Int
    let diastolicMmhg: Int
    var pulseBpm: Int?
    var tzIn15Min: Int?
}

struct TemperatureSample: Equatable {
    let timestamp: Int64
    var bodyCelsius: Double?
    var skinCelsius: Double?
    var tzIn15Min: Int?
}

struct Vo2MaxSample: Equatable { let timestamp: Int64; let mlPerKgMin: Double; var tzIn15Min: Int? }

struct WorkoutRoutePoint: Equatable {
    let timeSec: Int64
    let latitude: Double
    let longitude: Double
    var altitudeMeters: Double?
    var horizontalAccuracyMeters: Double?
}

struct WorkoutTimedSample: Equatable { let timeSec: Int64; let value: Double }

struct WorkoutKmSplit: Equatable { let kilometer: Int; let timeSec: Int64; var paceSecPerKm: Double? }

struct WorkoutSession: Equatable {
    var startTime: Int64
    var endTime: Int64
    /// Mi category / sport type string (e.g. running, cycling).
    var activityType: String
    var distanceMeters: Double?
    var caloriesKcal: Double?
    var avgHeartRateBpm: Int?
    var maxHeartRateBpm: Int?
    var minHeartRateBpm: Int?
    var totalSteps: Int?
    var avgPaceSecPerKm: Double?
    var maxPaceSecPerKm: Double?
    var minPaceSecPerKm: Double?
    var avgCadenceSpm: Double?
    var maxCadenceSpm: Double?
    var maxSpeedMps: Double?
    var avgStrideCm: Double?
    var avgPowerWatts: Double?
    var maxPowerWatts: Double?
    var avgGroundContactMs: Double?
    var avgVerticalOscillationCm: Double?
    var elevationGainM: Double?
    var elevationLossM: Double?
    var maxElevationM: Double?
    var minElevationM: Double?
    var avgElevationM: Double?
    var hrZoneWarmupSec: Int?
    var hrZoneFatBurnSec: Int?
    var hrZoneAerobicSec: Int?
    var hrZoneAnaerobicSec: Int?
    var hrZoneExtremeSec: Int?
    var trainEffect: Double?
    var trainLoad: Double?
    var recoverMinutes: Int?
    var vo2Max: Double?
    var tzIn15Min: Int?
    var route: [WorkoutRoutePoint] = []
    var heartRateSeries: [WorkoutTimedSample] = []
    var paceSeries: [WorkoutTimedSample] = []
    var cadenceSeries: [WorkoutTimedSample] = []
    var speedSeries: [WorkoutTimedSample] = []
    var elevationSeries: [WorkoutTimedSample] = []
    /// Stride length in meters over time.
    var strideMetersSeries: [WorkoutTimedSample] = []
    var powerWattsSeries: [WorkoutTimedSample] = []
    var groundContactMsSeries: [WorkoutTimedSample] = []
    var verticalOscillationCmSeries: [WorkoutTimedSample] = []
    var kmSplits: [WorkoutKmSplit] = []
    var recoverHeartRateSeries: [WorkoutTimedSample] = []
    /// FDS download keys (set when report version > 0); not written to Health.
    var gpsDeviceSid: String?
    var gpsTimestampSec: Int64?
    var gpsTzIn15Min: Int?
    var gpsProtoType: Int?

    init(startTime: Int64, endTime: Int64, activityType: String) {
        self.startTime = startTime
        self.endTime = endTime
        self.activityType = activityType
    }

    func zoneOffsetSeconds() -> Int { MiTimezone.resolveOffsetSeconds(tzIn15Min ?? gpsTzIn15Min, fallback: 0) }
}

/// Mi `timezone`: offset in 15-minute units.
enum MiTimezone {
    static let minOffset = -18 * 3600
    static let maxOffset = 18 * 3600

    /// Offset seconds when [units] is present and within ±18h, else nil.
    static func offsetSeconds(_ units: Int?) -> Int? {
        guard let units else { return nil }
        let s = units * 15 * 60
        return (minOffset...maxOffset).contains(s) ? s : nil
    }

    /// Mi offset when valid, else [fallback]; clamped to ±18h.
    static func resolveOffsetSeconds(_ units: Int?, fallback: Int = 0) -> Int {
        min(max(offsetSeconds(units) ?? fallback, minOffset), maxOffset)
    }
}
