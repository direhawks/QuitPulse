# QuitPulse

A menu bar utility for Apple Silicon Macs running macOS 13 or later.

## First use

Open QuitPulse and grant Accessibility access in System Settings. By default, only Preview is selected. Close its last window and QuitPulse will request a normal quit after one second. Opening another window during the delay cancels the request.

Use **Add app** to choose another application. Each submenu offers a delay from 0 to 30 seconds and a Remove action. Immediate mode retains a short safety check. Use Pause to suspend all rules. Launch at login is optional. To restore a hidden icon, open QuitPulse again from Finder.

## Safety and energy use

QuitPulse observes window events for selected apps. It checks the window count again before requesting termination. It never force-quits or dismisses save prompts. Saving remains the responsibility of each application. Avoid adding apps that perform important background work without windows.

Window checks run on a worker thread. The result timer stops when its queue drains. Settings are stored locally. The inherited window and Spaces checks use private macOS interfaces that need testing after OS upgrades.

## Development

This is an unverified development snapshot. On an Apple Silicon Mac with Xcode command line tools and Rust 1.88 or later, run `bash build.sh`. This runs Rust tests and builds an ad hoc signed app in `build/`. Run `python3 -m unittest discover -s tests` for packaging checks.

Sparkle is pinned by checksum. Development builds skip update checks without SPARKLE_PUBLIC_KEY. Release builds require the matching public key, Developer ID signing, notarization and a signed Sparkle update archive with appcast.xml on GitHub Releases. Never commit signing secrets. Complete SETUP.md before publishing.
For each update, increment both bundle versions and match the Cargo version. On a trusted Mac with the matching Sparkle key in Keychain and generate_appcast on PATH, run `bash scripts/package-update.sh` after signing, notarizing and stapling. Test the upgrade from the previous build. Attach the ZIP and appcast.xml together to the public stable vX.Y.Z release. Existing installations check daily or via **Check for updates…**.

## License and credits

QuitPulse is inspired by [SwiftQuit](https://github.com/onebadidea/swiftquit) and [RustQuit](https://github.com/asd123ch/rustquit). It incorporates RustQuit 0.5.3 engine and protection code, copyright © 2026 asd123.ai. Modified on 2026-12-30 for selected-app observation, individual delays, a Swift menu and an in-process Rust bridge. QuitPulse is distributed under the [GNU Affero General Public License v3.0 only](LICENSE).
