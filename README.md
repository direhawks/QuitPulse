# Pulse project template

Choose **Use this template → Create a new repository**. Keep the new project private until its first security review. Replace this introduction with a short description, installation instructions and an anonymous screenshot.

## First setup

1. Check **Actions** and run `python3 -m unittest discover -s tests -v` locally. Add feature tests in `tests/test_*.py` or `tests/*.test.mjs`. For other stacks, add the native tests to the Pulse checks job.
2. GitHub copies files. Configure repository settings separately using [the setup checklist](SETUP.md). Require **Pulse checks** on main.
3. Review Dependabot PRs manually. Add entries for each new package manager. CodeQL scans workflows and Python on public projects. Set the repository variable PULSE_CODEQL to true for eligible private projects. Add JavaScript or Swift when the project uses them.
4. Before a release, run `python3 scripts/verify_release.py PATH_TO_TESTED_FILE PATH_TO_DOWNLOADED_FILE` for every asset. It fails on empty or different files. This template never publishes by itself.

## Test fixtures

Use fictional entities. Keep credentials, local dashboards, screenshots of real homes and generated packages out of Git.
