Set-StrictMode -Version Latest

InModuleScope -ModuleName Pester {

    Describe "Should -Throw" {
        Context "Basic functionality" {
            It "given scriptblock that throws an exception it passes" {
                { throw } | Should -Throw
            }

            It "given scriptblock that does not throw an exception it fails" {
                { { 1 + 1 } | Should -Throw } | Verify-AssertionFailed
            }

            It "throws ArgumentException if null ScriptBlock is provided" {
                $err = { $null | Should -Throw } | Verify-Throw
                $err.Exception | Verify-Type ([System.ArgumentException])
            }

            It "returns nothing when -PassThru is not specified" {
                $err = { throw } | Should -Throw
                $err | Verify-Null
            }

            It "returns error when -PassThru is specified" {
                $err = { throw } | Should -Throw -PassThru
                $err | Verify-NotNull
                $err.Exception | Verify-Type ([System.Management.Automation.RuntimeException])
            }
        }

        Context "Matching error message" {
            It "given scriptblock that throws exception with the expected message it passes" {
                $expectedErrorMessage = "expected error message"
                { throw $expectedErrorMessage } | Should -Throw -ExpectedMessage $expectedErrorMessage
            }

            It "given scriptblock that throws exception with the expected message in UPPERCASE it passes" {
                $expectedErrorMessage = "expected error message"
                $errorMessage = $expectedErrorMessage.ToUpperInvariant()
                { throw $errorMessage } | Should -Throw -ExpectedMessage $expectedErrorMessage
            }

            It "given scriptblock that throws exception with a different message it fails" {
                $expectedErrorMessage = "expected error message"
                $unexpectedErrorMessage = "different error message"
                { { throw $unexpectedErrorMessage } | Should -Throw -ExpectedMessage $expectedErrorMessage } | Verify-AssertionFailed
            }

            It "given scriptblock that throws exception with message that contains the expected message it passes" {
                { throw 'expected error' } | Should -Throw -ExpectedMessage '*error*'
            }
        }

        Context "Matching ErrorId (FullyQualifiedErrorId)" {
            It "given scriptblock that throws exception with FullyQualifiedErrorId with the expected ErrorId it passes" {
                $expectedErrorId = "expected error id"
                $ScriptBlock = {
                    $errorRecord = New-Object System.Management.Automation.ErrorRecord(
                        (New-Object Exception),
                        $expectedErrorId,
                        'OperationStopped',
                        $null
                    )
                    throw $errorRecord
                }

                $ScriptBlock | Should -Throw -ErrorId $expectedErrorId
            }

            It "given scriptblock that throws exception with FullyQualifiedErrorId that contains the expected ErrorId it passes" {
                $expectedErrorId = "error id"
                $ScriptBlock = {
                    $errorRecord = New-Object System.Management.Automation.ErrorRecord(
                        (New-Object Exception),
                        "specific error id",
                        'OperationStopped',
                        $null
                    )
                    throw $errorRecord
                }

                $ScriptBlock | Should -Throw -ErrorId "*$expectedErrorId*"
            }

            It "given scriptblock that throws exception with FullyQualifiedErrorId that is different from the expected ErrorId it fails" {
                $unexpectedErrorId = "different error id"
                $expectedErrorId = "expected error id"

                $ScriptBlock = {
                    $errorRecord = New-Object System.Management.Automation.ErrorRecord(
                        (New-Object Exception),
                        $unexpectedErrorId,
                        'OperationStopped',
                        $null
                    )
                    throw $errorRecord
                }

                { $ScriptBlock | Should -Throw -ErrorId $expectedErrorId } | Verify-AssertionFailed
            }
        }

        Context 'Matching exception type' {
            It "given scriptblock that throws exception with the expected type it passes" {
                { throw [System.ArgumentException]"message" } | Should -Throw -ExceptionType ([System.ArgumentException])
            }

            It "given scriptblock that throws exception with a sub-type of the expected type it passes" {
                { throw [ArgumentNullException]"message" } | Should -Throw -ExceptionType ([System.ArgumentException])
            }

            It "given scriptblock that throws errorrecord with the expected exception type it passes" {
                $ScriptBlock = {
                    $errorRecord = New-Object System.Management.Automation.ErrorRecord(
                        (New-Object System.ArgumentException),
                        "id",
                        'OperationStopped',
                        $null
                    )
                    throw $errorRecord
                }

                $ScriptBlock | Should -Throw -ExceptionType ([System.ArgumentException])
            }

            It "given scriptblock that throws exception with a different type than the expected type it fails" {
                { { throw [System.InvalidOperationException]"message" } | Should -Throw -ExceptionType ([System.ArgumentException]) } | Verify-AssertionFailed
            }

            It "given scriptblock that throws errorrecord with a different exception type it fails" {
                $ScriptBlock = {
                    $errorRecord = New-Object System.Management.Automation.ErrorRecord(
                        (New-Object System.InvalidOperationException),
                        "id",
                        'OperationStopped',
                        $null
                    )
                    throw $errorRecord
                }

                { $ScriptBlock | Should -Throw -ExceptionType ([System.ArgumentException]) } | Verify-AssertionFailed
            }
        }

        Context 'Assertion messages' {
            It 'returns the correct assertion message when no exception is thrown' {
                $err = { { } | Should -Throw } | Verify-AssertionFailed
                $err.Exception.Message | Verify-Equal "Expected an exception to be thrown, but no exception was thrown."
            }

            It 'returns the correct assertion message when type filter is used, but no exception is thrown' {
                $err = { { } | Should -Throw -ExceptionType ([System.ArgumentException]) } | Verify-AssertionFailed
                $err.Exception.Message | Verify-Equal "Expected an exception with type [System.ArgumentException] to be thrown, but no exception was thrown."
            }

            It 'returns the correct assertion message when message filter is used, but no exception is thrown' {
                $err = { { } | Should -Throw -ExpectedMessage 'message' } | Verify-AssertionFailed
                $err.Exception.Message | Verify-Equal "Expected an exception with message like 'message' to be thrown, but no exception was thrown."
            }

            It 'returns the correct assertion message when errorId filter is used, but no exception is thrown' {
                $err = { { } | Should -Throw -ErrorId 'id' } | Verify-AssertionFailed
                $err.Exception.Message | Verify-Equal "Expected an exception with FullyQualifiedErrorId 'id' to be thrown, but no exception was thrown."
            }

            It "returns the correct assertion message when message filter is used and contain escaped wildcard character" {
                $testDrive = (Get-PSDrive TestDrive).Root
                $testScriptPath = Join-Path $testDrive test.ps1
                Set-Content -Path $testScriptPath -Value "throw [ArgumentException]'[!]'"

                # use the real path of the script, because we don't know it beforehand
                $assertionMessage = "Expected an exception with message like '[]' to be thrown, but the message was '[!]'. from ##path##:1 char:" -replace "##path##", $testScriptPath

                $err = { { & $testScriptPath } | Should -Throw -ExpectedMessage '`[`]' } | Verify-AssertionFailed
                $err.Exception.Message -replace "(`r|`n)" -replace '\s+', ' ' -replace '(char:).*$', '$1' | Verify-Equal $assertionMessage
            }

            It 'hints at wildcard matching when the message is identical except for unescaped wildcard characters' {
                # #1793: -ExpectedMessage matches with -like, so [ ] * ? are wildcards. When the expected
                # and actual messages look identical, the failure is baffling without a hint pointing at it.
                $testDrive = (Get-PSDrive TestDrive).Root
                $testScriptPath = Join-Path $testDrive test.ps1
                Set-Content -Path $testScriptPath -Value "throw 'value is [1]'"

                # spell out the whole expected message (the hint sits before the 'from <path>' location)
                $assertionMessage = "Expected an exception with message like 'value is [1]' to be thrown, but the message was 'value is [1]'. Note: -ExpectedMessage matches using wildcards (-like). The messages are identical except for the wildcard characters [ ] * ? in -ExpectedMessage. Escape them with a backtick (``[) or use [System.Management.Automation.WildcardPattern]::Escape() to match them literally."

                $err = { { & $testScriptPath } | Should -Throw -ExpectedMessage 'value is [1]' } | Verify-AssertionFailed
                $err.Exception.Message -replace "(`r|`n)", ' ' -replace '\s+', ' ' -replace ' from .*$', '' | Verify-Equal $assertionMessage
            }

            It 'does not hint at wildcard matching when the messages genuinely differ' {
                $testDrive = (Get-PSDrive TestDrive).Root
                $testScriptPath = Join-Path $testDrive test.ps1
                Set-Content -Path $testScriptPath -Value "throw 'error1'"

                $err = { { & $testScriptPath } | Should -Throw -ExpectedMessage 'error2' } | Verify-AssertionFailed
                if ($err.Exception.Message -like '*matches using wildcards*') {
                    throw "Did not expect the wildcard hint, but got: $($err.Exception.Message)"
                }
            }

            It 'returns the correct assertion message when exceptions messages differ' {
                $testDrive = (Get-PSDrive TestDrive).Root
                $testScriptPath = Join-Path $testDrive test.ps1
                Set-Content -Path $testScriptPath -Value "throw 'error1'"

                # use the real path of the script, because we don't know it beforehand
                $assertionMessage = "Expected an exception with message like 'error2' to be thrown, but the message was 'error1'. from ##path##:1 char:" -replace "##path##", $testScriptPath

                $err = { { & $testScriptPath } | Should -Throw -ExpectedMessage error2 } | Verify-AssertionFailed
                $err.Exception.Message -replace "(`r|`n)" -replace '\s+', ' ' -replace '(char:).*$', '$1' | Verify-Equal $assertionMessage
            }

            It 'returns the correct assertion message when reason is specified' {
                $testDrive = (Get-PSDrive TestDrive).Root
                $testScriptPath = Join-Path $testDrive test.ps1
                Set-Content -Path $testScriptPath -Value "throw 'error1'"

                # use the real path of the script, because we don't know it beforehand
                $assertionMessage = "Expected an exception with message like 'error2' to be thrown, because reason, but the message was 'error1'. from ##path##:1 char:" -replace "##path##", $testScriptPath

                $err = { { & $testScriptPath } | Should -Throw -ExpectedMessage error2 -Because 'reason' } | Verify-AssertionFailed
                $err.Exception.Message -replace "(`r|`n)" -replace '\s+', ' ' -replace '(char:).*$', '$1' | Verify-Equal $assertionMessage
            }

            Context "parameter combintation, returns the correct assertion message" {
                It "given scriptblock that throws an exception where <notMatching> parameter(s) don't match, it fails with correct assertion message$([System.Environment]::NewLine)actual:   id <actualId>, message <actualMess>, type <actualType>$([System.Environment]::NewLine)expected: id <expectedId>, message <expectedMess> type <expectedType>" -TestCases @(
                    @{  actualId = "-id"; actualMess = "+mess"; actualType = ([System.InvalidOperationException])
                        expectedId = "+id"; expectedMess = "+mess"; expectedType = ([System.InvalidOperationException])
                        notMatching = 1; assertionMessage = "Expected an exception with type [System.InvalidOperationException], message like '+mess' and FullyQualifiedErrorId '+id' to be thrown, but the FullyQualifiedErrorId was '-id'. from ##path##:8 char:"
                    }

                    @{  actualId = "-id"; actualMess = "-mess"; actualType = ([System.InvalidOperationException])
                        expectedId = "+id"; expectedMess = "+mess"; expectedType = ([System.InvalidOperationException])
                        notMatching = 2; assertionMessage = "Expected an exception with type [System.InvalidOperationException], message like '+mess' and FullyQualifiedErrorId '+id' to be thrown, but the message was '-mess' and the FullyQualifiedErrorId was '-id'. from ##path##:8 char:"
                    }

                    @{  actualId = "+id"; actualMess = "-mess"; actualType = ([System.ArgumentException])
                        expectedId = "+id"; expectedMess = "+mess"; expectedType = ([System.InvalidOperationException])
                        notMatching = 2; assertionMessage = "Expected an exception with type [System.InvalidOperationException], message like '+mess' and FullyQualifiedErrorId '+id' to be thrown, but the exception type was [System.ArgumentException] and the message was '-mess'. from ##path##:8 char:"
                    }

                    @{  actualId = "-id"; actualMess = "+mess"; actualType = ([System.ArgumentException])
                        expectedId = "+id"; expectedMess = "+mess"; expectedType = ([System.InvalidOperationException])
                        notMatching = 2; assertionMessage = "Expected an exception with type [System.InvalidOperationException], message like '+mess' and FullyQualifiedErrorId '+id' to be thrown, but the exception type was [System.ArgumentException] and the FullyQualifiedErrorId was '-id'. from ##path##:8 char:"
                    }

                    @{  actualId = "-id"; actualMess = "-mess"; actualType = ([System.ArgumentException])
                        expectedId = "+id"; expectedMess = "+mess"; expectedType = ([System.InvalidOperationException])
                        notMatching = 3; assertionMessage = "Expected an exception with type [System.InvalidOperationException], message like '+mess' and FullyQualifiedErrorId '+id' to be thrown, but the exception type was [System.ArgumentException], the message was '-mess' and the FullyQualifiedErrorId was '-id'. from ##path##:8 char:"
                    }
                ) {
                    $exception = New-Object ($actualType.FullName) $actualMess
                    $errorRecord = New-Object System.Management.Automation.ErrorRecord (
                        $exception,
                        $actualId,
                        'OperationStopped',
                        $null
                    )

                    # build a script that will throw an error record, and populate it with the actual data
                    $testDrive = (Get-PSDrive TestDrive).Root
                    $testScriptPath = Join-Path $testDrive test.ps1
                    Set-Content -Path $testScriptPath -Value "
                        `$errorRecord = New-Object System.Management.Automation.ErrorRecord(
                            (New-Object $($actualType.FullName) '$actualMess'),
                            '$actualId',
                            'OperationStopped',
                            `$null
                        )
                        throw `$errorRecord
                    "

                    # make sure we constructed the error correctly
                    $err = { & $testScriptPath } | Verify-Throw

                    $err.FullyQualifiedErrorId | Verify-Equal $actualId
                    $err.Exception | Verify-Type $actualType
                    $err.Exception.Message | Verify-Equal $actualMess

                    # use the real path of the script, because we don't know it beforehand
                    $assertionMessage = $assertionMessage -replace "##path##", $testScriptPath

                    # do the actual test
                    $err = { { & $testScriptPath } | Should -Throw -ExpectedMessage $expectedMess -ErrorId $expectedId -ExceptionType $expectedType } | Verify-AssertionFailed
                    # replace newlines, spacing, and everything after 'char:` because
                    # it's powershell version specific, and we are not formatting it ourselves
                    $err.Exception.Message -replace "(`r|`n)" -replace '\s+', ' ' -replace '(char:).*$', '$1' | Verify-Equal $assertionMessage
                }
            }
        }
    }

    Describe "Should -Not -Throw" {
        Context "Basic functionality" {
            It "given scriptblock that does not throw an exception it passes" {
                { } | Should -Not -Throw
            }

            It "given scriptblock that throws an exception it fails" {
                { { throw } | Should -Not -Throw } | Verify-AssertionFailed
            }

            It "given scriptblock that throws an exception it fails, even if the messages match " {
                { { throw "message" } | Should -Not -Throw -ExpectedMessage "message" } | Verify-AssertionFailed
            }

            # this might seem odd, but the filters are there to refine exceptions that were thrown
            # but for Should -Not -Throw it should not matter what properties the exception has,
            # once *any* exception was thrown it should fail
            It "given scriptblock that throws an exception it fails, even if the messages do not match " {
                { { throw "dummy" } | Should -Not -Throw -ExpectedMessage "message" } | Verify-AssertionFailed
            }

            It "throws ArgumentException if null ScriptBlock is provided" {
                $err = { $null | Should -Not -Throw } | Verify-Throw
                $err.Exception | Verify-Type ([System.ArgumentException])
            }

        }

        Context 'Assertion messages' {
            It 'returns the correct assertion message when an exception is thrown' {
                $err = { { throw } | Should -Not -Throw -Because 'reason' } | Verify-AssertionFailed
                $err.Exception.Message -replace "(`r|`n)" -replace '\s+', ' ' -replace ' "ScriptHalted"', '' -replace " from.*" | Verify-Equal "Expected no exception to be thrown, because reason, but an exception was thrown"
            }
        }
    }

    Describe "Get-DoMessagesMatch" {
        It "given the same messages it returns true" {
            $message = "expected"
            Get-DoValuesMatch $message $message | Verify-True
        }

        It "given different messages it returns false" {
            Get-DoValuesMatch "unexpected" "some expected message" | Verify-False
        }

        It "given no expectation it returns true" {
            Get-DoValuesMatch "any error message" <#expectation is null #> | Verify-True
        }

        It "given empty message and no expectation it returns true" {
            Get-DoValuesMatch "" <#expectation is null#>  | Verify-True
        }


        It "given empty message and empty expectation it returns true" {
            Get-DoValuesMatch "" "" | Verify-True
        }

        It "given message that contains the expectation it returns true" {
            Get-DoValuesMatch "this is a long error message" "*long error*" | Verify-True
        }
    }
}
