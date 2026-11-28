import Foundation

private extension Array where Element == UInt8 {
    func u32(_ o: Int) -> Int64 {
        guard o + 4 <= count else { return 0 }
        return Int64(self[o]) | Int64(self[o + 1]) << 8 | Int64(self[o + 2]) << 16 | Int64(self[o + 3]) << 24
    }
    func u16(_ o: Int) -> Int {
        guard o + 2 <= count else { return 0 }
        return Int(self[o]) | Int(self[o + 1]) << 8
    }
    func f32(_ o: Int) -> Float { Float(bitPattern: UInt32(truncatingIfNeeded: u32(o))) }
}

struct GpsPoint: Equatable {
    let timeSec: Int64
    let longitude: Double
    let latitude: Double
    var accuracy: Float?
    var speedMps: Float?
    var altitude: Float?
    var hdop: Float?
}

/// Mi sport GPS binary (FDS fileType=2), classic one-dimen packing.
enum SportGpsBinary {
    static func gpsValidLen(_ version: Int) -> Int {
        switch version { case 1...4: return 1; case 5: return 2; default: return -1 }
    }

    static func parsePoints(_ data: Data) -> [GpsPoint] {
        let b = [UInt8](data)
        guard b.count >= 8 else { return [] }
        let validLen = gpsValidLen(Int(b[5]))
        guard validLen >= 0, b.count >= 8 + validLen else { return [] }
        let dataValid = Array(b[8..<(8 + validLen)])
        let body = Array(b[(8 + validLen)...])

        // Field i uses bit (7 - i%8) of byte i/8; if none set assume time+lon+lat.
        var valid = (0..<8).map { i in i / 8 < dataValid.count && dataValid[i / 8] & (1 << (7 - i % 8)) != 0 }
        if !valid.contains(true) { valid[0] = true; valid[1] = true; valid[2] = true }
        // time4, lon4f, lat4f, acc4f, speed2, source0, alt4f, hdop4f
        let sizes = [4, 4, 4, 4, 2, 0, 4, 4]
        let recordSize = (0..<8).reduce(0) { $0 + (valid[$1] ? sizes[$1] : 0) }
        guard recordSize > 0 else { return [] }

        let points = parseLoop(body, start: 0, valid: valid, recordSize: recordSize)
        if !points.isEmpty || body.count < 4 { return points }
        let n = Int(body.u32(0))
        guard (1...200_000).contains(n), 4 + n * recordSize <= body.count else { return [] }
        return parseLoop(body, start: 4, valid: valid, recordSize: recordSize, maxRecords: n)
    }

    private static func parseLoop(_ body: [UInt8], start: Int, valid: [Bool], recordSize: Int, maxRecords: Int = .max) -> [GpsPoint] {
        var points: [GpsPoint] = []
        var off = start, n = 0
        while off + recordSize <= body.count && n < maxRecords {
            var p = off
            var time: Int64 = 0
            var lon: Float = 0, lat: Float = 0
            var acc, speed, alt, hdop: Float?
            for field in 0..<8 where valid[field] {
                switch field {
                case 0: time = body.u32(p); p += 4
                case 1: lon = body.f32(p); p += 4
                case 2: lat = body.f32(p); p += 4
                case 3: acc = body.f32(p); p += 4
                case 4: speed = Float(body.u16(p)) / 100; p += 2
                case 6: alt = body.f32(p); p += 4
                case 7: hdop = body.f32(p); p += 4
                default: break
                }
            }
            if (-90...90).contains(lat) && (-180...180).contains(lon) && (lat != 0 || lon != 0) {
                points.append(GpsPoint(timeSec: time, longitude: Double(lon), latitude: Double(lat),
                                       accuracy: acc, speedMps: speed, altitude: alt, hdop: hdop))
            }
            off += recordSize
            n += 1
        }
        return points
    }
}

/// Best-effort parser for Mi sport RECORD FDS blobs (fileType=0).
enum SportRecordBinary {
    struct TimedValue: Equatable { let timeSec: Int64; let value: Double }
    struct KmSplit: Equatable { let kilometer: Int; let timeSec: Int64 }

    struct Series {
        var heartRate: [TimedValue] = []
        var paceSecPerKm: [TimedValue] = []
        var cadenceSpm: [TimedValue] = []
        var speedMps: [TimedValue] = []
        var elevationM: [TimedValue] = []
        var kmSplits: [KmSplit] = []
    }

    static func parseSeries(_ data: Data, sessionStartHint: Int64 = 0) -> Series {
        let b = [UInt8](data)
        guard b.count >= 16 else { return Series() }
        let bodyOff = 8 + guessValidLen(Int(b[5]), b.count)
        guard bodyOff < b.count else { return Series() }
        let body = Array(b[bodyOff...])
        let structured = parseOutdoorStyleSegments(body, sessionStartHint)
        if structured.heartRate.count >= 10 || !structured.paceSecPerKm.isEmpty { return structured }
        return Series(heartRate: scanHrBytes(body, sessionStartHint))
    }

    static func parseRecoverHr(_ data: Data, recoverStartSec: Int64) -> [TimedValue] {
        let b = [UInt8](data)
        guard b.count >= 12 else { return [] }
        let bodyOff = 8 + ((1...5).contains(Int(b[5])) ? 1 : 2)
        return scanHrBytes(Array(b[min(bodyOff, b.count - 1)...]), recoverStartSec)
    }

    private static func guessValidLen(_ version: Int, _ size: Int) -> Int {
        let preferred: Int
        switch version {
        case 1: preferred = 2
        case 2, 3, 4: preferred = 3
        case 5: preferred = 5
        case 6, 7: preferred = 6
        case 8, 9: preferred = 7
        default: preferred = 2
        }
        return ([preferred, 2, 3, 5, 6, 7, 1, 4].first { 8 + $0 < size }) ?? 2
    }

    private static func parseOutdoorStyleSegments(_ body: [UInt8], _ hint: Int64) -> Series {
        var out = Series()
        var off = 0, segments = 0
        while off + 12 <= body.count && segments < 8 {
            var advanced = false
            for base in [off, off + 4] where base + 8 <= body.count {
                let count = Int(body.u32(base))
                let start = body.u32(base + 4)
                guard (1...50_000).contains(count) else { continue }
                let startOk = (1_000_000_000...2_200_000_000).contains(start) || (hint > 0 && abs(start - hint) < 7 * 86_400)
                if !startOk && start > 100_000 { continue }
                let sampleStart = findSampleStart(body, from: base + 8, count: count)
                guard sampleStart >= 0 else { continue }
                let stride = (body.count - sampleStart) / count
                guard (1...32).contains(stride) else { continue }
                extract(body, start: sampleStart, count: count, stride: stride,
                        absStart: start > 1_000_000_000 ? start : hint + start, into: &out)
                off = sampleStart + count * stride
                advanced = true
                segments += 1
                break
            }
            if !advanced { break }
        }
        return out
    }

    private static func findSampleStart(_ body: [UInt8], from: Int, count: Int) -> Int {
        for skip in 0...40 {
            let start = from + skip
            if start >= body.count { return -1 }
            let rem = body.count - start
            guard count > 0, rem >= count else { continue }
            let stride = rem / count
            guard (1...24).contains(stride) else { continue }
            let n = min(count, 40)
            var good = 0
            for i in 0..<n {
                if (50...210).contains(body[start + i * stride]) { good += 1 }
                if stride >= 2, (50...210).contains(body[start + i * stride + 1]) { good += 1 }
            }
            if good >= n / 2 { return start }
        }
        return -1
    }

    private static func extract(_ body: [UInt8], start: Int, count: Int, stride: Int, absStart: Int64, into out: inout Series) {
        var km = 0
        for i in 0..<count {
            let o = start + i * stride
            if o + stride > body.count { break }
            let t = absStart + Int64(i)
            if (45...220).contains(body[o]) {
                out.heartRate.append(TimedValue(timeSec: t, value: Double(body[o])))
            } else if stride >= 2, (45...220).contains(body[o + 1]) {
                out.heartRate.append(TimedValue(timeSec: t, value: Double(body[o + 1])))
            }
            if stride >= 4 {
                let p = body.u16(o + (stride >= 6 ? 2 : 0))
                if (120...3600).contains(p) { out.paceSecPerKm.append(TimedValue(timeSec: t, value: Double(p))) }
            }
            if stride >= 3, (60...250).contains(body[o + stride - 1]) {
                out.cadenceSpm.append(TimedValue(timeSec: t, value: Double(body[o + stride - 1])))
            }
            if stride >= 8 {
                let dist = body.u32(o)
                if dist > 0 && dist % 1000 == 0 && dist / 1000 <= 100, Int(dist / 1000) > km {
                    km = Int(dist / 1000)
                    out.kmSplits.append(KmSplit(kilometer: km, timeSec: t))
                }
            }
        }
        if stride >= 8 {
            for i in 0..<min(count, 5000) {
                let o = start + i * stride
                if o + 8 > body.count { break }
                let f = body.f32(o + 4)
                if (-100...9000).contains(f) && abs(f) > 0.5 { out.elevationM.append(TimedValue(timeSec: absStart + Int64(i), value: Double(f))) }
            }
        }
        if stride >= 4 && out.speedMps.isEmpty {
            for i in 0..<min(count, 5000) {
                let o = start + i * stride + 2
                if o + 2 > body.count { break }
                let s = Double(body.u16(o)) / 100
                if (0.5...15).contains(s) { out.speedMps.append(TimedValue(timeSec: absStart + Int64(i), value: s)) }
            }
        }
    }

    private static func scanHrBytes(_ body: [UInt8], _ hint: Int64) -> [TimedValue] {
        guard body.count >= 20 else { return [] }
        var bestStart = 0, bestLen = 0, curStart = 0, curLen = 0
        for (i, b) in body.enumerated() {
            if (50...210).contains(b) {
                if curLen == 0 { curStart = i }
                curLen += 1
                if curLen > bestLen { bestLen = curLen; bestStart = curStart }
            } else { curLen = 0 }
        }
        guard bestLen >= 30 else { return [] }
        let base = hint > 1_000_000_000 ? hint : 0
        return (0..<bestLen).map { TimedValue(timeSec: base + Int64($0), value: Double(body[bestStart + $0])) }
    }
}
