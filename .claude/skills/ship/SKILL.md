---
name: ship
description: Lint, run the full Pester suite, then commit, push the current branch and open a PR with a change summary and test results. Use when the user says "ship", "ship it", or asks to commit-push-and-PR the current work.
---

# Ship the current branch

Run each step in order. **If any step fails, stop**: show the failing output and don't commit, push or open a PR.
Use the PowerShell tool, from the repo root.

## 1. Preconditions

- `git branch --show-current`. If it's `main`, stop and ask the user for a branch name. Never ship from `main`.
- `git status --short`. If nothing is changed or staged, and the branch has no commits ahead of `origin/main`, stop: there's nothing to ship.
- Check the changes for anything that shouldn't be committed (`.env*`, keys, runtime logs, `*.local.psd1`). If you find any, stop and ask.

## 2. Lint (pwsh, same as CI)

```powershell
Import-Module PSScriptAnalyzer -RequiredVersion 1.25.0
$errors = @(Invoke-ScriptAnalyzer -Path . -Recurse -Severity Error)
$warnings = @(Invoke-ScriptAnalyzer -Path . -Recurse -Severity Warning)
"Lint: $($errors.Count) errors, $($warnings.Count) warnings"
$errors | Format-Table ScriptName, Line, RuleName, Message -AutoSize -Wrap
```
Stop if `$errors.Count -gt 0`. Warnings are reported but don't block. Note it if the warning count went up from the baseline in CLAUDE.md.

## 3. Full test suite (Windows PowerShell 5.1 + Pester 3.4, same as CI)

```powershell
& "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -Command "Import-Module Pester -RequiredVersion 3.4.0 -Force; Invoke-Pester -Path .\tests -EnableExit"
"exit $LASTEXITCODE"
```
- Stop if the exit code isn't 0. Keep the `Passed: / Failed: / Skipped:` line for the PR body.
- Takes about 1–2 minutes. UI suites use the real desktop, so don't run anything else in parallel.

## 4. Commit

- Stage only the files that belong to this change: `git add <paths>`. Don't use `git add -A` blindly.
- Write a clear message: an imperative subject of 72 characters or less, then a body saying what changed and why.
- If the change is user-facing, check that `CHANGELOG.md` has an entry under `## Unreleased`. If it doesn't, add one before committing.
- End the message with any attribution lines the session requires.

## 5. Push

```powershell
git push -u origin (git branch --show-current)
```
Never force-push. If the push is rejected, stop and tell the user.

## 6. Open the PR

Write the body to a temp file, then run `gh pr create --base main --title "<subject>" --body-file <file>`. The body:

```markdown
## Summary
- <what changed and why, 2–5 bullets>

## Test results
- Lint (PSScriptAnalyzer 1.25.0): <N> errors, <M> warnings
- Pester 3.4 (Windows PowerShell 5.1): Passed: X Failed: 0 Skipped: 0
- Not run: <e.g. tests\Intelligence.Live.Checks.ps1 (needs Ollama)>, or "none"
```
End with any PR attribution lines the session requires. If a PR already exists for the branch (`gh pr view`), don't create a new one: report its URL. Finish by giving the user the PR URL.
