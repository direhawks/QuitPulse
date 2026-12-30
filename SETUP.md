# Repository activation record

Complete this file in each new project. Record the date, evidence links and any unavailable features before the first release. Never paste tokens or private configuration.

- [ ] Private/public visibility confirmed with owner. No private data in history.
- [ ] Protect main. Require PRs and Pulse checks from GitHub Actions on an up-to-date branch. Disallow force pushes, deletions and bypasses including administrators. Add required app checks as they become available.
- [ ] Use hosted runners for all public PRs. Default workflow token read-only. No automatic dependency merges. Delete merged branches automatically.
- [ ] Enable Dependency Graph, Dependabot alerts and security updates. Add relevant package ecosystems and confirm the first scan.
- [ ] Enable Secret Protection, push protection and private vulnerability reporting where supported. Document an alternative private channel for unsupported projects.
- [ ] Verify CodeQL coverage for the project languages, check the Security tab for findings and document plan limitations. Add scope-specific tests and verify release assets.
- [ ] Confirm the first successful checks and document remaining risks with the owner before publication.

A successful workflow alone cannot confirm the settings above.

