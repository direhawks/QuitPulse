# Release checks

Reviewed 2026-12-30 for [QuitPulse](https://github.com/direhawks/QuitPulse).

- Public repository. The initial template and application changes were checked for private configuration.
- Protected main requires a PR, current branch and Pulse checks from GitHub Actions. No bypass, force pushes or deletion. Merged head branches are automatically deleted.
- Dependency graph, Dependabot alerts and security updates, private vulnerability reporting, Secret Protection and push protection enabled. No automatic dependency merging.
- Hosted macOS and Ubuntu jobs with pinned actions. CodeQL covers Swift, Rust, Python and Actions. Review [checks](https://github.com/direhawks/QuitPulse/pull/1/checks) and [security findings](https://github.com/direhawks/QuitPulse/security) before release.
- Release signing is separate from PR checks. No signing credentials are stored in the repository or its Actions environments. Verify Developer ID, notarization, Sparkle signatures and downloaded assets before distribution.
