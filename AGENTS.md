# AGENTS.md - Rules for this repository

Read and follow these rules for every change in this repository.

## Identity and credentials

- Only the GitHub account `mr-nicky-dev` is allowed.
- Use this git identity for every commit:
  - Name: `mr-nicky-dev`
  - Email: `210649914+mr-nicky-dev@users.noreply.github.com`
- Do not use, add, or store credentials of any other account, user, bot, or tool.
- Do not commit tokens, passwords, private keys, cookies, or personal credentials.
- Do not add trailers or co-authors that are not `mr-nicky-dev`.
- Never write `Co-Authored-By`, `Generated with`, `Codebuff`, `codebuff-team`, or any other AI/tool identity in commits, messages, files, or documentation.
- Commit messages must not contain attribution to any tool or account other than `mr-nicky-dev`.

## Start of work

- At the start of every session or task in this repository, check that the
  `gh` CLI is installed (`gh --version`).
- If `gh` is not installed, install it automatically without asking.
  Kali does not ship `gh` in its repos, so add the official GitHub CLI repo:
  ```bash
  sudo mkdir -p -m 755 /etc/apt/keyrings
  curl -fsSL https://cli.github.com/packages/githubcli-archive-keyring.gpg \
    | sudo tee /etc/apt/keyrings/githubcli-archive-keyring.gpg > /dev/null
  sudo chmod go+r /etc/apt/keyrings/githubcli-archive-keyring.gpg
  echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/githubcli-archive-keyring.gpg] https://cli.github.com/packages stable main" \
    | sudo tee /etc/apt/sources.list.d/github-cli.list > /dev/null
  sudo apt-get update && sudo apt-get install -y gh
  ```
  On other distros use their package manager.
- Check the login state with `gh auth status`. If not logged in, run
  `gh auth login` and log in as `mr-nicky-dev` only.
- Confirm the active account is `mr-nicky-dev`. If login as another account
  is active, stop and report it to the user before any git work. Do not
  store or add credentials for another account.

## Push workflow

- After each update, commit and push to `origin main` as `mr-nicky-dev`.
- Use the existing `gh` login (`gh auth git-credential`). Do not create other credential files.
- Before pushing, check the staged diff for secrets and for any identity text other than `mr-nicky-dev`.

## Scope

- Never run the Android APK through an emulator or full emulation on Linux.
- Document what was tested and what was not tested.