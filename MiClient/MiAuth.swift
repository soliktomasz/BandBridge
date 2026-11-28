import Foundation

struct MiCredentials: Codable, Equatable {
    var userId: String
    var ssecurity: String
    var serviceToken: String
    var passToken: String
    var deviceId: String
    var region: String
    var cUserId: String = ""
}

/// Server-issued meta-login triplet.
struct MetaLoginData { let sign, qs, callback: String }

enum LoginResult {
    case success(MiCredentials)
    case captchaRequired(CaptchaChallenge)
    case otpRequired(OtpChallenge)
}

struct CaptchaImage { let bytes: Data; let ick: String }

/// Picture captcha bound to the live HTTP session (the `ick` cookie must stay on it).
final class CaptchaChallenge {
    let auth: MiAuth
    let http: PassportHTTP
    let email: String
    let password: String
    let sid: String
    let callback: String
    let meta: MetaLoginData
    let captchaUrl: String
    let captchaType: String
    let deviceId: String

    init(auth: MiAuth, http: PassportHTTP, email: String, password: String, sid: String, callback: String,
         meta: MetaLoginData, captchaUrl: String, captchaType: String, deviceId: String) {
        self.auth = auth; self.http = http; self.email = email; self.password = password; self.sid = sid
        self.callback = callback; self.meta = meta; self.captchaUrl = captchaUrl; self.captchaType = captchaType
        self.deviceId = deviceId
    }

    var isPictureCaptcha: Bool { PassportAuthUtils.isPictureCaptchaType(captchaType) }
    func fetchImage() async throws -> CaptchaImage { try await auth.fetchCaptchaImage(http: http, captchaUrl: captchaUrl) }
    func submitCode(_ code: String, ick: String) async throws -> LoginResult {
        try await auth.loginWithCaptcha(self, code: code.trimmingCharacters(in: .whitespaces), ick: ick)
    }
}

/// Email OTP challenge bound to the live HTTP session so verification trust is not lost.
final class OtpChallenge {
    let auth: MiAuth
    let http: PassportHTTP
    let email: String
    let password: String
    let sid: String
    let callback: String
    let notificationUrl: String
    let maskedTarget: String
    let deviceId: String
    private var verifyPageUrl = ""
    private var sessionWarmed = false

    init(auth: MiAuth, http: PassportHTTP, email: String, password: String, sid: String, callback: String,
         notificationUrl: String, maskedTarget: String, deviceId: String) {
        self.auth = auth; self.http = http; self.email = email; self.password = password; self.sid = sid
        self.callback = callback; self.notificationUrl = notificationUrl; self.maskedTarget = maskedTarget
        self.deviceId = deviceId
    }

    private var ajaxHeaders: [String: String] {
        ["Referer": verifyPageUrl.isEmpty ? notificationUrl : verifyPageUrl, "X-Requested-With": "XMLHttpRequest"]
    }
    private var nowMs: Int64 { Int64(Date().timeIntervalSince1970) * 1000 }

    func sendOtp() async throws {
        if notificationUrl.isEmpty { throw MiAuthError(message: "No verification session from Xiaomi — try browser login.") }
        await warmVerificationSession()
        let r = try await http.postForm("https://account.xiaomi.com/identity/auth/sendEmailTicket?_dc=\(nowMs)",
                                        [("retry", "0"), ("icode", ""), ("_json", "true")], headers: ajaxHeaders)
        guard let obj = parseJSONObject(PassportAuthUtils.stripJsonPrefix(r.text)) else {
            throw MiAuthError(message: "Could not send verification email (unexpected response)")
        }
        let code = obj.int("code") ?? -1
        if code != 0 {
            throw MiAuthError(message: PassportAuthUtils.friendlySendOtpError(code, obj.str("desc") ?? obj.str("description") ?? "unknown"))
        }
    }

    /// Verifies the OTP, trusts this device, then re-auths on the same jar to mint serviceToken.
    func verifyOtp(_ rawCode: String) async throws -> MiCredentials {
        let code = rawCode.trimmingCharacters(in: .whitespaces)
        await warmVerificationSession()
        let r = try await http.postForm("https://account.xiaomi.com/identity/auth/verifyEmail?_dc=\(nowMs)",
                                        [("_flag", "8"), ("ticket", code), ("trust", "true"), ("_json", "true")],
                                        headers: ajaxHeaders)
        guard let obj = parseJSONObject(PassportAuthUtils.stripJsonPrefix(r.text)) else {
            throw MiAuthError(message: "Verification failed (unexpected response)")
        }
        let verifyCode = obj.int("code") ?? -1
        if verifyCode != 0 {
            throw MiAuthError(message: "Verification failed (code \(verifyCode)): \(obj.str("desc") ?? obj.str("description") ?? "verification failed")")
        }

        if let location = obj.str("location"), !location.isEmpty {
            _ = try? await auth.followRedirectsCollectingServiceToken(http: http, startUrl: PassportAuthUtils.absUrl(location))
        } else {
            let context = PassportAuthUtils.parseContext(notificationUrl)
            if !context.isEmpty {
                _ = try? await http.get(identityListUrl(context), headers: ["Referer": notificationUrl])
            }
        }

        let inlineUserId = obj.str("userId")
        let inlinePass = obj.str("passToken")
        let step1Token = PassportAuthUtils.setCookieValue(r.setCookies, "step1Token") ?? r.header("step1Token") ?? ""
        var meta: MetaLoginData?
        if let s = obj.str("_sign"), let q = obj.str("qs"), let c = obj.str("callback"), !s.isEmpty, !q.isEmpty, !c.isEmpty {
            meta = MetaLoginData(sign: s, qs: q, callback: c)
        }
        if let u = inlineUserId, let p = inlinePass, !u.isEmpty, !p.isEmpty {
            http.setCookie("userId", u)
            http.setCookie("passToken", p)
        }
        return try await auth.finishLoginAfterOtp(http: http, email: email, password: password, deviceId: deviceId,
                                                  sid: sid, callback: callback, step1Token: step1Token, meta: meta,
                                                  step2code: code, userId: inlineUserId ?? "")
    }

    private func identityListUrl(_ context: String) -> String {
        "https://account.xiaomi.com/identity/list?sid=\(sid)&supportedMask=0&_locale=en_US&context=\(context)"
    }

    private func warmVerificationSession() async {
        guard !notificationUrl.isEmpty, !sessionWarmed else { return }
        sessionWarmed = true
        _ = try? await http.get(notificationUrl)
        let context = PassportAuthUtils.parseContext(notificationUrl)
        if !context.isEmpty { _ = try? await http.get(identityListUrl(context), headers: ["Referer": notificationUrl]) }
        _ = try? await http.get("https://account.xiaomi.com/identity/auth/verifyEmail?_flag=8&_json=true",
                                headers: ["Referer": notificationUrl])
        verifyPageUrl = notificationUrl
            .replacingOccurrences(of: "/identity/authStart", with: "/identity/verifyEmail")
            .replacingOccurrences(of: "/fe/service/identity/authStart", with: "/fe/service/identity/verifyEmail")
    }
}

/// Mi Account authentication (password, captcha, OTP, browser STS callback, passToken refresh).
final class MiAuth {
    static let account = "https://account.xiaomi.com/"
    static let sts = "https://sts-hlth.io.mi.com/"

    func login(email: String, password: String, deviceId: String = "",
               sid: String = PassportAuthUtils.defaultSid, callback: String = PassportAuthUtils.defaultStsCallback) async throws -> LoginResult {
        let device = deviceId.isEmpty ? PassportAuthUtils.generateDeviceId() : deviceId
        let http = PassportHTTP()
        http.seedDeviceId(device)
        return try await passwordLoginStep(http: http, email: email, password: password, deviceId: device, sid: sid, callback: callback)
    }

    /// Completes browser login from the final STS redirect URL pasted from Safari.
    func completeFromCallbackUrl(_ stsCallbackUrl: String, sid: String = PassportAuthUtils.defaultSid) async throws -> MiCredentials {
        guard let cleaned = stsCallbackUrl.trimmingCharacters(in: .whitespacesAndNewlines)
            .components(separatedBy: .newlines).first(where: { !$0.isBlank })?.trimmingCharacters(in: .whitespaces)
        else { throw MiAuthError(message: "Empty redirect URL") }
        let params = queryParams(cleaned)
        guard let deviceId = params["d"] ?? params["deviceId"] else {
            throw MiAuthError(message: "Missing device id (d=…) in redirect URL — copy the full address bar URL", kind: .missingDeviceId)
        }
        let regionFromUrl = params["p_ur"] ?? ""
        let http = PassportHTTP()
        http.seedDeviceId(deviceId)

        let (token, region) = try await followRedirectsCollectingServiceToken(http: http, startUrl: cleaned)
        if !token.isEmpty {
            return try await finishBrowserCredentials(http: http, serviceToken: token, regionFromRedirects: region,
                                                      regionFromUrl: regionFromUrl, deviceId: deviceId, sid: sid)
        }
        // The pasted page may be a landing page rather than the STS endpoint: retry the canonical STS URL.
        if let retry = Self.buildStsUrl(cleaned, deviceId: deviceId) {
            let (retryToken, retryRegion) = try await followRedirectsCollectingServiceToken(http: http, startUrl: retry)
            if !retryToken.isEmpty {
                return try await finishBrowserCredentials(http: http, serviceToken: retryToken, regionFromRedirects: retryRegion,
                                                          regionFromUrl: regionFromUrl, deviceId: deviceId, sid: sid)
            }
        }
        throw MiAuthError(message: "Could not get a session from that redirect URL. Open the login page again, finish sign-in, "
            + "then paste the new full URL (it should start with https://sts-hlth.io.mi.com/).", kind: .stsFailed)
    }

    private func finishBrowserCredentials(http: PassportHTTP, serviceToken: String, regionFromRedirects: String,
                                          regionFromUrl: String, deviceId: String, sid: String) async throws -> MiCredentials {
        func cookie(_ name: String) -> String { http.cookie(name, for: Self.sts) ?? http.cookie(name, for: Self.account) ?? "" }
        let userId = cookie("userId"), passToken = cookie("passToken"), cUserId = cookie("cUserId")
        if passToken.isBlank {
            throw MiAuthError(message: "Browser login did not yield a passToken, so the session cannot be refreshed later. "
                + "Try password login or paste the URL immediately after Xiaomi shows “ok”.", kind: .missingPassToken)
        }
        let harvested = userId.isEmpty ? nil
            : try await harvestSsecurity(http: http, userId: userId, passToken: passToken, deviceId: deviceId, sid: sid)
        let ssecurity = harvested?.ssecurity ?? ""
        if ssecurity.isEmpty || userId.isEmpty {
            throw MiAuthError(message: "Got a service token but not full session details. "
                + "Try browser login again and paste the URL as soon as the page says “ok”.", kind: .stsFailed)
        }
        return MiCredentials(userId: userId, ssecurity: ssecurity, serviceToken: serviceToken,
                             passToken: harvested?.rotatedPassToken?.nonBlank ?? passToken, deviceId: deviceId,
                             region: PassportAuthUtils.resolveRegion(regionFromUrl.nonBlank ?? regionFromRedirects),
                             cUserId: cUserId)
    }

    /// Canonical STS retry URL for a pasted page that is not the STS grant itself.
    static func buildStsUrl(_ cleaned: String, deviceId: String) -> String? {
        guard let comps = URLComponents(string: cleaned), comps.host?.lowercased() == "sts-hlth.io.mi.com",
              comps.path.trimmingCharacters(in: CharacterSet(charactersIn: "/")) != "healthapp/sts" else { return nil }
        var query: [(String, String)] = []
        let d = deviceId.nonBlank ?? queryParams(cleaned)["d"] ?? ""
        if !d.isBlank { query.append(("d", d)) }
        var seen: Set<String> = ["d", "deviceId"]
        for item in comps.queryItems ?? [] where !seen.contains(item.name) {
            seen.insert(item.name)
            query.append((item.name, item.value ?? ""))
        }
        return query.isEmpty ? nil : "https://sts-hlth.io.mi.com/healthapp/sts?" + formEncode(query)
    }

    func buildLoginUrl(sid: String = PassportAuthUtils.defaultSid, callback: String = PassportAuthUtils.defaultStsCallback,
                       deviceId: String = "") -> String {
        let base = "https://account.xiaomi.com/pass/serviceLogin?sid=\(sid.urlParam)&callback=\(callback.urlParam)&_locale=en"
        return deviceId.isBlank ? base : "\(base)&d=\(deviceId.urlParam)"
    }

    /// Re-mints serviceToken (and ssecurity) from a stored passToken.
    func refreshWithPassToken(_ c: MiCredentials, sid: String = PassportAuthUtils.defaultSid,
                              callback: String = PassportAuthUtils.defaultStsCallback) async throws -> MiCredentials {
        if c.passToken.isBlank { throw MiAuthError(message: "No passToken saved — sign in again", kind: .missingPassToken) }
        if c.userId.isBlank { throw MiAuthError(message: "No userId saved — sign in again", kind: .invalidCredential) }
        if c.deviceId.isBlank {
            throw MiAuthError(message: "No deviceId saved — sign in again (device identity is required for refresh)", kind: .missingDeviceId)
        }
        let http = PassportHTTP()
        http.seedDeviceId(c.deviceId)
        http.setCookie("userId", c.userId)
        http.setCookie("passToken", c.passToken)
        var refreshed = try await loginWithPassTokenCookies(http: http, deviceId: c.deviceId, sid: sid, callback: callback,
                                                            previousPassToken: c.passToken, previousCUserId: c.cUserId)
        refreshed.deviceId = c.deviceId
        refreshed.region = refreshed.region.nonBlank ?? c.region.nonBlank ?? "sg"
        return refreshed
    }

    private func passwordLoginStep(http: PassportHTTP, email: String, password: String, deviceId: String,
                                   sid: String, callback: String) async throws -> LoginResult {
        // Server triplet, with the synthesized-qs fallback when Xiaomi omits _sign/qs/callback.
        let meta: MetaLoginData
        do { meta = try await fetchMetaLoginData(http: http, sid: sid, deviceId: deviceId) } catch {
            meta = MetaLoginData(sign: "", qs: "?sid=\(sid)&_json=true", callback: callback)
        }
        let auth = try await postServiceLoginAuth2(http: http, email: email, password: password, sid: sid, meta: meta)
        return try await handleAuthResponse(http: http, email: email, password: password, deviceId: deviceId,
                                            sid: sid, callback: callback, meta: meta, auth: auth)
    }

    /// Shared routing for first login and captcha retries (retries must reuse the challenge meta).
    private func handleAuthResponse(http: PassportHTTP, email: String, password: String, deviceId: String,
                                    sid: String, callback: String, meta: MetaLoginData, auth: JSON) async throws -> LoginResult {
        let code = auth.int("code") ?? -1
        if code != 0 {
            let desc = auth.str("desc") ?? auth.str("description") ?? "Login failed"
            let captchaPath = auth.str("captchaUrl").flatMap { $0.isBlank || $0.lowercased() == "null" ? nil : $0 }
            let captchaUrl = captchaPath.map { PassportAuthUtils.absUrl($0) } ?? ""
            if !captchaUrl.isBlank && (code == 87001 || code == 70016) {
                return .captchaRequired(CaptchaChallenge(auth: self, http: http, email: email, password: password, sid: sid,
                                                         callback: callback, meta: meta, captchaUrl: captchaUrl,
                                                         captchaType: auth.str("type") ?? "", deviceId: deviceId))
            }
            throw MiAuthError(message: PassportAuthUtils.friendlyLoginError(code, desc), kind: .invalidCredential, businessCode: code)
        }
        let securityStatus = auth.int("securityStatus") ?? 0
        let notification = auth.str("notificationUrl") ?? ""
        if securityStatus != 0 || !notification.isEmpty {
            return .otpRequired(OtpChallenge(auth: self, http: http, email: email, password: password, sid: sid, callback: callback,
                                             notificationUrl: PassportAuthUtils.absUrl(notification),
                                             maskedTarget: PassportAuthUtils.inferMaskedEmail(email), deviceId: deviceId))
        }
        return .success(try await exchangeLocationForCredentials(http: http, auth: auth, deviceId: deviceId))
    }

    func fetchCaptchaImage(http: PassportHTTP, captchaUrl: String) async throws -> CaptchaImage {
        // Each fetch rotates both the picture and its ick: fetch once per shown picture.
        let url = PassportAuthUtils.absUrl(captchaUrl)
        if url.isBlank { throw MiAuthError(message: "Captcha image URL is missing") }
        let r = try await http.get(url)
        if r.data.isEmpty { throw MiAuthError(message: "Captcha image download was empty — refresh and try again") }
        let ick = PassportAuthUtils.setCookieValue(r.setCookies, "ick") ?? r.header("ick") ?? ""
        if ick.isBlank { throw MiAuthError(message: "Captcha session expired — refresh the picture and try again") }
        return CaptchaImage(bytes: r.data, ick: ick)
    }

    func loginWithCaptcha(_ ch: CaptchaChallenge, code: String, ick: String) async throws -> LoginResult {
        if code.isBlank { throw MiAuthError(message: "Type the code shown in the picture first") }
        if ick.isBlank { throw MiAuthError(message: "Captcha session expired — refresh the picture and try again") }
        ch.http.seedDeviceId(ch.deviceId)
        ch.http.setCookie("ick", ick)
        let auth = try await postServiceLoginAuth2(http: ch.http, email: ch.email, password: ch.password, sid: ch.sid,
                                                   meta: ch.meta, captCode: code, captIck: ick)
        return try await handleAuthResponse(http: ch.http, email: ch.email, password: ch.password, deviceId: ch.deviceId,
                                            sid: ch.sid, callback: ch.callback, meta: ch.meta, auth: auth)
    }

    func finishLoginAfterOtp(http: PassportHTTP, email: String, password: String, deviceId: String, sid: String,
                             callback: String, step1Token: String, meta: MetaLoginData?, step2code: String,
                             userId: String) async throws -> MiCredentials {
        http.seedDeviceId(deviceId)
        // Passport device trust binding (APK loginByStep2); any failure falls through.
        if !step1Token.isBlank, let meta {
            if let step2 = try? await loginByStep2(http: http, userId: userId.nonBlank ?? email, code: step2code,
                                                   step1Token: step1Token, meta: meta, deviceId: deviceId, sid: sid),
               step2.int("code") == 0,
               let creds = try? await exchangeLocationForCredentials(http: http, auth: step2, deviceId: deviceId) {
                return creds
            }
        }
        switch try await passwordLoginStep(http: http, email: email, password: password, deviceId: deviceId, sid: sid, callback: callback) {
        case .success(let c): return c
        case .captchaRequired:
            throw MiAuthError(message: "Captcha is still required after verification — solve the picture and try again.", kind: .invalidCredential)
        case .otpRequired: break // same session; fall through to passToken cookies
        }
        do {
            return try await loginWithPassTokenCookies(http: http, deviceId: deviceId, sid: sid, callback: callback,
                                                       previousPassToken: nil, previousCUserId: "")
        } catch let e as MiAuthError {
            throw MiAuthError(message: "OTP_ACCEPTED_NEEDS_BROWSER: Email code was accepted, but Xiaomi still won't finish app login "
                + "for this session. Use browser login once to trust this device. (\(e.message))", kind: .needsVerification)
        }
    }

    /// passToken cookie login + STS (APK loginByPassToken shape).
    private func loginWithPassTokenCookies(http: PassportHTTP, deviceId: String, sid: String, callback: String,
                                           previousPassToken: String?, previousCUserId: String) async throws -> MiCredentials {
        guard let userId = http.cookie("userId", for: Self.account)?.nonBlank,
              let passToken = http.cookie("passToken", for: Self.account)?.nonBlank else {
            throw MiAuthError(message: "Missing userId/passToken cookies for session refresh", kind: .missingPassToken)
        }
        http.seedDeviceId(deviceId)
        let r = try await http.get("https://account.xiaomi.com/pass/serviceLogin?sid=\(sid.urlParam)&_json=true"
            + "&callback=\(callback.urlParam)&d=\(deviceId.urlParam)")
        guard let obj = parseJSONObject(PassportAuthUtils.stripJsonPrefix(r.text)) else {
            throw MiAuthError(message: "Session refresh returned non-JSON from serviceLogin", kind: .stsFailed)
        }
        let code = obj.int("code") ?? -1
        if code != 0 {
            let kind = PassportAuthUtils.passTokenRefreshFailureKind(code)
            let message = kind == .invalidCredential
                ? "Saved Mi session was rejected by Xiaomi (code 70016) — sign in again"
                : PassportAuthUtils.friendlyLoginError(code, obj.str("desc") ?? obj.str("description") ?? "passToken login failed")
            throw MiAuthError(message: message, kind: kind, businessCode: code)
        }
        let securityStatus = obj.int("securityStatus") ?? 0
        if securityStatus != 0 {
            throw MiAuthError(message: "Xiaomi requires re-verification to renew the session (securityStatus=\(securityStatus))",
                              kind: .needsVerification, notificationUrl: obj.str("notificationUrl").map(PassportAuthUtils.absUrl),
                              businessCode: securityStatus)
        }

        // Passport rotates passToken on every successful passToken login via Set-Cookie/header; keep the newest.
        let oldPass = previousPassToken ?? passToken
        var effectivePass = responseCredential(r, "passToken")
            ?? PassportSts.preferRotatedPassToken(old: oldPass, new: obj.str("passToken"), rePassTokenHeader: r.header("re-pass-token"))
        if effectivePass != oldPass { http.setCookie("passToken", effectivePass) }

        var ssecurity = obj.str("ssecurity") ?? ""
        if ssecurity.isEmpty {
            let h = try await harvestSsecurity(http: http, userId: userId, passToken: effectivePass, deviceId: deviceId, sid: sid)
            ssecurity = h.ssecurity
            if let rotated = h.rotatedPassToken, rotated != effectivePass {
                effectivePass = rotated
                http.setCookie("passToken", rotated)
            }
        }
        if ssecurity.isEmpty { throw MiAuthError(message: "Session refresh missing ssecurity", kind: .stsFailed) }

        let uid = PassportAuthUtils.jsonUserId(obj).nonBlank ?? responseCredential(r, "userId")?.nonBlank ?? userId
        let cUserId = responseCredential(r, "cUserId") ?? obj.str("cUserId") ?? obj.str("encryptedUserId") ?? previousCUserId

        var serviceToken = "", region = ""
        if let location = obj.str("location"), !location.isEmpty {
            (serviceToken, region) = try await exchangeStsLocation(http: http, location: PassportAuthUtils.absUrl(location),
                                                                   ssecurity: ssecurity, nonce: obj.str("nonce") ?? "", sid: sid)
        } else {
            serviceToken = http.cookie("serviceToken", for: Self.sts) ?? http.cookie("serviceToken", for: Self.account) ?? ""
        }
        if serviceToken.isEmpty { throw MiAuthError(message: "Session refresh did not yield a serviceToken", kind: .stsFailed) }
        return MiCredentials(userId: uid, ssecurity: ssecurity, serviceToken: serviceToken, passToken: effectivePass,
                             deviceId: deviceId, region: PassportAuthUtils.resolveRegion(region), cUserId: cUserId)
    }

    private func fetchMetaLoginData(http: PassportHTTP, sid: String, deviceId: String) async throws -> MetaLoginData {
        http.seedDeviceId(deviceId)
        let r = try await http.get("https://account.xiaomi.com/pass/serviceLogin?sid=\(sid.urlParam)&_json=true")
        guard let obj = parseJSONObject(PassportAuthUtils.stripJsonPrefix(r.text)) else {
            throw MiAuthError(message: "serviceLogin returned non-JSON meta login data", kind: .stsFailed)
        }
        // 70016 here is the expected empty-passToken rejection carrying the triplet.
        guard let sign = obj.str("_sign")?.nonBlank, let qs = obj.str("qs")?.nonBlank, let cb = obj.str("callback")?.nonBlank else {
            throw MiAuthError(message: "serviceLogin meta login missing _sign/qs/callback (code \(obj.str("code") ?? "?"))", kind: .stsFailed)
        }
        return MetaLoginData(sign: sign, qs: qs, callback: cb)
    }

    private func postServiceLoginAuth2(http: PassportHTTP, email: String, password: String, sid: String, meta: MetaLoginData,
                                       captCode: String = "", captIck: String = "") async throws -> JSON {
        var params: [(String, String)] = [("sid", sid), ("hash", MiCloudSigner.hashPassword(password))]
        if !captCode.isBlank { params.append(("captCode", captCode)) }
        params += [("callback", meta.callback), ("qs", meta.qs), ("user", email), ("_json", "true")]
        if !meta.sign.isEmpty { params.append(("_sign", meta.sign)) }
        params.append(("_locale", "en"))
        let r = try await http.postForm("https://account.xiaomi.com/pass/serviceLoginAuth2", params)
        guard let obj = parseJSONObject(PassportAuthUtils.stripJsonPrefix(r.text)) else {
            throw MiAuthError(message: "Unexpected response from Xiaomi login (HTTP \(r.status))")
        }
        return obj
    }

    private func loginByStep2(http: PassportHTTP, userId: String, code: String, step1Token: String, meta: MetaLoginData,
                              deviceId: String, sid: String) async throws -> JSON {
        http.seedDeviceId(deviceId)
        http.setCookie("step1Token", step1Token)
        let r = try await http.postForm("https://account.xiaomi.com/pass/loginStep2", [
            ("user", userId), ("code", code), ("_sign", meta.sign), ("qs", meta.qs), ("callback", meta.callback),
            ("trust", "true"), ("sid", sid), ("_json", "true"), ("_locale", "en"),
        ])
        guard let obj = parseJSONObject(PassportAuthUtils.stripJsonPrefix(r.text)) else { throw MiAuthError(message: "loginStep2 non-JSON") }
        return obj
    }

    private func exchangeLocationForCredentials(http: PassportHTTP, auth: JSON, deviceId: String) async throws -> MiCredentials {
        guard let location = auth.str("location") else {
            throw MiAuthError(message: "Login succeeded but no location URL (can't get serviceToken)", kind: .stsFailed)
        }
        let ssecurity = auth.str("ssecurity") ?? ""
        // Xiaomi can issue the passToken as a Set-Cookie instead of the JSON body.
        guard let passToken = auth.str("passToken")?.nonBlank ?? http.cookie("passToken", for: Self.account)?.nonBlank else {
            throw MiAuthError(message: "Login succeeded but no passToken — session cannot be refreshed later", kind: .missingPassToken)
        }
        let cUserId = auth.str("cUserId") ?? auth.str("encryptedUserId")
            ?? http.cookie("cUserId", for: Self.account)?.nonBlank ?? http.cookie("cUserId", for: Self.sts)?.nonBlank ?? ""
        let (serviceToken, region) = try await exchangeStsLocation(http: http, location: PassportAuthUtils.absUrl(location),
                                                                   ssecurity: ssecurity, nonce: auth.str("nonce") ?? "",
                                                                   sid: PassportAuthUtils.defaultSid)
        if serviceToken.isEmpty { throw MiAuthError(message: "STS did not set serviceToken — location follow failed", kind: .stsFailed) }
        return MiCredentials(userId: PassportAuthUtils.jsonUserId(auth), ssecurity: ssecurity, serviceToken: serviceToken,
                             passToken: passToken, deviceId: deviceId, region: PassportAuthUtils.resolveRegion(region), cUserId: cUserId)
    }

    /// Prefer the APK signed STS (`clientSign`); fall back to a bare redirect follow.
    private func exchangeStsLocation(http: PassportHTTP, location: String, ssecurity: String, nonce: String,
                                     sid: String) async throws -> (String, String) {
        if !ssecurity.isEmpty && !nonce.isEmpty {
            let signed = PassportSts.signedLocationUrl(location: location, nonce: nonce, ssecurity: ssecurity)
            let result = try await followRedirectsCollectingServiceToken(http: http, startUrl: signed, sid: sid)
            if !result.0.isEmpty { return result }
        }
        return try await followRedirectsCollectingServiceToken(http: http, startUrl: location, sid: sid)
    }

    func followRedirectsCollectingServiceToken(http: PassportHTTP, startUrl: String,
                                               sid: String = PassportAuthUtils.defaultSid) async throws -> (String, String) {
        var serviceToken = "", region = "", current = startUrl
        for _ in 0..<12 {
            let r = try await http.get(current)
            for c in r.setCookies { if let t = PassportSts.extractServiceToken(fromCookie: c, sid: sid) { serviceToken = t } }
            if let h = (r.header("serviceToken") ?? r.header("\(sid)_serviceToken"))?.nonBlank { serviceToken = h }
            if current.contains("p_ur=") { region = queryParams(current)["p_ur"] ?? region }
            // STS bitmap page answers 200 "ok" with the grant in Set-Cookie (no redirect).
            if !serviceToken.isEmpty { return (serviceToken, region) }
            guard let loc = r.header("Location"), !loc.isEmpty, (300...399).contains(r.status) else { continue }
            current = PassportAuthUtils.absUrl(loc)
        }
        return (serviceToken, region)
    }

    /// Credential passport returns as a response cookie or header.
    private func responseCredential(_ r: HTTPResult, _ name: String) -> String? {
        PassportAuthUtils.setCookieValue(r.setCookies, name) ?? r.header(name)?.nonBlank
    }

    private func harvestSsecurity(http: PassportHTTP, userId: String, passToken: String, deviceId: String,
                                  sid: String) async throws -> (ssecurity: String, rotatedPassToken: String?) {
        let r = try await http.get("https://account.xiaomi.com/pass/serviceLogin?sid=\(sid.urlParam)&_json=true&d=\(deviceId.urlParam)",
                                   headers: ["Cookie": "userId=\(userId); passToken=\(passToken); deviceId=\(deviceId)"],
                                   handleCookies: false)
        let rotated = responseCredential(r, "passToken")
        if let pragma = r.header("Extension-Pragma") {
            let s = PassportAuthUtils.parseJsonField(pragma, "ssecurity")
            if !s.isEmpty { return (s, rotated) }
        }
        return (PassportAuthUtils.parseJsonField(PassportAuthUtils.stripJsonPrefix(r.text), "ssecurity"), rotated)
    }
}
