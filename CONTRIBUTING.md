# Contributing to Mesa Plus

This is a public fork. Share [MightyPotato22/mesa-plus](https://github.com/MightyPotato22/mesa-plus) with a collaborator. They can fork it and submit a pull request using their own GitHub account and AI assistant. A maintainer can optionally invite a trusted GitHub username under Settings → Collaborators. Never share passwords, API keys, session files or signing keys. No private chat history is needed.

## Start a task

1. Read [AGENTS.md](AGENTS.md) and the [roadmap](docs/ROADMAP.md). Check [open PRs](https://github.com/MightyPotato22/mesa-plus/pulls) for claimed IDs. Issues may be disabled on a fork. Coordinate ownership before editing shared files.
2. Clone your own fork. If you have write access, you can clone Mesa Plus directly. Use a fresh branch per task. The following example assumes a personal fork and MP-01.

   ```bash
   git clone https://github.com/YOUR-LOGIN/mesa-plus.git
   cd mesa-plus
   git remote add plus https://github.com/MightyPotato22/mesa-plus.git
   git fetch plus
   git switch -c mp-01/identity-fixtures plus/main
   ```

3. Follow [BUILD.md](docs/BUILD.md). Keep changes small. Test only with synthetic messages and fake contacts. Never put real device logs, API responses, accounts, databases, private notifications or credentials in a public issue, PR or AI conversation.
4. Review the diff, stage specific paths and commit. Push the topic branch to your fork. Open a draft PR **against MightyPotato22/mesa-plus → main** and include the task ID. GitHub may default to lemuxon/mesa. Verify the base before submitting. Maintainers may need to approve CI for outside contributors.
5. Fill in the [PR template](.github/pull_request_template.md), include passing and skipped checks, and ask another person to review permissions, identity or schema changes. Run builds from trusted revisions only. Treat PR artifacts as untrusted. Do not grant notification access to an unreviewed APK.

## Starter prompt for an AI assistant

> Work in MightyPotato22/mesa-plus. Read AGENTS.md, CONTRIBUTING.md and docs/ROADMAP.md, then inspect the affected files and open PRs. Take MP-01 if unclaimed. Use a new branch, synthetic data and a minimal test-only diff. Do not change runtime behavior. Run relevant checks in docs/BUILD.md and report exact outcomes, skipped checks, changed files and the next step. Do not publish, merge or access private data.

A second contributor can replace MP-01 with MP-04 and request the pure consent policy plus tests. The scope and acceptance criteria live in the roadmap. Keep workflow changes separate from product behavior when practical.

## Review checklist

- Keep Flutter channel names, Kotlin handlers, Dart models, localization keys and Android resources consistent. Check both RTL and LTR for UI changes.
- Explain any new permission, exported component, external request, background job, retention change or additional dependency. Include opt-out behavior, license and failure modes.
- Test duplicate arrival in both orders, same-name contacts, profile separation, restart, permission loss and denied conversations where applicable. No automatic replies on replays.
- Update the support table only when evidence changes. Preserve [upstream attribution](LICENSE). For upstream sync, fetch lemuxon/mesa separately, review changes on a branch and rerun checks. Never overwrite the fork's main branch.
