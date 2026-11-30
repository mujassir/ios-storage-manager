# App Review notes: Offload 1.0 and 1.0.1

Used unchanged for 1.0.1: nothing a reviewer tests changed, and the notes are already at the 4,000-character limit.

Paste the text between the lines into App Store Connect → App Review Information → Notes. Tick
"Sign-in required" and put the demo Dropbox account (no two-step verification) in User name / Password.
Keep it under 4,000 characters.

---

1. SCREEN RECORDING
Attached: recorded on a physical iPhone 17 Pro, starting from launch. It shows: allowing Photos access, the Storage dashboard, connecting a cloud account, selecting videos and moving them, the upload progress, playing a moved video from the Library, creating and removing a share link, restoring a video that is no longer on the iPhone, and deleting a video from the cloud. Offload has no Offload account, no shared user-generated content and no in-app purchases; it is free.

2. PURPOSE AND TARGET AUDIENCE
Offload is for iPhone users who are running out of space because of videos. It finds the largest videos in Photos and moves the ones the user picks to cloud storage they already own (Google Drive, OneDrive or Dropbox), to stream, share or restore later. There is no Offload server: videos go directly from the iPhone to the user's own cloud account.

3. SETUP AND MAIN FEATURES
No Offload account needed. A demo Dropbox account (no 2FA) is in Sign-In Information; any free Google, Microsoft or Dropbox account also works. Please have some videos in Photos.
a) Launch Offload and allow Photos access. The Storage tab shows the iPhone's free space and how much the videos use.
b) Clouds tab → Add a Cloud Account → Dropbox (or OneDrive / Google Drive). Sign-in happens on the provider's own page in a secure Apple web sign-in sheet.
c) Videos tab → search (e.g. "beach") or tap videos to select them (tap a thumbnail to play one) → Move. "Delete from iPhone after upload" is off by default; when on, each upload is verified against the original's checksum before iOS asks the user to confirm the deletion (deleted videos stay in Recently Deleted for 30 days). With "Upload on Wi-Fi only" (Settings, on by default), a move on mobile data waits and says so; the progress screen can allow mobile data for the listed videos.
d) Library tab → moving videos at the top, moved ones below. Open one to stream it, create or remove a share link, delete it from the cloud, or Restore to Photos (shown when the original is no longer on the iPhone).
e) Optional: Settings → Auto-Move Rules (uploads matching videos overnight while charging; never deletes in the background), the Offload location in the Files app, and the Storage widget.

4. EXTERNAL SERVICES
- The user's own cloud storage, connected with OAuth 2.0 + PKCE in ASWebAuthenticationSession: Google Drive API (drive.file scope: only files Offload created), Microsoft Graph / OneDrive (app folder only), Dropbox API (app folder only). These sign-ins connect storage only; they don't create an Offload account, so Sign in with Apple doesn't apply.
- Apple CloudKit private database: syncs the user's list of moved videos between their own devices.
- Apple frameworks on device: Vision and Apple Intelligence (Foundation Models) for scene labels, titles and search, with a plain fallback where Apple Intelligence isn't available; MapKit reverse geocoding for place names.
No analytics, advertising, tracking or third-party SDKs; nothing is sent to the developer.

5. REGIONAL DIFFERENCES
None. Apple Intelligence titles appear only where Apple Intelligence is available; everything else works the same everywhere.

6. REGULATED INDUSTRY / THIRD-PARTY MATERIAL
Not applicable. No third-party content; Google Drive, OneDrive and Dropbox are named only to identify the services the user connects.

Permissions: Photos (read and write) to list videos, upload the ones chosen and delete originals only when the user asks; Photos (add) to restore videos; notifications (asked only when an auto-move rule is turned on, or when a move has to wait for Wi-Fi) to say when videos are ready to free, are waiting for Wi-Fi, or finished uploading in the background. Background modes: audio (video playback and Picture in Picture), processing (overnight auto-move while charging, and continuing a move the user started that was waiting for Wi-Fi), remote notifications (CloudKit sync).
Privacy policy: https://mujassir.com/offload/privacy/

---
