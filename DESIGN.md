---
name: BetterMiFitnessSync
description: A friendly, plain-spoken helper that tells you whether your band's data reached Apple Health.
colors:
  action-ember: "#E8552B"
  action-ember-text: "#C4421C"
  on-action: "#FFFFFF"
  warm-ink: "#2A2522"
  warm-ink-secondary: "#6E625A"
  warm-ink-tertiary: "#8F837A"
  placeholder: "#7D7169"
  linen-ground: "#F6F1EB"
  card-white: "#FFFFFF"
  linen-inset: "#F6F1EB"
  hairline: "#EDE5DC"
  disabled-fill: "#EDE5DC"
  success-green: "#3F8F5E"
  success-well: "#E5F2EA"
  caution-amber: "#B5581C"
  caution-well: "#FBEDE3"
  health-red: "#E0314B"
  health-well: "#FDE7EA"
  danger-system-red: "#FF3B30"
typography:
  display:
    fontFamily: "SF Pro Rounded, -apple-system, system-ui"
    fontSize: "34pt (largeTitle, Dynamic Type)"
    fontWeight: 700
  headline:
    fontFamily: "SF Pro Rounded, -apple-system, system-ui"
    fontSize: "28pt (title, Dynamic Type)"
    fontWeight: 700
  title:
    fontFamily: "SF Pro Rounded, -apple-system, system-ui"
    fontSize: "20pt (title3, Dynamic Type)"
    fontWeight: 700
  numeral:
    fontFamily: "SF Pro Rounded, -apple-system, system-ui"
    fontSize: "22pt (title2, Dynamic Type)"
    fontWeight: 700
    fontFeature: "tnum"
  card-title:
    fontFamily: "SF Pro Rounded, -apple-system, system-ui"
    fontSize: "17pt (headline, Dynamic Type)"
    fontWeight: 600
  body:
    fontFamily: "SF Pro Text, -apple-system, system-ui"
    fontSize: "17pt (body, Dynamic Type)"
    fontWeight: 400
  body-small:
    fontFamily: "SF Pro Text, -apple-system, system-ui"
    fontSize: "15pt (subheadline, Dynamic Type)"
    fontWeight: 400
  label:
    fontFamily: "SF Pro Text, -apple-system, system-ui"
    fontSize: "13pt (footnote, Dynamic Type)"
    fontWeight: 400
rounded:
  tile: "16px"
  field: "16px"
  card: "24px"
  pill: "9999px"
spacing:
  hair: "4px"
  tight: "10px"
  stack: "12px"
  row: "14px"
  margin: "16px"
  card: "18px"
components:
  button-primary:
    backgroundColor: "{colors.action-ember}"
    textColor: "{colors.on-action}"
    typography: "{typography.card-title}"
    rounded: "{rounded.pill}"
    padding: "0 16px"
    height: "54px"
  button-primary-disabled:
    backgroundColor: "{colors.disabled-fill}"
    textColor: "{colors.warm-ink-tertiary}"
    rounded: "{rounded.pill}"
    height: "54px"
  button-secondary:
    backgroundColor: "{colors.card-white}"
    textColor: "{colors.warm-ink}"
    typography: "{typography.card-title}"
    rounded: "{rounded.pill}"
    padding: "0 16px"
    height: "50px"
  card:
    backgroundColor: "{colors.card-white}"
    rounded: "{rounded.card}"
    padding: "{spacing.card}"
  card-caution:
    backgroundColor: "{colors.caution-well}"
    textColor: "{colors.caution-amber}"
    rounded: "{rounded.card}"
    padding: "{spacing.card}"
  metric-tile:
    backgroundColor: "{colors.linen-inset}"
    textColor: "{colors.warm-ink}"
    typography: "{typography.numeral}"
    rounded: "{rounded.tile}"
    padding: "12px"
  metric-tile-failed:
    backgroundColor: "{colors.caution-well}"
    textColor: "{colors.caution-amber}"
    typography: "{typography.numeral}"
    rounded: "{rounded.tile}"
    padding: "12px"
  field:
    backgroundColor: "{colors.card-white}"
    textColor: "{colors.warm-ink}"
    rounded: "{rounded.field}"
    padding: "14px"
    height: "52px"
---

# Design System: BetterMiFitnessSync

## Overview

**Creative North Star: "The Calm Helper on Warm Linen"**

The app is a friendly, plain-spoken helper. White cards sit on a warm linen ground, and one calm card says whether your band's data reached Apple Health. The healthy state is quiet: ink on white, a green check, a time. A problem turns its own card burnt amber, names the fix, and puts that fix one tap away. The only saturated colour on any screen is the ember orange of the thing you can press.

The world is native iOS with a warm skin. It keeps the system tab bar, navigation bars with large titles, grouped lists, toggles and a segmented control. It retints them with the linen ground (bars blur over the ground at 92% opacity, not the system's cool grey) and sets titles in SF Pro Rounded. It rejects the stock grouped-settings utility look of system grey, coloured icon tiles and lists of rows on Home. It also rejects anything that reads as an official Xiaomi app.

Density is relaxed: one column with 16pt margins, 12pt between cards, and generous 18pt card padding. Everything follows Dynamic Type, works in light and dark mode, and mirrors for right-to-left text across 23 locales. That includes the icon wells, which scale with `@ScaledMetric`. There is exactly one motion, the soft press spring.

**Key Characteristics:**
- Warm linen ground, white cards with 24pt continuous corners and a soft two-layer shadow.
- One ember action colour, reserved for things you can press.
- Status colour (green, amber) lives inside cards only and always carries meaning.
- SF Pro Rounded for titles and numbers, SF Pro for body, all Dynamic Type.
- Native navigation and controls, retinted rather than replaced.
- One motion: a soft spring on press, which becomes an opacity dip under Reduce Motion.

### On the Web
The GitHub Pages site (docs/) carries the same world in static HTML and CSS.
- **Tokens:** CSS custom properties mirror the Brand tokens one for one, light values at the root and the sidecar's dark values under `prefers-color-scheme: dark`. The card rest shadow deepens in dark mode.
- **Type:** `ui-rounded` stands in for SF Pro Rounded and `system-ui` for SF Pro, with the same split: rounded for headlines, card titles and numbers, system for reading text.
- **Question cards:** each question is a native `details` card (Card White, 24px, card rest shadow). Its summary presses with the spring (scale 0.985), and only the plus glyph in its inset toggle well rotates to a cross on open.
- **App UI as proof:** answers hold live HTML slices of the app (the verdict card, metric tiles, the sync-range segmented control, the auto-sync row) built from the same tokens, never screenshots.
- **Custody line:** one labelled line, band to Xiaomi to iPhone to Apple Health, fading from Hairline into Health Red where it reaches the Apple Health heart well.

## Colors

A warm, low-chroma linen-and-ink palette with one ember accent and two status pairs, each a colour plus its pale well. Every token is a light/dark pair. The frontmatter holds the light value, and the sidecar records the dark value.

### Primary
- **Ember** (action-ember): fills for pressable things only. That means the primary pill, the selected tab, toggle tint, the text cursor and the active OTP box stroke. Dark mode lifts it slightly brighter.
- **Ember Text** (action-ember-text): the text-weight action colour for inline actions and links ("Open Health"). It is darker in light mode so it holds 4.5:1 on white.
- **On Ember** (on-action): white label on Ember fills.

### Tertiary (status, inside cards only)
- **Success Green** with **Success Well**: the check badge on a healthy verdict and "Done" rows on Sync.
- **Caution Amber** with **Caution Well**: everything that needs a fix. Uses include the warning verdict card fill, the failed metric tile, the caution banner on Sync, the Health-off section in Settings, and failed row values.
- **Health Red** with **Health Well**: only the Apple Health heart in its icon well.
- **System Red** (danger-system-red): credential and login errors and the destructive "Log out" action. It is never used for sync problems, which are amber.

### Neutral
- **Linen Ground** (linen-ground): the page behind everything, and the base of the blurred bars.
- **Card White** (card-white): cards, list rows, fields and secondary buttons.
- **Linen Inset** (linen-inset): wells inside a card, such as metric tiles and neutral icon wells. In light mode it equals the ground. Dark mode raises it above the card (#332B26).
- **Warm Ink / Secondary / Tertiary**: primary text, supporting text and empty or disabled text.
- **Hairline** (hairline): dividers and the secondary button and field strokes. **Disabled Fill** shares its value.

### Named Rules
**The Ember Means Press Rule.** Ember appears only on things the user can press. A screen has one Ember fill, the primary pill. If it is not tappable, it is not Ember.

**The Status Stays Home Rule.** Green and amber appear inside cards, tiles, banners and rows, never as page decoration, headers or tab tint. Amber always names a problem that has a fix.

**The Warm Grey Rule.** No system cool greys on surfaces or bars. Neutrals come from the warm ink and linen family.

## Typography

**Display Font:** SF Pro Rounded (system `.rounded` design)
**Body Font:** SF Pro (system default)

**Character:** The rounded face carries the voice: greetings, verdicts and counts read soft and friendly. Plain SF Pro carries everything you read at length, so the app still sits natively beside Apple Health.

### Hierarchy
- **Display** (Rounded bold, largeTitle): navigation large titles, such as the time-of-day greeting on Home. Set through UINavigationBar appearance.
- **Headline** (Rounded bold, title): the login screen title.
- **Title** (Rounded bold, title3): the status verdict on Home.
- **Numeral** (Rounded bold, title2, monospaced digits): metric-group counts and fractions ("5", "2/3").
- **Card Title** (Rounded semibold, headline): card headings ("Apple Health"), inline nav titles and button labels (bold on primary).
- **Body** (SF Pro regular, body): the lede, Sync metric names and login copy.
- **Body Small** (SF Pro regular, subheadline): verdict detail, card subtitles, account rows and banners.
- **Label** (SF Pro, footnote/caption): tile captions, row status words and privacy notes.

### Named Rules
**The Rounded Is For Voice And Numbers Rule.** Use the rounded face for titles, verdicts and counts only. Paragraphs, rows and controls stay in SF Pro.

**The Dynamic Type Only Rule.** Every size is a text style. No fixed point sizes, and numbers use monospaced digits so times and counts don't jitter.

## Layout

The layout is a single column in a ScrollView on the linen ground, with 16pt side margins and a 12pt vertical stack between cards. Copy that sits directly on the ground (the lede, the Sync range line) is inset a further 4pt so it lines up with the card content. Cards use 18pt padding by default. Row-style cards use 4pt (Home account) or 0pt (Sync list) padding, with rows that have 14pt horizontal padding and at least 52pt of height. Sync dividers start 60pt in so they clear the icon well.

The primary action floats. A full-width pill sits above the tab bar in a safe-area inset, with 16pt sides, 20pt top and 10pt bottom. Content fades under it through a linen gradient (transparent to solid by 35%). Metric tiles sit three across with 10pt gaps and fall back to a vertical stack (`ViewThatFits`) when Dynamic Type or long translations no longer fit. Leading/trailing alignment is used throughout, so RTL mirrors without special cases.

## Elevation & Depth

Depth is soft and ambient. Cards rest on the ground with a two-layer shadow: a tight 1pt contact shadow plus a 12pt diffuse lift. The shadow sits on the card shape only, so text and inner tiles never inherit it. Wells inside cards are flat tonal fills. The primary pill carries an Ember-tinted glow. Bars are translucent linen, not opaque.

### Shadow Vocabulary
- **Card rest** (black 4%, radius 1, y 1, plus black 5%, radius 12, y 6): every `brandCard`.
- **Action glow** (Ember 28%, radius 12, y 6): the enabled primary pill only. It is removed when disabled.

### Named Rules
**The Flat Inside Rule.** Only cards and the primary pill cast shadows. Anything inside a card is a flat tonal well.

## Shapes

Corners are continuous (squircle) everywhere. There are three radii: 24pt for cards, 16pt for tiles, badges, banners and fields, and a full capsule for buttons. Icon wells take 30% of their scaled size as their radius, so they stay proportional as Dynamic Type grows. Borders are rare: a 1pt hairline on the secondary pill and fields, and a 2pt Ember stroke on the active OTP box.

## Components

### Buttons
Soft, full-width pills that press with a spring.
- **Shape:** capsule.
- **Primary:** Ember fill, white Rounded bold label, at least 54pt tall, with the action glow. Disabled uses Disabled Fill with tertiary ink and no glow.
- **Secondary:** card-white capsule with a 1pt hairline stroke and ink Rounded semibold label, at least 50pt tall.
- **Press:** scales to 0.97 on a spring (response 0.3, damping 0.7). Under Reduce Motion it dims to 85% opacity instead.
- **Inline actions:** plain text in Ember Text, subheadline semibold.

### Cards / Containers
- **Corner Style:** 24pt continuous.
- **Background:** Card White, or Caution Well when the card itself is the warning.
- **Shadow Strategy:** card rest (see Elevation).
- **Internal Padding:** 18pt default. Row lists use 4pt or 0pt with 14pt row padding.
- Tappable cards (the verdict card) use the press spring with no chrome change.

### Status Verdict Card
A 52pt scaled badge (capped at 64) in a 16pt well beside a Rounded title and subheadline detail. Each tone pairs a badge with a well and a title colour:
- **ok:** green check on Success Well, ink title.
- **warn:** amber "!" on white, amber title, and the whole card turns Caution Well.
- **neutral:** clock on Inset.
- **busy:** spinner.

### Metric-Group Tiles (signature)
Three Linen Inset tiles inside the Apple Health card, covering Heart & sleep, Activity, and Body & workouts. Each shows a Rounded bold count over a footnote caption. When a kind in the group failed, the tile turns Caution Well with amber text and shows a fraction of ok over enabled ("2/3"). Tiles are pressable (spring) and open Settings.

### Icon Wells
SF Symbols in a 36pt rounded well (34pt in Sync rows) that scales with Dynamic Type. The well colour follows meaning: Health Well for the heart, Linen Inset with secondary ink for metric symbols.

### Inputs / Fields
- **Style:** Card White, 16pt continuous radius, 1pt hairline stroke, at least 52pt tall, 14pt padding. The prompt uses the placeholder colour.
- **Focus:** Ember tint on the cursor. The active OTP box takes a 2pt Ember stroke.
- **Error:** a System Red banner (10% fill, 16pt radius) under the fields.

### Navigation
- A native TabView (Home, Sync, Settings) with filled SF Symbols. The selected item is tinted Ember, and unselected items are system grey.
- Native navigation bars: a Rounded bold large title, a Rounded semibold inline title, warm ink, and linen blur at 92%. They are transparent at the scroll edge.
- Settings is a native List with its default content background hidden. Rows are Card White on the linen ground and use native toggles and a segmented picker.

## Do's and Don'ts

### Do:
- **Do** keep Ember for pressable things: one primary pill per screen, plus tint on native controls.
- **Do** pair each status colour with its own well (Success Well, Caution Well), and keep both inside a card.
- **Do** turn the whole card or tile amber when it is the problem, and say the fix in plain words.
- **Do** use Brand tokens with their light/dark pairs. Never write a raw hex in a view.
- **Do** set titles and counts in `Brand.rounded`, and use text styles with monospaced digits for numbers.
- **Do** use the native tab bar, lists, toggles and segmented control, retinted with the linen ground.
- **Do** give every pressable card or tile the press spring, with the Reduce Motion fallback.
- **Do** let rows wrap and tiles restack (`ViewThatFits`) so long translations and accessibility sizes survive. Use leading/trailing, never left/right.

### Don't:
- **Don't** use Ember for decoration, headings, icons or status.
- **Don't** put green or amber on the page ground, in nav bars or in the tab bar.
- **Don't** use system cool grey (`systemGroupedBackground`) as a surface.
- **Don't** add shadows to elements inside a card.
- **Don't** add motion beyond the press spring.
- **Don't** use fixed font sizes.
