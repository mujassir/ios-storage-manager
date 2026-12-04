# What's New: Offload 1.1.0

Build to submit: **1.1.0 (2)** (uploaded December 4, 2026). Build 1 saved pCloud videos without their file name and must not be submitted. Tracking issue mujassir/ios-storage-manager#6.

## What's New (paste into App Store Connect)

Offload now works with pCloud.

• Connect a pCloud account in Clouds and move videos there, alongside Google Drive, OneDrive and Dropbox
• US and EU pCloud accounts are both supported, and you can connect more than one
• Uploads to pCloud are checked against pCloud's own checksum before anything is removed from your iPhone

## App Review notes: changes from 1.0.2

- **pCloud** added as a fourth cloud provider. Sign-in happens on pCloud's own page (my.pcloud.com) in ASWebAuthenticationSession, using OAuth 2.0. pCloud has no PKCE, so Offload uses the implicit grant with no client secret in the app. Offload asks for *Private* folder access, so it only sees its own app folder in pCloud.
- Done in review-notes.md (purpose, setup, steps b and g, external services, section 5): paste from there.
- The demo Dropbox account in Sign-In Information is still enough to review the app; any free pCloud account also works.

## Metadata to update

Done in metadata.md: pCloud in the description and the trademark line. Keywords stay unchanged: provider names
stay out of keywords (Guideline 2.3.7).
