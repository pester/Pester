function ConvertTo-OrdinalWildcardRegex {
    # Translates a PowerShell wildcard pattern (* ? [set] and the backtick escape) to a regex, so the
    # match can be done ordinally. -like and -clike use culture-aware comparison that skips characters
    # with no sort weight, such as ESC or U+200B, so "A`e(0B" -like "A(0B" is true.
    # Returns $null when a [ has no closing ], so the caller can let -like report the invalid pattern.
    param (
        [String]$Pattern
    )

    $sb = [System.Text.StringBuilder]::new('^')
    $i = 0
    while ($i -lt $Pattern.Length) {
        $c = $Pattern[$i]
        switch ($c) {
            '*' { $null = $sb.Append('.*') }
            '?' { $null = $sb.Append('.') }
            '`' {
                # backtick escapes the next character, a trailing backtick is taken literally
                if ($i + 1 -lt $Pattern.Length) { $i++ }
                $null = $sb.Append([regex]::Escape([string]$Pattern[$i]))
            }
            '[' {
                $set = [System.Text.StringBuilder]::new('[')
                $j = $i + 1
                if ($j -lt $Pattern.Length -and $Pattern[$j] -eq '^') { $null = $set.Append('^'); $j++ }
                $first = $true
                $closed = $false
                while ($j -lt $Pattern.Length) {
                    $d = $Pattern[$j]
                    if ($d -eq ']' -and -not $first) { $closed = $true; break }
                    if ($d -eq '`' -and $j + 1 -lt $Pattern.Length) { $j++; $d = $Pattern[$j] }
                    if ($d -eq '-' -and -not $first -and $j + 1 -lt $Pattern.Length -and $Pattern[$j + 1] -ne ']') {
                        $null = $set.Append('-')
                    }
                    else {
                        $null = $set.Append(([regex]::Escape([string]$d)).Replace(']', '\]').Replace('-', '\-').Replace('^', '\^'))
                    }
                    $first = $false
                    $j++
                }
                if (-not $closed) { return $null }
                $null = $sb.Append($set.ToString()).Append(']')
                $i = $j
            }
            default { $null = $sb.Append([regex]::Escape([string]$c)) }
        }
        $i++
    }

    $sb.Append('$').ToString()
}

function Test-Like {
    param (
        [String]$Expected,
        $Actual,
        [switch]$CaseSensitive
    )

    $regex = ConvertTo-OrdinalWildcardRegex -Pattern $Expected
    if ($null -eq $regex) {
        # invalid pattern, let -like report it the way it always did
        if (-not $CaseSensitive) {
            return $Actual -like $Expected
        }
        return $Actual -clike $Expected
    }

    # Singleline so that * and ? also match line breaks, like they do in -like
    $options = [System.Text.RegularExpressions.RegexOptions]::Singleline -bor [System.Text.RegularExpressions.RegexOptions]::CultureInvariant
    if (-not $CaseSensitive) {
        $options = $options -bor [System.Text.RegularExpressions.RegexOptions]::IgnoreCase
    }

    [regex]::IsMatch($Actual, $regex, $options)
}

function Should-BeLikeString {
    <#
    .SYNOPSIS
    Asserts that the actual value is like the expected value.

    .DESCRIPTION
    The `Should-BeLikeString` assertion compares the actual value to the expected value using the same wildcards as the `-like` operator (`*`, `?`, `[a-z]` and the backtick escape). Characters are compared ordinally, so control characters such as ESC are compared too, which `-like` does not do. The comparison is case-insensitive by default, but you can make it case-sensitive by using the `-CaseSensitive` switch.

    .PARAMETER Expected
    The expected value.

    .PARAMETER Actual
    The actual value.

    .PARAMETER CaseSensitive
    Indicates that the comparison should be case-sensitive.

    .PARAMETER Because
    The reason why the actual value should be like the expected value.

    .EXAMPLE
    ```powershell
    "hello" | Should-BeLikeString "h*"
    ```

    This assertion will pass, because the actual value is like the expected value.

    .EXAMPLE
    ```powershell
    "hello" | Should-BeLikeString "H*" -CaseSensitive
    ```

    This assertion will fail, because the actual value is not like the expected value.

    .NOTES
    The `Should-BeLikeString` assertion is the opposite of the `Should-NotBeLikeString` assertion.

    Use the `-ErrorAction` parameter to control soft-assertion behavior for this assertion. `-ErrorAction Continue` records the failure and lets the rest of the test run (a soft assertion), while `-ErrorAction Stop` fails the test immediately, for example to guard a precondition before continuing.

    When `-ErrorAction` is not specified, the behavior comes from `Should.ErrorAction` in the configuration, which defaults to `Stop`. See https://pester.dev/docs/assertions/soft-assertions for more about soft assertions.

    .LINK
    https://pester.dev/docs/commands/Should-BeLikeString

    .LINK
    https://pester.dev/docs/assertions
    #>
    [System.Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseProcessBlockForPipelineCommand', '')]
    [CmdletBinding()]
    param (
        [Parameter(Position = 1, ValueFromPipeline = $true)]
        $Actual,
        [Parameter(Position = 0, Mandatory = $true)]
        [String]$Expected,
        [Switch]$CaseSensitive,
        [String]$Because
    )

    $assert = New-ShouldAssertion -Caller $PSCmdlet -Actual $Actual -Buffer $local:Input
    $Actual = $assert.Actual()

    if ($Actual -isnot [string]) {
        throw [ArgumentException]"Actual is expected to be string, to avoid confusing behavior that -like operator exhibits with collections. To assert on collections use Should-Any, Should-All or some other collection assertion."
    }

    $stringsAreAlike = Test-Like -Expected $Expected -Actual $Actual -CaseSensitive:$CaseSensitive -IgnoreWhitespace:$IgnoreWhiteSpace
    if (-not ($stringsAreAlike)) {
        $caseSensitiveMessage = ""
        if ($CaseSensitive) {
            $caseSensitiveMessage = " case sensitively"
        }

        $assert.Fail("Expected the string '$Actual' to$caseSensitiveMessage be like '$Expected',<because> but it did not.", @{ Because = $Because })
    }
}
