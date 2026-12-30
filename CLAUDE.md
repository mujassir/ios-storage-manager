@AGENTS.md

## Build numbers

The build number always goes up by 1 for every App Store Connect upload. Never restart it at 1 for a new version.

- **Next build: 22**
- Last upload: 1.4.5 (1), 30 December 2026. Offload had 21 uploads by then (20 completed, 1 failed).
- Before uploading, set `CURRENT_PROJECT_VERSION` in `project.yml` to the next build number, and regenerate the Xcode project.
- After uploading, update "Next build" and "Last upload" here. A failed upload also uses up its number.
