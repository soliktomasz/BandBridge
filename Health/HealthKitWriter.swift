import CoreLocation
import HealthKit
import UIKit

/// Write-side readiness of Apple Health for our metrics.
struct HealthReadiness {
    var available: Bool
    var permissionsGranted: Bool
    var hint: String?
    var isReady: Bool { available && permissionsGranted }
    var statusTitle: String { !available ? L10n.healthNotAvailable : !permissionsGranted ? L10n.healthPermissionsIncomplete : L10n.healthReady }
    var statusDetail: String {
        !available ? (hint ?? L10n.outcomeHealthDetail)
            : !permissionsGranted ? L10n.homeAllowAccessDetail(HealthKitWriter.serviceName) : L10n.healthReady
    }
}

/// Writes normalized Mi samples to HealthKit with stable sync identifiers (upsert, never duplicate).
final class HealthKitWriter {
    static let serviceName = "Apple Health"
    private let store = HKHealthStore()
    private static let saveChunk = 500

    private static func q(_ id: HKQuantityTypeIdentifier) -> HKQuantityType { HKQuantityType(id) }
    private static func date(_ s: Int64) -> Date { Date(timeIntervalSince1970: TimeInterval(s)) }
    private static func meta(_ id: String, _ version: Int64) -> [String: Any] {
        [HKMetadataKeySyncIdentifier: id, HKMetadataKeySyncVersion: NSNumber(value: version)]
    }
    private static func point(_ id: HKQuantityTypeIdentifier, _ unit: HKUnit, _ v: Double, _ t: Int64, _ m: [String: Any]) -> HKQuantitySample {
        HKQuantitySample(type: q(id), quantity: HKQuantity(unit: unit, doubleValue: v), start: date(t), end: date(t), metadata: m)
    }

    // MARK: Availability / permissions

    /// Core share set; blood pressure uses systolic+diastolic (requesting the correlation type aborts).
    static let coreTypes: Set<HKSampleType> = Set([
        HKQuantityTypeIdentifier.heartRate, .restingHeartRate, .stepCount, .distanceWalkingRunning, .activeEnergyBurned,
        .oxygenSaturation, .bodyMass, .bodyFatPercentage, .bodyTemperature, .bloodPressureSystolic, .bloodPressureDiastolic,
        .vo2Max, .heartRateVariabilitySDNN,
    ].map { q($0) as HKSampleType }).union([HKCategoryType(.sleepAnalysis), HKObjectType.workoutType(), HKSeriesType.workoutRoute()])

    static let activityTypes: Set<HKSampleType> = Set([
        HKQuantityTypeIdentifier.runningSpeed, .runningStrideLength, .runningPower, .runningGroundContactTime,
        .runningVerticalOscillation, .walkingSpeed, .walkingStepLength, .cyclingCadence, .cyclingSpeed, .cyclingPower,
        .distanceCycling, .distanceSwimming, .swimmingStrokeCount, .heartRateRecoveryOneMinute, .flightsClimbed,
    ].map { q($0) as HKSampleType })

    var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

    func hasWritePermissions() -> Bool {
        isAvailable && Self.coreTypes.allSatisfy { store.authorizationStatus(for: $0) == .sharingAuthorized }
    }

    func requestPermissions() async throws {
        try await store.requestAuthorization(toShare: Self.coreTypes.union(Self.activityTypes), read: [Self.q(.bodyMass)])
    }

    func readiness() -> HealthReadiness {
        let granted = hasWritePermissions()
        return HealthReadiness(available: isAvailable, permissionsGranted: granted, hint: availabilityHint())
    }

    func availabilityHint() -> String? {
        !isAvailable ? L10n.healthNotAvailable : !hasWritePermissions() ? L10n.homeAllowAccessDetail(Self.serviceName) : nil
    }

    /// HealthKit has no deep link to per-app access; app Settings → Health is the closest.
    @MainActor func openHealthService() {
        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
    }

    private func save(_ objects: [HKObject]) async throws {
        for start in stride(from: 0, to: objects.count, by: Self.saveChunk) {
            try await store.save(Array(objects[start..<min(start + Self.saveChunk, objects.count)]))
        }
    }

    // MARK: Metric writers

    func writeHeartRate(_ samples: [HeartRateSample], resting: Bool = false) async throws {
        let bpm = HKUnit.count().unitDivided(by: .minute())
        try await save(HealthDataNormalizer.normalizeHeartRate(samples).map {
            Self.point(resting ? .restingHeartRate : .heartRate, bpm, Double($0.bpm), $0.timestamp,
                       Self.meta(HealthRecordIds.id(resting ? "rhr" : "hr", $0.timestamp), HealthRecordIds.version($0.timestamp, $0.bpm)))
        })
    }

    func writeSleep(_ sessions: [SleepSession]) async throws {
        let type = HKCategoryType(.sleepAnalysis)
        let objects: [HKObject] = HealthDataNormalizer.normalizeSleep(sessions).flatMap { s -> [HKObject] in
            let bedStart = s.inBedStart > 0 ? s.inBedStart : s.startTime
            let bedEnd = s.inBedEnd > 0 ? s.inBedEnd : s.endTime
            // "In Bed" spans the bed period; version grows with end so fuller syncs replace truncated ones.
            let inBed = HKCategorySample(type: type, value: HKCategoryValueSleepAnalysis.inBed.rawValue,
                                         start: Self.date(bedStart), end: Self.date(bedEnd),
                                         metadata: Self.meta("mifit-sleep-inbed-\(bedStart)", HealthRecordIds.counterVersion(bedEnd, s.startTime)))
            return [inBed] + s.stages.map { st in
                let value: HKCategoryValueSleepAnalysis
                switch st.stage {
                case 5, 1: value = .awake
                case 2: value = .asleepDeep
                case 3: value = .asleepCore
                case 4: value = .asleepREM
                default: value = .asleepUnspecified
                }
                return HKCategorySample(type: type, value: value.rawValue, start: Self.date(st.startTime), end: Self.date(st.endTime),
                                        metadata: Self.meta("mifit-sleep-stage-\(st.startTime)", HealthRecordIds.counterVersion(st.endTime, st.stage)))
            }
        }
        try await save(objects)
    }

    func writeSteps(_ records: [StepsRecord]) async throws {
        try await save(HealthDataNormalizer.normalizeSteps(records).map { r in
            // Adjusted buckets get a version bump so the lower corrected value still wins (issue #51).
            let v = HealthRecordIds.counterVersion(Int64(r.steps), r.hourStart) + (r.workoutAdjusted ? HealthRecordIds.workoutAdjustmentBump : 0)
            return HKQuantitySample(type: Self.q(.stepCount), quantity: HKQuantity(unit: .count(), doubleValue: Double(r.steps)),
                                    start: Self.date(r.hourStart), end: Self.date(r.hourStart + 3599),
                                    metadata: Self.meta(HealthRecordIds.id("steps", r.hourStart), v))
        })
    }

    func writeDistance(_ samples: [DistanceSample]) async throws {
        try await save(HealthDataNormalizer.normalizeDistance(samples).map { s in
            let v = HealthRecordIds.counterVersion(Int64((s.meters * 1000).rounded()), s.startTime) + (s.workoutAdjusted ? HealthRecordIds.workoutAdjustmentBump : 0)
            return HKQuantitySample(type: Self.q(.distanceWalkingRunning), quantity: HKQuantity(unit: .meter(), doubleValue: s.meters),
                                    start: Self.date(s.startTime), end: Self.date(s.endTime), metadata: Self.meta(HealthRecordIds.id("dist", s.startTime), v))
        })
    }

    func writeActiveCalories(_ samples: [ActiveCaloriesSample]) async throws {
        try await save(HealthDataNormalizer.normalizeActiveCalories(samples).map { s in
            let v = HealthRecordIds.counterVersion(Int64((s.kilocalories * 1000).rounded()), s.startTime) + (s.workoutAdjusted ? HealthRecordIds.workoutAdjustmentBump : 0)
            return HKQuantitySample(type: Self.q(.activeEnergyBurned), quantity: HKQuantity(unit: .kilocalorie(), doubleValue: s.kilocalories),
                                    start: Self.date(s.startTime), end: Self.date(s.endTime), metadata: Self.meta(HealthRecordIds.id("kcal", s.startTime), v))
        })
    }

    func writeSpO2(_ samples: [SpO2Sample]) async throws {
        try await save(HealthDataNormalizer.normalizeSpO2(samples).map {
            Self.point(.oxygenSaturation, .percent(), Double($0.percentage) / 100, $0.timestamp,
                       Self.meta(HealthRecordIds.id("spo2", $0.timestamp), HealthRecordIds.version($0.timestamp, $0.percentage)))
        })
    }

    func writeWeight(_ measurements: [WeightMeasurement]) async throws {
        let clean = HealthDataNormalizer.normalizeWeight(measurements)
        let kg = HKUnit.gramUnit(with: .kilo)
        var objects: [HKObject] = clean.map {
            Self.point(.bodyMass, kg, $0.weightKg, $0.timestamp, Self.meta(HealthRecordIds.id("weight", $0.timestamp), HealthRecordIds.version($0.timestamp, $0.weightKg)))
        }
        objects += clean.compactMap { m in
            m.bodyFatPercent.map { Self.point(.bodyFatPercentage, .percent(), $0 / 100, m.timestamp,
                                              Self.meta(HealthRecordIds.id("bodyfat", m.timestamp), HealthRecordIds.version(m.timestamp, $0))) }
        }
        try await save(objects)
    }

    func writeBloodPressure(_ samples: [BloodPressureSample]) async throws {
        let mmHg = HKUnit.millimeterOfMercury()
        try await save(HealthDataNormalizer.normalizeBloodPressure(samples).map { s in
            let m = Self.meta(HealthRecordIds.id("bp", s.timestamp), HealthRecordIds.version(s.timestamp, s.systolicMmhg, s.diastolicMmhg))
            let sys = Self.point(.bloodPressureSystolic, mmHg, Double(s.systolicMmhg), s.timestamp, m)
            let dia = Self.point(.bloodPressureDiastolic, mmHg, Double(s.diastolicMmhg), s.timestamp, m)
            return HKCorrelation(type: HKCorrelationType(.bloodPressure), start: Self.date(s.timestamp), end: Self.date(s.timestamp),
                                 objects: [sys, dia], metadata: m)
        })
    }

    func writeTemperature(_ samples: [TemperatureSample]) async throws {
        // Prefer body °C; fall back to skin rather than dropping data.
        try await save(HealthDataNormalizer.normalizeTemperature(samples).compactMap { s in
            guard let v = s.bodyCelsius ?? s.skinCelsius else { return nil }
            let id = HealthRecordIds.id(s.bodyCelsius != nil ? "bodytemp" : "skintemp", s.timestamp)
            return Self.point(.bodyTemperature, .degreeCelsius(), v, s.timestamp, Self.meta(id, HealthRecordIds.version(s.timestamp, v)))
        })
    }

    func writeVo2Max(_ samples: [Vo2MaxSample]) async throws {
        let unit = HKUnit(from: "ml/kg*min")
        try await save(HealthDataNormalizer.normalizeVo2Max(samples).map {
            Self.point(.vo2Max, unit, $0.mlPerKgMin, $0.timestamp, Self.meta(HealthRecordIds.id("vo2max", $0.timestamp), HealthRecordIds.version($0.timestamp, $0.mlPerKgMin)))
        })
    }

    /// Mi overnight HRV → HealthKit SDNN (the only public HRV type).
    func writeHrv(_ samples: [HrvSample]) async throws {
        try await save(HealthDataNormalizer.normalizeHrv(samples).map {
            Self.point(.heartRateVariabilitySDNN, .secondUnit(with: .milli), $0.hrvMs, $0.timestamp,
                       Self.meta(HealthRecordIds.id("hrv", $0.timestamp), HealthRecordIds.version($0.timestamp, $0.hrvMs)))
        })
    }

    /// Latest non-self-written weight (skips our `mifit-` records to avoid a sync loop).
    func readLatestWeight() async -> WeightMeasurement? {
        guard isAvailable else { return nil }
        let samples: [HKSample] = await withCheckedContinuation { cont in
            let q = HKSampleQuery(sampleType: Self.q(.bodyMass), predicate: nil, limit: 50,
                                  sortDescriptors: [NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: false)]) { _, r, _ in
                cont.resume(returning: r ?? [])
            }
            store.execute(q)
        }
        let now = HealthTimePolicy.now()
        for case let s as HKQuantitySample in samples {
            if (s.metadata?[HKMetadataKeySyncIdentifier] as? String)?.hasPrefix("mifit-") == true { continue }
            let kg = s.quantity.doubleValue(for: .gramUnit(with: .kilo))
            let ts = Int64(s.startDate.timeIntervalSince1970)
            guard (1...500).contains(kg), HealthTimePolicy.isNotFuture(ts, now),
                  let m = HealthDataNormalizer.normalizeWeight([WeightMeasurement(timestamp: ts, weightKg: kg)], now: now).first else { continue }
            return m
        }
        return nil
    }

    // MARK: Workouts

    func writeWorkouts(_ sessions: [WorkoutSession]) async {
        for s in HealthDataNormalizer.normalizeWorkouts(sessions) {
            do { try await importWithBuilder(s) } catch {
                print("BetterMi: workout builder failed (\(s.startTime)): \(error); legacy")
                do { try await importLegacy(s) } catch { print("BetterMi: workout write failed (\(s.startTime)): \(error)") }
            }
        }
    }

    /// Historical import via HKWorkoutBuilder so form metrics associate with the workout.
    private func importWithBuilder(_ s: WorkoutSession) async throws {
        let mapping = SportTypeMapper.map(s.activityType)
        let version = WorkoutFormSeries.contentVersion(s, mapping.title, "builder-v3-stride")
        let config = HKWorkoutConfiguration()
        config.activityType = mapping.type
        let a = s.activityType.lowercased()
        config.locationType = ["indoor", "treadmill", "spinning"].contains { a.contains($0) } ? .indoor : .outdoor

        let builder = HKWorkoutBuilder(healthStore: store, configuration: config, device: nil)
        try await builder.beginCollection(at: Self.date(s.startTime))
        try await builder.addMetadata(workoutMetadata(s, version))
        let core = coreSamples(s, version)
        for chunk in stride(from: 0, to: core.count, by: 100) {
            try await builder.addSamples(Array(core[chunk..<min(chunk + 100, core.count)]))
        }
        for (typeId, list) in Dictionary(grouping: formSamples(s, version), by: \.quantityType.identifier) {
            do { try await builder.addSamples(list) } catch { print("BetterMi: skip form type \(typeId): \(error)") }
        }
        try await builder.endCollection(at: Self.date(s.endTime))
        guard let workout = try await builder.finishWorkout() else { throw MiApiError.unexpected("finishWorkout returned nil") }
        if s.route.count >= 2 {
            do { try await saveRoute(workout, s.route) } catch { print("BetterMi: route failed: \(error)") }
        }
        try? await save(recoverHeartRateSamples(s, version))
    }

    private func importLegacy(_ s: WorkoutSession) async throws {
        let mapping = SportTypeMapper.map(s.activityType)
        let version = WorkoutFormSeries.contentVersion(s, mapping.title, "builder-v3-stride")
        let workout = HKWorkout(activityType: mapping.type, start: Self.date(s.startTime), end: Self.date(s.endTime), workoutEvents: nil,
                                totalEnergyBurned: s.caloriesKcal.map { HKQuantity(unit: .kilocalorie(), doubleValue: $0) },
                                totalDistance: s.distanceMeters.map { HKQuantity(unit: .meter(), doubleValue: $0) },
                                metadata: workoutMetadata(s, version))
        try await store.save(workout)
        if s.route.count >= 2 { try? await saveRoute(workout, s.route) }
        let all = coreSamples(s, version) + formSamples(s, version)
        for chunk in stride(from: 0, to: all.count, by: 200) { try? await store.save(Array(all[chunk..<min(chunk + 200, all.count)])) }
        try? await save(recoverHeartRateSamples(s, version))
    }

    private func saveRoute(_ workout: HKWorkout, _ route: [WorkoutRoutePoint]) async throws {
        let locations = route.map { p in
            CLLocation(coordinate: CLLocationCoordinate2D(latitude: p.latitude, longitude: p.longitude), altitude: p.altitudeMeters ?? 0,
                       horizontalAccuracy: p.horizontalAccuracyMeters ?? 10, verticalAccuracy: p.altitudeMeters != nil ? 10 : -1,
                       timestamp: Self.date(p.timeSec))
        }
        let builder = HKWorkoutRouteBuilder(healthStore: store, device: nil)
        try await builder.insertRouteData(locations)
        _ = try await builder.finishRoute(with: workout, metadata: nil)
    }

    private func workoutMetadata(_ s: WorkoutSession, _ version: Int64) -> [String: Any] {
        var m = Self.meta(HealthRecordIds.id("workout", s.startTime), version)
        m["MiAvgHeartRate"] = s.avgHeartRateBpm
        m["MiMaxHeartRate"] = s.maxHeartRateBpm
        m["MiMinHeartRate"] = s.minHeartRateBpm
        m["MiFitnessNotes"] = WorkoutNotes.build(s)
        return m
    }

    /// Sample only when sharing is authorized for its type.
    private func authorized(_ id: HKQuantityTypeIdentifier, _ unit: HKUnit, _ v: Double, _ start: Int64, _ end: Int64,
                            _ syncId: String, _ version: Int64) -> HKQuantitySample? {
        let type = Self.q(id)
        guard store.authorizationStatus(for: type) == .sharingAuthorized else { return nil }
        return HKQuantitySample(type: type, quantity: HKQuantity(unit: unit, doubleValue: v), start: Self.date(start), end: Self.date(end),
                                metadata: Self.meta(syncId, version))
    }

    private func series(_ id: HKQuantityTypeIdentifier, _ unit: HKUnit, _ samples: [WorkoutTimedSample], _ prefix: String, _ version: Int64) -> [HKQuantitySample] {
        guard !samples.isEmpty, store.authorizationStatus(for: Self.q(id)) != .sharingDenied else { return [] }
        return samples.map { Self.point(id, unit, $0.value, $0.timeSec, Self.meta("\(prefix):\($0.timeSec)", version)) }
    }

    private func coreSamples(_ s: WorkoutSession, _ version: Int64) -> [HKQuantitySample] {
        let p = HealthRecordIds.id("workout", s.startTime)
        let family = WorkoutMetricFamily.classify(s.activityType)
        var out: [HKQuantitySample] = []
        if let c = s.caloriesKcal, c > 0, let x = authorized(.activeEnergyBurned, .kilocalorie(), c, s.startTime, s.endTime, "\(p):v3:energy", version) {
            out.append(x)
        }
        if let d = s.distanceMeters, d > 0 {
            let id: HKQuantityTypeIdentifier = family == .cycling ? .distanceCycling : family == .swimming ? .distanceSwimming : .distanceWalkingRunning
            if let x = authorized(id, .meter(), d, s.startTime, s.endTime, "\(p):v3:dist", version) { out.append(x) }
        }
        let bpm = HKUnit.count().unitDivided(by: .minute())
        out += s.heartRateSeries.map { Self.point(.heartRate, bpm, $0.value, $0.timeSec, Self.meta("\(p):v3:hr:\($0.timeSec)", version)) }
        if [.running, .walking, .other].contains(family), let steps = s.totalSteps, steps > 0 {
            out.append(HKQuantitySample(type: Self.q(.stepCount), quantity: HKQuantity(unit: .count(), doubleValue: Double(steps)),
                                        start: Self.date(s.startTime), end: Self.date(s.endTime), metadata: Self.meta("\(p):v3:steps", version)))
        }
        return out
    }

    private func formSamples(_ s: WorkoutSession, _ version: Int64) -> [HKQuantitySample] {
        let p = HealthRecordIds.id("workout", s.startTime)
        let speed = WorkoutFormSeries.speed(s), stride = WorkoutFormSeries.strideMeters(s)
        let mps = HKUnit.meter().unitDivided(by: .second())
        var out: [HKQuantitySample] = []
        switch WorkoutMetricFamily.classify(s.activityType) {
        case .running:
            out += series(.runningSpeed, mps, speed, "\(p):v3:rspeed", version)
            out += series(.runningStrideLength, .meter(), stride, "\(p):v3:stride", version)
            out += series(.runningPower, .watt(), s.powerWattsSeries, "\(p):v3:rpow", version)
            out += series(.runningGroundContactTime, .secondUnit(with: .milli), s.groundContactMsSeries, "\(p):v3:gct", version)
            out += series(.runningVerticalOscillation, .meterUnit(with: .centi), s.verticalOscillationCmSeries, "\(p):v3:vo", version)
        case .walking:
            out += series(.walkingSpeed, mps, speed, "\(p):v3:wspeed", version)
            out += series(.walkingStepLength, .meter(), stride, "\(p):v3:wstep", version)
        case .cycling:
            out += series(.cyclingCadence, .count().unitDivided(by: .minute()), WorkoutFormSeries.cadence(s), "\(p):v3:ccad", version)
            out += series(.cyclingSpeed, mps, speed, "\(p):v3:cspd", version)
            out += series(.cyclingPower, .watt(), s.powerWattsSeries, "\(p):v3:cpow", version)
        case .swimming, .other: break
        }
        if let v = s.vo2Max, (10...100).contains(v), let x = authorized(.vo2Max, HKUnit(from: "ml/(kg*min)"), v, s.endTime, s.endTime, "\(p):v3:vo2", version) {
            out.append(x)
        }
        if let b = WorkoutFormSeries.recoverOneMinuteBpm(s),
           let x = authorized(.heartRateRecoveryOneMinute, .count().unitDivided(by: .minute()), b, s.endTime + 60, s.endTime + 60, "\(p):v3:hrr1", version) {
            out.append(x)
        }
        if let gain = s.elevationGainM, gain >= 3,
           let x = authorized(.flightsClimbed, .count(), Double(max(Int(gain / 3), 1)), s.startTime, s.endTime, "\(p):v3:flights", version) {
            out.append(x)
        }
        return out
    }

    private func recoverHeartRateSamples(_ s: WorkoutSession, _ version: Int64) -> [HKObject] {
        let p = HealthRecordIds.id("workout", s.startTime)
        return s.recoverHeartRateSeries.map {
            Self.point(.heartRate, .count().unitDivided(by: .minute()), $0.value, $0.timeSec, Self.meta("\(p):rhr:\($0.timeSec)", version))
        }
    }
}
