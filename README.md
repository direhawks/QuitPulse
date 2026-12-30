# QuitPulse 0.2.7

A menu bar utility for Apple Silicon Macs running macOS 13 or later.

<img src="https://github.com/direhawks/quitpulse/releases/latest/download/overview.png" width="490" alt="QuitPulse AutoClean panel with sample folders">

Download the [latest ZIP](https://github.com/direhawks/quitpulse/releases/latest), unzip it and move QuitPulse to Applications. The app is ad hoc signed and not notarized.

QuitPulse checks daily and offers **Check for updates…** in Settings. It verifies the prebuilt ZIP against the successful GitHub Actions run before replacing the app. No local build or GitHub login is needed. macOS may ask for Accessibility access again.

## First use

Use **Apps → Allow Accessibility…** to grant access to the installed copy. Startup checks silently. A red warning means monitoring is blocked. After approval, monitoring resumes automatically unless paused. Open the menu for an immediate check. AutoClean runs independently. Ad hoc signatures change between builds, so macOS may require approval again after updates. By default, only Preview is selected. Close its last window and QuitPulse will request a normal quit after one second. Opening another window during the delay cancels the request.

Use **Apps → Add app…** to choose another application. Each row offers a delay from 0 to 30 seconds and a Remove action. Immediate mode retains a short safety check. Pause app quitting independently of AutoClean. Overview shows current status. History lists the last 50 cleanup checks. **Clear** removes only those entries. Launch at login is optional. To restore a hidden icon, open QuitPulse again from Finder.

## AutoClean

Choose **AutoClean → Add folder…**, select a folder in your home directory, choose 15 or 30 minutes or 1, 6, 12 or 24 hours and enable it. Enabling a rule also starts AutoClean. The master switch pauses all cleanup independently of app quitting. Checks resume after sleep. Only visible, directly contained regular files you own are eligible. Recent edits, metadata changes and additions restart the minimum age. Subfolders, links and common incomplete downloads are skipped.

Cloud subfolders in iCloud Drive and macOS CloudStorage (Dropbox, OneDrive and Google Drive) are supported. Provider roots and other Library folders stay protected. Online-only placeholders are skipped. Removing local cloud files also removes them from synced devices.

Folder cleanup moves files to Trash. Optional **Trash** cleanup permanently deletes eligible files from your local home Trash, including files placed there manually. After confirmation, older files may be deleted on the first check. QuitPulse uses the date added to Trash when valid, falling back to first observation. Recent changes and previously recorded waiting periods remain protected.

History counts visible entries, including skipped items. Finder may combine several Trash locations. QuitPulse also checks the iCloud Drive Trash when exposed locally. **Include iCloud Trash** requires separate confirmation and allows permanent deletion across devices only for verified, current local copies. Offline placeholders are skipped without requesting downloads. Additional mounted local volumes are excluded unless individually approved. Manual checks respect the same limits. Allow macOS access if requested. History estimates freed space from allocated blocks, which may differ from actual free space.

**AutoClean → Trash → Scan Trash** compares visible entries in local and iCloud Trash and system-reported Trash directories on mounted local volumes with Finder’s combined view. Allow Automation for Finder to see its counts and a five-name preview. Paths are matched locally, with no file content reads or download requests. Results stay in memory until dismissed or replaced. Scans never expand deletion scope or start age tracking. Scheduled cleanup resumes afterward.

With Trash enabled, use **Scan Trash** and confirm **Volume Trash** for the specific location you want to clean. Only the approved path and directory identity are saved. Each cleanup checks macOS Trash locations again, skips missing or replaced folders and reuses the verified directory handle for the pass. Finder is never queried by scheduled checks. Recognized iCloud items still require **Include iCloud Trash**. Disabling and re-enabling Trash clears volume approvals.

Use **AutoClean → Trash → Check access…** to test access without deleting anything. If blocked, check the installed copy in Privacy & Security, then restart QuitPulse and retest. Prefer Trash-only access if available. Full Disk Access extends to all files.

## Safety and energy use

QuitPulse observes window events for selected apps. It checks the window count again before requesting termination. It never force-quits or dismisses save prompts. Saving remains the responsibility of each application. Avoid adding apps that perform important background work without windows.

Window checks run on a worker thread. The result timer stops when its queue drains. Settings are stored locally. The inherited window and Spaces checks use private macOS interfaces that need testing after OS upgrades.

## Development
Run `bash build.sh` with Xcode Command Line Tools and Rust on Apple Silicon. Use `PREVIEW=1 bash build.sh` to capture a sample menu. See [release history](https://github.com/direhawks/quitpulse/releases).


## License and credits

QuitPulse is inspired by [SwiftQuit](https://github.com/onebadidea/swiftquit) and [RustQuit](https://github.com/asd123ch/rustquit). It incorporates RustQuit 0.5.3 engine and protection code, copyright © 2026 asd123.ai. Modified on 2026-12-30 for selected-app observation, individual delays, a Swift menu and an in-process Rust bridge. QuitPulse is distributed under the [GNU Affero General Public License v3.0 only](LICENSE).
