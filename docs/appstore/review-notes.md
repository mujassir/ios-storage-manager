# App Review notes: Offload 1.4.2

Update to 1.4.1 (Ready for Distribution). NEW IN 1.4.2: duplicate-video finder (Storage tab → Duplicates). 3,952 of 4,000 characters. Entered in App Store Connect on December 9, 2026 (mujassir/ios-storage-manager#30).

Paste the text between the lines into App Store Connect → App Review Information → Notes. Tick
"Sign-in required" and keep the demo Dropbox account (no two-step verification) in User name / Password.
No attachment. Notes stay in English for the Arabic localization too.

---

1. PURPOSE AND TARGET AUDIENCE
Offload is for iPhone users short of space because of videos. It finds the largest videos in Photos and moves the ones picked to cloud storage the user already owns (Google Drive, OneDrive, Dropbox or pCloud) or shrinks them into smaller copies on the device. There is no Offload server: videos go directly from the iPhone to the user's own cloud.

2. SETUP AND MAIN FEATURES
No Offload account needed. A demo Dropbox account (no 2FA) is in Sign-In Information. Please have some videos in Photos.
a) Launch and allow Photos access. Storage tab shows free space and video use.
b) Clouds tab → Add a Cloud Account → Dropbox (or another). Sign-in is on the provider's page in an Apple web sheet.
c) Videos tab → select videos → Move. "Delete from iPhone after upload" is off by default; when on, each upload is checksum-verified before iOS asks to confirm deletion. Wi-Fi only by default (Settings).
d) Library tab: stream, share, delete from the cloud, or Restore to Photos.
e) Shrink. Videos tab → select videos → Shrink (or the Shrink card on the Storage tab). Choose High Quality (same resolution) or Smaller (up to 1080p), tap Preview a 5-Second Clip to compare, then Shrink. Copies are HEVC, made on device and saved in Photos. "Delete originals after saving" is off by default; when on, originals go only after their copy is saved and checked, via the iOS prompt (Recently Deleted keeps them 30 days). With a cloud connected, the originals can also be uploaded there. If iOS stops a shrink, the Storage tab lists what wasn't and resumes it.
f) Settings → Overnight Shrink shrinks matching videos while charging (BGProcessingTask) and never deletes in the background: originals wait until the user taps Free on the Storage tab (iOS prompt).
g) Shortcuts actions "Shrink Videos" (opens Offload with the videos selected; nothing is shrunk or deleted unseen) and "Estimate Shrink Saving".
h) Optional: Auto-Move Rules (never delete in the background), Files app location, Storage widget, Face ID lock (off by default), Settings → Check for Updates.
i) NEW IN 1.4.2: Storage tab → Duplicates finds exact copies and look-alikes on device. The best copy is kept (tap another to keep it instead). Others are deleted only after Offload's confirmation, then the iOS prompt (Recently Deleted keeps them 30 days). Arabic since 1.4.0.

3. EXTERNAL SERVICES
- The user's own cloud storage via OAuth in ASWebAuthenticationSession: Google Drive (drive.file scope), OneDrive and Dropbox (app folder only), with PKCE; pCloud (token flow, as pCloud has no PKCE; no client secret in the app; app folder only). Storage only, no Offload account, so Sign in with Apple doesn't apply.
- Apple CloudKit private database: syncs the moved-video list across the user's devices.
- Check for Updates (only when tapped): Apple's App Store lookup (itunes.apple.com/lookup) with the bundle ID and region.
- On device: AVFoundation (Shrink), Vision (duplicate matching) and Apple Intelligence (labels, titles, search), MapKit place names, LocalAuthentication.
No analytics, ads, tracking or third-party SDKs; nothing is sent to the developer. Shrink sends nothing (iOS may first download an iCloud Photos original).

4. REGIONAL DIFFERENCES
English and Arabic (Saudi wording, right to left). Otherwise none, except Apple Intelligence titles appear only where it is available.

5. REGULATED INDUSTRY / THIRD-PARTY MATERIAL
Not applicable. Cloud providers are named only to identify services the user connects.

Permissions: Photos read/write (list, upload, save shrunk copies, delete only when the user asks), Photos add (restore), Face ID (only with the app lock on), notifications (asked when an automatic rule is turned on, a move waits for Wi-Fi, or a deleting shrink starts). Background modes: audio (playback, PiP), processing (overnight jobs while charging), remote notifications (CloudKit).
Privacy policy: https://mujassir.com/offload/privacy/
---
