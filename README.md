# gh-license-scan

Scan all repositories for a GitHub user or org and report any files whose basename matches `license*` (case-insensitive). Optionally add a `LICENSE.md` file to repos that don’t have a license file.

This is a small Bash script that uses the GitHub CLI to:
- List repositories for a given user/organization.
- Search the default branch tree for files like `LICENSE`, `LICENSE.txt`, `LICENSE.md`, etc. (any basename starting with `license`, case-insensitive, anywhere in the repo).
- Optionally add a `LICENSE.md` file (with your provided content) to repos that lack any `license*` file.

Note: The script writes `LICENSE.md` (not `LICENSE`) when adding a file.


## Requirements

- Bash (macOS or Linux; also works in Git Bash/WSL on Windows)
- GitHub CLI (`gh`)
- `jq`
- `base64` (GNU or BSD)
- Network access to `api.github.com`

Authentication and permissions:
- Run `gh auth login` before use.
- To add a license file, your token/user must have push permissions on the target repos.
  - For public repos, `public_repo` scope is sufficient.
  - For private repos, `repo` scope is required.


## Installation

- Clone this repo or copy the script into your PATH:
  ```
  curl -o gh-license-scan.sh https://raw.githubusercontent.com/<your-user>/<your-repo>/main/gh-license-scan.sh
  chmod +x gh-license-scan.sh
  ```
- Verify prerequisites:
  ```
  gh --version
  jq --version
  base64 --help
  ```


## Usage

```
gh-license-scan.sh USERNAME [--add /path/to/LICENSE] [--limit N] [--skip-forks] [--include-archived]
```

Examples:
```
# List license files across all repos for a user/org
gh-license-scan.sh octocat

# Scan and add a LICENSE.md to repos that have no license* file
gh-license-scan.sh my-username --add ./LICENSE

# Scan up to 200 repos, skipping forks
gh-license-scan.sh orgname --limit 200 --skip-forks

# Include archived repositories in the scan
gh-license-scan.sh orgname --include-archived
```

Options:
- `--add PATH`: Adds a LICENSE.md file at the repository root of the default branch for repos that have no existing license* file. PATH is the local file whose contents will be committed.
- `--limit N` or `-L N`: Maximum number of repositories to fetch (default: 1000).
- `--skip-forks`: Skip forked repositories.
- `--include-archived`: Include archived repositories.
- `-h`, `--help`: Show usage.

Exit codes:
- `0` on success
- `1` on most errors (missing deps, bad args, API failures, etc.)


## What it does exactly

- Lists repos with `gh repo list USERNAME --json nameWithOwner,defaultBranchRef,isArchived,isFork`
- For each repo (respecting forks/archived flags and limit), fetches the full default branch tree:
  - `GET repos/:owner/:repo/git/trees/:default_branch?recursive=1`
- Matches any file path whose basename satisfies `/^license[^/]*$/i`.
- Prints all matches per repo. If none are found and `--add` was provided:
  - `PUT repos/:owner/:repo/contents/LICENSE.md` with your file content (base64-encoded), on the default branch, commit message `Add license`.
  - Will not overwrite if `LICENSE.md` already exists (GitHub API will return an error, which is reported as `Failed to add LICENSE`).

Note about file name:
- When adding, this script writes `LICENSE.md` (not `LICENSE`). If you prefer plain `LICENSE`, change the endpoint path in the script from `contents/LICENSE.md` to `contents/LICENSE`.


## Output example

```
Scanning up to 200 repositories for user: orgname

orgname/repo-a:
  LICENSE
  docs/LICENSE.txt

orgname/repo-b: NO LICENSE FILES FOUND
  Added LICENSE.md on branch main

orgname/repo-c: archived (skipped)
orgname/repo-d: fork (skipped)
```


## Platform notes

- `base64` flags differ across platforms. The script detects GNU vs BSD `base64` and uses:
  - GNU: `base64 -w 0`
  - BSD/macOS: `base64 | tr -d '\n'`
- Works on macOS, Linux, and Windows via WSL or Git Bash (with the above dependencies installed).


## Limitations and tips

- Default branch only: The scan inspects the default branch tree; other branches aren’t searched.
- Very large repos: The Git Trees API may return truncated results for very large repositories. In those rare cases, license files beyond the truncation may be missed.
- Rate limits: Large orgs may hit GitHub API rate limits. Re-run later or reduce `--limit`.
- Permissions: `Resource not accessible by integration` or `Requires authentication` usually indicates insufficient scopes or not being authenticated via `gh auth login`.
- Safety: The script only writes when `--add` is provided. It won’t overwrite existing files. It commits as the currently authenticated gh user.


## Development

- The matching rule is case-insensitive on the basename: it matches paths where the final path segment starts with license (e.g., `LICENSE`, `license.txt`, `subdir/License.md`).
- Commit message is `Add license`; change it in the script if you prefer a custom message.


## Contributing

Issues and pull requests are welcome. Please open an issue for feature requests or bug reports.
