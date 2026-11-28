---
version: 1
slug: "app-views-homeview-swift"
primary_target: "App/Views/HomeView.swift"
related_targets: ["App/Views/SyncView.swift","App/Views/SettingsView.swift","App/Views/LoginView.swift","App/Theme/BrandTheme.swift"]
---

# App shell: Home, Sync, Settings, Login

Mode: Operate (iOS app). Audience: non-technical App Store users with a Xiaomi band. Job: set up once, then glance to confirm data reached Apple Health; fix problems when told. Home leads with freshness at a glance. Must feel native to iOS, never like an official Xiaomi app, and not too plain to trust.

## Direction contract

THESIS: The app as a friendly, plain-spoken helper: one calm card says whether your band's data reached Apple Health. It refuses the stock grouped-settings utility (system grey, coloured icon tiles, a list of rows).

OWN-WORLD: Warm tinted ground (light #F6F1EB, dark warm near-black #1A1613), cards white / dark #27211D at 24pt continuous radius with a soft two-layer shadow in light mode, ink #2A2522, secondary #6E625A. One action colour #E8552B, used only on things you can press. Status: green check badge for healthy, burnt-amber card for a fix. SF Pro Rounded for titles and numbers, SF Pro for body. Native tab bar, lists and toggles throughout.

STORY: The user opens the app, reads "Everything's synced · 3 hours ago" and leaves. When something is wrong, a warning card names the problem and the fix, one tap away.

FIRST VIEWPORT: Rounded large title greeting, a one-line lede, then the status card (badge, verdict, "12 of 13 kinds · 3 hours ago"), an Apple Health card with three metric-group tiles (Heart & sleep, Activity, Body & workouts), a warning card only when something needs fixing, and a full-width "Sync now" pill floating above the tab bar (Home, Sync, Settings).

FORM: Warm consumer app surface (dealt challenger digital-design-canon-warm-consumer-app-surface, chosen over the assigned candidate 4, Lab Report). Signature move: the metric-group tiles that turn amber with a fraction (4/5) when one kind failed; press feedback is a soft spring. seed: c1e74b1ebe73ec8e

FINISH: unreviewed and undocumented is unfinished; this build ends with the finish review, the verdict, DESIGN.md, and every shipping raster carrying its provenance
