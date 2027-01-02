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
| Contact Info › Name | Yes | App Functionality | The AnyRouter account |
| Contact Info › Email Address | Yes | App Functionality | The AnyRouter account |
| Identifiers › User ID | Yes | App Functionality | The AnyRouter account |
| User Content › Photos or Videos | Yes | App Functionality | Photos attached to a cloud chat |
| User Content › Other User Content | Yes | App Functionality | Messages to cloud models |
| Search History | Yes | App Functionality | Web search queries (AnyRouter with the account, else Exa) |
| Diagnostics › Crash Data | No | App Functionality, Analytics | Opt-in crash reports (Sentry) |
| Diagnostics › Performance Data | No | Analytics | Opt-in timings (Sentry) |
| Usage Data › Product Interaction | Yes | App Functionality, Analytics | Cloud requests logged against the account; opt-in event counts (Sentry) |

**Availability.** Pricing and Availability: untick the Mac (Apple silicon) and Apple Vision Pro availability. Neither is
tested (`mac.yml` only compiles).

**Sign in with Apple** (App Review 4.8). The anyrouter.dev sign-in page offers Google and GitHub, so it also needs Apple:
in Apple Developer, create a Services ID and a Sign in with Apple key for anyrouter.dev; in the Clerk dashboard, User &
Authentication › Social connections › Apple, turn it on for production with that Services ID, Team ID, Key ID and key.
The app needs no change: it signs in through the web page.

**Submit.** Open the version, check the listing, press **Add for Review**, then **Submit**. Or run `gh workflow run app-store.yml -f apply=true -f submit=true` (with `apply` unticked it only runs the checks). It first stops when a review is already under way (the same version with the same build: it says so and passes; anything else in flight prints `BLOCKED: in flight`; it cancels a review only when `-f withdraw=<version>` names the version, that version still waits, and the new build can be submitted). It then refuses, with a `BLOCKED` line and a failed job, when the build has no export compliance answer, the fill left an item open, or App Store Connect answers the submit with an agreement, EU DSA trader status, App Privacy or other state error (its text is printed whole). It never answers a declaration, agreement, export compliance, age rating or trader question and never changes the price. Those answers stay with the owner in App Store Connect.
