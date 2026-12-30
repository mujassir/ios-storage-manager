# Photos, storage details and freeing up space

**Status:** in code, with unit tests for the logic. Not yet tried on a real iPhone.

Installed apps (their sizes and last use) are left out for now: iOS doesn't give apps that information. *Clear Other
Apps* has steps for the user instead.

## Photos

Storage tab → **Clean Up Photos**.

| Screen | What it does | What is lost |
|---|---|---|
| Screenshots | Opens on ones older than 30 days, to review and delete | the ones you pick |
| Saved Images | Small images without a place or a camera file name | the ones you pick |
| Live Photos | Saves the still as a new photo, then deletes the original | the motion and sound |
| Large Photos | Saves RAW, very large, JPEG and PNG photos again as HEIC | RAW data, undo for edits |
| Similar Photos | Groups shots of one moment, and bursts; suggests the best | the ones you pick |
| Blurry, Receipts and Documents | Found with Vision, on the device | the ones you pick |
| Move to Cloud | Uploads to `Offload/Photos/YYYY/YYYY-MM`, verified like videos | nothing |

Rules that keep it safe:

- Nothing is deleted without iOS's own confirmation. Declining it changes nothing.
- A smaller copy is opened and checked before its original can be deleted. If the user declines, the pair is
  remembered and offered again on the Photos screen.
- Live Photos and RAW + JPEG pairs are never moved, because only one of their files would be uploaded.
- A burst always keeps the photo that the library shows.
- Sizes only count what is on the iPhone. iCloud-only photos are left out.

Photos are scanned once and then only when they change. Vision runs only after the user taps **Check My Photos**; after
that, new photos are checked after each scan.

## Storage details

- **Bar:** videos, photos, Live Photos and screenshots are measured. *Apps, System and Other* is the rest.
- **Over time:** one reading a day, kept for 400 days on the device. Growth needs two weeks of readings.
- **Months, albums, places:** the largest first; open one to delete from it.
- **Recently Deleted:** apps can't see that album, so Offload counts what *it* deleted in the last 30 days until the
  user says it was emptied.

## Free up space

`offload://freeup` opens the plan. It takes the steps in a fixed order, safest first, until the target is reached. The
low storage warning (Settings, off by default) checks about once a day when iOS allows it, and warns at most once a week.

**Clean Up Files** looks through a folder the user picks. Duplicates are compared by the content of the whole file.
Files are deleted for good, and the confirmation says so.

## Code

| Piece | Where |
|---|---|
| Photo model, categories, estimates | `Services/Photos/PhotoAsset.swift` |
| Scan, Vision, copies | `PhotoScanner`, `PhotoAnalyzer`, `PhotoEncoder`, `PhotoCopyService` |
| Totals, history, plan, warning | `Services/Insights/` |
| Files | `Services/Files/` |
| Tests | `StorageManagerTests/StorageInsightsTests.swift` |

## Before release

- `MovedVideo.isPhoto` and `MovedVideo.entryID` are new CloudKit fields: run the app once in development, then **Deploy Schema Changes** to
  production (see [SETUP.md](../SETUP.md)). An older version of the app shows a moved photo as a video that won't play.
- Try on a real iPhone: HDR and RAW shrinking, Live Photo stills, a burst, a photo move and restore, and the low
  storage warning.
