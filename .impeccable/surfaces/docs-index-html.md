---
version: 1
slug: "docs-index-html"
primary_target: "docs/index.html"
related_targets: ["docs/privacy.html","docs/support.html"]
---

# GitHub Pages site: landing, privacy, support

Mode: Persuade (landing, docs/index.html); privacy and support pages are Read and share its shell. Static HTML/CSS in docs/, served by GitHub Pages from main, no build step. Audience: iPhone owners with a Xiaomi band, wary of handing over a Xiaomi login. Action: the app is not live yet, so the primary action is a non-link "Coming soon to the App Store" badge plus "View the source" on GitHub. Contact is GitHub Issues; no email is published. No testimonials, ratings, counts or press exist; invent none.

## Direction contract

THESIS: The page is the conversation a wary user has before handing over a login: each question set as a headline and answered by the app's own UI. It refuses the App Store landing default (a phone-screenshot hero over a row of feature cards).

OWN-WORLD: The app's world on the web: linen ground #F6F1EB (dark #1A1613), white cards (#27211D) at 24px radius with the two-layer rest shadow, ink #2A2522 / #6E625A, ui-rounded for headlines and numbers, system-ui for body. Ember only on pressable things. Green and amber appear only inside answer cards.

STORY: The visitor reads what it does, sees exactly where their login and data travel (band → Xiaomi → iPhone → Apple Health, nothing between), opens the remaining questions, then follows the source link or remembers the name.

FIRST VIEWPORT: Desktop: two columns. Left: rounded 64px headline, lede, Coming-soon badge and View-the-source pill, small facts line. Right: stacked question cards, the first open with the four-hop custody line, the answer, and a healthy status card; three closed questions below. Mobile: one column, headline first.

FORM: Surface structure "Questions first", candidate 7 of the grounded list, dealt lead; raise from the declined Provenance ribbon challenger: one continuous labelled custody line. Signature interaction: questions are native <details> cards that open with a soft spring, each answer holding a live piece of the app UI. seed: 1ca29639ec02206f

FINISH: unreviewed and undocumented is unfinished; this build ends with the finish review, the verdict, DESIGN.md, and every shipping raster carrying its provenance
