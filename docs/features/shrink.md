# Shrink instead of move

**Status:** first version in code (issue #10). Builds on `develop`; not yet tested on a device.

## Goal

Free up space **without a cloud account**: re-encode large videos on the iPhone to a smaller HEVC copy and keep that
copy in Photos. Works on first launch with no sign-in.

## How it works

On the Videos tab, select videos and tap **Shrink** (⌘R) next to **Move**. The sheet shows the estimate before
anything happens ("4K, 2.1 GB → 1.1 GB"), lets the user pick a preset, and whether to delete the originals.

```
Photos original ──export (iCloud download if needed)──▶ temp file
     ──AVAssetReader ▶ AVAssetWriter (HEVC, set bitrate)──▶ smaller .mov ──check──▶ new asset in Photos
                                                       (picture, length ±max(0.5 s, 1%), smaller)
When the batch ends: one PhotoKit delete of the originals whose copies checked out (iOS asks once; 30 days in
Recently Deleted).
```

| Piece | File |
|---|---|
| Presets, size estimate, "already efficient" rule, eligibility | `Core/Support/ShrinkEstimate.swift` |
| Re-encoder (reader → writer, HDR, audio passthrough, verification) | `Services/Shrink/VideoReencoder.swift` |
| Queue, pause rules, saving copies, deleting originals | `Services/Shrink/VideoShrinkService.swift` |
| Save copy with date, place, favorite, hidden, albums | `PhotoLibraryService.saveShrunkCopy` |
| Sheet and progress screen | `Features/Shrink/` |
| Tests | `StorageManagerTests/ShrinkTests.swift` |

### Presets

| Preset | Resolution | Video bits per pixel per frame | 4K30 / 1080p30 |
|---|---|---|---|
| High Quality | same | 0.05 | ≈ 12.4 / 3.1 Mbit/s |
| Smaller | up to 1080p | 0.07 | ≈ 4.4 / 4.4 Mbit/s |

For reference, the camera records HEVC at ≈ 0.09 (4K30 ≈ 23 Mbit/s) and H.264 at ≈ 0.19. Frames above 30 fps count
half (60 fps ≈ 1.5× the rate); HDR adds 15%. Audio is copied as is (the estimate assumes 192 kbit/s).

### Skipped videos

- **Already shrunk**: every copy carries a label in its movie metadata (QuickTime `mdta` key
  `com.mujassir.offload.shrink`, value = the preset), so it follows the video through iCloud Photos to other
  devices and into exports. The sheet reads it for selected videos on the iPhone (file header only, no download);
  for iCloud-only videos the encoder reads it after downloading and skips before re-encoding. A High Quality copy
  may still be shrunk with Smaller (the drop to 1080p hides the second encode). Not caught: an original kept next
  to its copy (the label is on the copy; shrinking the original again just makes another copy).
- **The dot**: on the Videos tab, a shrunk copy shows a small accent-colored dot on its thumbnail (also in the Shrink
  sheet; VoiceOver reads "Shrunk with High Quality"; the context menu says which preset). `ShrinkLabels` reads each
  row's label as it appears (videos on the iPhone only, header only) and keeps it in memory for the launch; copies
  saved in this launch are known without reading. iCloud-only copies get the dot once they're on the iPhone.
- **The Shrunk filter**: a "Shrunk" chip on the Videos tab, shown once a copy is known (or when opened with
  `offload://videos?filter=shrunk`). After each library scan `ShrinkLabels.checkAll` reads every unread label on
  the iPhone in the background, one file at a time; while it runs the filter says "Still checking N videos".
  Widgets and the dashboard use `VideoFilter.matches(_:)`, where Shrunk matches nothing.
- **Already efficient**: the source's rate is under 1/0.7 × the preset's target, or the saving is under 25% or under
  20 MB. This also catches copies made before the label existed, except a Smaller copy whose encoder overshot by
  ~10%, shrunk with High Quality.
- **Slow-motion** (`.videoHighFrameRate`): Photos slows it down from its own edit data, which a new asset wouldn't
  have, so the copy would play at normal speed.
- **Cinematic** (`.videoCinematic`): the depth/focus track can't be carried over.
- Live Photos aren't listed at all (the scan only fetches `.video` assets), so their pairing is never touched.

The estimate uses the file size, duration and resolution from Photos (frame rate assumed 30). The encoder recomputes
it with the real frame rate, data rate and HDR flag, and skips the video then if it isn't worth it.

### What's kept

- In the file: orientation (`preferredTransform`), the movie's metadata (date, place, camera), every audio track
  (passthrough), HDR as 10-bit HEVC Main10 with the source's color primaries, transfer function and matrix.
- In Photos: creation date, location, favorite, hidden, and membership of albums the app may add to
  (`canPerform(.addContent)`; shared albums can't be changed). The file keeps its original filename.
- **Not kept:** Dolby Vision metadata (the copy plays as HLG/HDR10), timed metadata tracks, edits that Photos stores
  as adjustment data (the edited rendition is what's shrunk, as with Move, so the edit becomes permanent),
  shared-album membership, the "Shared Library" vs personal library choice (the copy goes to the default).

### Safety

Same rules as Move: an original is only deleted after its copy is saved and checked (has a video track, same length
within max(0.5 s, 1%), smaller than the original), with one iOS confirmation for the batch, and stays in Recently
Deleted for 30 days. If the user declines, both are kept and the summary says how to free the space. Turning off
**Delete originals after saving** keeps both. Cancelling stops the current video; copies already saved stay.

### Heat, battery, background

- Pauses (between videos and inside the encoder) while the thermal state is serious/critical, the battery is under
  20% and not charging, or Low Power Mode is on with "Pause on Low Power Mode" set.
- Runs while the user uses the rest of the app; the Videos tab shows a "Shrinking 2 of 5" button to reopen progress.
- Asks iOS for a `BGContinuedProcessingTask` (`<bundle>.shrink`), like Move. If the encoder fails while the app is
  in the background, that video is retried once when Offload is open again.

## Device test checklist

- [ ] 4K HDR (HLG / Dolby Vision) from an iPhone 12 or later: plays as HDR in Photos, colors match
- [ ] 4K 60 fps SDR, 1080p 30 fps, a 720p or older H.264 video (biggest savings)
- [ ] Portrait video: orientation correct in Photos and when shared
- [ ] Slow-motion and Cinematic are listed as skipped
- [ ] The Shrunk chip appears after the first shrink; time the background sweep on 1,000+ videos and check
      scrolling meanwhile
- [ ] The dot: appears right after a shrink, after relaunch (read from the file), and on a second iPhone; scrolling
      a library of 1,000+ videos stays smooth
- [ ] The label survives: shrink, then check the copy's file (export from Photos, `ffprobe`/`mediainfo`) on this
      and a second iPhone signed in to the same iCloud Photos
- [ ] Shrink a copy again: skipped in the sheet; iCloud-only copy: skipped after download; High Quality copy with
      Smaller: shrinks, and the new copy's label says Smaller
- [ ] A copy trimmed in Photos: the sheet still finds the label (reads the original file); the encoder reads the
      edited rendition, which may not keep it
- [ ] Long video (20+ min): memory stays flat, pauses when hot, resumes when cool
- [ ] Spatial audio (APAC) and multiple audio tracks survive passthrough
- [ ] Favorite, hidden, user album, location and date carried over; shared album not changed
- [ ] iCloud-only original with Optimize Storage: downloads, copy saved, original deleted
- [ ] Declining the delete prompt keeps both and the summary explains it
- [ ] Leaving the app mid-encode: does `BGContinuedProcessingTask` keep the hardware encoder? If not, the retry
      when reopened works
- [ ] Estimate vs actual size on 10 real videos; tune `bitsPerPixel` if they're far apart

## Later

- Catch kept originals too, e.g. by also writing the original's `PHCloudIdentifier` into the copy's label.
- Save the queue so a shrink continues after the app is closed, like Move's saved queue.
- A Storage tab card: "Shrink 12 large videos, save about 9 GB".
