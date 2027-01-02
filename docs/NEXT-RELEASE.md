<!--
  Release notes for the version in development.

  Written in one pass, before a release goes out. Not from every PR.

  Editing this file in every PR means every PR appends to the same list under the same
  anchor, so they conflict with each other even when the entries have nothing to do with
  one another. Each conflict costs a merge commit and a full CI run, and the same text
  gets reviewed again in every PR that happened to touch the file.

  One pass also keeps the original goal, which is that there is one set of notes to read
  and approve. The pass before the next prerelease only adds what merged since the last
  one, so it stays a small diff to review.

  Write the pass from the PRs merged since the last release. Their descriptions carry the
  reasoning, so this is not reconstructing anything from raw commit messages.

  The file is copied into the GitHub release body from the heading down. This comment stays
  behind. It does not render on the release page, but it is still in the body, where the API,
  the edit view and the notification email show it, and 6.2.0 and 6.3.0 shipped with it before
  anyone noticed.

  When the stable release ships the notes are copied one last time, and the branding pull
  request for the next version is what empties the file.

  Do not hand-wrap the prose. GitHub renders a release body with hard line breaks, so every
  wrap point in a paragraph shows up as a line break in the release. One line per paragraph
  and one line per list item. Code blocks and tables are not affected.

  Anchors are prefixed with the release line (6.3.0-...) so they stay valid across the
  prereleases and do not collide with other releases on the /releases page.
-->

# Pester 6.3.1

> 🙋 Want to share feedback or report a bug? Open an [issue](https://github.com/pester/Pester/issues/new/choose) or start a [discussion](https://github.com/pester/Pester/discussions).

- [Potentially breaking changes](#6.3.1-potentially-breaking-changes)
- [Fixes](#6.3.1-fixes)
- [Thank you](#6.3.1-thank-you)
- [Questions?](#6.3.1-questions)

## <a id="6.3.1-potentially-breaking-changes"></a>Potentially breaking changes

`Should-BeString` and `Should-NotBeString` compare strings character by character. They used `-eq` and `-ceq`, which compare with invariant culture rules, and on .NET 5 and later those skip characters that carry no sort weight, such as ESC, NUL, the zero-width space and the soft hyphen. `"a$([char]27)b" -ceq "ab"` is `$true`, so the assertion passed on two strings that are not the same. A test that relied on that does not pass any more.

The failure message of `Should-NotBeString` escapes control characters, so a raw ESC in a value cannot change the state of the terminal.

## <a id="6.3.1-fixes"></a>Fixes

- `Pester.psm1` is built with a UTF-8 BOM, so its Authenticode signature verifies on any machine. The file had no BOM and contains non-ASCII characters, and Authenticode decodes a script file that has no BOM using the ANSI code page of the machine that runs the check, so `Get-AuthenticodeSignature` reported `HashMismatch` wherever that code page differed from the one used when signing. The released files are unchanged, only the signature check failed.
- Code coverage keeps a covered file that is not under the report root, instead of dropping it.
- Code coverage handles a wildcard path that matches no file.
- The JaCoCo and Cobertura reports name a class method by its own class.
- A name that looks like a template, such as `<w:p>` or `</w:p>`, is kept as written.
- A mock failure says that the module name was inferred, not specified.

**Full Changelog**: https://github.com/pester/Pester/compare/6.3.0...6.3.1

## <a id="6.3.1-thank-you"></a>Thank you

Thank you to everyone who filed issues and sent fixes.

@dirtyvanity for the ordinal string comparison, the report class names and the templates, and @NginxL for the coverage wildcards.

@gutx3718lc-jpg for the Authenticode report, with the verification matrix and the hashes that made it quick to confirm.

## <a id="6.3.1-questions"></a>Questions?

Open an [issue](https://github.com/pester/Pester/issues/new/choose) or start a [discussion](https://github.com/pester/Pester/discussions).
