# Ship AnyRouter to TestFlight

CI uploads internal TestFlight builds. Xcode creates the certificate, App ID and profile itself through an App Store Connect API key, so no signing files go in the repo or in secrets.

## 1. App Store Connect (once)

1. In App Store Connect, Apps, New App: platform iOS, name **AnyRouter**, bundle ID `oneni.anyr.app` (register it under Identifiers first if it is not listed), any SKU.
2. Users and Access, Integrations, App Store Connect API, create a key with role **App Manager**. Download the `.p8` once and note the Key ID and Issuer ID.
3. The app uses two entitlements: `com.apple.developer.kernel.increased-memory-limit` and `com.apple.developer.kernel.extended-virtual-addressing`. With automatic signing and these keys, Xcode enables the Increased Memory Limit and Extended Virtual Addressing capabilities on the App ID when it builds. If the archive step fails on them, enable both capabilities by hand on the App ID. Either one gives the large address space, but keep both.
4. The app embeds two extensions, `oneni.anyr.app.controls` (Control Center controls) and `oneni.anyr.app.share` (share sheet), and an App Group `group.oneni.anyr.app` shared by the app and the share extension. With automatic signing and the key above, Xcode registers the two App IDs and the group on the first archive. If the archive fails on them, register the group under Identifiers, App Groups, and enable App Groups on `oneni.anyr.app` and `oneni.anyr.app.share` by hand.
5. Sign-in uses Clerk, and the app claims `webcredentials:clerk.anyrouter.dev` (`com.apple.developer.associated-domains`) so passkeys and saved passwords work in the sign-in sheet. Associated Domains is already enabled on `oneni.anyr.app`. The TestFlight job turns Associated Domains on for `oneni.anyr.app` itself (`CAPABILITIES` in the Signing step, `.github/scripts/ci-signing.mjs`) and then replaces the App Store profile, because a profile made before the capability lacks it and fails the archive. The App Store Connect API key needs a role that may edit identifiers (Admin or App Manager).
6. The app also claims Sign in with Apple (`com.apple.developer.applesignin`). The TestFlight job turns it on for `oneni.anyr.app` as a primary App ID (`APPLE_ID_AUTH` in `CAPABILITIES`). It replaces an App Store profile that is invalid or lacks an entitlement `CAPABILITIES` names; nothing has to be deleted in the portal.

## 2. Repository secrets

```bash
gh secret set APPLE_TEAM_ID --body "<your team id>"
gh secret set ASC_KEY_ID --body "<key id>"
gh secret set ASC_ISSUER_ID --body "<issuer id>"
base64 -i AuthKey_XXXXXX.p8 | gh secret set ASC_KEY_P8_BASE64
# Linux: base64 -w0 AuthKey_XXXXXX.p8 | gh secret set ASC_KEY_P8_BASE64
```

Never commit these values. If any secret is missing, the workflow skips and lists what is missing in the job summary.

## 3. When a build uploads

CI builds and tests every push to `main`. That does not upload. release-please reads conventional commits on `main` and opens one pull request, `chore(main): release 0.1.x`, with the changelog and the new marketing version in `Config/Base.xcconfig`. `feat` and `fix` each move the patch number, so the line stays `0.1.x`. `ci`, `docs`, `chore`, `test`, `perf`, and `refactor` do not open a release by themselves.

Before a merge, run `python3 scripts/release-ready.py`. If it prints `READY`, the operator or an agent squash-merges that pull request. If it prints `NOT READY`, leave it. CI does not merge it. The merge creates the tag `v0.1.x`. The release-please job then starts TestFlight for that tag. A tag push from the Actions token does not start a second upload. A tag outside `v0.1.*` is refused before the Mac runner starts.

To retry a tag that already exists, run TestFlight with that tag selected:

```bash
gh workflow run testflight.yml --ref v0.1.1
```

The build number is this workflow's run number, so a retry of the same version is still a newer build. The job archives, uploads straight to App Store Connect, and keeps the dSYMs as an artifact. `ITSAppUsesNonExemptEncryption` is set to NO, so there is no export-compliance prompt. Testers are emailed when a release uploads, not on every green commit. The workflow then waits until Apple marks the build valid, writes What to Test from that version's changelog, and adds the build to the internal group and the external group. External testers see it after Beta App Review.

When the upload starts, and again when it finishes, the workflow writes a TestFlight section on the GitHub release for that tag and comments the same note on the merged release pull request. The note has the status, the build number, the commit, the changelog, and links to the workflow run, the release, TestFlight in App Store Connect, and this doc. A retry replaces the section on the release and adds another comment on the pull request.

## 4. Install

1. In App Store Connect, Users and Access, add yourself (or any teammate) with a role that allows TestFlight. Then in the app's TestFlight tab, create an **Internal Testing** group and add the person.
2. Wait for the build to finish processing (a few minutes), then add it to the group.
3. Install the **TestFlight** app on the iPhone or iPad, sign in with the same Apple ID, and install AnyRouter.

## 5. Apple Intelligence on Private Cloud Compute (optional, off)

The Cloud scope of the picker has "Apple Intelligence (Cloud)": Apple's server model, the same Foundation Models API as the on-device one, with a 32K context and no API key. It works only when all of these hold:

1. **The account has the entitlement.** Apple grants `com.apple.developer.private-cloud-compute` on request to developers in the App Store Small Business Program with fewer than 2 million first-time downloads ([eligibility](https://developer.apple.com/private-cloud-compute/), [entitlement](https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.developer.private-cloud-compute)). The operator applies from that page.
2. **The App ID has the capability.** In Certificates, Identifiers & Profiles, turn on Private Cloud Compute for `oneni.anyr.app`, then regenerate the provisioning profile used by the TestFlight workflow.
3. **The build carries the key.** Set `AR_PCC_ENTITLEMENT = YES` (in `Config/Local.xcconfig` locally, or as `AR_PCC_ENTITLEMENT=YES` on the TestFlight build). It picks `App/AnyRouter-PCC.entitlements` instead of `App/AnyRouter.entitlements`. Leave it `NO` until steps 1 and 2 are done: a key the App ID lacks breaks signing.
4. **The phone runs iOS 27.** TestFlight is archived with Xcode 27, so the binary is built with the iOS 27 SDK. That is what ITMS-90725 requires from April 2027. The deployment target stays 26.0, so an iOS 26 phone can still install the build. The Private Cloud Compute code is compiled in that archive, and it stays off until steps 1 and 2 are done (`AR_PCC_ENTITLEMENT` is `NO`). A phone on iOS 26 still shows "Needs iOS 27" for that row.

Without the key, the row sits under Not available with "This build is not yet allowed to use Private Cloud Compute".
