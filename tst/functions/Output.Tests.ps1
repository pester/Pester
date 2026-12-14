Set-StrictMode -Version Latest

BeforeAll {
    $PSDefaultParameterValues = @{ 'Should:ErrorAction' = 'Stop' }
    $thisScriptRegex = [regex]::Escape((Get-Item $PSCommandPath).FullName)
}

# not used but might be useful for future reference
# Describe 'ConvertTo-PesterResult' {
#     BeforeAll {
#         $getPesterResult = InModuleScope -ModuleName Pester { ${function:ConvertTo-PesterResult} }
#     }

#     Context 'failed tests in Tests file' {
#         BeforeAll {
#             #the $script scriptblock below is used as a position marker to determine
#             #on which line the test failed.
#             $errorRecord = $null
#             try {
#                 $script = {}; 'something' | Should -Be 'nothing' -ErrorAction Stop
#             }
#             catch {
#                 $errorRecord = $_
#             }
#             $result = & $getPesterResult -Time 0 -ErrorRecord $errorRecord
#         }

#         It 'records the correct stack line number' {
#             $result.StackTrace | should -match "${thisScriptRegex}: line $($script.startPosition.StartLine)"
#         }
#         It 'records the correct error record' {
#             $result.ErrorRecord -is [System.Management.Automation.ErrorRecord] | Should -be $true
#             $result.ErrorRecord.Exception.Message | Should -match "Expected: 'nothing'"
#         }
#     }

#     It 'Does not modify the error message from the original exception' {
#         $object = New-Object psobject
#         $message = 'I am an error.'
#         Add-Member -InputObject $object -MemberType ScriptMethod -Name ThrowSomething -Value { throw $message }

#         $errorRecord = $null
#         try {
#             $object.ThrowSomething()
#         }
#         catch {
#             $errorRecord = $_
#         }

#         $pesterResult = & $getPesterResult -Time 0 -ErrorRecord $errorRecord

#         $pesterResult.FailureMessage | Should -Be $errorRecord.Exception.Message
#     }

#     Context 'failed tests in another file' {
#         BeforeAll {
#             $errorRecord = $null

#             $testPath = Join-Path $TestDrive test.ps1
#             Set-Content -Path $testPath -Value "$([System.Environment]::NewLine)'One' | Should -Be 'Two' -ErrorAction Stop"

#             $escapedTestPath = [regex]::Escape((Get-Item $testPath).FullName)

#             try {
#                 & $testPath
#             }
#             catch {
#                 $errorRecord = $_
#             }

#             $result = & $getPesterResult -Time 0 -ErrorRecord $errorRecord
#         }


#         It 'records the correct stack line number' {
#             $result.StackTrace | should -match "${escapedTestPath}: line 2"
#         }

#         It 'records the correct error record' {
#             $result.ErrorRecord -is [System.Management.Automation.ErrorRecord] | Should -be $true
#             $result.ErrorRecord.Exception.Message | Should -match "Expected: 'Two'"
#         }
#     }
# }

InModuleScope -ModuleName Pester -ScriptBlock {
    Describe "Format-PesterPath" {

        It "Writes path correctly when it is given `$null" {
            Format-PesterPath -Path $null | Should-BeNull
        }

        if ((GetPesterOS) -ne 'Windows') {

            It "Writes path correctly when it is provided as string" {
                Format-PesterPath -Path '/home/username/folder1' | Should-BeString '/home/username/folder1'
            }

            It "Writes path correctly when it is provided as string[]" {
                Format-PesterPath -Path @('/home/username/folder1', '/home/username/folder2') -Delimiter ', ' | Should-BeString '/home/username/folder1, /home/username/folder2'
            }

            It "Writes path correctly when provided through hashtable" {
                Format-PesterPath -Path @{ Path = '/home/username/folder1' } | Should-BeString '/home/username/folder1'
            }

            It "Writes path correctly when provided through array of hashtable" {
                Format-PesterPath -Path @{ Path = '/home/username/folder1' }, @{ Path = '/home/username/folder2' } -Delimiter ', ' | Should-BeString '/home/username/folder1, /home/username/folder2'
            }
        }
        else {

            It "Writes path correctly when it is provided as string" {
                Format-PesterPath -Path 'C:\path' | Should-BeString 'C:\path'
            }

            It "Writes path correctly when it is provided as string[]" {
                Format-PesterPath -Path @('C:\path1', 'C:\path2') -Delimiter ', ' | Should-BeString 'C:\path1, C:\path2'
            }

            It "Writes path correctly when provided through hashtable" {
                Format-PesterPath -Path @{ Path = 'C:\path' } | Should-BeString 'C:\path'
            }

            It "Writes path correctly when provided through array of hashtable" {
                Format-PesterPath -Path @{ Path = 'C:\path1' }, @{ Path = 'C:\path2' } -Delimiter ', ' | Should-BeString 'C:\path1, C:\path2'
            }

        }
    }

    Describe "ConvertTo-FailureLines" {
        BeforeAll {

            $showFullErrors = & (Get-Module Pester) {
                # disable the debugging prefrerence inside of pester module
                # otherwise this wouldm never pass. This might obscure some of
                # our own errors because it shortens the stack trace, use $error[0]
                # to debug suff around here not just the screen output
                $PesterPreference.Debug.ShowFullErrors # <- outputs the value
                $PesterPreference.Debug.ShowFullErrors = $false # <- sets the value
            }

        }

        AfterAll {
            & (Get-Module Pester) {
                param ($p)
                $PesterPreference.Debug.ShowFullErrors = $p
            } $showFullErrors
        }

        It 'produces correct message lines.' {
            try {
                throw 'message'
            }
            catch {
                $e = $_
            }

            $r = $e | ConvertTo-FailureLines

            $r.Message[0] | Should-BeString 'RuntimeException: message'
            $r.Message.Count | Should-Be 1
        }

        It 'failed should produces correct message lines.' {
            try {
                'One' | Should-BeString 'Two' -ErrorAction Stop
            }
            catch {
                $e = $_
            }

            $r = $e | ConvertTo-FailureLines

            $r.Message[0] | Should-BeString 'Expected strings to be the same, but they were different.'
            $r.message[1] | Should-BeString 'String lengths are both 3.'
            $r.message[2] | Should-BeString 'Strings differ at index 0.'
            $r.Message[3] | Should-BeString "Expected: 'Two'"
            $r.Message[4] | Should-BeString "But was:  'One'"
            $r.Message[5] | Should-BeString '           ^'
            $r.Message.Count | Should-Be 6

            $r.Trace[0] | Should-MatchString "'One' | Should-BeString 'Two'"
            $r.Trace.Count | Should-Be 1
        }
        # TODO: should fails with a very weird error, probably has something to do with dynamic params...
        #         Context 'Should fails in file' {
        #             BeforeAll {
        #                 $testPath = Join-Path $TestDrive test.ps1

        #                 Set-Content -Path $testPath -Value @'
        #                 $script:IgnoreErrorPreference = 'SilentlyContinue'
        #                 'One' | Should -Be 'Two'
        # '@

        #                 try { & $testPath } catch { $e = $_ }
        #                 $r = $e | ConvertTo-FailureLines
        #                 $hasStackTrace = $e | Get-Member -Name ScriptStackTrace
        #                 $escapedTestPath = [regex]::Escape((Get-Item $testPath).FullName)
        #             }

        #             It 'produces correct message lines.' {
        #                 $r.Message[0] | Should -be 'String lengths are both 3. Strings differ at index 0.'
        #                 $r.Message[1] | Should -be 'Expected: {Two}'
        #                 $r.Message[2] | Should -be 'But was:  {One}'
        #                 $r.Message[3] | Should -be '-----------^'
        #                 $r.Message[4] | Should -be "2:                 'One' | Should -be 'Two'"
        #                 $r.Message.Count | Should -be 5
        #             }

        #             It 'produces correct trace lines.' {
        #                 if ($hasStackTrace) {
        #                     $r.Trace[0] | Should -be "at <ScriptBlock>, $testPath`: line 2"
        #                     $r.Trace[1] -match 'at <ScriptBlock>, .*\\functions\\Output.Tests.ps1: line [0-9]*$' |
        #                         Should -be $true
        #                     $r.Trace.Count | Should -be 3
        #                 }
        #             }

        #             It 'produces correct trace lines.' {
        #                 if (-not $hasStackTrace) {
        #                     $r.Trace[0] | Should -be "at line: 2 in $testPath"
        #                     $r.Trace.Count | Should -be 1
        #                 }
        #             }
        #         }

        Context 'exception thrown in nested functions in file' {
            BeforeAll {
                $testPath = Join-Path $TestDrive test.ps1
                Set-Content -Path $testPath -Value @'
                    function f1 {
                        throw 'f1 message'
                    }
                    function f2 {
                        f1
                    }
                    f2
'@

                try {
                    & $testPath
                }
                catch {
                    $e = $_
                }

                $r = $e | ConvertTo-FailureLines
                $hasStackTrace = $e | Get-Member -Name ScriptStackTrace
            }

            It 'produces correct message lines.' {
                $r.Message[0] | Should-BeString 'RuntimeException: f1 message'
            }

            if ((GetPesterOS) -ne 'Windows') {
                It 'produces correct trace lines.' {
                    if ($hasStackTrace) {
                        $r.Trace[0] | Should-BeString "at f1, ${testPath}:2"
                        $r.Trace[1] | Should-BeString "at f2, ${testPath}:5"
                        $r.Trace[2] | Should-BeString "at <ScriptBlock>, ${testPath}:7"
                        $r.Trace[3] | Should-BeString "at <ScriptBlock>, ${PSCommandPath}:244"
                        $r.Trace.Count | Should-Be 4
                    }
                }
            }
            else {
                It 'produces correct trace lines.' {
                    if ($hasStackTrace) {
                        $r.Trace[0] | Should-BeString "at f1, ${testPath}:2"
                        $r.Trace[1] | Should-BeString "at f2, ${testPath}:5"
                        $r.Trace[2] | Should-BeString "at <ScriptBlock>, ${testPath}:7"
                        $r.Trace[3] | Should-BeString "at <ScriptBlock>, ${PSCommandPath}:244"
                        $r.Trace.Count | Should-Be 4
                    }
                }
            }

            It 'produces correct trace lines.' {
                if (-not $hasStackTrace) {
                    $r.Trace[0] | Should-BeString "at line: 2 in $testPath"
                    $r.Trace.Count | Should-Be 1
                }
            }
        }

        Context 'nested exceptions thrown in file' {
            BeforeAll {
                $testPath = Join-Path $TestDrive test.ps1
                Set-Content -Path $testPath -Value @'
                    try
                    {
                        throw New-Object System.ArgumentException(
                            'inner message',
                            'param_name'
                        )
                    }
                    catch
                    {
                        throw New-Object System.FormatException(
                            'outer message',
                            $_.Exception
                        )
                    }
'@

                try {
                    & $testPath
                }
                catch {
                    $e = $_
                }

                $r = $e | ConvertTo-FailureLines
                $hasStackTrace = $e | Get-Member -Name ScriptStackTrace
            }

            It 'produces correct message lines.' {
                if (6 -ge $PSVersionTable.PSVersion.Major) {
                    $r.Message[0] | Should-BeString 'ArgumentException: inner message'
                    $r.Message[1] | Should-BeString 'Parameter name: param_name'
                    $r.Message[2] | Should-BeString 'FormatException: outer message'
                }
                else {
                    $r.Message[0] | Should-BeString "ArgumentException: inner message (Parameter 'param_name')"
                    $r.Message[1] | Should-BeString 'FormatException: outer message'
                }
            }

            if ((GetPesterOS) -ne 'Windows') {
                It 'produces correct trace line.' {
                    if ($hasStackTrace) {
                        $r.Trace[0] | Should-BeString "at <ScriptBlock>, $testPath`:10"
                        $r.Trace[1] | Should-BeString "at <ScriptBlock>, $PSCommandPath`:310"
                        $r.Trace.Count | Should-Be 2
                    }
                }
            }
            else {
                It 'produces correct trace line.' {
                    if ($hasStackTrace) {
                        $r.Trace[0] | Should-BeString "at <ScriptBlock>, $testPath`:10"
                        $r.Trace[1] | Should-BeString "at <ScriptBlock>, $PSCommandPath`:310"
                        $r.Trace.Count | Should-Be 2
                    }
                }
            }
            It 'produces correct trace line.' {
                if (-not $hasStackTrace) {
                    $r.Trace[0] | Should-BeString "at line: 10 in $testPath"
                    $r.Trace.Count | Should-Be 1
                }
            }
        }

        Context 'Exceptions with no error message property set' {
            BeforeAll {
                try {
                    $exceptionWithNullMessage = New-Object -TypeName 'System.Management.Automation.ParentContainsErrorRecordException'
                    throw $exceptionWithNullMessage
                }
                catch {
                    $exception = $_
                }
                $r = $exception | ConvertTo-FailureLines
            }


            It 'produces correct message lines' {
                $r.Message.Length | Should-Be 0
            }

            It 'produces correct trace line' {
                $r.Trace.Count | Should-Be 1
            }
        }

        Context 'error thrown from inside a Pester function' {
            BeforeAll {
                $testPath = Join-Path $TestDrive test.ps1
                Set-Content -Path $testPath -Value @'
1, 2, 3 | Should-Be 1, 2, 3
'@

                try {
                    & $testPath
                }
                catch {
                    $e = $_
                }

                $r = $e | ConvertTo-FailureLines
            }

            It 'keeps the line from the test file.' {
                $r.Trace[0] | Should-BeString "at <ScriptBlock>, ${testPath}:1"
            }

            It 'drops the frames that are inside Pester.' {
                $r.Trace -join [Environment]::NewLine | Should-NotMatchString 'Should-Be|EnsureScalar|Ensure-ExpectedIsNotCollection'
            }
        }

        Context 'assertion fails inside a function defined in file' {
            BeforeAll {
                $testPath = Join-Path $TestDrive test.ps1
                Set-Content -Path $testPath -Value @'
function f1 {
    1 | Should-Be 2
}
f1
'@

                try {
                    & $testPath
                }
                catch {
                    $e = $_
                }

                $r = $e | ConvertTo-FailureLines
            }

            It 'produces the line with the assertion, and the line that called the function.' {
                $r.Trace[0] | Should-BeString "at 1 | Should-Be 2, ${testPath}:2"
                $r.Trace[1] | Should-BeString "at <ScriptBlock>, ${testPath}:4"
            }
        }

        Context 'assertion fails directly in file' {
            BeforeAll {
                $testPath = Join-Path $TestDrive test.ps1
                Set-Content -Path $testPath -Value @'
1 | Should-Be 2
'@

                try {
                    & $testPath
                }
                catch {
                    $e = $_
                }

                $r = $e | ConvertTo-FailureLines
            }

            It 'does not print the same file and line twice.' {
                $r.Trace[0] | Should-BeString "at 1 | Should-Be 2, ${testPath}:1"
                @($r.Trace -match ([regex]::Escape("${testPath}:1"))).Count | Should-Be 1
            }
        }
    }

    Describe Format-ErrorMessage {
        Context 'Formats error messages for one error' {
            BeforeEach {
                try {
                    1 / 0
                }
                catch [System.DivideByZeroException] {
                    $errorRecord = $_
                }
                # the line above where 1/0 is, taken from the record so adding tests to this file does not break it
                $divideLine = $errorRecord.InvocationInfo.ScriptLineNumber
                $errorRecord | Add-Member -Name "DisplayErrorMessage" -MemberType NoteProperty -Value "Failed to divide 1/0"

                $stackTraceText = $errorRecord.Exception.ToString() + "$([Environment]::NewLine)at <ScriptBlock>, ${PSCommandPath}:230"
                $errorRecord | Add-Member -Name 'DisplayStackTrace' -MemberType NoteProperty -Value $stackTraceText
            }

            It 'When StackTraceVerbosity is None, it has only one error message in output' {
                $errorMessage = Format-ErrorMessage -Err $errorRecord -StackTraceVerbosity 'None'
                $messages = $errorMessage -split [Environment]::NewLine
                $messages[0] | Should-BeString 'Failed to divide 1/0' -CaseSensitive
                $messages | Should-BeCollection -Count 1
            }

            It 'When StackTraceVerbosity is FirstLine, it has error message and first line of stack trace in output' {
                $errorMessage = Format-ErrorMessage -Err $errorRecord -StackTraceVerbosity 'FirstLine'
                $messages = $errorMessage -split [Environment]::NewLine
                $messages[0] | Should-BeString 'Failed to divide 1/0' -CaseSensitive
                $messages[1] | Should-BeString 'System.DivideByZeroException: Attempted to divide by zero.' -CaseSensitive
                $messages | Should-BeCollection -Count 2
            }

            It 'When StackTraceVerbosity is Filtered, it has error message and two lines of stacktrace output' {
                $errorMessage = Format-ErrorMessage -Err $errorRecord -StackTraceVerbosity 'Filtered'
                $messages = $errorMessage -split [Environment]::NewLine
                $messages[0] | Should-BeString 'Failed to divide 1/0' -CaseSensitive
                $messages[1] | Should-BeString 'System.DivideByZeroException: Attempted to divide by zero.' -CaseSensitive
                $messages[2] | Should-BeString "at <ScriptBlock>, ${PSCommandPath}:230" -CaseSensitive
                $messages.Count | Should-BeGreaterThan 2
            }

            It 'When StackTraceVerbosity is Full, it has error message and two lines of stacktrace output' {
                $errorMessage = Format-ErrorMessage -Err $errorRecord -StackTraceVerbosity 'Full'
                $messages = $errorMessage -split [Environment]::NewLine
                $messages[0] | Should-BeString 'Failed to divide 1/0' -CaseSensitive
                $messages[1] | Should-BeString 'System.DivideByZeroException: Attempted to divide by zero.' -CaseSensitive
                $messages[2] | Should-BeString "at <ScriptBlock>, ${PSCommandPath}:230" -CaseSensitive
                $messages.Count | Should-BeGreaterThan 2
            }

            It "When DisplayErrorMessage is `$null the error is filtered, and StackTraceVerbosity is honoured" {
                # An error record that nothing has decorated, which is what a discovery failure is:
                # a container's errors only get DisplayErrorMessage and DisplayStackTrace in
                # PostProcess-RspecTestRun, long after discovery printed them. This used to append
                # Exception.ToString() and the raw ScriptStackTrace, so the full exception type name
                # followed by every Pester-internal frame, the same for every verbosity (#3057).
                $errorRecord.DisplayErrorMessage = $null
                $errorRecord.DisplayStackTrace = $null

                $none = (Format-ErrorMessage -Err $errorRecord -StackTraceVerbosity 'None') -split [Environment]::NewLine
                $none[0] | Should-BeString "DivideByZeroException: Attempted to divide by zero." -CaseSensitive
                $none | Should-BeCollection -Count 1

                $firstLine = (Format-ErrorMessage -Err $errorRecord -StackTraceVerbosity 'FirstLine') -split [Environment]::NewLine
                $firstLine[0] | Should-BeString "DivideByZeroException: Attempted to divide by zero." -CaseSensitive
                $firstLine[1] | Should-BeString "at <ScriptBlock>, ${PSCommandPath}:$divideLine" -CaseSensitive
                $firstLine | Should-BeCollection -Count 2

                $filtered = (Format-ErrorMessage -Err $errorRecord -StackTraceVerbosity 'Filtered') -split [Environment]::NewLine
                $filtered[0] | Should-BeString "DivideByZeroException: Attempted to divide by zero." -CaseSensitive
                $filtered[1] | Should-BeString "at <ScriptBlock>, ${PSCommandPath}:$divideLine" -CaseSensitive

                $full = (Format-ErrorMessage -Err $errorRecord -StackTraceVerbosity 'Full') -split [Environment]::NewLine
                $full[0] | Should-BeString "DivideByZeroException: Attempted to divide by zero." -CaseSensitive
                $full.Count | Should-BeGreaterThanOrEqual $filtered.Count
            }

            It "With -Raw it reports the error as the runtime gave it, whatever the verbosity says" {
                # Invoke-Pester's own catch reports an error raised inside Pester, where the internal
                # frames, the managed frames and the inner-exception chain are the only diagnostic.
                # Filtering those away left one line, and nothing at all when no user frame was in
                # the trace.
                $errorRecord.DisplayErrorMessage = $null
                $errorRecord.DisplayStackTrace = $null

                foreach ($verbosity in 'None', 'FirstLine', 'Filtered', 'Full') {
                    $messages = (Format-ErrorMessage -Err $errorRecord -StackTraceVerbosity $verbosity -Raw) -split [Environment]::NewLine
                    # Exception.ToString(), so the full type name and not the short one.
                    $messages[0] | Should-BeString "System.DivideByZeroException: Attempted to divide by zero." -CaseSensitive
                    # The trace is there even for 'None', and unfiltered.
                    $messages.Count | Should-BeGreaterThan 1
                    ($messages -join [Environment]::NewLine) | Should-BeLikeString "*${PSCommandPath}*"
                }
            }

            It "With StackTraceVerbosity Full an undecorated error is not filtered" {
                # ConvertTo-FailureLines decides whether to filter from the preference, not from the
                # caller, so 'Full' has to be passed down explicitly or it filters anyway.
                $errorRecord.DisplayErrorMessage = $null
                $errorRecord.DisplayStackTrace = $null

                $filtered = (Format-ErrorMessage -Err $errorRecord -StackTraceVerbosity 'Filtered') -split [Environment]::NewLine
                $full = (Format-ErrorMessage -Err $errorRecord -StackTraceVerbosity 'Full') -split [Environment]::NewLine

                $full[0] | Should-BeString "DivideByZeroException: Attempted to divide by zero." -CaseSensitive
                # Everything the filter dropped is a Pester frame, so Full has to have more lines
                # than Filtered here, not the same number.
                $full.Count | Should-BeGreaterThan $filtered.Count
            }

            It "Ignores a DisplayStackTrace that comes without a DisplayErrorMessage" {
                # Half-decorated is not a shape anything produces, but Format-ErrorForDisplay decides
                # on DisplayErrorMessage alone, so this pins what it does with the other half.
                $errorRecord.DisplayErrorMessage = $null
                # DisplayStackTrace is left as the BeforeEach set it.

                $messages = (Format-ErrorMessage -Err $errorRecord -StackTraceVerbosity 'Filtered') -split [Environment]::NewLine
                $messages[0] | Should-BeString "DivideByZeroException: Attempted to divide by zero." -CaseSensitive
                ($messages -join [Environment]::NewLine) | Should-NotBeLikeString '*:230*'
            }

            It "When StackTraceVerbosity is '<_>' and DisplayStackTrace is `$null, it has only one error message in output" -ForEach @('None', 'FirstLine', 'Filtered', 'Full') {
                $errorRecord.DisplayStackTrace = $null
                $errorMessage = Format-ErrorMessage -Err $errorRecord -StackTraceVerbosity $_
                $messages = $errorMessage -split [Environment]::NewLine
                $messages[0] | Should-BeString 'Failed to divide 1/0' -CaseSensitive
                $messages | Should-BeCollection -Count 1
            }
        }

        Context 'Formats error messages for multiple errors' {
            BeforeEach {
                $errorRecords = @()
                for ($i = 1; $i -lt 3; $i++) {
                    try {
                        $i / 0
                    }
                    catch [System.DivideByZeroException] {
                        $errorRecord = $_
                    }
                    $errorRecord | Add-Member -Name 'DisplayErrorMessage' -MemberType NoteProperty -Value "Failed to divide $i/0"
                    $stackTraceText = $errorRecord.Exception.ToString() + "$([Environment]::NewLine)at <ScriptBlock>, ${PSCommandPath}:230"
                    $errorRecord | Add-Member -Name 'DisplayStackTrace' -MemberType NoteProperty -Value $stackTraceText
                    $errorRecords += $errorRecord
                }
            }

            It 'When StackTraceVerbosity is None, it has only one error message in output' {
                $errorMessage = Format-ErrorMessage -Err $errorRecords -StackTraceVerbosity 'None'
                $messages = $errorMessage -split [Environment]::NewLine
                $messages[0] | Should-BeString '[0] Failed to divide 1/0' -CaseSensitive
                $messages[1] | Should-BeString '[1] Failed to divide 2/0' -CaseSensitive
                $messages | Should-BeCollection -Count 2
            }

            It 'When StackTraceVerbosity is FirstLine, it has error message and first line of stack trace in output' {
                $errorMessage = Format-ErrorMessage -Err $errorRecords -StackTraceVerbosity 'FirstLine'
                $messages = $errorMessage -split [Environment]::NewLine
                $messages[0] | Should-BeString '[0] Failed to divide 1/0' -CaseSensitive
                $messages[1] | Should-BeString 'System.DivideByZeroException: Attempted to divide by zero.' -CaseSensitive
                $messages[2] | Should-BeString '[1] Failed to divide 2/0' -CaseSensitive
                $messages[3] | Should-BeString 'System.DivideByZeroException: Attempted to divide by zero.' -CaseSensitive
                $messages | Should-BeCollection -Count 4
            }

            It 'When StackTraceVerbosity is Filtered, it has two error messages and four lines stacktrace output' {
                $errorMessage = Format-ErrorMessage -Err $errorRecords -StackTraceVerbosity 'Filtered'
                $messages = $errorMessage -split [Environment]::NewLine
                $messages[0] | Should-BeString '[0] Failed to divide 1/0' -CaseSensitive
                $messages[1] | Should-BeString 'System.DivideByZeroException: Attempted to divide by zero.' -CaseSensitive
                $messages[2] | Should-BeString "at <ScriptBlock>, ${PSCommandPath}:230" -CaseSensitive
                $messages[3] | Should-BeString '[1] Failed to divide 2/0' -CaseSensitive
                $messages[4] | Should-BeString 'System.DivideByZeroException: Attempted to divide by zero.' -CaseSensitive
                $messages[5] | Should-BeString "at <ScriptBlock>, ${PSCommandPath}:230" -CaseSensitive
                $messages.Count | Should-BeGreaterThan 4
            }

            It 'When StackTraceVerbosity is Full, it has two error messages and four lines stacktrace output' {
                $errorMessage = Format-ErrorMessage -Err $errorRecords -StackTraceVerbosity 'Full'
                $messages = $errorMessage -split [Environment]::NewLine
                $messages[0] | Should-BeString '[0] Failed to divide 1/0' -CaseSensitive
                $messages[1] | Should-BeString 'System.DivideByZeroException: Attempted to divide by zero.' -CaseSensitive
                $messages[2] | Should-BeString "at <ScriptBlock>, ${PSCommandPath}:230" -CaseSensitive
                $messages[3] | Should-BeString '[1] Failed to divide 2/0' -CaseSensitive
                $messages[4] | Should-BeString 'System.DivideByZeroException: Attempted to divide by zero.' -CaseSensitive
                $messages[5] | Should-BeString "at <ScriptBlock>, ${PSCommandPath}:230" -CaseSensitive
                $messages.Count | Should-BeGreaterThan 4
            }

            It "When StackTraceVerbosity is '<_>' and DisplayErrorMessage is `$null, the error is filtered" -ForEach @('None', 'FirstLine', 'Filtered', 'Full') {
                foreach ($errorRecord in $errorRecords) {
                    $errorRecord.DisplayErrorMessage = $null
                    $errorRecord.DisplayStackTrace = $null
                    $messages = (Format-ErrorMessage -Err $errorRecord -StackTraceVerbosity $_) -split [Environment]::NewLine
                    $messages[0] | Should-BeString "DivideByZeroException: Attempted to divide by zero." -CaseSensitive
                    if ('None' -eq $_) {
                        $messages | Should-BeCollection -Count 1
                    }
                    else {
                        $messages.Count | Should-BeGreaterThan 1
                    }
                }
            }

            It "When StackTraceVerbosity is '<_>' and DisplayStackTrace is `$null, it has only one error message in output" -ForEach @('None', 'FirstLine', 'Filtered', 'Full') {
                for ($i = 0; $i -lt $errorRecords.Count; $i++) {
                    $errorRecords[$i].DisplayStackTrace = $null
                    $errorMessage = Format-ErrorMessage -Err $errorRecords[$i] -StackTraceVerbosity $_
                    $messages = $errorMessage -split [Environment]::NewLine
                    $messages[0] | Should-BeString "Failed to divide $($i + 1)/0" -CaseSensitive
                    $messages | Should-BeCollection -Count 1
                }
            }
        }
    }

    Describe Write-ErrorToScreen {
        BeforeAll {
            try {
                1 / 0
            }
            catch [System.DivideByZeroException] {
                $errorRecord = $_
            }
            $errorRecord | Add-Member -Name 'DisplayErrorMessage' -MemberType NoteProperty -Value 'Failed to divide 1/0'
            $errorRecord | Add-Member -Name 'DisplayStackTrace' -MemberType NoteProperty -Value $errorRecord.Exception.ToString()
        }
        It 'Throw error message' {
            { Write-ErrorToScreen -Err $errorRecord -Throw } | Should-Throw
        }
    }

    Describe Format-CIErrorMessage {
        Context 'Azure Devops Error Format' {
            It "Header '<header>' and Message '<message>' returns '<expected>'" -TestCases @(
                @{
                    Header   = 'header'
                    Message  = 'message'
                    Expected = @(
                        '##vso[task.logissue type=error] header',
                        '##[error] message'
                    )
                }
                @{
                    Header   = 'header'
                    Message  = @('message1', 'message2')
                    Expected = @(
                        '##vso[task.logissue type=error] header',
                        '##[error] message1',
                        '##[error] message2'
                    )
                }
            ) {
                Format-CIErrorMessage -CIFormat 'AzureDevops' -CILogLevel 'Error' -Header $Header -Message $Message | Should-BeCollection $Expected
            }
        }

        Context 'Azure Devops Warning Format' {
            It "Header '<header>' and Message '<message>' returns '<expected>'" -TestCases @(
                @{
                    Header   = 'header'
                    Message  = 'message'
                    Expected = @(
                        '##vso[task.logissue type=warning] header',
                        '##[warning] message'
                    )
                }
                @{
                    Header   = 'header'
                    Message  = @('message1', 'message2')
                    Expected = @(
                        '##vso[task.logissue type=warning] header',
                        '##[warning] message1',
                        '##[warning] message2'
                    )
                }
            ) {
                Format-CIErrorMessage -CIFormat 'AzureDevops' -CILogLevel 'Warning' -Header $Header -Message $Message | Should-BeCollection $Expected
            }
        }

        Context 'Github Actions Error Format' {
            It "Header '<header>' and Message '<message>' returns '<expected>'" -TestCases @(
                @{
                    Header   = 'header'
                    Message  = 'message'
                    Expected = @(
                        '::error::header',
                        '::group::Message',
                        'message',
                        '::endgroup::'
                    )
                }
                @{
                    Header   = 'header'
                    Message  = @('message1', 'message2')
                    Expected = @(
                        '::error::header',
                        '::group::Message',
                        'message1',
                        'message2',
                        '::endgroup::'
                    )
                }
                @{
                    Header   = 'header'
                    Message  = @('  message1', '  message2')
                    Expected = @(
                        '::error::header',
                        '::group::Message',
                        'message1',
                        'message2',
                        '::endgroup::'
                    )
                }
            ) {
                Format-CIErrorMessage -CIFormat 'GithubActions' -CILogLevel 'Error' -Header $Header -Message $Message | Should-BeCollection $Expected
            }
        }

        Context 'Github Actions Warning Format' {
            It "Header '<header>' and Message '<message>' returns '<expected>'" -TestCases @(
                @{
                    Header   = 'header'
                    Message  = 'message'
                    Expected = @(
                        '::warning::header',
                        '::group::Message',
                        'message',
                        '::endgroup::'
                    )
                }
                @{
                    Header   = 'header'
                    Message  = @('message1', 'message2')
                    Expected = @(
                        '::warning::header',
                        '::group::Message',
                        'message1',
                        'message2',
                        '::endgroup::'
                    )
                }
                @{
                    Header   = 'header'
                    Message  = @('  message1', '  message2')
                    Expected = @(
                        '::warning::header',
                        '::group::Message',
                        'message1',
                        'message2',
                        '::endgroup::'
                    )
                }
            ) {
                Format-CIErrorMessage -CIFormat 'GithubActions' -CILogLevel 'Warning' -Header $Header -Message $Message | Should-BeCollection $Expected
            }
        }
    }

    Describe 'Get-CIDebugFlag' {
        BeforeAll {
            $script:originalSystemDebug = $env:SYSTEM_DEBUG
            $script:originalRunnerDebug = $env:RUNNER_DEBUG
        }
        AfterAll {
            $env:SYSTEM_DEBUG = $script:originalSystemDebug
            $env:RUNNER_DEBUG = $script:originalRunnerDebug
        }
        BeforeEach {
            $env:SYSTEM_DEBUG = $null
            $env:RUNNER_DEBUG = $null
        }

        It 'returns $false when no CI debug flag is set' {
            Get-CIDebugFlag | Should-BeFalse
        }

        It "returns `$true when Azure DevOps System.Debug is '<value>' (case-insensitive)" -TestCases @(
            @{ Value = 'true' }
            @{ Value = 'True' }
            @{ Value = 'TRUE' }
        ) {
            $env:SYSTEM_DEBUG = $Value
            Get-CIDebugFlag | Should-BeTrue
        }

        It "returns `$false when Azure DevOps System.Debug is 'false'" {
            $env:SYSTEM_DEBUG = 'false'
            Get-CIDebugFlag | Should-BeFalse
        }

        It "returns `$true when GitHub Actions RUNNER_DEBUG is '1'" {
            $env:RUNNER_DEBUG = '1'
            Get-CIDebugFlag | Should-BeTrue
        }

        It "returns `$false when GitHub Actions RUNNER_DEBUG is '0'" {
            $env:RUNNER_DEBUG = '0'
            Get-CIDebugFlag | Should-BeFalse
        }
    }

    Describe 'Test-CIDebugOutputEnabled' {
        BeforeAll {
            $script:originalSystemDebug = $env:SYSTEM_DEBUG
            $script:originalRunnerDebug = $env:RUNNER_DEBUG
        }
        AfterAll {
            $env:SYSTEM_DEBUG = $script:originalSystemDebug
            $env:RUNNER_DEBUG = $script:originalRunnerDebug
        }
        BeforeEach {
            $env:SYSTEM_DEBUG = $null
            $env:RUNNER_DEBUG = $null
        }

        It 'is $true when a CI debug flag is set and not opted out' {
            $env:SYSTEM_DEBUG = 'true'
            $c = [PesterConfiguration]::Default
            Test-CIDebugOutputEnabled -PesterPreference $c | Should-BeTrue
        }

        It "is `$false when opted out via CIDebugOutput = 'None'" {
            $env:SYSTEM_DEBUG = 'true'
            $c = [PesterConfiguration]::Default
            $c.Output.CIDebugOutput = 'None'
            Test-CIDebugOutputEnabled -PesterPreference $c | Should-BeFalse
        }

        It 'is $false when no CI debug flag is set' {
            $c = [PesterConfiguration]::Default
            Test-CIDebugOutputEnabled -PesterPreference $c | Should-BeFalse
        }
    }

    Describe 'Resolve-OutputConfiguration - CI debug output' {
        BeforeAll {
            $script:originalSystemDebug = $env:SYSTEM_DEBUG
            $script:originalRunnerDebug = $env:RUNNER_DEBUG
        }
        AfterAll {
            $env:SYSTEM_DEBUG = $script:originalSystemDebug
            $env:RUNNER_DEBUG = $script:originalRunnerDebug
        }
        BeforeEach {
            $env:SYSTEM_DEBUG = $null
            $env:RUNNER_DEBUG = $null
        }

        It 'raises Verbosity to Diagnostic when Azure DevOps System.Debug is enabled and Verbosity is unset' {
            $env:SYSTEM_DEBUG = 'true'
            $c = [PesterConfiguration]::Default
            Resolve-OutputConfiguration -PesterPreference $c
            $c.Output.Verbosity.Value | Should-BeString 'Diagnostic'
        }

        It 'raises Verbosity to Diagnostic when GitHub Actions RUNNER_DEBUG is enabled and Verbosity is unset' {
            $env:RUNNER_DEBUG = '1'
            $c = [PesterConfiguration]::Default
            Resolve-OutputConfiguration -PesterPreference $c
            $c.Output.Verbosity.Value | Should-BeString 'Diagnostic'
        }

        It 'does not change Verbosity when no CI debug flag is set' {
            $c = [PesterConfiguration]::Default
            Resolve-OutputConfiguration -PesterPreference $c
            $c.Output.Verbosity.Value | Should-BeString 'Normal'
        }

        It 'does not override an explicit Verbosity choice' {
            $env:SYSTEM_DEBUG = 'true'
            $c = [PesterConfiguration]::Default
            $c.Output.Verbosity = 'Detailed'
            Resolve-OutputConfiguration -PesterPreference $c
            $c.Output.Verbosity.Value | Should-BeString 'Detailed'
        }

        It "does nothing when opted out via CIDebugOutput = 'None'" {
            $env:SYSTEM_DEBUG = 'true'
            $c = [PesterConfiguration]::Default
            $c.Output.CIDebugOutput = 'None'
            Resolve-OutputConfiguration -PesterPreference $c
            $c.Output.Verbosity.Value | Should-BeString 'Normal'
        }

        It 'throws for an unsupported CIDebugOutput value' {
            $c = [PesterConfiguration]::Default
            $c.Output.CIDebugOutput = 'Bogus'
            { Resolve-OutputConfiguration -PesterPreference $c } | Should-Throw -ExceptionMessage '*Output.CIDebugOutput*'
        }
    }
}

# Can't run inside InModuleScope Pester { } because variables defined in BeforeDiscovery will be lost due to same module state as scriptblock = no testcases
Describe 'Write-PesterHostMessage' {
    Context 'Is syntax-compatible with Write-Host' {
        BeforeDiscovery {
            # Using internal code as [System.Management.Automation.Cmdlet]::CommonParameters is unavailable in PSv3
            $CommonParameters = [System.Management.Automation.Internal.CommonParameters].DeclaredProperties.Name
            $WriteHostParam = @(Get-Command 'Write-Host' -Module 'Microsoft.PowerShell.Utility' -CommandType Cmdlet).Parameters.Values |
                Where-Object Name -NotIn $CommonParameters
        }
        BeforeAll {
            $WritePesterHostMessageParam = & (Get-Module Pester) { (Get-Command 'Write-PesterHostMessage' -Module Pester).Parameters }
        }
        It 'Parameter <_.Name> is equal' -TestCases $WriteHostParam {
            $param = $_
            $WritePesterHostMessageParam.Keys | Should-ContainCollection $param.Name
            $WritePesterHostMessageParam[$param.Name].ParameterType | Should-Be $param.ParameterType
            if ($param.Aliases) { $WritePesterHostMessageParam[$param.Name].Aliases | Sort-Object | Should-ContainCollection ($param.Aliases | Sort-Object) }
        }
    }
}

Describe 'Output.ShowTags' {
    It 'defaults to $false and exposes a description' {
        $c = New-PesterConfiguration
        $c.Output.ShowTags.Value | Should-BeFalse
        $c.Output.ShowTags.Description | Should-NotBeNull
    }

    It 'round-trips when set through a hashtable' {
        $c = New-PesterConfiguration -Hashtable @{ Output = @{ ShowTags = $true } }
        $c.Output.ShowTags.Value | Should-BeTrue
    }

    Context 'Rendering' {
        BeforeAll {
            function Invoke-PesterCapturingOutput ([bool] $ShowTags) {
                $sb = {
                    Describe 'Planets' -Tag 'Slow' {
                        It 'tagged test' -Tag 'Fast', 'Unit' {
                            1 | Should-Be 1
                        }

                        Context 'Filtering' -Tag 'Ctx' {
                            It 'untagged test' {
                                2 | Should-Be 2
                            }
                        }
                    }
                }

                $c = New-PesterConfiguration
                $c.Run.ScriptBlock = $sb
                $c.Output.Verbosity = 'Detailed'
                $c.Output.RenderMode = 'Plaintext'
                $c.Output.ShowTags = $ShowTags

                $records = Invoke-Pester -Configuration $c 6>&1
                ($records | ForEach-Object { $_.ToString() }) -join [Environment]::NewLine
            }
        }

        It 'does not render tags when the option is off (default behaviour is unchanged)' {
            $out = Invoke-PesterCapturingOutput -ShowTags $false
            $out | Should-MatchString 'Describing Planets'
            $out | Should-MatchString '\[\+\] tagged test'
            $out | Should-NotMatchString '\[Tags:'
        }

        It 'renders block tags on the Describe line when the option is on' {
            $out = Invoke-PesterCapturingOutput -ShowTags $true
            $out | Should-MatchString 'Describing Planets \[Tags: Slow\]'
        }

        It 'renders block tags on the Context line when the option is on' {
            $out = Invoke-PesterCapturingOutput -ShowTags $true
            $out | Should-MatchString 'Context Filtering \[Tags: Ctx\]'
        }

        It 'renders test tags on the It line when the option is on' {
            $out = Invoke-PesterCapturingOutput -ShowTags $true
            $out | Should-MatchString '\[\+\] tagged test \[Tags: Fast, Unit\]'
        }

        It 'leaves untagged blocks and tests unchanged when the option is on' {
            $out = Invoke-PesterCapturingOutput -ShowTags $true
            $untaggedLine = @($out -split [Environment]::NewLine) | Where-Object { $_ -match '\[\+\] untagged test' }
            $untaggedLine | Should-NotMatchString '\[Tags:'
        }
    }
}
