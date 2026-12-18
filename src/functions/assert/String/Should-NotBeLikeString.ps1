function Test-NotLike {
    param (
        [String]$Expected,
        $Actual,
        [switch]$CaseSensitive
    )

    -not (Test-Like -Expected $Expected -Actual $Actual -CaseSensitive:$CaseSensitive)
}

function Get-NotLikeDefaultFailureMessage ([String]$Expected, $Actual, [switch]$CaseSensitive) {
    $caseSensitiveMessage = ""
    if ($CaseSensitive) {
        $caseSensitiveMessage = " case sensitively"
    }
    "Expected the string '$Actual' to$caseSensitiveMessage not match '$Expected' but it matched it."
}

function Should-NotBeLikeString {
    <#
    .SYNOPSIS
    Asserts that the actual value is not like the expected value.

    .DESCRIPTION
    The `Should-NotBeLikeString` assertion compares the actual value to the expected value using the same wildcards as the `-notlike` operator (`*`, `?`, `[a-z]` and the backtick escape). Characters are compared ordinally, so control characters such as ESC are compared too, which `-notlike` does not do. The comparison is case-insensitive by default, but you can make it case-sensitive by using the `-CaseSensitive` switch.

    .PARAMETER Expected
    The expected value.

    .PARAMETER Actual
    The actual value.

    .PARAMETER CaseSensitive
    Indicates that the comparison should be case-sensitive.

    .PARAMETER Because
    The reason why the actual value should not be like the expected value.

    .EXAMPLE
    ```powershell
    "hello" | Should-NotBeLikeString "H*"
    ```

    This assertion will pass, because the actual value is not like the expected value.

    .EXAMPLE
    ```powershell
    "hello" | Should-NotBeLikeString "h*" -CaseSensitive
    ```

    This assertion will fail, because the actual value is like the expected value.

    .NOTES
    The `Should-NotBeLikeString` assertion is the opposite of the `Should-BeLikeString` assertion.

    Use the `-ErrorAction` parameter to control soft-assertion behavior for this assertion. `-ErrorAction Continue` records the failure and lets the rest of the test run (a soft assertion), while `-ErrorAction Stop` fails the test immediately, for example to guard a precondition before continuing.

    When `-ErrorAction` is not specified, the behavior comes from `Should.ErrorAction` in the configuration, which defaults to `Stop`. See https://pester.dev/docs/assertions/soft-assertions for more about soft assertions.

    .LINK
    https://pester.dev/docs/commands/Should-NotBeLikeString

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

    $stringsAreANotLike = Test-NotLike -Expected $Expected -Actual $Actual -CaseSensitive:$CaseSensitive -IgnoreWhitespace:$IgnoreWhiteSpace
    if (-not ($stringsAreANotLike)) {
        if (-not $CustomMessage) {
            $formattedMessage = Get-NotLikeDefaultFailureMessage -Expected $Expected -Actual $Actual -CaseSensitive:$CaseSensitive
        }
        else {
            $formattedMessage = Get-CustomFailureMessage -Expected $Expected -Actual $Actual -Because $Because -CaseSensitive:$CaseSensitive
        }

        $assert.Fail($formattedMessage, @{ Expected = $Expected; Actual = $Actual; Because = $Because })
    }
}
