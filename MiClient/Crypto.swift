import CommonCrypto
import CryptoKit
import Foundation

enum Hash {
    static func sha256(_ d: Data) -> Data { Data(SHA256.hash(data: d)) }
    static func sha1(_ d: Data) -> Data { Data(Insecure.SHA1.hash(data: d)) }
    static func md5(_ d: Data) -> Data { Data(Insecure.MD5.hash(data: d)) }
    static func md5HexUpper(_ s: String) -> String {
        md5(Data(s.utf8)).map { String(format: "%02X", $0) }.joined()
    }
}

/// RC4 with Xiaomi's 1024-byte keystream skip (symmetric).
struct SkippedRC4 {
    private var s = [UInt8](0...255)
    private var i = 0, j = 0

    init(key: Data) {
        let k = [UInt8](key)
        var swap = 0
        for n in 0..<256 {
            swap = (swap + Int(s[n]) + Int(k[n % k.count])) & 0xFF
            s.swapAt(n, swap)
        }
        for _ in 0..<1024 { _ = next() }
    }

    private mutating func next() -> UInt8 {
        i = (i + 1) & 0xFF
        j = (j + Int(s[i])) & 0xFF
        s.swapAt(i, j)
        return s[(Int(s[i]) + Int(s[j])) & 0xFF]
    }

    mutating func process(_ input: Data) -> Data {
        Data(input.map { $0 ^ next() })
    }
}

struct EncryptedRequest {
    let nonce, data, rc4Hash, signature, signedNonce: String
}

/// Signs + RC4-encrypts Mi Cloud / Mi Fitness data requests.
enum MiCloudSigner {
    static func buildEncryptedRequest(path: String, ssecurity: String, plaintext: String) -> EncryptedRequest {
        let nonce = generateNonce()
        let signedNonce = computeSignedNonce(ssecurity: ssecurity, nonce: nonce)
        let rc4HashPlain = Hash.sha1(Data("POST&\(path)&data=\(plaintext)&\(signedNonce)".utf8)).base64EncodedString()
        let rc4Hash = rc4(signedNonce, Data(rc4HashPlain.utf8)).base64EncodedString()
        let data = rc4(signedNonce, Data(plaintext.utf8)).base64EncodedString()
        let sigInput = "POST&\(path)&data=\(data)&rc4_hash__=\(rc4Hash)&\(signedNonce)"
        let signature = Hash.sha1(Data(sigInput.utf8)).base64EncodedString()
        return EncryptedRequest(nonce: nonce, data: data, rc4Hash: rc4Hash, signature: signature, signedNonce: signedNonce)
    }

    static func decryptResponse(signedNonce: String, responseBase64: String) throws -> Data {
        guard let cipher = Data(base64Encoded: responseBase64) else { throw MiApiError.unexpected("Response is not base64") }
        return rc4(signedNonce, cipher)
    }

    /// UPPER(hex(MD5(password))) as Mi login expects.
    static func hashPassword(_ password: String) -> String { Hash.md5HexUpper(password) }

    static func generateNonce() -> String {
        var buf = Data((0..<8).map { _ in UInt8.random(in: 0...255) })
        let minutes = UInt32(truncatingIfNeeded: Int(Date().timeIntervalSince1970) / 60)
        withUnsafeBytes(of: minutes.bigEndian) { buf.append(contentsOf: $0) }
        return buf.base64EncodedString()
    }

    static func computeSignedNonce(ssecurity: String, nonce: String) -> String {
        let s = Data(base64Encoded: ssecurity) ?? Data()
        let n = Data(base64Encoded: nonce) ?? Data()
        return Hash.sha256(s + n).base64EncodedString()
    }

    private static func rc4(_ signedNonce: String, _ input: Data) -> Data {
        var c = SkippedRC4(key: Data(base64Encoded: signedNonce) ?? Data([0]))
        return c.process(input)
    }
}

/// STS helpers matching the Xiaomi passport SDK.
enum PassportSts {
    static func clientSign(nonce: String, ssecurity: String) -> String {
        Hash.sha1(Data("nonce=\(nonce)&\(ssecurity)".utf8)).base64EncodedString()
    }

    static func signedLocationUrl(location: String, nonce: String, ssecurity: String) -> String {
        let abs = PassportAuthUtils.absUrl(location)
        let sign = clientSign(nonce: nonce, ssecurity: ssecurity).urlParam
        let sep = abs.contains("?") ? "&" : "?"
        return "\(abs)\(sep)clientSign=\(sign)&_userIdNeedEncrypt=true"
    }

    /// Prefer a rotated passToken only when it differs and any `re-pass-token` header matches MD5(old).
    static func preferRotatedPassToken(old: String, new: String?, rePassTokenHeader: String?) -> String {
        guard let candidate = new?.nonBlank, candidate != old else { return old }
        let re = rePassTokenHeader?.trimmingCharacters(in: .whitespaces) ?? ""
        if !re.isEmpty && re.uppercased() != Hash.md5HexUpper(old) { return old }
        return candidate
    }

    static func extractServiceToken(fromCookie cookie: String, sid: String = PassportAuthUtils.defaultSid) -> String? {
        for marker in ["\(sid)_serviceToken=", "serviceToken="] where cookie.contains(marker) {
            return cookie.after(marker).before(";").nonBlank
        }
        return nil
    }
}

/// AES-128-CBC/PKCS7 with the fixed IV used for FDS objects.
enum FdsAes {
    private static let iv = Data("1234567887654321".utf8)

    static func decryptBase64Ciphertext(objectKey: String, base64Ciphertext: String) throws -> Data {
        guard let key = FdsKeys.decodeUrlSafe(objectKey), key.count == 16 else { throw MiApiError.unexpected("AES key must be 16 bytes") }
        guard let cipher = FdsKeys.decodeUrlSafe(base64Ciphertext.trimmingCharacters(in: .whitespacesAndNewlines)),
              !cipher.isEmpty, cipher.count % 16 == 0 else { throw MiApiError.unexpected("Bad FDS ciphertext") }
        return try crypt(CCOperation(kCCDecrypt), key, cipher)
    }

    static func encrypt(key: Data, plaintext: Data) throws -> Data { try crypt(CCOperation(kCCEncrypt), key, plaintext) }

    private static func crypt(_ op: CCOperation, _ key: Data, _ input: Data) throws -> Data {
        var out = Data(count: input.count + kCCBlockSizeAES128)
        let outCapacity = out.count
        var moved = 0
        let status = out.withUnsafeMutableBytes { o in
            input.withUnsafeBytes { i in
                key.withUnsafeBytes { k in
                    iv.withUnsafeBytes { v in
                        CCCrypt(op, CCAlgorithm(kCCAlgorithmAES), CCOptions(kCCOptionPKCS7Padding),
                                k.baseAddress, key.count, v.baseAddress, i.baseAddress, input.count,
                                o.baseAddress, outCapacity, &moved)
                    }
                }
            }
        }
        guard status == kCCSuccess else { throw MiApiError.unexpected("FDS AES failed (\(status))") }
        return out.prefix(moved)
    }
}

/// FDS object-key suffix construction (`FitnessFDSUploader.genFdsUrlItem`).
enum FdsKeys {
    static let fileTypeRecord = 0
    static let fileTypeGps = 2
    static let fileTypeRecoverRate = 3

    static func dataTypeByte(dataType: Int, sportType: Int = 0, dailyType: Int = 0, fileType: Int) -> UInt8 {
        UInt8(truncatingIfNeeded: (dataType << 7) + (sportType << 2) + (dailyType << 2) + fileType)
    }

    static func dataIdKeyBytes(timeSec: Int64, tzIn15Min: Int, dataTypeByte: UInt8) -> Data {
        let t = UInt32(truncatingIfNeeded: timeSec)
        return Data([UInt8(t & 0xFF), UInt8((t >> 8) & 0xFF), UInt8((t >> 16) & 0xFF), UInt8(t >> 24),
                     UInt8(truncatingIfNeeded: tzIn15Min), dataTypeByte])
    }

    static func suffixForSportFile(sid: String, timeSec: Int64, tzIn15Min: Int, protoType: Int, fileType: Int) -> String {
        let key = dataIdKeyBytes(timeSec: timeSec, tzIn15Min: tzIn15Min,
                                 dataTypeByte: dataTypeByte(dataType: 1, sportType: protoType, fileType: fileType))
        return "\(encodeUrlSafeNoPad(key))_\(encodeUrlSafeNoPad(Hash.sha1(Data(sid.utf8))))"
    }

    static func serverKey(suffix: String, timeSec: Int64) -> String { "\(suffix)_\(timeSec)" }

    static func encodeUrlSafeNoPad(_ d: Data) -> String {
        d.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    static func decodeUrlSafe(_ s: String) -> Data? {
        var t = s.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while t.count % 4 != 0 { t += "=" }
        return Data(base64Encoded: t)
    }
}
