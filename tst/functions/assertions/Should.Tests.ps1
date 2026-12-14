Set-StrictMode -Version Latest

InModuleScope -ModuleName Pester {

    Describe -Tag "Acceptance" "Should" {
        It "can use the Be assertion" {
            1 | Should -Be 1
        }

        It "can use the Not Be assertion" {
            1 | Should -Not -Be 2
        }

        It "can use the BeNullOrEmpty assertion" {
            $null | Should -BeNullOrEmpty
            @()   | Should -BeNullOrEmpty
            ""    | Should -BeNullOrEmpty
        }

        It "can use the Not BeNullOrEmpty assertion" {
            @("foo") | Should -Not -BeNullOrEmpty
            "foo"    | Should -Not -BeNullOrEmpty
            "   "    | Should -Not -BeNullOrEmpty
            @(1, 2, 3) | Should -Not -BeNullOrEmpty
            12345    | Should -Not -BeNullOrEmpty
            $item1 = New-Object PSObject -Property @{Id = 1; Name = "foo" }
            $item2 = New-Object PSObject -Property @{Id = 2; Name = "bar" }
            @($item1, $item2) | Should -Not -BeNullOrEmpty
        }

        It "can handle exception thrown assertions" {
            { foo } | Should -Throw
        }

        It "can handle exception should not be thrown assertions" {
            { $foo = 1 } | Should -Not -Throw
        }

        It "can handle Exist assertion" {
            "TestDrive:" | Should -Exist
        }

        It "can handle the Match assertion" {
            "abcd1234" | Should -Match "d1"
        }

        It "can test for file contents" {
            "expected text" | Set-Content "TestDrive:\test.foo"
            "TestDrive:\test.foo" | Should -FileContentMatch "expected text"
        }

        It "ensures all assertion functions provide failure messages" {
            $assertionFunctions = @("ShouldBe", "ShouldThrow", "ShouldBeNullOrEmpty", "ShouldExist",
                "ShouldMatch", "ShouldFileContentMatch")
            $assertionFunctions | ForEach-Object {
                "function:$($_)FailureMessage" | Should -Exist
                "function:Not$($_)FailureMessage" | Should -Exist
            }
        }

        # TODO: understand the purpose of this test, perhaps some better wording
        Context "can process functions with empty output as input" {
            BeforeAll {
                function ReturnNothing {
                }
            }

            It 'throws using ErrorAction Stop' {
                { $(ReturnNothing) | Should -Not -BeNullOrEmpty -ErrorAction Stop } | Verify-Throw
            }

            It 'does not throw without ErrorAction Stop' {
                $errors = @( { $(ReturnNothing) | Should -Not -BeNullOrEmpty } | Verify-AssertionFailed)

                $errors.Count | Should -Be 1
            }
        }

        # Assertion messages aren't convention-based anymore, but we should probably still make sure
        # that our tests are complete (including negative tests) to verify the proper messages get
        # returned.  Those will need to exist in other tests files.

        <#
        It 'All failure message functions are present' {
            $assertionFunctions = Get-Command -CommandType Function -Module Pester |
                                  Select -ExpandProperty Name |
                                  Where { $_ -like 'Pester*' -and $_ -notlike '*FailureMessage' }

            $missingFunctions = @(
                foreach ($assertionFunction in $assertionFunctions)
                {
                    $positiveFailureMessage = "${assertionFunction}FailureMessage"
                    $negativeFailureMessage = "Not${assertionFunction}FailureMessage"

                    if (-not (Test-Path function:$positiveFailureMessage)) { $positiveFailureMessage }
                    if (-not (Test-Path function:$negativeFailureMessage)) { $negativeFailureMessage }
                }
            )

            [string]$missingFunctions | Should BeNullOrEmpty
        }
        #>
    }

    Describe 'Returning values from Should' {
        It 'Should -Be swallows the given object' {
            $user = [PSCustomObject]@{
                Name = "Jakub"
            }

            $returnedValue = $user | Should -Not -Be $null # just some test so we call the assertion
            $returnedValue | Should -BeNullOrEmpty # make sure the previous assertion returned nothing
        }
    }

    Describe 'Using Should without the main assertion switch' {
        It 'Should -Throw should be used when one of its parameters is used' {
            { throw "abc" } | Should -ErrorId "abc" # -Throw is not used
        }
    }

    Describe 'Using Should without MyInvocation when generating help' {
        It 'Get-Command Should -Syntax should show all help' {
            Get-Command Should -Syntax | Should -Not -BeNullOrEmpty
        }
    }

    Describe 'Providing the actual value by parameter instead of the pipeline (#2314)' {
        It 'compares an array given via -ActualValue / splatting the same as via the pipeline' {
            # https://github.com/pester/Pester/issues/2314
            # SupportsArrayInput assertions used to wrap a by-parameter value one level too deep.
            Should -ActualValue @(1, 2, 3) -Be -ExpectedValue @(1, 2, 3)

            $splat = @{ ActualValue = @(1, 2, 3); Be = $true; ExpectedValue = @(1, 2, 3) }
            Should @splat

            { Should -ActualValue @(1, 2, 3) -Be -ExpectedValue @(1, 2, 4) } | Verify-AssertionFailed
        }

        It 'counts an array given via -ActualValue with -HaveCount' {
            Should -ActualValue @(1, 2, 3) -HaveCount 3
            { Should -ActualValue @(1, 2, 3) -HaveCount 2 } | Verify-AssertionFailed
        }
    }

    Describe 'Legacy Should syntax without dashes (#3101)' {
        It 'names the dashed form of the operator' {
            { 1 | Should Be 1 } | Should -Throw -ExpectedMessage "*Legacy Should syntax (without dashes) is not supported. Use 'Should -Be' instead of 'Should Be'.*"
        }

        It 'puts a dash on both words of Should Not Be' {
            { 1 | Should Not Be 2 } | Should -Throw -ExpectedMessage "*Use 'Should -Not -Be' instead of 'Should Not Be'*"
        }

        It 'works for an operator that takes no value' {
            { $null | Should BeNullOrEmpty } | Should -Throw -ExpectedMessage "*Use 'Should -BeNullOrEmpty' instead of 'Should BeNullOrEmpty'*"
        }

        It 'points at the v4 to v5 migration guide' {
            { 1 | Should Be 1 } | Should -Throw -ExpectedMessage '*https://pester.dev/docs/migrations/v4-to-v5*'
        }

        It 'stays out of the way of a call broken across lines with backticks (#2138)' {
            # The line continuation is what made this check trouble the first time. The old regex
            # took any token after Should that was not a dash or an at sign, and a backtick is such a
            # token, so a call formatted over several lines threw. The operator has to start with a
            # letter now. This is the exact shape from #2138, which is why the check was removed in
            # #2445, so it stays here as a test.
            Should `
                -ActualValue 1 `
                -Be `
                -ExpectedValue 1
        }

        It 'leaves the supported syntax alone' {
            # The check looks at the text after Should, so every supported way of writing the call has
            # to stay out of its way: a dashed operator, splatting, and -ActualValue.
            1 | Should -Be 1
            1 | Should -Not -Be 2

            $splat = @{ ActualValue = 1; Be = $true; ExpectedValue = 1 }
            Should @splat

            Should -ActualValue 1 -Be -ExpectedValue 1
        }
    }
}
