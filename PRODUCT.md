# Product

<!-- impeccable:product-schema 1 -->

## Platform

ios

## Users
Public App Store users: iPhone owners who wear a Xiaomi band or watch (Mi Fitness app) and want that data in Apple Health. They are not technical. They hand the app their Xiaomi login, so the app must earn trust from the first screen. Day to day they use it in two ways: a one-time setup (sign in, grant Health access, turn on auto-sync), then return visits to check what synced, when, and whether anything failed.

## Product Purpose
Copies Mi Fitness cloud data into Apple Health, on demand, in the background, and from Shortcuts. Success: the user sets it up once and their Health app stays complete without thinking about it; when something breaks (expired session, Health permissions, rate limits), the app says plainly what happened and what to do.

## Positioning
A direct Mi cloud → Apple Health bridge that covers more than the official Mi Fitness Health integration: 13 metrics including sleep stages, HRV, SpO2, blood pressure, temperature, VO2 max and workouts with GPS routes, heart-rate series and splits, plus two-way weight sync. Runs on-device with no third-party server.

## Operating Context
- Login is Xiaomi's own passport flow: password, picture captcha, email OTP, and a browser fallback where the user pastes a redirect URL. These steps are fragile and must stay understandable.
- Region discovery chooses the Mi health server automatically.
- Sync runs per metric with live progress (waiting / syncing / N records / error), on demand, in iOS background refresh, on app foreground, and via a Shortcuts intent.
- Settings: choose metrics, sync range in days, auto-sync toggle, last foreground/background sync status, Health permission status, sign out.
- Debug builds have an offline demo account with generated data.

## Capabilities and Constraints
- SwiftUI, iOS 17+, iPhone only, no third-party dependencies.
- 23 locales including RTL (ar, fa, ur); text must survive long translations.
- HealthKit needs a paid developer account; Health permissions are per data type and can be partly granted.
- Screens: Login (credentials, OTP, captcha, browser fallback), Home, Sync, Settings.

## Brand Commitments
None binding. Name, icon and orange accent can all change (confirmed by the user).

## Evidence on Hand
No testimonials, ratings, user counts or press. Do not invent any.

## Product Principles
1. Trust first: be clear about what happens to the Xiaomi login and data (on-device, straight to Apple Health).
2. Set and forget: the healthy state is quiet; only problems ask for attention.
3. Every failure names its fix.
4. Feel native next to Apple Health, not like a port.

## Accessibility & Inclusion
Dynamic Type, VoiceOver, light and dark mode, and RTL layouts across 23 locales.
