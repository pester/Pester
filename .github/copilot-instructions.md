# Copilot instructions for Pester

These instructions apply to all Copilot sessions working in this repository.

## GitHub workflow

- **Milestones:** When an issue is linked to a milestone, add the pull request that
  fixes it to the **same milestone**.
- **When you are nohwnd (the maintainer), don't push to a fork.** Push branches
  directly to the `pester/Pester` repository and open the pull request from there.
  (Other contributors may work from a personal fork as usual.)
- **Target branch:** Open pull requests against `main`.
- **Link the fixed issue in the PR, not in commits.** If a PR resolves an issue,
  reference it with `Fix #<issue_number>` in the **PR description** so the issue
  closes automatically on merge. Do **not** mention the fixed issue in commit
  messages (no `Fix #34:` prefix or similar) — it's unnecessary noise.
- Give every PR a meaningful title and a summary describing the changes.
- **Make changes through a pull request, and never force-push a branch.** Add new
  commits on top instead. We squash-merge, so the commit history inside a PR is
  irrelevant (it becomes a single commit on merge), and plain pushes avoid needless
  merge conflicts.

## Signing AI-authored messages

- End **every** message you post with the robot emoji `🤖` on its own new line as the very
  last line — PR descriptions, PR/issue comments, and commit messages. It marks the message as
  written by an AI and sits below the content without changing its voice.
- The `🤖` is the **single** sign-off. Do not duplicate it, and drop any other AI attribution
  footer: no `Co-authored-by: Claude` (or other AI co-author trailer) and no
  `Generated with Claude Code` / `🤖 Generated with …` line. One robot emoji, nothing else.

## Building

Pester is written in PowerShell and C#. Build from the repository root:

```powershell
# First clone, or whenever the C# code changes (rebuilds assemblies):
.\build.ps1 -Clean

# When only PowerShell code changes:
.\build.ps1
```

> If the assemblies changed and a previous version is already loaded in the session,
> start a new PowerShell session before re-importing the module.

## Source layout

The module is written as many files in `src/` and shipped as one merged `bin/Pester.psm1`. The
`How the source is organized` section in `CONTRIBUTING.md` says how and why. What matters when you
add or move a file:

- **There are no `Public` and `Private` folders, and a file is not one function.** The public
  surface is `FunctionsToExport` in `src/Pester.psd1`, written by hand and grouped by topic. A
  newly exported function goes in that list.
- **The order of the files in the `$script` list in `build.ps1` matters.** Some source files run
  code at the top level and not only define functions, so they are merged after the files they
  use. A file that only defines functions needs no entry, because `src/functions/*` is picked up
  by folder.
- **A file that is dot-sourced on its own declares its prerequisites in a `# PESTER_BUILD` block.**
  `src/Pester.Runtime.ps1` and `src/Format.ps1` do, which is how the P tests load the runtime
  without importing the whole module. Keep the block current when you add a dependency on another
  file.

Do not propose moving `src/` into `Public` and `Private` folders, or splitting the files to one
function each. The layout is deliberate and `CONTRIBUTING.md` says why.

## Testing

Use `test.ps1`, which runs a build and imports required helpers before starting:

```powershell
.\test.ps1 -File <filename>              # run a specific test file
.\test.ps1 -File <filename> -SkipPTests  # skip the P-module (*.ts.ps1) tests
```

There are two kinds of tests:

- `*.ts.ps1` — P tests (unit tests for the runtime and acceptance tests for Pester).
- `*.tests.ps1` — Pester tests for the module's functions.

## Performance and the build analyzer

Pester ships custom PSScriptAnalyzer rules in `Pester.BuildAnalyzerRules/`. These rules
are **not** run by `build.ps1` or `test.ps1`; they only run in the `Code analysis`
workflow (`.github/workflows/code-analysis.yml`) on push and pull requests to `main`.
A green `test.ps1` run therefore does **not** mean the analyzer is happy — check it
locally before pushing:

```powershell
Install-Module PSScriptAnalyzer -Scope CurrentUser   # once
Invoke-ScriptAnalyzer -Path ./src -Recurse -Settings ./.github/workflows/PSScriptAnalyzerSettings.psd1
```

Two custom rules come up most often:

- **`Measure-ObjectCmdlets` — avoid the slow `*-Object` cmdlets in `src/`.** Do not use
  `Foreach-Object`, `Where-Object`, `Select-Object` or `New-Object`; they are slow
  compared to the language and .NET alternatives. Wrapping them as
  `& $SafeCommands['Foreach-Object']` does **not** satisfy the rule — it still fires.
  Use instead:
  - `foreach ($x in $items) { ... }` or a `for` loop instead of `... | Foreach-Object`.
  - the `.Where({ ... })` / `.ForEach({ ... })` array methods, or a `foreach` with `if`,
    instead of `... | Where-Object`.
  - direct member access (`$items.Name`) instead of `... | Select-Object -ExpandProperty`.
  - `[Type]::new(...)` instead of `New-Object Type`.
- **`Measure-SafeCommands` — call external commands through `$SafeCommands`.** Inside the
  module call `& $SafeCommands['Command-Name'] ...` instead of the bare command, so a
  user-defined function or alias cannot shadow it.

When a violation is truly unavoidable, suppress it explicitly next to the code with
`[Diagnostics.CodeAnalysis.SuppressMessageAttribute('Pester.BuildAnalyzerRules\<RuleName>', '<id>', Justification = '...')]`,
matching the existing suppressions in `src/`.

## Documentation

- Documentation is written in Markdown; update it when behavior changes.
- Use fenced code blocks for multi-line examples in comment-based help.

## Releasing

The steps, in order, so they are not reconstructed from the git history each time.

1. **One notes pass per release, in `docs/NEXT-RELEASE.md`.** The comment at the top of that
   file says why the notes are not written per PR. A second pass before the release adds what
   merged since the first one. Example: [#3046](https://github.com/pester/Pester/pull/3046) - *Release notes and branding for 6.3.0*.
2. **Branding is a pull request.** `src/Pester.psd1` carries the version that ships:
   `ModuleVersion`, `PrivateData.PSData.Prerelease`, and `ReleaseNotes` pointing at the tag URL.
   A prerelease sets `Prerelease` to `'rc1'`, a stable release sets it to `''`. Examples:
   [#2843](https://github.com/pester/Pester/pull/2843) - *Branding to 6.0.0*,
   [#2972](https://github.com/pester/Pester/pull/2972) - *Branding to 6.1.0*,
   [#3042](https://github.com/pester/Pester/pull/3042) - *Branding to 6.2.0*, and
   [#2961](https://github.com/pester/Pester/pull/2961) - *Bump prerelease to 6.1.0-rc1*.
3. **The draft release carries the tag name, and publishing it creates the tag.** There is no
   `git tag` push and no API call that tags. The draft is made with the version as its tag name
   and `main` as its target, and its body is `docs/NEXT-RELEASE.md` copied as it is, because
   HTML comments do not render. Branding has to be merged before publishing: the tag lands on
   the target commit, and that commit's manifest is what gets packaged.
   A draft whose tag does not exist yet can come back with `tag_name` set to an
   `untagged-<sha>` placeholder while the release name still reads the version, so read
   `tag_name` back after editing a draft through the API.
4. **The PowerShell Gallery push is a separate manual step.** `azure-pipelines-publish.yml` has
   `trigger: none`, so it is started by hand in Azure DevOps. `publish/release.ps1` reads the
   version from `src/Pester.psd1`, not from the tag, and pushes to the PowerShell Gallery, NuGet
   and Chocolatey. Publishing the GitHub release only creates the tag.
5. **The notes become the release body, and the file is cleared when the next version is
   branded.** Copy `docs/NEXT-RELEASE.md` from its `# Pester X.Y.Z` heading down, and leave the
   HTML comment at the top of the file behind. The comment does not render on the release page,
   but it is still in the body, where the API, the edit view and the notification email show it.
   `docs/NEXT-RELEASE.md` stays as it is after the release, and the branding pull
   request for the next version is what clears it and starts the next line's notes.
   `docs/CHANGELOG.md` is frozen at 5.x and says that newer releases are tracked only in GitHub
   releases, so there is no changelog step. Generated documentation, such as the command reference
   and the configuration tables, is regenerated in its own pull request after the release, never
   bundled with the notes.
6. **The migration skills are synced downstream after a stable release.** `skills/` in this
   repository is the canonical copy (see "Skills" below). After a stable release, open one pull
   request per downstream repository carrying everything the skills gained since the previous
   release, and say which Pester version the copy mirrors. Today that is
   [github/awesome-copilot](https://github.com/github/awesome-copilot), under its own `skills/`
   path, where the folders are a straight copy. One sync per release, not one per change: the
   downstream repositories are mirrors, and a reviewer there should see one coherent update rather
   than a stream of edits. A correction that makes the skill wrong in the meantime, rather than
   merely incomplete, is the exception and goes downstream when it is made.

## Skills

`skills/` holds the agent skills this project owns, as plain Markdown: a `SKILL.md` with the
`name` and `description` front matter, and the long material in `references/`.

- `skills/pester-migration` migrates a suite from one major version to the next, v3 to v4, v4 to
  v5 and v5 to v6, and carries the verification method that proves a migration did not lose tests.
- `skills/pester-should-migration` maps the classic `Should -Be` assertions to the `Should-Be`
  family.

Read `skills/pester-migration/SKILL.md` before answering a question about upgrading a suite, or
before editing somebody's `*.Tests.ps1` files to run on a newer Pester. The references are
symptom-driven: match the error to the section rather than reading all of them.

Keep each claim in these files tied to something measured, and say where it was measured. They are
copied into other repositories, where nobody can check them against this source tree.
