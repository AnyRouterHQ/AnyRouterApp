# App Store listing

The listing text lives in `AppStore/`, one folder per store language (`en-US`, `vi`). `scripts/app_store.py` writes it to App Store Connect through the API key the
TestFlight workflow already uses. It stops at "ready to submit" unless the `submit` input is ticked. The version stays
on `0.1.x` (D36, D37); the script refuses anything else.

## Run it

1. Screenshots (once per visible UI change): `gh workflow run screenshots.yml -f app_store=true`. It captures the screens
   in `AppStore/screenshots.txt` on a 6.9-inch iPhone Pro Max (1320×2868) and a 13-inch iPad Pro (2064×2752).
2. Dry run: `gh workflow run app-store.yml -f screenshots_run=<run id from step 1>`. The job summary lists every field it
   would change and what is still missing. It stops before any write when a listed screen is missing for either device.
3. Apply: `gh workflow run app-store.yml -f apply=true -f screenshots_run=<run id>`.

It fills: content rights, categories (Productivity, Developer Tools), name, subtitle, privacy policy URL, age rating,
price (no charge), availability (every territory except those in `excludedTerritories` in `AppStore/app.json`: China), the version's description, keywords, promotional text, support and
marketing URLs, copyright, manual release, review contact and notes, demo account, the newest valid build of the version
(the app icon in App Store Connect comes from that build), and the screenshots.

## While a version is with Apple

Apple locks the version's text, screenshots and app info. Two things stay open, and the `waiting` input does both:

```bash
gh workflow run app-store.yml -f waiting=true                 # report what App Store Connect holds
gh workflow run app-store.yml -f waiting=true -f apply=true   # also write promo text, upload AppStore/art
```

It never submits. Everything else goes in with the next version.

## Launch checklist

For this app and the next ones. "Script" is `app-store.yml`; "owner" has no API or is the owner's to answer.

| Item | Rule | Who |
|---|---|---|
| Name, subtitle | 30 characters each; no "free" or prices | repo, script |
| Promotional text | 170 characters; editable at any time | repo, script |
| Description, keywords | 4000 characters; 100 bytes; locked during review | repo, script |
| Support, marketing, privacy URL | each returns 200; support page has a way to reach us | repo, script |
| Copyright, categories, age rating, price, availability | `AppStore/app.json` | script |
| Review contact, notes, demo account | secrets and `AppStore/review_notes.txt`; notes match the build | script, owner (secrets) |
| Screenshots | 6.9" iPhone 1320×2868, 13" iPad 2064×2752; look at each, demo data only | `screenshots.yml`, script |
| App previews | optional video, up to 3 per device size; none yet | repo |
| Header and search art | universal 16:9 PNG 5244×2950, no alpha, safe area 1402×962 at (1921, 660); or header 3840×1646 and search 3:2 (1920×1280 to 3840×2560). Shown on iOS 27 and later | `AppStore/art`, script uploads |
| Submit art and put it on the product page | App Store Connect › Asset Library › submit; then version page › Header and Search Results › Browse Assets. A live version takes approved art without a new version | owner |
| App Privacy, agreements, DSA trader status, export compliance, paid items | answered in App Store Connect | owner |
| Submit the version, release it | `submit` input or the website | owner, or an agent the owner told to |

Apple's rules: [creative asset sizes](https://developer.apple.com/help/app-store-connect/reference/app-information/creative-assets-specifications/),
[asset best practices](https://developer.apple.com/app-store/asset-best-practices/) (no prices, URLs or unproven claims; art suits age 4+),
[screenshot sizes](https://developer.apple.com/help/app-store-connect/reference/app-information/screenshot-specifications/),
[version fields](https://developer.apple.com/help/app-store-connect/reference/app-information/platform-version-information/).

`AppStore/art/universal.png` is drawn by `duyet/art-engine` in the art-engine style (one chat: a question, and a reply that holds several doors):
`node AppStore/art/art.mjs <art-engine clone> AppStore/art/universal.png`.

## Secrets

Repository secrets, never committed. The review contact falls back to the TestFlight beta review contact.

| Secret | What |
|---|---|
| `ASC_REVIEW_FIRST_NAME`, `ASC_REVIEW_LAST_NAME`, `ASC_REVIEW_EMAIL`, `ASC_REVIEW_PHONE` | Who App Review calls |
| `ASC_REVIEW_DEMO_USER`, `ASC_REVIEW_DEMO_PASSWORD` | Optional. An AnyRouter account that signs in with email and password, no email code, with some credits. Without them the review runs on device models only (sign-in is optional) |

```bash
gh secret set ASC_REVIEW_PHONE --body "+1 555 0100"
gh secret set ASC_REVIEW_DEMO_USER --body "<email>"
gh secret set ASC_REVIEW_DEMO_PASSWORD   # paste when asked
```

## Background time

The app declares the background modes `fetch` and `processing` for one feature: the schedules of bots.
`AppStore/review_notes.txt` tells App Review what they are for. Change it with the feature.

## By hand on the website

The API cannot set these.

**App Privacy** (App Store Connect › App › App Privacy). Data is collected: Yes. Tracking: No for every type. It matches
`App/PrivacyInfo.xcprivacy`.

| Data type | Linked to the user | Purposes | Why |
|---|---|---|---|
| Contact Info › Email Address | Yes | App Functionality | The AnyRouter account |
| Identifiers › User ID | Yes | App Functionality | The AnyRouter account |
| User Content › Photos or Videos | Yes | App Functionality | Photos attached to a cloud chat |
| User Content › Other User Content | Yes | App Functionality | Messages to cloud models |
| Search History | No | App Functionality | Web search queries (Exa without an account) |
| Diagnostics › Crash Data | No | App Functionality, Analytics | Opt-in crash reports (Sentry) |
| Diagnostics › Performance Data | No | Analytics | Opt-in timings (Sentry) |
| Usage Data › Product Interaction | No | Analytics | Opt-in event counts (Sentry) |

**Availability.** Pricing and Availability: untick the Mac (Apple silicon) and Apple Vision Pro availability. Neither is
tested (`mac.yml` only compiles).

**Sign in with Apple** (App Review 4.8). The anyrouter.dev sign-in page offers Google and GitHub, so it also needs Apple:
in Apple Developer, create a Services ID and a Sign in with Apple key for anyrouter.dev; in the Clerk dashboard, User &
Authentication › Social connections › Apple, turn it on for production with that Services ID, Team ID, Key ID and key.
The app needs no change: it signs in through the web page.

**Submit.** Open the version, check the listing, press **Add for Review**, then **Submit**. Or run `gh workflow run app-store.yml -f apply=true -f submit=true` (with `apply` unticked it only runs the checks). It first stops when a review is already under way (the same version with the same build: it says so and passes; anything else in flight prints `BLOCKED: in flight`; it cancels a review only when `-f withdraw=<version>` names the version, that version still waits, and the new build can be submitted). It then refuses, with a `BLOCKED` line and a failed job, when the build has no export compliance answer, the fill left an item open, or App Store Connect answers the submit with an agreement, EU DSA trader status, App Privacy or other state error (its text is printed whole). It never answers a declaration, agreement, export compliance, age rating or trader question and never changes the price. Those answers stay with the owner in App Store Connect.
