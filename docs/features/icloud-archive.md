# Archive iCloud-only videos to another cloud

**Status:** implemented on `feature/icloud-archive` (December 10, 2026), not yet tested on a device. Step 1
(the device test) is still open: PhotoKit's streaming behaviour hasn't been confirmed on a physical iPhone. Look
for the `Offload / ICloudStream` log lines ("peak on disk") while archiving a large iCloud-only video.
Koofr isn't covered yet because there's no Koofr provider in the app.

## Goal

Let people copy old videos that live **only in iCloud Photos** (not stored on the iPhone) to Google Drive, OneDrive
or Dropbox, so they have an archive outside iCloud.

- **Copy only.** Offload never deletes an iCloud-only video from Photos or iCloud. Users can delete it themselves
  in Photos later if they want iCloud space back.
- **Stream, don't stage.** Download the original from iCloud in pieces and upload it in 8 MB chunks as it arrives,
  instead of writing the whole video to the iPhone first.

## What already works

`TransferEngine.move` already handles iCloud-only videos: `PhotoLibraryService.exportOriginal` downloads the whole
original with `PHAssetResourceManager.writeData` into a temporary folder, uploads it, verifies the checksum and
deletes the temporary copy. What's missing is streaming, the copy-only rule, and UI built around archiving.

Today an iCloud-only video **can** be deleted after a move: `TransferEngine.run` deletes every entry in
`movedEntries`, and `freeUpVerifiedOriginals` deletes anything `isPendingCleanup`. That must change (see step 4).

## Design

### Data flow

```
iCloud ──pieces──▶ append to 8 MiB segment files on disk ──read by offset──▶ provider upload (8 MB chunks)
          │                                    ▲
          │                                    └─ segments below the offset the provider asks for next are deleted
          └─▶ incremental checksum (verify without a full file)
```

- Source: `PHAssetResourceManager.default().requestData(for:options:dataReceivedHandler:completionHandler:)` with
  `isNetworkAccessAllowed = true`. It delivers `Data` pieces in order.
- **No back-pressure.** PhotoKit can't be paused, so when download is faster than upload the unsent data spills to
  disk. Memory stays at roughly one chunk (about 8 MB); disk use is "downloaded minus uploaded", worst case close to
  the whole video. Don't block the PhotoKit callback to throttle it (undocumented, may stall).
- **No rewind.** `requestData` can't start mid-file. A provider asks for offsets at or after what its server has
  confirmed, so deleting segments below the requested offset is safe. If a provider ever asks for an offset that
  was already deleted, throw `cannotRewind` and restart that video once with a fresh stream (new upload session).
- **Chunk size: 8 MB.** Google needs multiples of 256 KiB and OneDrive multiples of 320 KiB, so keep the current
  provider chunk sizes (Google 8 MiB, OneDrive 7.5 MiB = 24 × 320 KiB, Dropbox 8 MiB). 1 MB was considered and
  rejected: about 8× more HTTP requests, and not valid for OneDrive.
- **Size must be exact.** Providers declare the total size up front. Use the resource's real `fileSize` (not the
  duration-based estimate in `makeVideoAsset`). If the stream ends with a different byte count, fail the job.

### Copy-only rule

- Add `var isArchiveCopy: Bool = false` to `MovedVideo` (SwiftData + CloudKit: additive property with a default
  is a safe migration) and `var isArchiveCopy: Bool?` to `CatalogManifest.Entry` (optional so old `index.json`
  files still decode).
- Set it when the video was iCloud-only at move time.
- Exclude archive copies everywhere originals get deleted or counted as "ready to free".

## Implementation steps

### 1. Device test first (small spike)
Confirm PhotoKit really streams from iCloud instead of caching the whole original in Photos' own storage and then
handing it over. On a physical iPhone with an iCloud-only video of 1–2 GB:
- log bytes received over time, Offload's memory, the spill-folder size and the phone's free space;
- if the phone's free space drops by the full video size anyway, streaming gives little benefit: keep today's
  `exportOriginal` path and only build the copy-only rule and the UI (steps 4 and 5).

### 2. Incremental checksum and upload source (Core, shared with the Files extension)
- `ChecksumAccumulator` (in `Core/Support/FileHasher.swift`): `update(Data)` / `finalize() -> String` for
  `.md5Hex` (`Insecure.MD5`), `.quickXorBase64` (`QuickXorHash`), `.dropboxContentHash` (SHA-256 per 4 MiB
  block, then SHA-256 of the block hashes). Re-implement `FileHasher.checksum(of:kind:)` on top of it so the
  existing `QuickXorHashTests` and `DropboxTests` cover it.
- `UploadSource` protocol (new `Core/Support/UploadSource.swift`): `var size: Int64` and
  `func read(offset: Int64, length: Int) async throws -> Data`. `FileUploadSource` wraps a file
  (`FileHasher.readChunk`). Errors: `cannotRewind`, `sizeMismatch`, `streamEnded`.

### 3. Providers read from `UploadSource`
Change `CloudProvider.upload(fileURL:metadata:progress:)` to `upload(source:metadata:progress:)` and replace
`FileHasher.fileSize` / `FileHasher.readChunk` in the three upload loops:
- `GoogleDriveProvider.upload` (resumable session; `uploadedBytes` after failures)
- `OneDriveProvider.uploadSession` (upload session; `nextExpectedRanges`)
- `DropboxProvider.uploadSession` (`upload_session/start`, `append_v2`, `finish`; `incorrect_offset` handling)

### 4. Streaming source and engine wiring (app target)
- `Services/Photos/ICloudVideoStream.swift`: a lock-protected `UploadSource` that starts `requestData`, appends
  pieces to `seg-<n>` files of 8 MiB, updates the `ChecksumAccumulator`, wakes waiting `read` calls, deletes
  segments below the requested offset, supports cancellation (`cancelDataRequest`) and removes its folder when
  closed. Log peak spill size for the device test.
- `PhotoLibraryService`: a factory that resolves the primary resource and its exact `fileSize`, and throws if the
  size is unknown (then fall back to `exportOriginal`).
- `TransferEngine.move`: local videos keep the export path (wrapped in `FileUploadSource`); iCloud-only videos use
  the stream, taking the checksum from the stream when it finishes. On `cannotRewind`, retry the video once.
- New job state, e.g. `.copyingFromICloud(Double)` with the label "Copying from iCloud 40%".
- Copy-only: set `isArchiveCopy`; in `TransferEngine.run` delete only entries that aren't archive copies; make
  `MovedVideo.isPendingCleanup` false for archive copies (this covers `freeUpVerifiedOriginals`,
  `DashboardView.pendingCleanup` and `ExtensionBridge`'s widget snapshot); carry the flag through
  `MovedVideo.manifestEntry` and `MovedVideo(manifestEntry:account:)`.

### 5. UI
- `VideoFilter`: add `.inICloud` ("In iCloud", `!isLocallyAvailable`). Combined with "Over 1 Year" it is the
  "archive old videos" view. Consider an oldest-first sort.
- `MoveSheet`: when every selected video is iCloud-only, title "Archive from iCloud", hide the delete toggle and say
  that nothing is deleted from iCloud and that iCloud storage isn't freed. For a mixed selection, say the
  iCloud-only ones are copied only. Warn when the largest iCloud-only video is bigger than the iPhone's free space
  ("Needs up to 4.1 GB free on your iPhone temporarily"), using `LibraryScanner.deviceStorage`.
- Note that archiving uses data twice (download from iCloud, upload to the other cloud). PhotoKit's download has no
  per-request cellular switch, so "Upload on Wi-Fi only" only covers the upload half.
- Optional: a Storage dashboard card ("Videos only in iCloud: 38.4 GB · Archive old ones").
- Auto-move rules keep skipping iCloud-only videos (`AutoMoveRule` checks `isLocallyAvailable`).

### 6. Tests
- `ChecksumAccumulator` fed in odd-sized pieces equals the whole-file result for all three kinds.
- A fake `UploadSource` (pieces arriving with delays) exercises the segment store: in-order reads, a read across a
  segment boundary, discarding below an offset, `cannotRewind`, `sizeMismatch`, cancellation.
- `isArchiveCopy` survives a manifest round trip; archive copies are never `isPendingCleanup`.
- Device: archive a large iCloud-only video on Wi-Fi to each provider; kill the network midway and check resume;
  confirm nothing disappears from Photos.

## App Review and docs
- Wording: "iCloud Photos" only descriptively; never imply Apple involvement or show the user's iCloud quota
  (there's no API for it).
- Update `docs/appstore/review-notes.md` (new feature, copy-only) and the privacy policy on
  mujassir.com/offload/privacy/ if the wording about deletion changes.
