---
name: aws-sso-wsl
description: Log in to AWS with IAM Identity Center (SSO) from WSL by opening the Windows browser (Vivaldi by default), then use the profile without ever handling raw keys. Use when an aws command fails with NoCredentials/ExpiredToken, when the user asks to log in to AWS, or before any task that needs AWS access from this WSL machine.
---

# AWS SSO login from WSL

Exported keys (`export AWS_ACCESS_KEY_ID=...`) do not reach Claude's shell, and pasting keys into the
conversation leaves them in the transcript. Log in through SSO instead: the token lands in
`~/.aws/sso/cache`, which every shell (Claude's included) reads.

## Steps

1. Check first: `aws sts get-caller-identity --profile <profile> --query Arn --output text`.
   Works → skip the login.
2. Pick the profile: the user's `AWS_PROFILE`, the one they name, or the only SSO profile in
   `~/.aws/config` (`aws configure list-profiles`). Several and none named → ask which one.
3. Tell the user, in one line, that a browser tab will open for them to approve. Then run, in the
   background (it blocks until they approve), with a timeout of a few minutes:
   `bash ~/.claude/skills/aws-sso-wsl/scripts/sso-login.sh <profile>`
   It sets `BROWSER` to `scripts/open-browser.sh`, which opens the URL in Windows Vivaldi
   (override with `WIN_BROWSER_EXE=/mnt/c/.../browser.exe`), falling back to `wslview` and
   `cmd.exe /c start`.
4. Hangs or the page says the callback failed (the 127.0.0.1 redirect did not reach WSL) → stop it
   and rerun with `--device-code`. The CLI then prints a URL and a short code; give both to the user.
5. Confirm with `aws sts get-caller-identity`, then pass `--profile <profile>` (or set
   `AWS_PROFILE` in the same command) on every aws call. Each Bash call is a fresh shell, so
   repeat it per command.

## Rules

- Never print, echo, log or write secrets, session tokens or the SSO cache contents. Show only the
  role ARN, with the account id masked when sharing it outside the user's terminal.
- Never copy credentials out of a password manager or the browser. The user approves the login;
  Claude only runs the CLI.
- Token expired mid-task (`ExpiredToken`, `UnauthorizedSSOTokenError`) → run the login again.
- `aws login` (console credentials) is a different command; this skill uses `aws sso login`.
