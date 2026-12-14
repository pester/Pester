Set-StrictMode -Version Latest

Describe "Should-Throw" {
    It "Passes when exception is thrown" {
        { throw } | Should-Throw
    }

    It "Fails when no exception is thrown" {
        { { } | Should-Throw } | Verify-AssertionFailed
    }

    It "Passes when non-terminating exception is thrown" {
        { Write-Error "fail!" } | Should-Throw
    }

    It "Fails when non-terminating exception is thrown and -AllowNonTerminatingError switch is specified" {
        { { Write-Error "fail!" } | Should-Throw -AllowNonTerminatingError } | Verify-AssertionFailed
    }

    It "Ignores a non-terminating error and reports the terminating one when -AllowNonTerminatingError is specified" {
        $err = { Write-Error "ignored"; throw "real" } | Should-Throw -AllowNonTerminatingError
        # The ignored error used to come back next to the reported one, because the redirect sat
        # on the assignment and the error escaped it into the assertion's own output (#3092).
        @($err).Count | Verify-Equal 1
        $err.Exception.Message | Verify-Equal "real"
    }

    It "Lets the script block run past a non-terminating error when -AllowNonTerminatingError is specified" {
        # A hashtable, because the script block is invoked in its own scope and an assignment
        # to a plain variable there does not reach this one.
        $state = @{ Reached = $false }
        $null = { Write-Error "ignored"; $state.Reached = $true; throw "real" } | Should-Throw -AllowNonTerminatingError
        $state.Reached | Verify-True
    }

    It "Stops the script block on a non-terminating error when -AllowNonTerminatingError is not specified" {
        $state = @{ Reached = $false }
        $null = { Write-Error "fail!"; $state.Reached = $true } | Should-Throw
        $state.Reached | Verify-False
    }

    It 'Supports positional ExceptionMessage, FullyQualifiedErrorId and ExceptionType, with Because named' {
        { Write-Error -Message 'MockErrorMessage' -ErrorId 'MockErrorId' -Category 'InvalidOperation' -TargetObject 'MockTargetObject' -ErrorAction 'Stop' } |
            Should-Throw 'MockErrorMessage' 'MockErrorId' ([Microsoft.PowerShell.Commands.WriteErrorException]) -Because 'MockBecauseString'
    }

    It 'Because is named-only and cannot be bound positionally' {
        # Passing a fourth positional argument used to bind to Because. Now that Because
        # is named-only there is no positional parameter for it, so binding fails. (#2932)
        $ex = { { throw } | Should-Throw 'MockErrorMessage' 'MockErrorId' ([Microsoft.PowerShell.Commands.WriteErrorException]) 'MockBecauseString' } | Verify-Throw
        $ex.Exception.Message | Verify-Like '*positional parameter*'
    }

    It 'Throws when provided unbound scriptblock' {
        # Unbound scriptblocks would execute in Pester's internal module state
        $ex = { ([scriptblock]::Create('')) | Should-Throw } | Verify-Throw
        $ex.Exception.Message | Verify-Like 'Unbound scriptblock*'
    }

    Context "Filtering with exception type" {
        It "Passes when exception has the expected type" {
            { throw [ArgumentException]"A is null!" } | Should-Throw -ExceptionType ([ArgumentException])
        }

        It "Passes when exception has type that inherits from the expected type" {
            { throw [ArgumentNullException]"A is null!" } | Should-Throw -ExceptionType ([ArgumentException])
        }

        It "Fails when exception is thrown, but is not the expected type nor iheriting form the expected type" {
            { { throw [InvalidOperationException]"This operation is invalid!" } | Should-Throw -ExceptionType ([ArgumentException]) } | Verify-AssertionFailed
        }

        It "Matches the real exception type for a parameter binding failure (#2873)" {
            # Used to report ParentContainsErrorRecordException instead of the real type.
            { Get-Item "/non-existing" -NonExistentParameter 1 } |
                Should-Throw -ExceptionType ([System.Management.Automation.ParameterBindingException])
        }
    }

    Context "Filtering with exception message" {
        It "Passes when exception has the expected message" {
            { throw [ArgumentException]"A is null!" } | Should-Throw -ExceptionMessage 'A is null!'
        }

        It "Fails when exception does not have the expected message" {
            { { throw [ArgumentException]"A is null!" } | Should-Throw -ExceptionMessage 'flabbergasted' } | Verify-AssertionFailed
        }

        It "Passes when exception has message that matches based on wildcards" {
            { throw [ArgumentNullException]"A is null!" } | Should-Throw -ExceptionMessage '*null*'
        }

        It "Fails when exception does not match the message with wildcard" {
            { { throw [ArgumentException]"A is null!" } | Should-Throw -ExceptionMessage '*flabbergasted*' } | Verify-AssertionFailed
        }

        It "Passes when exception match the message with escaped wildcard" {
            { throw [ArgumentException]"[]" } | Should-Throw -ExceptionMessage '`[`]'
        }
    }

    Context "Filtering with FullyQualifiedErrorId" {
        It "Passes when exception has the FullyQualifiedErrorId" {
            { throw [ArgumentException]"A is null!" } | Should-Throw -FullyQualifiedErrorId 'A is null!'
        }

        It "Fails when exception does not have the FullyQualifiedErrorId" {
            { { throw [ArgumentException]"A is null!" } | Should-Throw -FullyQualifiedErrorId 'flabbergasted' } | Verify-AssertionFailed
        }

        It "Passes when exception has FullyQualifiedErrorId that matches based on wildcards" {
            { throw [ArgumentNullException]"A is null!" } | Should-Throw -FullyQualifiedErrorId '*null*'
        }

        It "Fails when exception does not match the FullyQualifiedErrorId with wildcard" {
            { { throw [ArgumentException]"A is null!" } | Should-Throw -FullyQualifiedErrorId '*flabbergasted*' } | Verify-AssertionFailed
        }
    }

    Context "Verify messages" {
        It "Given no exception it returns the correct message" {
            $err = { { } | Should-Throw } | Verify-AssertionFailed
            $err.Exception.Message | Verify-Equal 'Expected an exception, to be thrown, but no exception was thrown.'
        }

        It "Given exception that does not match on type it returns the correct message" {
            $err = { { throw [ArgumentException]"" } | Should-Throw -ExceptionType ([System.InvalidOperationException]) } | Verify-AssertionFailed
            $err.Exception.Message | Verify-Equal "Expected an exception, of type [InvalidOperationException] to be thrown, but the exception type was [ArgumentException]."
        }

        It "Given exception that does not match on message it returns the correct message" {
            $err = { { throw [ArgumentException]"fail!" } | Should-Throw -ExceptionMessage 'halt!' } | Verify-AssertionFailed
            $err.Exception.Message | Verify-Equal "Expected an exception, with message like 'halt!' to be thrown, but the message was 'fail!'."
        }

        It "Given exception that does not match on FullyQualifiedErrorId it returns the correct message" {
            $err = { { throw [ArgumentException]"SomeId" } | Should-Throw -FullyQualifiedErrorId 'DifferentId' } | Verify-AssertionFailed
            $err.Exception.Message | Verify-Equal "Expected an exception, with FullyQualifiedErrorId 'DifferentId' to be thrown, but the FullyQualifiedErrorId was 'SomeId'."
        }

        It "Given exception that does not match on type and message it returns the correct message" {
            $err = { { throw [ArgumentException]"fail!" } | Should-Throw -ExceptionType ([System.InvalidOperationException]) -ExceptionMessage 'halt!' } | Verify-AssertionFailed
            $err.Exception.Message | Verify-Equal "Expected an exception, of type [InvalidOperationException], with message like 'halt!' to be thrown, but the exception type was [ArgumentException] and the message was 'fail!'."
        }

        It "Given exception that does not match on type and FullyQualifiedErrorId it returns the correct message" {
            $err = { { throw [ArgumentException]"SomeId!" } | Should-Throw -ExceptionType ([System.InvalidOperationException]) -FullyQualifiedErrorId 'DifferentId!' } | Verify-AssertionFailed
            $err.Exception.Message | Verify-Equal "Expected an exception, of type [InvalidOperationException], with FullyQualifiedErrorId 'DifferentId!' to be thrown, but the exception type was [ArgumentException] and the FullyQualifiedErrorId was 'SomeId!'."
        }

        It "Given exception that does not match on message and FullyQualifiedErrorId it returns the correct message" {
            $err = { { throw [ArgumentException]"halt!" } | Should-Throw -ExceptionMessage 'fail!'  -FullyQualifiedErrorId 'fail!' } | Verify-AssertionFailed
            $err.Exception.Message | Verify-Equal "Expected an exception, with message like 'fail!', with FullyQualifiedErrorId 'fail!' to be thrown, but the message was 'halt!' and the FullyQualifiedErrorId was 'halt!'."
        }

        It "Given exception that does not match on type, message and FullyQualifiedErrorId it returns the correct message" {
            $err = { { throw [ArgumentException]"halt!" } | Should-Throw -ExceptionType ([System.InvalidOperationException]) -ExceptionMessage 'fail!'  -FullyQualifiedErrorId 'fail!' } | Verify-AssertionFailed
            $err.Exception.Message | Verify-Equal "Expected an exception, of type [InvalidOperationException], with message like 'fail!' and with FullyQualifiedErrorId 'fail!' to be thrown, but the exception type was [ArgumentException], the message was 'halt!' and the FullyQualifiedErrorId was 'halt!'."
        }

        It "Given exception that does not match on a message with escaped wildcard it returns the correct message" {
            $err = { { throw [ArgumentException]"[!]" } | Should-Throw -ExceptionMessage '`[`]' } | Verify-AssertionFailed
            $err.Exception.Message | Verify-Equal "Expected an exception, with message like '[]' to be thrown, but the message was '[!]'."
        }

        It "Hints at wildcard matching when the message is identical except for unescaped wildcard characters (#2968)" {
            # -ExceptionMessage matches with -like, so [ ] * ? are wildcards. When the actual message
            # is identical to the expected one treated literally, the match failed only because those
            # characters were not escaped. The hint points that out instead of showing two
            # identical-looking messages.
            $err = { { throw 'value is [1]' } | Should-Throw -ExceptionMessage 'value is [1]' } | Verify-AssertionFailed
            $err.Exception.Message | Verify-Equal "Expected an exception, with message like 'value is [1]' to be thrown, but the message was 'value is [1]'.`n`nHint: -ExceptionMessage matches using wildcards (-like). The messages are identical except for the wildcard characters [ ] * ? in -ExceptionMessage. Escape them with a backtick (``[) or use [System.Management.Automation.WildcardPattern]::Escape() to match them literally."
        }

        It "Does not hint at wildcard matching when the messages genuinely differ" {
            $err = { { throw [ArgumentException]"fail!" } | Should-Throw -ExceptionMessage 'halt!' } | Verify-AssertionFailed
            ($err.Exception.Message -like '*matches using wildcards*') | Verify-False
        }
    }

    Context "Unwrapping exception from different sources" {
        It 'Exception is thrown by throw keyword' {
            { throw "fail!" } | Should-Throw
        }

        It 'Exception is thrown by static .net method' {
            { [io.directory]::delete("non-existing") } | Should-Throw
        }

        It 'Exception is thrown by failed constructor' {
            { New-Object DateTime "incorrect parameter" } | Should-Throw
        }

        # division by zero circumvents try catch in pwsh v2
        # so we divide by $null to trigger the same exception
        It 'Exception is thrown by division by zero' {
            { 1 / $null } | Should-Throw
        }

        It 'Terminating error is thrown by cmdlet failing to bind paramaters' {
            { Get-Item "non-existing" } | Should-Throw
        }

        It 'Terminating error is thrown by cmdlet with -ErrorAction Stop' {
            { Get-Item "non-existing" -ErrorAction 'stop' } | Should-Throw
        }

        It 'Non-terminating error is thrown by cmdlet and converted to terminating error by the assertion' {
            { Get-Item "non-existing" } | Should-Throw
        }
    }

    It "Given scriptblock that throws it returns ErrorRecord to the output" {
        $err = { throw [InvalidOperationException]"error" } | Should-Throw
        $err | Verify-Type ([Management.Automation.ErrorRecord])
        $err.Exception | Verify-Type ([System.InvalidOperationException])
        $err.Exception.Message | Verify-Equal "error"
    }
}

Describe "General try catch behavior" {
    It 'Gets error record when exception is thrown by throw keyword' {
        try {
            & { throw "fail!" }
        }
        catch {
            $err = $_
        }

        $err | Verify-NotNull
        $err | Verify-Type ([Management.Automation.ErrorRecord])
    }

    It 'Gets error record when exception is thrown from .net' {
        try {
            & { [io.directory]::delete("non-existing"); }
        }
        catch {
            $err = $_
        }

        $err | Verify-NotNull
        $err | Verify-Type ([Management.Automation.ErrorRecord])
    }

    It 'Gets error record when non-terminating error is translated to terminating error' {
        try {
            & { Get-Item "non-existing" -ErrorAction 'stop' }
        }
        catch {
            $err = $_
        }

        $err | Verify-NotNull
        $err | Verify-Type ([Management.Automation.ErrorRecord])
    }


    It 'Gets error record when non-terminating error is translated to terminating error' {
        try {
            $ErrorActionPreference = 'stop'
            & { Get-Item "non-existing" }
        }
        catch {
            $err = $_
        }

        $err | Verify-NotNull
        $err | Verify-Type ([Management.Automation.ErrorRecord])
    }
}

InModuleScope -ModuleName Pester {
    Describe "Get-ErrorObject" {
        It 'Unwraps error from invoke with context' {
            $ErrorActionPreference = 'stop'
            try {
                $sb = {
                    Get-Item "/non-existing"
                }

                $eap = [PSVariable]::new("erroractionpreference", 'Stop')
                $null = $sb.InvokeWithContext($null, $eap, $null) 2>&1
            }
            catch {
                $e = $_
            }

            $err = Get-ErrorObject $e
            $err.ExceptionMessage | Verify-Like "Cannot find path*because it does not exist."
            $err.ExceptionType | Verify-Equal ([Management.Automation.ItemNotFoundException])
            $err.FullyQualifiedErrorId | Verify-Equal 'PathNotFound,Microsoft.PowerShell.Commands.GetItemCommand'
        }

        # #2873 - the exception type must match what & { } would surface in $_, not the
        # ParentContainsErrorRecordException placeholder that some inner error records carry.
        BeforeAll {
            function Get-ThrownError ([scriptblock] $ScriptBlock) {
                try {
                    $eap = [PSVariable]::new("erroractionpreference", 'Stop')
                    $null = $ScriptBlock.InvokeWithContext($null, $eap, $null) 2>&1
                }
                catch {
                    return Get-ErrorObject $_
                }
            }
        }

        It 'Reports the real exception type for a parameter binding failure (#2873)' {
            $err = Get-ThrownError { Get-Item "/non-existing" -NonExistentParameter 1 }
            $err.ExceptionType | Verify-Equal ([System.Management.Automation.ParameterBindingException])
        }

        It 'Reports the real exception type for a division by zero (#2873)' {
            $err = Get-ThrownError { 1 / $null }
            $err.ExceptionType | Verify-Equal ([System.Management.Automation.RuntimeException])
        }

        It 'Reports the wrapped exception for Write-Error -ErrorAction Stop (#2873)' {
            $err = Get-ThrownError { Write-Error -ErrorAction Stop -Exception ([System.ArgumentException]"boom") }
            $err.ExceptionType | Verify-Equal ([System.ArgumentException])
        }

        It 'Reports the wrapped exception for a cmdlet with -ErrorAction Stop (#2873)' {
            $err = Get-ThrownError { Get-Item "/non-existing" -ErrorAction Stop }
            $err.ExceptionType | Verify-Equal ([System.Management.Automation.ItemNotFoundException])
        }

        It 'Unwraps the wrapper when its message is localized (#3089)' {
            # PowerShell quotes the method name in this message with the quotation marks of the
            # current UI culture, so the text around InvokeWithContext differs per language. The
            # wrapper is recognized by its type, so a message in any language still unwraps.
            $inner = [System.InvalidOperationException]::new('probe')
            $wrapper = [System.Management.Automation.MethodInvocationException]::new(
                "Exception calling 'InvokeWithContext' with '3' argument(s): 'probe'", $inner)
            $record = [System.Management.Automation.ErrorRecord]::new($wrapper, 'MethodInvocationException', 'NotSpecified', $null)

            $err = Get-ErrorObject $record
            $err.ExceptionType | Verify-Equal ([System.InvalidOperationException])
            $err.ExceptionMessage | Verify-Equal 'probe'
        }
    }
}
