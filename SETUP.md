# Release checks

Reviewed 2026-12-30 for [QuitPulse](https://github.com/direhawks/quitpulse).

- Public repository. The initial template and application changes were checked for private configuration.
- Protected main requires a PR, current branch and Pulse checks from GitHub Actions. No bypass, force pushes or deletion. Merged head branches are automatically deleted.
- Dependency graph, Dependabot alerts and security updates, private vulnerability reporting, Secret Protection and push protection enabled. No automatic dependency merging.
- Hosted macOS and Ubuntu jobs with pinned actions. CodeQL covers Swift, Rust, Python and Actions. Review [checks](https://github.com/direhawks/quitpulse/pull/1/checks) and [security findings](https://github.com/direhawks/quitpulse/security) before release.
- Release ZIPs use ad hoc signing. After checks pass, merge the approved release PR with a merge commit titled `Release QuitPulse X.Y.Z [publish]`. The workflow captures the menu, verifies downloads and keeps the two newest ZIPs without removing releases or tags.
