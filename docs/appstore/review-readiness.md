# App Review readiness: Offload 1.4.2, 1.4.0 and 1.3.0

## 1.4.2 (build 1)

**Submitted for review on December 9, 2026** (mujassir/ios-storage-manager#30): Waiting for Review, with build **1.4.2 (1)** (`release/1.4.2` at 748f422). 1.4.1 (1) was Ready for Distribution first. Automatic release, keep existing rating, no attachment; demo Dropbox sign-in carried over.

| Area | Guideline | Status |
|---|---|---|
| Duplicate finder (Vision feature prints, CryptoKit hash of first/last MB) | 2.1, 5.1.1 | OK. On device; no new network, SDKs or data collected. Notes step i) and the On-device line. |
| Deleting duplicates | 5.1.1 | OK. Offload's confirmation dialog, then `deleteVideos` through PhotoKit (iOS prompt, Recently Deleted 30 days). |
| Background run (`.duplicates` continued-processing task) | 2.5.4 | OK. Identifier in `BGTaskSchedulerPermittedIdentifiers`; only continues a search the user started. |
| Privacy manifest | 5.1.1 | Unchanged. Last-run date in UserDefaults (CA92.1); `modificationDate` is a PHAsset property, not a file timestamp API. |
| What's New (English and Arabic) | 2.3 | **Done.** From `whats-new-1.4.2.md`. |
| Review notes | 2.1 | **Done.** `review-notes.md`, 3,952 of 4,000 characters. |
| Support and privacy URLs | 1.5, 5.1.1 | OK. Both return 200 (checked today). |
| Real-iPhone test (look-alikes need a device) | 2.1 | **Not done before submission.** Test build 1 from TestFlight while it waits. |

## 1.4.0 (build 1)

**Submitted for review on December 7, 2026** (mujassir/ios-storage-manager#27): Waiting for Review, with build **1.4.0 (1)** (`release/1.4.0` at 2b9d90f). 1.3.0 (2) was live, released December 6. Arabic (ar-SA) localization added: name, subtitle, description, promotional text, keywords and URLs from `metadata-ar.md`, What's New from `whats-new-1.4.0.md`, 10 iPhone and 10 iPad Arabic screenshots. English What's New from `whats-new-1.4.0.md`. Review notes 3,959 characters (`review-notes.md`). Automatic release, no earlier than December 7, 11 PM.

Known gap: build 1 lacks the right-to-left and Arabic text fixes in 27a38bf (jumbled Shrink row text, "iPhone" on the iPad storage card, double period after sizes, digits and parentheses). The Arabic screenshots were taken with those fixes. Submitted with build 1 by decision; if App Review flags any of these, submit 1.4.0 (2) built from 27a38bf or later. Not done before submission: the TestFlight device check in English and Arabic.

## 1.3.0 (build 2)

Checked on December 6, 2026 for version 1.3.0, build 2 (mujassir/ios-storage-manager#26, `release/1.3.0` at f2058b5).

**Submitted for review on December 6, 2026** (1.3.0, build 2): Waiting for Review. 1.2.0 (3) had been approved and released automatically, so 1.3.0 is an update to it. Automatic release, keep existing rating, no attachment. Notes 3,982 characters; demo Dropbox sign-in carried over.

| Area | Guideline | Status |
|---|---|---|
| Check for Updates (Settings) | 5.1.1 | OK. Asks Apple's App Store lookup (bundle ID and region) only when tapped; listed under external services. |
| Approval notification when a shrink that deletes originals finishes in the background | 4.5.4 | OK. Permission asked once, with the app open, when such a shrink starts; in the Permissions line. |
| Resume after a stopped shrink, preview length and landscape, Photos change observer | 2.1 | OK. In notes steps e) and h). No new data, network or entitlements. |
| What's New / description | 2.3 | **Done.** "If 1.2.0 shipped first" text from `whats-new-1.3.0.md`; preview line in `metadata.md`. |
| Screenshots | 2.3.3 | **Partly done.** `docs/appstore/screenshots/iphone-6.3/` (alpha removed, 1206 × 2622). Three Shrink shots uploaded at positions 8-10; `04-overnight-shrink.jpg` not uploaded (slot full at 10). Move them to the front, and drop IMG_0979 and IMG_0983, with the next version. |
| TestFlight device check | 2.1 | **Not done before submission.** |

---

# App Review readiness: Offload 1.2.0

Checked on December 5, 2026 for version 1.2.0, build 3 (tracking issue mujassir/ios-storage-manager#25).

**Submitted for review on December 5, 2026** (1.2.0, build 3): Waiting for Review. 1.1.0 (2) was Ready for Distribution and nothing else was in review. Automatic release, all users at once, keep existing rating, no attachment. Notes 3,917 characters; demo Dropbox sign-in carried over.

## What changed since 1.1.0, and the review risk

| Area | Guideline | Status |
|---|---|---|
| Shrink (on-device HEVC re-encode, AVAssetReader/AVAssetWriter) | 2.5, 5.1.1 | OK. No network apart from iOS downloading an iCloud Photos original. "Delete originals after saving" is off by default; deletes go through `PHAssetChangeRequest.deleteAssets` (iOS prompt, Recently Deleted for 30 days) and only after the copy is saved. In notes step e). |
| Overnight Shrink (`BGProcessingTask`, external power) | 2.5.4 | OK. Never deletes in the background; originals wait for the user to tap Free. In notes step f). |
| Shortcuts actions (Shrink Videos, Estimate Shrink Saving) | ITMS-90626 | OK. No "iPhone" in intent titles, descriptions, parameters or dialogs (build 1 was rejected in processing for this). Shrink Videos only opens the app. |
| Privacy label, manifests | 5.1.1 | Unchanged: App Privacy is Published as "Data Not Collected" (re-checked). Shrink uses existing UserDefaults (CA92.1) only. |
| Review notes | 2.1 | **Done.** `docs/appstore/review-notes.md`, 3,917 of 4,000 characters, pasted. |
| What's New / description | 2.3 | **Done.** `docs/appstore/whats-new-1.2.0.md` (Shrink first) and the SHRINK WITHOUT A CLOUD section in `metadata.md`, pasted. Keywords unchanged. |
| Version / build | — | 1.2.0 (3), `release/1.2.0` at e3bae31; finished processing; attached (not 1 or 2). |
| TestFlight device check | 2.1 | **Not done before submission.** Test build 3 on a device while it waits for review. |

---

# App Review readiness: Offload 1.0.2

Checked on December 1, 2026 for version 1.0.2, build 1 (tracking issue mujassir/ios-storage-manager#4).

**Submitted for review on December 1, 2026** (1.0.2, build 1): Waiting for Review. 1.0.1 (2) was approved first (Ready for Distribution). Automatic release, all users at once, keep existing rating, no attachment. Notes 3,975 characters; demo Dropbox sign-in carried over.

## What changed since 1.0.1, and the review risk

| Area | Guideline | Status |
|---|---|---|
| Optional Face ID lock (Settings › Security › Require Face ID) | 5.1.1 | OK. `LAContext` with `.deviceOwnerAuthentication` (passcode fallback, Touch ID / Optic ID where present); off by default; turning it on or off asks to authenticate. `NSFaceIDUsageDescription` is set and specific. Covered in notes step f) and the Permissions line. |
| What's New screen | 2.3 | OK. Shown once after updating (skipped on fresh installs) and from Settings › What's New. |
| Privacy label, manifest, network | 5.1.1 | Unchanged. LocalAuthentication returns pass/fail only; no new data collected. |
| Support and privacy URLs | 1.5, 5.1.1 | OK. Both return 200 (checked today). |
| Review notes | 2.1 | **Ready.** `docs/appstore/review-notes.md`, 3,976 of 4,000 characters. Demo Dropbox sign-in carries over. |
| What's New text | 2.3 | **Ready.** `docs/appstore/whats-new-1.0.2.md`. |
| Version / build | — | 1.0.2 (1) in `project.yml`; uploaded December 1, 2026. Confirm it finished processing. |

## Steps (done December 1, 2026, except the TestFlight check)

1. TestFlight spot-check on iPhone: Require Face ID on/off, background and reopen, cancel then Unlock, lock covers sheets and the video player; What's New appears once and shows "Version 1.0.2".
2. Distribution → **+ Version** `1.0.2`, select build **1.0.2 (1)**, paste What's New.
3. App Review Information: paste the notes, keep the demo Dropbox sign-in.
4. Add for Review → Submit for Review.

---

# App Review readiness: Offload 1.0.1

Checked on December 1, 2026 for version 1.0.1, build 2 (tracking issue mujassir/ios-storage-manager#1).
1.0 (build 4) went live today.

**Submitted for review on December 1, 2026** (1.0.1, build 2): Waiting for Review. Automatic release, all users at once, no attachment.

## What changed since 1.0, and the review risk

| Change | Guideline | Status |
|---|---|---|
| In-app review request | 5.6.1, HIG | **Fixed in build 2.** Build 1 showed a custom "Enjoying Offload?" alert (Rate / Send Feedback / Not Now) before the system prompt, which is review-gating. Build 2 calls the system `requestReview()` directly after an eligible upload (more than 5 open days and more than 5 uploads, once per version). Send Feedback is only in Settings. |
| Add another account: Dropbox `force_reauthentication`, Google/OneDrive `prompt=select_account` | 2.1 | OK. Sign-in still happens on the provider's page in ASWebAuthenticationSession. |
| Settings: version label, Send Feedback (`mailto:hello@mujassir.com`) | 1.5 | OK. Needs a mail account on the device; otherwise nothing happens, which is acceptable. |
| Appearance: System / Light / Dark | — | OK. |
| Privacy label, manifest, permissions, background modes | 5.1.1 | Unchanged from 1.0. Review prompt counters use UserDefaults, already declared (`CA92.1`). |
| Support and privacy URLs | 1.5, 5.1.1 | OK. Both return 200 (checked today). |
| Review notes | 2.1 | **Done.** Screen recording section removed for this minor update (no attachment); the other five sections renumbered (3,500 characters). Demo Dropbox sign-in carried over. |
| What's New | 2.3 | **Ready.** `docs/appstore/whats-new-1.0.1.md`. Names Dropbox, Google Drive, OneDrive (fine in What's New; keep them out of keywords). |

## Your steps in App Store Connect

1. Archive and upload **1.0.1 (2)** (Xcode → Product → Archive → Distribute → App Store Connect), then confirm it finished processing in TestFlight. Don't submit build 1: it still has the custom alert. Smoke-test it on iPhone and iPad (add a second account of the same provider).
2. **Done.** Distribution → **+ Version** → `1.0.1`. Metadata, screenshots and App Privacy carry over from 1.0.
3. **Done.** Build **1.0.1 (2)** selected, What's New saved.
4. App Review Information: notes updated, demo sign-in carried over, no attachment (minor update). **Done.**
5. Add for Review → Submit for Review.

## Repo hygiene

Most of the 1.0 and 1.0.1 code (Dropbox provider, privacy manifests, Info.plists, entitlements, Pro removal, review prompt) is **uncommitted** on `develop`. The commits only hold version bumps and docs. Commit it so the shipped build can be rebuilt.

---

# App Review readiness: Offload 1.0

Checked on November 26, 2026 and again on November 29, 2026 (build 4) against the App Review Guidelines and the code. The App Store Connect record
(app 6838749858) couldn't be opened from the browser pane, so those rows are marked for you to confirm.

## Status

**Submitted for review on November 30, 2026** (version 1.0, build 4): Waiting for Review. Available in 147
countries (not China mainland or the EU), free, automatic release after approval. Keep an eye on the demo
Dropbox account's inbox for sign-in codes while in review.

## Verdict

The code is in good shape for review. Before submitting:

1. **Google Drive: done.** The OAuth consent screen is In production and its branding (name, logo) is verified,
   so a reviewer can connect any Google account. Dropbox (Development, up to 500 users) and OneDrive (any Microsoft account) also work. No demo login needed.
2. **Select build 4** for the version (uploaded November 29, 2026). It has everything since build 3: Remove Account,
   Appearance, the move queue (Wi-Fi waiting, cancel, saved across restarts, background resume, reminder), Cloud
   Library list, delete from cloud, content search on the Videos tab, and plainer titles for screen recordings.
3. Finish the App Store Connect items marked **To do (you)**.

## Checklist

| Area | Guideline | Status |
|---|---|---|
| Builds and runs on a physical iPhone | 2.1 | OK. Debug builds run on iPhone 17 Pro. Test build 3 from TestFlight on iPhone and iPad before submitting. |
| Placeholder or unfinished content | 2.1, 2.3 | OK. No TODO, lorem or debug output. Widget sample values appear only in the widget gallery placeholder. |
| Network code matches the privacy label | 5.1.1, 5.1.2 | OK. Only the user's own Google Drive, OneDrive and Dropbox, Apple CloudKit and MapKit. No analytics, ads or third-party SDKs. |
| Privacy manifest | ITMS-91053 | **Fixed.** Added `PrivacyInfo.xcprivacy` to the app, Files extension and widgets: no tracking, no collected data, UserDefaults `CA92.1` + `1C8F.1`, disk space `85F4.1`. |
| Usage descriptions | 5.1.1 | **Fixed.** Photos text now also says Offload can delete videos from the iPhone after a verified upload, if asked. Photos-add text is accurate. Notifications are requested only when an auto-move rule is turned on or a move has to wait for Wi-Fi. |
| Sign in with Apple | 4.8 | Not applicable. Google, Microsoft and Dropbox sign-ins connect storage; there's no Offload account. Explained in the notes. |
| Account deletion | 5.1.1(v) | Not applicable. No accounts. Disconnecting a cloud deletes its tokens. |
| In-App Purchase | 3.1.1 | Not applicable. Pro was removed; the app is free with no purchases. |
| User-generated content | 1.2 | Not applicable. Share links are view-only links to the user's own videos, created by their cloud provider. |
| Deleting user photos | 5.1.1, 2.5 | OK. Off by default, checksum-verified first, then the iOS confirmation; Recently Deleted keeps them 30 days. Auto-move never deletes. |
| Background modes | 2.5.4 | OK. `audio` for video playback and Picture in Picture, `processing` for overnight auto-move and continuing a waiting move, `remote-notification` for CloudKit. Explained in the notes. |
| On-device AI claims | 2.3.1 | OK. Vision and Foundation Models run on device, with a fallback when Apple Intelligence isn't available. |
| Third-party names | 2.3.7, 5.2 | OK in the app (names only, SF Symbols, no logos). In App Store metadata, keep Google Drive, OneDrive and Dropbox in the description but **out of the keywords**. |
| Export compliance | — | OK. `ITSAppUsesNonExemptEncryption = NO` (HTTPS and CryptoKit hashing only). |
| Release hygiene | ITMS-91306 | OK. No Metal code. **Fixed:** build number raised to 4. |
| iPad | 2.1, 2.3 | Supported (`TARGETED_DEVICE_FAMILY 1,2`, all iPad orientations), so **iPad 13" screenshots are required**. |
| Mac (Designed for iPad) | 2.1 | **Fixed.** Not offered on Mac: `SUPPORTS_MAC_DESIGNED_FOR_IPHONE_IPAD: NO` from build 3. Also check that Pricing and Availability → Mac shows it as unavailable. |
| Support and privacy URLs | 1.5, 5.1.1 | OK. `https://mujassir.com/offload/` and `/offload/privacy/` return 200. |
| Screenshots (iPhone 6.1"/6.3", iPad 13") | 2.3.3 | **To do (you).** Show the app in use: Storage dashboard, Videos list, Move sheet, Library player, Clouds. |
| Content Rights, age rating | — | **To do (you).** App Information → Content Rights: "does not contain third-party content". Age rating: all "None" → 4+. |
| App Privacy | 5.1.1 | **To do (you).** Answer "Data Not Collected" (nothing reaches the developer) and click **Publish**. |
| Review notes | 2.1 | **Done.** `docs/appstore/review-notes.md` updated for build 4 (3,997 characters) and pasted. A demo Dropbox account (no two-step verification) is in Sign-In Information, with "Sign-in required" ticked. |
| Notifications | 4.5.4, 5.1.1 | OK. Asked only in context (an auto-move rule is turned on, or a move has to wait for Wi-Fi). Used for the user's own moves only; no marketing. |
| Background processing | 2.5.4 | OK. The existing `processing` task now also continues a move the user started; it never deletes in the background. Documented in the notes. |
| Deleting cloud files | 5.1.1 | OK. Delete Video asks first and says whether it's the last copy and how each cloud handles deleted files. |
| Screen recording attachment | 2.1 | **To do (you).** See below. |
| Pricing and availability | — | **To do (you).** Free; for the EU, set Digital Services Act trader status. |

## Screen recording: what to record

On the iPhone, with a few videos in Photos and a cloud account ready:

1. Start Screen Recording from Control Center, go to the Home Screen, open Offload.
2. Allow Photos access (on a fresh install), show the Storage tab.
3. Clouds → Connect Dropbox (or Google Drive), sign in, show the account card.
4. Videos → tap a thumbnail to play one, close it → select two videos → Move → Move. Show progress.
5. Library → open a moved video (it starts playing), tap Create Share Link, then Stop Sharing.
6. Restore to Photos on a video whose original is no longer on the iPhone (move one with "Delete from iPhone after
   upload" on beforehand; Restore is hidden for videos still in Photos). Then Delete Video on another one.
7. Settings → Privacy (scroll to the policy link). Don't lock the phone; it stops the recording.
8. AirDrop to the Mac, rename to lowercase `.mp4`, drag onto App Review Information → Attachment.

## Optional

- Apply for Dropbox Production before many users connect (the Development limit is 500).
- The App Store button on mujassir.com/offload links to the app's store page, which shows "not available" until release.
