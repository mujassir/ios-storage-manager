# App Review notes: Offload 1.1.0

Same as 1.0.2 with pCloud added as a fourth cloud provider (purpose, setup, steps b and g, external services, section 5). 3983 of 4,000 characters.

Paste the text between the lines into App Store Connect → App Review Information → Notes. Tick
"Sign-in required" and put the demo Dropbox account (no two-step verification) in User name / Password.
No attachment (minor update).

---

1. PURPOSE AND TARGET AUDIENCE
Offload is for iPhone users who are running out of space because of videos. It finds the largest videos in Photos and moves the ones the user picks to cloud storage they already own (Google Drive, OneDrive, Dropbox or pCloud), to stream, share or restore later. There is no Offload server: videos go directly from the iPhone to the user's own cloud account.

2. SETUP AND MAIN FEATURES
No Offload account needed. A demo Dropbox account (no 2FA) is in Sign-In Information; any free Google, Microsoft, Dropbox or pCloud account also works. Please have some videos in Photos.
a) Launch Offload and allow Photos access. The Storage tab shows the iPhone's free space and how much the videos use.
b) Clouds tab → Add a Cloud Account → Dropbox (or OneDrive / Google Drive / pCloud). Sign-in happens on the provider's own page in a secure Apple web sign-in sheet.
c) Videos tab → search (e.g. "beach") or tap videos to select them (tap a thumbnail to play one) → Move. "Delete from iPhone after upload" is off by default; when on, each upload is verified against the original's checksum before iOS asks the user to confirm the deletion (deleted videos stay in Recently Deleted for 30 days). Uploads use Wi-Fi only by default (Settings); on mobile data a move waits and says so, and the progress screen can allow mobile data.
d) Library tab → moving videos at the top, moved ones below. Open one to stream it, create or remove a share link, delete it from the cloud, or Restore to Photos (shown when the original is no longer on the iPhone).
e) Optional: Settings → Auto-Move Rules (uploads matching videos overnight while charging; never deletes in the background), the Offload location in the Files app, and the Storage widget.
f) Settings → Security → Require Face ID (off by default; passcode fallback). When on, Offload shows a lock screen when reopened; uploads keep running while locked. Settings → What's New shows this release's highlights.
g) New in 1.1.0: pCloud (Clouds → Add a Cloud Account → pCloud).

3. EXTERNAL SERVICES
- The user's own cloud storage, connected with OAuth 2.0 + PKCE in ASWebAuthenticationSession: Google Drive API (drive.file scope: only files Offload created), Microsoft Graph / OneDrive (app folder only), Dropbox API (app folder only). pCloud API (OAuth 2.0 token flow, as pCloud has no PKCE; no client secret in the app; app folder only). These sign-ins connect storage only; they don't create an Offload account, so Sign in with Apple doesn't apply.
- Apple CloudKit private database: syncs the user's list of moved videos between their own devices.
- Apple frameworks on device: Vision and Apple Intelligence (Foundation Models) for scene labels, titles and search (plain fallback without Apple Intelligence); MapKit reverse geocoding for place names; LocalAuthentication for the optional Face ID lock.
No analytics, advertising, tracking or third-party SDKs; nothing is sent to the developer.

4. REGIONAL DIFFERENCES
None, except that Apple Intelligence titles appear only where it is available.

5. REGULATED INDUSTRY / THIRD-PARTY MATERIAL
Not applicable. No third-party content; Google Drive, OneDrive, Dropbox and pCloud are named only to identify the services the user connects.

Permissions: Photos (read and write) to list videos, upload the ones chosen and delete originals only when the user asks; Photos (add) to restore videos; Face ID, only if the user turns on the app lock in Settings (iOS handles it; the app only gets a pass or fail); notifications (asked only when an auto-move rule is turned on, or when a move has to wait for Wi-Fi) to say when videos are ready to free, waiting for Wi-Fi, or done uploading in the background. Background modes: audio (video playback and Picture in Picture), processing (overnight auto-move while charging, and continuing a move the user started that was waiting for Wi-Fi), remote notifications (CloudKit sync).
Privacy policy: https://mujassir.com/offload/privacy/

---
