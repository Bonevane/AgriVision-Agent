# Farmer app: UX audit

Last updated 27 Nov 2026. Covers the **farmer build** (`flutter run --flavor farmer -t lib/main_farmer.dart`) as of commit `2b9e963`. UI drafts that answer this audit: [AgriVision Farmer App: UI Drafts](https://claude.ai/artifact/QG9XNC43kLLMpYiF5Q8u5U) (12 screens in Urdu plus the design system; ask Rafay for access).

## Who we are designing for

A wheat farmer in Punjab, often 35–60 years old, who:

- reads Urdu slowly or not at all; may speak Punjabi or Saraiki at home rather than Urdu;
- uses WhatsApp voice notes and YouTube, but rarely types;
- has a shared, mid-range Android phone (3–4 GB RAM, 720p screen), often with a cracked screen, low storage and prepaid mobile data;
- uses it **outdoors in bright sun**, sometimes with dirty or gloved hands;
- trusts the pesticide dealer, the extension officer and neighbours more than an app;
- sprays with a **16-litre knapsack**, so thinks in "how much per tank", not "per acre".

If a screen works for this person, it works for everyone else.

## Design principles

1. **Answer first.** The first thing on the result screen is the verdict: *spray / don't spray / keep watching*. Details come after, on request.
2. **One job per screen.** Never two equal-weight decisions side by side.
3. **A picture or icon with every word.** Never rely on reading alone. Colour is never the only signal.
4. **Speak it.** Every verdict and instruction has a play button that reads it aloud in Urdu.
5. **Big and bright.** Touch targets at least 56 dp; body text at least 16 sp; key numbers 28 sp or more; contrast that survives sunlight.
6. **No dead ends.** Every screen says what to do next, including error and empty screens.
7. **Forgiving.** Undo instead of "are you sure?"; nothing is lost by tapping the wrong thing.
8. **Earn trust.** Say what we don't know, show who checked the advice, and never show a raw error message.

## Severity scale

| | Meaning |
| --- | --- |
| **Critical** | Blocks the farmer, costs them money or data, or could lead to a wrong spray. Fix before any field test. |
| **High** | The farmer will get confused or give up. Fix for the MVP. |
| **Medium** | Friction or a "looks unfinished" moment. Fix for the release. |
| **Low** | Polish. |

## Summary

| # | Area | Critical | High | Medium | Low |
| --- | --- | --- | --- | --- | --- |
| 1 | First launch and onboarding | 1 | 2 | 1 | |
| 2 | Home / Scan | | 3 | 2 | |
| 3 | Taking the photo | | 2 | 1 | |
| 4 | Processing | | 2 | | |
| 5 | Result: what it is | | 3 | 2 | 1 |
| 6 | Result: what to do | 1 | 4 | 2 | |
| 7 | Retake | | 1 | 1 | |
| 8 | Other crop or disease | 1 | | | |
| 9 | Diary | | 1 | 3 | 1 |
| 10 | Advisor | 2 | 2 | 1 | |
| 11 | Language, text and accessibility | | 3 | 2 | |
| 12 | Brand and visual design | | 2 | 2 | |
| 13 | Errors, offline and trust | | 2 | 2 | |
| | **Total** | **5** | **27** | **19** | **2** |

## Findings

### 1. First launch and onboarding

| ID | Severity | Problem | Why it matters | Fix |
| --- | --- | --- | --- | --- |
| 1.1 | **Critical** | Location permission pops up **in the middle of the first scan** (`ScanService` calls `getDeviceLocation`) with no explanation. | A system dialog with English text appears while the farmer is waiting for a result. Most will tap "Don't allow"; then the weather check never works and they are never asked again. | Explain first in onboarding ("we use your location for the weather, it never leaves the phone"), then ask. Never ask mid-scan. |
| 1.2 | High | No onboarding at all: the app opens straight on two buttons. | The farmer doesn't know what the app can do, that it works offline, or that it only knows wheat rust well. | Three swipeable cards with pictures and audio: *photograph a leaf → see how much rust → know whether to spray*. One "Start" button. |
| 1.3 | High | Language is preset (Urdu) and the switch is a small text button in the corner. | Someone who wants English or needs another language won't find it. | Language choice as the very first screen, with big buttons and each language's name in its own script. Later: Punjabi. |
| 1.4 | Medium | Nothing asks for the farmer's variety or sowing date once. | Every rust result then asks for crop stage and variety again (see 6.3, 6.4). | Optional "my field" setup: variety (by name) and sowing date. The app estimates the crop stage from the sowing date. |

### 2. Home / Scan

| ID | Severity | Problem | Why it matters | Fix |
| --- | --- | --- | --- | --- |
| 2.1 | High | The home screen has no "what should I do today". The app calculates "check again in 3 days" but never reminds anyone. | The most useful thing the app knows (when to look again, whether a spray is still working) is invisible unless the farmer opens an old scan. | A "today" card at the top: *Check your field today*, *Your spray is protecting the crop for 9 more days*, *Weather favours rust this week*. Plus an optional local notification on the re-check day. |
| 2.2 | High | "Take photo" and "Choose from gallery" sit next to each other as two big buttons. | Two equal choices for one job. Gallery is the rare case. | One very large camera button as the hero; gallery becomes a small secondary link. |
| 2.3 | High | Past scans are a plain text list: name, date, "%", severity word, a small coloured dot. | Hard to scan with the eye; the severity is colour-only (a problem for colour-blind users and in sunlight). | Cards with a thumbnail, a big coloured verdict chip with an icon (*Spray*, *Watch*, *OK*) and a relative date ("3 days ago"). |
| 2.4 | Medium | "Getting ready..." with a spinner while models load; the buttons are greyed out with no reason. | Looks broken on a slow phone. | Keep the camera button active; if a photo is taken before models are ready, queue it and say "Almost ready". |
| 2.5 | Medium | The app bar shows only the title and the language button. | Wasted space; no brand. | A proper header with the logo, a greeting ("السلام علیکم") and the today card. |

### 3. Taking the photo

| ID | Severity | Problem | Why it matters | Fix |
| --- | --- | --- | --- | --- |
| 3.1 | High | The plain system camera opens with no guidance. | Farmers will photograph a whole field, a plant from far away, or a blurry leaf. The models expect one leaf, close up. | Before the camera: a one-screen picture guide (good photo vs three bad ones) with audio, shown the first three times and then via a "?" button. Later, our own camera screen with a leaf-shaped frame overlay. |
| 3.2 | High | A bad photo is only rejected **after** the full analysis. | 10–30 seconds wasted, then a "retake" dialog. Feels like the app failed. | A quick check right after capture (too dark, too blurry, no green) before running the models: "Too dark, move into daylight". |
| 3.3 | Medium | No way to take several photos of one field. | A single leaf doesn't represent a field. | The stretch goal "field scouting" (5 photos → one summary) belongs here; design it now, build later. |

### 4. Processing

| ID | Severity | Problem | Why it matters | Fix |
| --- | --- | --- | --- | --- |
| 4.1 | High | A small 18 px spinner and one line of text while segmentation runs (can take tens of seconds on a mid-range phone). | Looks frozen; the farmer taps around or leaves. | Full-screen progress: the photo with a scanning animation, three clear steps (*checking the photo → measuring rust → preparing advice*) and a progress bar. |
| 4.2 | High | No cancel. | A wrong photo can't be abandoned. | A "cancel" button that goes back to the camera. |

### 5. Result: what it is

| ID | Severity | Problem | Why it matters | Fix |
| --- | --- | --- | --- | --- |
| 5.1 | High | **The verdict is the last thing on the screen.** Order today: photo → three stats → crop questions → spray decision (below the fold). | The one thing the farmer needs, "spray or not", needs scrolling past jargon to find. | Verdict card first, directly under a smaller photo. Everything else below it, collapsed. |
| 5.2 | High | Jargon: "Cobb score 20MS", "Severity: Moderate", "95% sure", raw GPS coordinates. | Means nothing to a farmer; makes the app feel like a lab tool. | Replace with a plain sentence plus a picture scale: *About 1 in 5 parts of the leaf has rust* with a 5-step leaf illustration from clean to covered. Move Cobb score, confidence and coordinates into a "details for experts" section (useful for extension officers). |
| 5.3 | High | Three equal-weight stats side by side; the progress bar has no scale. | No hierarchy. | One big severity meter (traffic-light scale with icons), one sentence. |
| 5.4 | Medium | The "show rust in red" switch is a settings-style toggle. | Not obvious what it does. | Tap-and-hold the photo to see the original; release to see the rust highlighted. Plus a small legend: "red = rust". |
| 5.5 | Medium | The photo is a 4:3 black box that fills most of the first screen. | Pushes everything down. | Smaller photo (or a collapsing header), tap to view full screen and zoom. |
| 5.6 | Low | "Test build" banner sits above the photo. | Fine for now, but loud. | Keep until Zain's model lands; restyle as a small info chip. |

### 6. Result: what to do

| ID | Severity | Problem | Why it matters | Fix |
| --- | --- | --- | --- | --- |
| 6.1 | **Critical** | Doses are "per acre" only. | Farmers mix per **knapsack tank** (usually 16 L). Converting "200 ml per acre in about 100–200 L of water" in their head leads to wrong doses. | Show "per 16-litre tank" as the main number, with "per acre" below. The water volume per acre must come from the agronomist (the knowledge base only has PAU's Indian 200 L/acre), so this waits on Miss Momina's review. |
| 6.2 | High | The decision depends on crop stage and variety, asked through two long **dropdowns**. | Dropdowns with long text are hard to read and to hit. Most farmers won't touch them, so the advice runs on "don't know". | Ask once per field (see 1.4) and remember it. When asked here, use picture cards, not dropdowns. |
| 6.3 | High | Crop stage options are text ("Tillering (plants spreading)", "Flag leaf out / boot"). | Farmers know the stage by sight, not the name. | Six stage cards with an illustration of the plant at each stage. |
| 6.4 | High | "Is your variety resistant to yellow rust?" | Farmers know their variety's **name** (Akbar-2019, Dilkash-20), not its rust rating. | Pick the variety by name; the app looks up its rust rating from the knowledge base (`pakistan_variety_table.csv` has six Pakistani varieties with ratings), plus "another / don't know". |
| 6.5 | High | Fungicides shown as chemistry: "trifloxystrobin + tebuconazole 75 WG … FRAC group 11 + 3". | Unreadable for the farmer and hard to match at the dealer's shop. | Lead with the brand name the dealer knows, large; one line "kind A / kind B" instead of FRAC numbers; chemistry under "details". Ideally a photo of the packet (permission needed from manufacturers, so later). Add a "show this to the dealer" view: big text, full screen. |
| 6.6 | Medium | The weather and last-spray lines are small grey text. | Two of the most persuasive reasons for the verdict are easy to miss. | Turn them into "why" chips under the verdict with icons: ☁ *cool damp nights*, 🧴 *sprayed 3 days ago*. |
| 6.7 | Medium | The "not checked by an agronomist" warning is small grey text at the bottom. | It matters, but it reads like small print. | Keep it, but as a clear trust strip near the verdict; replace with "Checked by <name>, <institution>" after review. |

### 7. Retake

| ID | Severity | Problem | Why it matters | Fix |
| --- | --- | --- | --- | --- |
| 7.1 | High | An alert dialog with three bullet points of text. | Text-only; a dialog feels like an error. | A full screen with the farmer's own photo next to a "good photo" example, the reason in one line with an icon, audio, and one big "take again" button. |
| 7.2 | Medium | "Not a leaf" and "not sure" give the same tips. | Different causes, different fixes. | Tailor: *not a leaf* → show what a leaf close-up looks like; *not sure* → closer, more light, steadier. |

### 8. Other crop or disease

| ID | Severity | Problem | Why it matters | Fix |
| --- | --- | --- | --- | --- |
| 8.1 | **Critical** | Every non-rust result ends in "No advice written for this problem yet". `advice.json` is empty for all 31 classes. | The moment Zain's model lands, most results will be a dead end. | Write short advice for each class (Zain drafts, agronomist checks), in the same verdict-first card as rust: what it is, what to do, when to call the extension officer. Until written, offer "ask the Advisor" and "call the helpline" buttons instead of a dead end. |

### 9. Diary

| ID | Severity | Problem | Why it matters | Fix |
| --- | --- | --- | --- | --- |
| 9.1 | High | Sprays are only useful if logged, but nothing prompts the farmer to log one. | The two-week rule and fungicide switching silently do nothing. | After a *Spray* verdict, the home screen's today card asks "Did you spray?" (yes / not yet) the next day. |
| 9.2 | Medium | Icons don't match meanings: a hand-sanitiser icon for spraying, a grass icon for fertiliser. | Confusing at a glance. | Custom icons: knapsack sprayer, water drop / channel, fertiliser bag. |
| 9.3 | Medium | Picking a fungicide shows chemistry names and FRAC groups. | Same as 6.5. | Brand names first, with "another / don't know" always visible. |
| 9.4 | Medium | The diary is a plain list. | Hard to see "how long since I sprayed". | A simple timeline grouped by week, with the "protected until" period shaded after a spray. |
| 9.5 | Low | Irrigation and fertiliser entries aren't used by anything. | Fine for a diary, but say so. | Keep; later, use irrigation timing for the leaf-wetness advice. |

### 10. Advisor

| ID | Severity | Problem | Why it matters | Fix |
| --- | --- | --- | --- | --- |
| 10.1 | **Critical** | Tapping "Load Agent" starts a **2.59 GB download** over any connection, including mobile data, with no size warning. | Can burn a month of prepaid data and fill the phone. | Before downloading: say the size in plain terms ("about 2.6 GB, like 3 hours of video"), recommend Wi-Fi, and need a clear confirm. Check free storage first. Better: download it at a dealer's shop or over Wi-Fi during setup. |
| 10.2 | **Critical** | Typing is the only way to ask. | Many target users can't type, let alone in Urdu. | A big hold-to-talk microphone (Urdu speech-to-text, on-device if possible), plus 4–6 suggested question chips ("How do I mix the spray?", "Which variety resists rust?"). Read the answers aloud. |
| 10.3 | High | Developer wording: "Load Agent", "Gemma decides whether to classify+segment the image…", "Preparing Gemma 4 model...". | Meaningless and intimidating. | "Ask a question about your wheat"; hide model names entirely. |
| 10.4 | High | English only, with the research build's layout. | Inconsistent with the rest of the app. | Localise, and restyle as chat bubbles in the app's design. |
| 10.5 | Medium | It's a separate tab, disconnected from scans. | The natural moment to ask is right after a result. | An "Ask about this result" button on the result screen that opens the Advisor with the scan attached. |

### 11. Language, text and accessibility

| ID | Severity | Problem | Why it matters | Fix |
| --- | --- | --- | --- | --- |
| 11.1 | High | No audio anywhere. | Reading is the main barrier for this audience. | A play button on every verdict, instruction and onboarding card. Pre-recorded Urdu clips for the fixed sentences (verdicts, rules, tips) are the reliable route; the phone's text-to-speech may not have an Urdu voice installed, so use it only as a fallback. |
| 11.2 | High | Key information uses small text (12 sp "bodySmall" for weather, last spray, doses, waiting days). | Unreadable outdoors and for older eyes. | Minimum 16 sp for anything the farmer must act on; respect the phone's font-size setting and test at 1.3×. |
| 11.3 | High | Urdu uses the phone's default Naskh font. | Pakistani readers expect Nastaliq; Naskh reads as foreign or "Arabic". | Bundle **Gulzar** (a Nastaliq made for Urdu, OFL) for all Urdu text. Nastaliq rules: no bold (hierarchy by size and colour), line height about 2.0, no fixed-height text boxes, no letter-spacing, Latin digits. Test that nothing overflows. |
| 11.4 | Medium | Severity and verdict rely on colour (red/amber/green) in places (history dot, progress bar). | Colour-blind users and sun glare. | Always pair colour with an icon and a word. |
| 11.5 | Medium | No Punjabi. | Many farmers are more comfortable in Punjabi (Shahmukhi). | Add later; the ARB setup makes it a translation job, not a code job. |

### 12. Brand and visual design

| ID | Severity | Problem | Why it matters | Fix |
| --- | --- | --- | --- | --- |
| 12.1 | High | The launcher icon is still the default Flutter logo; the app name is plain text. | Looks unfinished; hard to find among other apps. | A proper icon (a wheat ear with a leaf) and an Urdu + English app name. |
| 12.2 | High | Default Material 3 theme from one seed colour; no type scale, spacing system or illustration style. | Looks like a prototype, not a flagship app. | A small design system ("Fasal") following Material 3 Expressive: a tonal field-green scheme with a wheat-gold tertiary colour; red/amber/green verdicts always paired with an icon and a word; Gulzar for Urdu and Google Sans Flex for Latin and numbers; Material Symbols Rounded icons without boxes around them; expressive shapes (cookie-shaped hero button, connected button groups, segmented lists, wavy progress); no gradients. |
| 12.3 | Medium | Empty states are a line of text. | Missed chance to teach. | Illustrated empty states that say what to do ("Take your first photo"). |
| 12.4 | Medium | No dark mode decision. | Night use in the field, battery. | Support the system dark mode in the design system. |

### 13. Errors, offline and trust

| ID | Severity | Problem | Why it matters | Fix |
| --- | --- | --- | --- | --- |
| 13.1 | High | Raw exception text is shown to the farmer ("Scan failed: StateError: …", "Could not load the models: …"). | Frightening and useless. | Friendly messages with a next step ("Something went wrong. Try again"), and the technical detail sent to the debug log only. |
| 13.2 | High | No sense of what works offline. | Farmers may think they need data for everything. | A small "works without internet" badge on scan; weather and Advisor download clearly marked as needing internet. |
| 13.3 | Medium | No way to share a result. | Farmers will want to send it to the dealer, an expert or family on WhatsApp. | "Share on WhatsApp": an image card with the photo, verdict and product, in Urdu. |
| 13.4 | Medium | No visible source of authority. | Trust drives whether they follow advice. | An "about this advice" page: who built it, who checked it, the knowledge-base sources, a helpline number. |

## Fix order

1. **Before any field test (Critical):** 1.1 permission flow, 6.1 dose per tank (needs agronomist), 8.1 non-rust advice (needs Zain + agronomist), 10.1 download warning, 10.2 voice input.
2. **MVP redesign (High), in this order:** result screen (5.1–5.3, 6.2–6.6), home with the today card (2.1–2.3), capture guide and pre-check (3.1–3.2), processing screen (4.1–4.2), retake (7.1), onboarding (1.2–1.3), audio and text size (11.1–11.3), brand and design system (12.1–12.2), errors (13.1–13.2), Advisor wording and Urdu (10.3–10.4), diary prompt (9.1).
3. **Release polish (Medium/Low):** everything else.

The design system and the result screen come first in practice: every other screen reuses their parts.

## Progress (28 Nov 2026)

Built in the farmer app (`mobile-app/`, commits `8d1a0aa` → `066837e`). Screens can be rendered without a phone with `flutter test test_screens --update-goldens` (images in `mobile-app/test_screens/out/`).

| Status | Findings |
| --- | --- |
| **Done** | 1.1 location asked once in onboarding, never mid-scan · 1.2 welcome with three pictured steps · 1.3 language as the first screen · 1.4 "my field" (sowing date in two taps, variety, acres; stage estimated from sowing) · 2.1 today card (re-check, spray protection, "did you spray?") · 2.2 one hero scan button, gallery secondary · 2.3 history with verdict chips (icon + word) · 2.5 header with greeting · 3.1 photo guide (first three photos, then the "?" button) · 4.1–4.2 full-screen processing with steps and cancel · 5.1–5.5 verdict first, leaf scale instead of Cobb, hold for original · 6.2–6.5 crop stage by picture, variety by name, brand first, dealer screen · 6.6 weather and last spray as "why" chips · 7.1–7.2 retake screen with the farmer's photo beside a good one · 8.1 no dead end (ask the Advisor, retake) · 9.1–9.4 diary prompt, icons, brand names, protection bar · 10.1 download warning · 10.2 hold-to-talk · 10.3–10.4 plain wording, answers in the app language · 10.5 "ask about this" from a result · 11.1 listen buttons (phone text-to-speech) · 11.2 every farmer screen tested at 1.3× text, both languages · 11.3 a bundled Urdu font (Gulzar; replaced by Noto Naskh Arabic on 17 Dec 2026 at the team’s request) · 11.4 colour always with icon and word · 12.1 app icon · 12.2 design system · 13.1 friendly errors |
| **Waiting on others** | 6.1 dose per tank (agronomist's water volume) · 8.1 written advice for non-rust classes (Zain + agronomist) · 13.4 helpline number and "checked by" name |
| **Not started** | 2.4 queue a photo while models load · 3.2 blur/darkness pre-check · 3.3 field scouting · 9.5 · 11.5 Punjabi · 12.3 illustrated empty states · 12.4 dark mode · 13.2 offline badge beyond scan · 13.3 share on WhatsApp · recorded Urdu audio |
