# What's New: Offload 1.0.1

Text for App Store Connect → iOS App Version **1.0.1** → English (U.S.) → What's New.
Build to submit: **1.0.1 (2)**. Build 1 had a custom rating alert; don't submit it.

## What's New (paste into App Store Connect)

This update makes Offload smoother when you use more than one cloud account, and asks for a rating only after you've really used the app.

• Add another Dropbox, Google Drive, or OneDrive account without getting stuck on the one already signed in
• After you've used Offload for a while, you may be asked to rate it
• See the app version in Settings, and send feedback from there
• Choose Light, Dark, or System appearance in Settings

## Internal notes (not for the store listing)

Relative to 1.0 (4), live since December 1, 2026:

- Dropbox OAuth: `force_reauthentication=true` so “Add Dropbox” can switch accounts; Google/OneDrive use `prompt=select_account`
- In-app review prompt (`ReviewPromptTracker`): >5 open days and >5 uploads, only after a successful upload; once per marketing version; never again after Send Feedback in Settings. Build 2 calls the system prompt directly (no custom "Enjoying Offload?" alert, Guideline 5.6.1)
- Settings: version + build label; Send Feedback
- Appearance preference (system / light / dark)
- Free app path (Pro paywall removed in the local tree that produced this TestFlight build)

Do **not** put Google Drive, OneDrive, or Dropbox in App Store **keywords** (Guideline 2.3.7); naming them in What's New / description is fine.
