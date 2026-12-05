# App Review notes: Offload 1.2.0

Adds Shrink (steps e-g, external services, permissions and background modes). 3917 of 4,000 characters.

Paste the text between the lines into App Store Connect → App Review Information → Notes. Tick
"Sign-in required" and keep the demo Dropbox account (no two-step verification) in User name / Password.
No attachment.

---

1. PURPOSE AND TARGET AUDIENCE
Offload is for iPhone users running out of space because of videos. It finds the largest videos in Photos and either moves the ones the user picks to cloud storage they already own (Google Drive, OneDrive, Dropbox or pCloud) or, new in 1.2.0, shrinks them into smaller copies on the device. There is no Offload server: videos go directly from the iPhone to the user's own cloud.

2. SETUP AND MAIN FEATURES
No Offload account needed. A demo Dropbox account (no 2FA) is in Sign-In Information; any free Google, Microsoft, Dropbox or pCloud account also works. Please have some videos in Photos.
a) Launch Offload and allow Photos access. The Storage tab shows free space and how much videos use.
b) Clouds tab → Add a Cloud Account → Dropbox (or OneDrive / Google Drive / pCloud). Sign-in happens on the provider's own page in an Apple web sign-in sheet.
c) Videos tab → select videos → Move. "Delete from iPhone after upload" is off by default; when on, each upload is checked against the original's checksum before iOS asks the user to confirm the deletion. Wi-Fi only by default (Settings).
d) Library tab: stream a moved video, share or unshare a link, delete it from the cloud, or Restore to Photos.
e) NEW: Shrink. Videos tab → select videos → Shrink (or the Shrink card on the Storage tab). Choose High Quality (same resolution) or Smaller (up to 1080p), tap Preview a 10-Second Clip to compare, then Shrink. Copies are re-encoded to HEVC on the device with AVFoundation and saved in Photos. "Delete originals after saving" is off by default; when on, originals are deleted only after their copy is saved and checked, through the iOS confirmation prompt, and stay in Recently Deleted for 30 days. With a cloud connected, the user can also upload the originals there.
f) NEW: Settings → Overnight Shrink shrinks matching videos while charging (BGProcessingTask). It never deletes in the background: the originals wait until the user taps Free on the Storage tab, which shows the iOS prompt. Storage tab → Originals with Copies lists originals next to their copies.
g) NEW: Shortcuts actions "Shrink Videos" (opens Offload with the videos selected; nothing is shrunk or deleted unseen) and "Estimate Shrink Saving".
h) Optional: Auto-Move Rules (upload overnight, never delete in the background), Files app location, Storage widget, Face ID lock (Settings → Security, off by default).

3. EXTERNAL SERVICES
- The user's own cloud storage via OAuth in ASWebAuthenticationSession: Google Drive (drive.file scope), OneDrive and Dropbox (app folder only), with PKCE; pCloud (token flow, as pCloud has no PKCE; no client secret in the app; app folder only). These connect storage only and create no Offload account, so Sign in with Apple doesn't apply.
- Apple CloudKit private database: syncs the list of moved videos between the user's devices.
- On device: AVFoundation (Shrink), Vision and Apple Intelligence (labels, titles, search; plain fallback without it), MapKit place names, LocalAuthentication.
No analytics, ads, tracking or third-party SDKs; nothing is sent to the developer. Shrink sends nothing anywhere (iOS may first download an iCloud Photos original).

4. REGIONAL DIFFERENCES
None, except Apple Intelligence titles appear only where it is available.

5. REGULATED INDUSTRY / THIRD-PARTY MATERIAL
Not applicable. Google Drive, OneDrive, Dropbox and pCloud are named only to identify the services the user connects.

Permissions: Photos read/write (list, upload, save shrunk copies, delete only when the user asks), Photos add (restore), Face ID (only with the app lock on), notifications (asked when an auto-move or Overnight Shrink rule is turned on, or a move waits for Wi-Fi). Background modes: audio (playback, PiP), processing (overnight auto-move and Shrink while charging), remote notifications (CloudKit).
Privacy policy: https://mujassir.com/offload/privacy/

---
