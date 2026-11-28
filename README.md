# BandBridge: Sync to Health (Swift)

Pure Swift / SwiftUI port of [ilyasaftr/better-mi-fitness-sync](https://github.com/ilyasaftr/better-mi-fitness-sync)
(iOS only): Mi Fitness cloud → Apple Health. No Kotlin, Gradle or third-party dependencies.

## Build

Open `BetterMiFitnessSync.xcodeproj` in Xcode, pick your team (HealthKit needs a paid developer account), run.
The project is generated from `project.yml`; after adding files run `xcodegen generate`.

## Layout

| Folder | Port of |
|---|---|
| `MiClient/` | `miclient` — passport login (password, captcha, email OTP, browser STS), RC4-signed data client, FDS download + AES, GPS/record binary parsers. Hashing/AES use CryptoKit/CommonCrypto. |
| `Data/` | Models, `MiFitnessParsers`, Mi data API, region discovery, Keychain/UserDefaults storage, session refresh |
| `Health/` | Normalizer, record ids/versions, sport-type mapping, HealthKit writer (samples, sleep, BP, workouts + routes) |
| `Sync/` | Single-flight sync engine + per-metric repository (shared auth refresh, workout overlap correction) |
| `App/` | The original SwiftUI views, stores, BGTask scheduling, Shortcuts intent |
| `Resources/` | 23 locales converted from the moko-resources XML, app icon, Info.plist |

The app icon is drawn in code: `swift Tools/make-app-icon.swift Resources/Assets.xcassets/AppIcon.appiconset/AppIcon.png`.

## Website

`docs/` holds the static GitHub Pages site (landing, privacy policy, support): https://soliktomasz.github.io/BetterMiFitnessSync/
Enable it once in the repo's Settings › Pages: Deploy from a branch, `main`, folder `/docs`.
