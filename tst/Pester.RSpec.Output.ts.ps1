param ([switch] $PassThru, [switch] $NoBuild)

Get-Module P, PTestHelpers, Pester, Axiom | Remove-Module

Import-Module $PSScriptRoot\p.psm1 -DisableNameChecking
Import-Module $PSScriptRoot\axiom\Axiom.psm1 -DisableNameChecking
Import-Module $PSScriptRoot\PTestHelpers.psm1 -DisableNameChecking

if (-not $NoBuild) { & "$PSScriptRoot\..\build.ps1" }
Import-Module $PSScriptRoot\..\bin\Pester.psd1

$global:PesterPreference = @{
    Debug  = @{
        ShowFullErrors         = $true
        WriteDebugMessages     = $false
        WriteDebugMessagesFrom = "Mock"
        ReturnRawResultObject  = $true
    }
    Output = @{
        Verbosity = "None"
    }
}
$PSDefaultParameterValues = @{}

i -PassThru:$PassThru {
    b 'Output in VSCode mode' {
        # VSCode-powershell Problem Matcher pattern
        # Storing the original pattern below for easier comparison and maintenance
        $titlePattern = ('^\\s*(?:\\[-\\]\\s+)(.*?)(?:\\s+\\d+\\.?\\d*\\s*m?s)(?:\\s+\\(\\d+\\.?\\d*m?s\\|\\d+\\.?\\d*m?s\\))?\\s*$' -replace '\\\\', '\')
        $atPattern = ('^\\s+[Aa]t\\s+([^,]+,)?(.+?):(\\s+line\\s+)?(\\d+)(\\s+char:\\d+)?$' -replace '\\\\', '\')

        t 'Matches problem pattern with single error' {
            $sb = {
                $env:TERM_PROGRAM = 'vscode'
                $psEditor = $null

                $container = New-PesterContainer -ScriptBlock {
                    Describe 'VSCode Output Test' {
                        It 'Single error' {
                            1 | Should -Be 2
                        }
                    }
                }
                Invoke-Pester -Container $container
            }

            $output = Invoke-InNewProcess -ScriptBlock $sb

            $hostSingleError = $output | Select-String -Pattern 'Single error' -Context 0, 1
            $hostSingleError.Line -match $titlePattern | Verify-True
            $hostSingleError.Context.PostContext[0] -match $atPattern | Verify-True
        }

        t 'Matches problem pattern with multiple errors' {
            $sb = {
                $env:TERM_PROGRAM = 'vscode'
                $psEditor = $null

                $PesterPreference = [PesterConfiguration]::Default
                $PesterPreference.Should.ErrorAction = 'Continue'

                $container = New-PesterContainer -ScriptBlock {
                    Describe 'VSCode Output Test' {
                        It 'Multiple errors' {
                            1 | Should -Be 2
                            1 | Should -Be 3
                        }
                    }
                }
                Invoke-Pester -Container $container
            }

            $output = Invoke-InNewProcess $sb

            $hostMultipleErrors = $output | Select-String -Pattern 'Multiple errors' -Context 0, 1
            $hostMultipleErrors.Count | Verify-Equal 2
            $hostMultipleErrors[0].Line -match $titlePattern | Verify-True
            $hostMultipleErrors[0].Context.PostContext[0] -match $atPattern | Verify-True
            $hostMultipleErrors[1].Line -match $titlePattern | Verify-True
            $hostMultipleErrors[1].Context.PostContext[0] -match $atPattern | Verify-True
        }
    }

    b 'Output for nested blocks' {
        t 'All describes and contexts are output in Detailed mode' {
            # we postpone output of Describe and Context till we expand the name
            # so without walking up the stack we don't output them automatically
            # https://github.com/pester/Pester/issues/1716

            $sb = {
                $PesterPreference = [PesterConfiguration]::Default
                $PesterPreference.Output.Verbosity = 'Detailed'
                $PesterPreference.Output.CIFormat = 'None'
                $PesterPreference.Output.RenderMode = 'ConsoleColor'

                $container = New-PesterContainer -ScriptBlock {
                    Describe 'd1' {
                        Context 'c1' {
                            It 'i1' {
                                1 | Should -Be 1
                            }

                            It 'i2' {
                                1 | Should -Be 1
                            }
                        }

                        Context 'c2' {
                            It 'i3' {
                                1 | Should -Be 1
                            }
                        }
                    }

                    Describe 'd failing' {
                        # this failed but we should still see "c failing" and "d failing" on the screen
                        Context 'c failing' {
                            BeforeAll { throw }

                            It 'i3' {
                                1 | Should -Be 1
                            }
                        }
                    }
                }
                Invoke-Pester -Container $container
            }

            $output = Invoke-InNewProcess $sb
            # only print the relevant part of output
            $null, $run = $output -join "`n" -split 'Running tests.'
            $run | Write-Host

            $describe1 = $output | Select-String -Pattern 'Describing d1\s*$'
            $context1 = $output | Select-String -Pattern 'Context c1\s*$'
            @($describe1).Count | Verify-Equal 1
            @($context1).Count | Verify-Equal 1

            $describeFailing = $output | Select-String -Pattern 'Describing d failing\s*$'
            $contextFailing = $output | Select-String -Pattern 'Context c1\s*$'
            @($describeFailing).Count | Verify-Equal 1
            @($contextFailing).Count | Verify-Equal 1
        }

        t 'All start markers are output when ShowStartMarkers is enabled' {
            $sb = {
                $PesterPreference = [PesterConfiguration]::Default
                $PesterPreference.Output.Verbosity = 'Detailed'
                $PesterPreference.Debug.ShowStartMarkers = $true
                $PesterPreference.Output.CIFormat = 'None'
                $PesterPreference.Output.RenderMode = 'ConsoleColor'

                $container = New-PesterContainer -ScriptBlock {
                    Describe 'd1' {
                        Context 'c1' {
                            It 'i1' {
                                1 | Should -Be 1
                            }

                            It 'i2' {
                                1 | Should -Be 1
                            }
                        }

                        Context 'c2' {
                            It 'i3' {
                                1 | Should -Be 1
                            }
                        }
                    }
                }
                Invoke-Pester -Container $container
            }

            $output = Invoke-InNewProcess $sb
            # only print the relevant part of output
            $null, $run = $output -join "`n" -split 'Running tests.'
            $run | Write-Host

            $i1Start = $output | Select-String -Pattern '\[\|\] i1\.\.\.$'
            @($i1Start).Count | Verify-Equal 1
            $i2Start = $output | Select-String -Pattern '\[\|\] i2\.\.\.$'
            @($i2Start).Count | Verify-Equal 1
            $i3Start = $output | Select-String -Pattern '\[\|\] i3\.\.\.$'
            @($i3Start).Count | Verify-Equal 1
        }

        t 'Start markers show the expanded name of a data-driven test (#2635)' {
            $sb = {
                $PesterPreference = [PesterConfiguration]::Default
                $PesterPreference.Output.Verbosity = 'Detailed'
                $PesterPreference.Debug.ShowStartMarkers = $true
                $PesterPreference.Output.CIFormat = 'None'
                $PesterPreference.Output.RenderMode = 'ConsoleColor'

                $container = New-PesterContainer -ScriptBlock {
                    Describe 'd1' {
                        It 'Iteration <_>' -ForEach (@(1..3)) {
                            1 | Should -Be 1
                        }
                    }
                }
                Invoke-Pester -Container $container
            }

            $output = Invoke-InNewProcess $sb
            # only print the relevant part of output
            $null, $run = $output -join "`n" -split 'Running tests.'
            $run | Write-Host

            # One marker per iteration, each with the value in it. All three used to read
            # '[|] Iteration <_>...' (#2635).
            @($output | Select-String -Pattern '\[\|\] Iteration 1\.\.\.$').Count | Verify-Equal 1
            @($output | Select-String -Pattern '\[\|\] Iteration 2\.\.\.$').Count | Verify-Equal 1
            @($output | Select-String -Pattern '\[\|\] Iteration 3\.\.\.$').Count | Verify-Equal 1
            @($output | Select-String -Pattern 'Iteration <_>').Count | Verify-Equal 0
        }
    }

    b 'Output for container test count in Normal mode' {
        t 'Passing container line shows the total test count' {
            $sb = {
                $PesterPreference = [PesterConfiguration]::Default
                $PesterPreference.Output.Verbosity = 'Normal'
                $PesterPreference.Output.CIFormat = 'None'
                $PesterPreference.Output.RenderMode = 'Plaintext'

                $container = New-PesterContainer -ScriptBlock {
                    Describe 'd1' {
                        It 'i1' {
                            1 | Should -Be 1
                        }

                        It 'i2' {
                            1 | Should -Be 1
                        }

                        It 'i3' {
                            1 | Should -Be 1
                        }
                    }
                }
                Invoke-Pester -Container $container
            }

            $output = Invoke-InNewProcess $sb
            # only print the relevant part of output
            $null, $run = $output -join "`n" -split 'Running tests.'
            $run | Write-Host

            $passingLine = $output | Select-String -Pattern '^\[\+\].*\(3 tests\)\s*$'
            @($passingLine).Count | Verify-Equal 1
        }

        t 'Passing container line uses singular test for a single test' {
            $sb = {
                $PesterPreference = [PesterConfiguration]::Default
                $PesterPreference.Output.Verbosity = 'Normal'
                $PesterPreference.Output.CIFormat = 'None'
                $PesterPreference.Output.RenderMode = 'Plaintext'

                $container = New-PesterContainer -ScriptBlock {
                    Describe 'd1' {
                        It 'i1' {
                            1 | Should -Be 1
                        }
                    }
                }
                Invoke-Pester -Container $container
            }

            $output = Invoke-InNewProcess $sb
            # only print the relevant part of output
            $null, $run = $output -join "`n" -split 'Running tests.'
            $run | Write-Host

            $passingLine = $output | Select-String -Pattern '^\[\+\].*\(1 test\)\s*$'
            @($passingLine).Count | Verify-Equal 1
        }

        t 'Detailed mode passing test lines do not include the container test count' {
            $sb = {
                $PesterPreference = [PesterConfiguration]::Default
                $PesterPreference.Output.Verbosity = 'Detailed'
                $PesterPreference.Output.CIFormat = 'None'
                $PesterPreference.Output.RenderMode = 'Plaintext'

                $container = New-PesterContainer -ScriptBlock {
                    Describe 'd1' {
                        It 'i1' {
                            1 | Should -Be 1
                        }

                        It 'i2' {
                            1 | Should -Be 1
                        }
                    }
                }
                Invoke-Pester -Container $container
            }

            $output = Invoke-InNewProcess $sb
            # only print the relevant part of output
            $null, $run = $output -join "`n" -split 'Running tests.'
            $run | Write-Host

            # Detailed shows per-test [+] lines, none of them should carry the "(N tests)" suffix
            $countSuffix = $output | Select-String -Pattern '\(\d+ tests?\)\s*$'
            @($countSuffix).Count | Verify-Equal 0
        }
    }

    b 'Output for container names' {
        t 'Script Block container names are output' {
            $sb = {
                $PesterPreference = [PesterConfiguration]::Default
                $PesterPreference.Output.Verbosity = 'Detailed'
                $PesterPreference.Output.CIFormat = 'None'
                $PesterPreference.Output.RenderMode = 'ConsoleColor'

                $container = New-PesterContainer -ScriptBlock {
                    Describe 'd1' {
                        It 'i1' {
                            1 | Should -Be 1
                        }
                    }
                }
                Invoke-Pester -Container $container
            }

            $output = Invoke-InNewProcess $sb
            # only print the relevant part of output
            $null, $run = $output -join "`n" -split 'Running tests.'
            $run | Write-Host

            $d1Running = $output | Select-String -Pattern '^Running tests from.*\<ScriptBlock\>.*$'
            @($d1Running).Count | Verify-Equal 1
        }
    }

    b 'Output for data-driven blocks' {
        t 'Each block generated from dataset is output' {
            # we incorrectly shared reference to the same framework data hashtable
            # so we only output the first context / describe, this test ensures each one is output
            # https://github.com/pester/Pester/issues/1759

            $sb = {
                $PesterPreference = [PesterConfiguration]::Default
                $PesterPreference.Output.Verbosity = 'Detailed'
                $PesterPreference.Output.RenderMode = 'ConsoleColor'

                $container = New-PesterContainer -ScriptBlock {
                    Describe 'd1 <value>' -ForEach @(
                        @{ Value = 'abc' }
                        @{ Value = 'def' }
                    ) {
                        It 'i1' {
                            1 | Should -Be 1
                        }
                    }
                }
                Invoke-Pester -Container $container
            }

            $output = Invoke-InNewProcess $sb
            # only print the relevant part of output
            $null, $run = $output -join "`n" -split 'Running tests.'
            $run | Write-Host

            $describe1 = $output | Select-String -Pattern 'Describing d1 abc\s*$'
            $describe2 = $output | Select-String -Pattern 'Describing d1 def\s*$'
            @($describe1).Count | Verify-Equal 1
            @($describe2).Count | Verify-Equal 1
        }

        t 'A failing BeforeAll is reported under the expanded block name (#2571)' {
            $sb = {
                $PesterPreference = [PesterConfiguration]::Default
                $PesterPreference.Output.Verbosity = 'Detailed'
                $PesterPreference.Output.RenderMode = 'ConsoleColor'
                $PesterPreference.Output.CIFormat = 'None'

                $container = New-PesterContainer -ScriptBlock {
                    Describe 'Test <_>' -ForEach @('a', 'b') {
                        BeforeAll { throw 'something' }
                        It 'is a or b' { $_ | Should -Match '[ab]' }
                    }
                }
                Invoke-Pester -Container $container
            }

            $output = Invoke-InNewProcess $sb
            # only print the relevant part of output
            $null, $run = $output -join "`n" -split 'Running tests.'
            $run | Write-Host

            # The error line and the summary at the end both name the iteration that failed. Both used
            # to print 'Test <_>', which is one name for two failures (#2571).
            @($output | Select-String -Pattern '\[-\] Describe Test a failed').Count | Verify-Equal 1
            @($output | Select-String -Pattern '\[-\] Describe Test b failed').Count | Verify-Equal 1
            @($output | Select-String -Pattern '^  - Test a$').Count | Verify-Equal 1
            @($output | Select-String -Pattern '^  - Test b$').Count | Verify-Equal 1
            @($output | Select-String -Pattern 'Test <_>').Count | Verify-Equal 0
        }
    }

    b 'Output for container names' {
        t 'Script Block container names are output when BeforeAll fails' {
            $sb = {
                $PesterPreference = [PesterConfiguration]::Default
                $PesterPreference.Output.Verbosity = 'Detailed'
                $PesterPreference.Output.RenderMode = 'ConsoleColor'
                $PesterPreference.Output.CIFormat = 'None'

                $container = New-PesterContainer -ScriptBlock {
                    BeforeAll {
                        throw 'bad error'
                    }
                    Describe 'd1' {
                        It 'i1' {
                            1 | Should -Be 1
                        }
                    }
                }
                Invoke-Pester -Container $container
            }

            $output = Invoke-InNewProcess $sb
            $null, $run = $output -join "`n" -split 'Running tests.'
            $run | Write-Host

            $run | Verify-Like '*[-]*<ScriptBlock>* failed with:*'
        }
    }

    b 'Tests that did not run because a setup failed (#2646)' {
        t 'A container whose BeforeAll fails lists them in Detailed output' {
            $sb = {
                $PesterPreference = [PesterConfiguration]::Default
                $PesterPreference.Output.Verbosity = 'Detailed'
                $PesterPreference.Output.RenderMode = 'ConsoleColor'
                $PesterPreference.Output.CIFormat = 'None'

                $container = New-PesterContainer -ScriptBlock {
                    BeforeAll { throw 'bad error' }
                    Describe 'd1' {
                        It 'i1' { }
                        It 'i2' { }
                    }
                    Describe 'd2' {
                        It 'i3' { }
                    }
                }
                Invoke-Pester -Container $container
            }

            $output = Invoke-InNewProcess $sb
            # only print the relevant part of output
            $null, $run = $output -join "`n" -split 'Running tests.'
            $run | Write-Host

            # The run reports three failed tests and used to name none of them.
            @($output | Select-String -Pattern '\[-\] d1\.i1$').Count | Verify-Equal 1
            @($output | Select-String -Pattern '\[-\] d1\.i2$').Count | Verify-Equal 1
            @($output | Select-String -Pattern '\[-\] d2\.i3$').Count | Verify-Equal 1
            @($output | Select-String -Pattern 'Tests Passed: 0, Failed: 3,').Count | Verify-Equal 1
        }

        t 'Normal output does not list them' {
            $sb = {
                $PesterPreference = [PesterConfiguration]::Default
                $PesterPreference.Output.Verbosity = 'Normal'
                $PesterPreference.Output.RenderMode = 'ConsoleColor'
                $PesterPreference.Output.CIFormat = 'None'

                $container = New-PesterContainer -ScriptBlock {
                    BeforeAll { throw 'bad error' }
                    Describe 'd1' {
                        It 'i1' { }
                    }
                }
                Invoke-Pester -Container $container
            }

            $output = Invoke-InNewProcess $sb
            $null, $run = $output -join "`n" -split 'Running tests.'
            $run | Write-Host

            @($output | Select-String -Pattern '\[-\] d1\.i1$').Count | Verify-Equal 0
        }

        t 'A block whose BeforeAll fails lists its own tests and the ones in blocks under it' {
            $sb = {
                $PesterPreference = [PesterConfiguration]::Default
                $PesterPreference.Output.Verbosity = 'Detailed'
                $PesterPreference.Output.RenderMode = 'ConsoleColor'
                $PesterPreference.Output.CIFormat = 'None'

                $container = New-PesterContainer -ScriptBlock {
                    Describe 'outer' {
                        It 'runs first' { }
                        Describe 'broken' {
                            BeforeAll { throw 'no' }
                            It 'i1' { }
                            Context 'nested' {
                                It 'i2' { }
                            }
                        }
                        It 'runs last' { }
                    }
                }
                Invoke-Pester -Container $container
            }

            $output = Invoke-InNewProcess $sb
            $null, $run = $output -join "`n" -split 'Running tests.'
            $run | Write-Host

            @($output | Select-String -Pattern '\[-\] outer\.broken\.i1$').Count | Verify-Equal 1
            @($output | Select-String -Pattern '\[-\] outer\.broken\.nested\.i2$').Count | Verify-Equal 1
            # The tests around the failing block ran and are reported as themselves.
            @($output | Select-String -Pattern '\[\+\] runs first').Count | Verify-Equal 1
            @($output | Select-String -Pattern '\[\+\] runs last').Count | Verify-Equal 1
        }

        t 'A test skipped by Run.SkipRemainingOnFailure is not listed' {
            $sb = {
                $PesterPreference = [PesterConfiguration]::Default
                $PesterPreference.Output.Verbosity = 'Detailed'
                $PesterPreference.Output.RenderMode = 'ConsoleColor'
                $PesterPreference.Output.CIFormat = 'None'
                $PesterPreference.Run.SkipRemainingOnFailure = 'Block'

                $container = New-PesterContainer -ScriptBlock {
                    Describe 'd1' {
                        It 'fails' { throw 'boom' }
                        It 'never runs' { }
                    }
                }
                Invoke-Pester -Container $container
            }

            $output = Invoke-InNewProcess $sb
            $null, $run = $output -join "`n" -split 'Running tests.'
            $run | Write-Host

            # It is skipped, not failed, and it already has a line of its own.
            @($output | Select-String -Pattern '\[!\] never runs').Count | Verify-Equal 1
            @($output | Select-String -Pattern '\[-\] d1\.never runs$').Count | Verify-Equal 0
        }

        t 'The list names the block the run generated, not the template' {
            $sb = {
                $PesterPreference = [PesterConfiguration]::Default
                $PesterPreference.Output.Verbosity = 'Detailed'
                $PesterPreference.Output.RenderMode = 'ConsoleColor'
                $PesterPreference.Output.CIFormat = 'None'

                $container = New-PesterContainer -ScriptBlock {
                    Describe 'Test <_>' -ForEach @('a') {
                        Context 'inner' {
                            BeforeAll { throw 'bad' }
                            It 'i1' { }
                        }
                    }
                }
                Invoke-Pester -Container $container
            }

            $output = Invoke-InNewProcess $sb
            $null, $run = $output -join "`n" -split 'Running tests.'
            $run | Write-Host

            # The path is built from the block, which carries the expanded name. A test's own
            # ExpandedPath is the one discovery gave it, and that still holds the template, so this
            # line read 'Test <_>.inner.i1' (#2571).
            @($output | Select-String -Pattern '\[-\] Test a\.inner\.i1$').Count | Verify-Equal 1
            @($output | Select-String -Pattern '\[-\] Test <_>\.inner\.i1$').Count | Verify-Equal 0
        }
    }

    b 'Write-PesterHostMessage' {
        t 'Ansi output includes colors when set and always reset' {
            $sb = {
                $cmd = & (Get-Module Pester) { Get-Command Write-PesterHostMessage }

                'Hello', 'both' | & $cmd -RenderMode 'Ansi' -ForegroundColor Green -BackgroundColor Blue
                'green' | & $cmd -RenderMode 'Ansi' -ForegroundColor Green
                'blue' | & $cmd -RenderMode 'Ansi'  -BackgroundColor Blue
                & $cmd 'NoColorsOnlyReset' -RenderMode 'Ansi'
            }

            $output = Invoke-InNewProcess -ScriptBlock $sb
            $esc = [char]27
            $expected = @(
                "$esc[92m$esc[104mHello$esc[0m",
                "$esc[92m$esc[104mboth$esc[0m",
                "$esc[92mgreen$esc[0m"
                "$esc[104mblue$esc[0m"
                "NoColorsOnlyReset$esc[0m"
            )

            $output -join "`n" | Verify-Equal ($expected -join "`n")
        }

        t 'Multiline string has ansi style at start of every line and reset at end of last line' {
            $sb = {
                $cmd = & (Get-Module Pester) { Get-Command Write-PesterHostMessage }

                "Hello`nWorld" | & $cmd -RenderMode 'Ansi' -ForegroundColor Green -BackgroundColor Blue
            }

            $output = Invoke-InNewProcess -ScriptBlock $sb
            $esc = [char]27
            $expected = @(
                "$esc[92m$esc[104mHello",
                "$esc[92m$esc[104mWorld$esc[0m"
            )

            $output -join "`n" | Verify-Equal ($expected -join "`n")
        }

        t 'Ansi and ConsoleColor output are equal' {
            $sb = {
                $cmd = & (Get-Module Pester) { Get-Command Write-PesterHostMessage }

                'Hello', 'world' | & $cmd -RenderMode 'Ansi'
                'No', 'NewLine' | & $cmd -RenderMode 'Ansi' -NoNewLine
                'hello', ('foo', 'bar') | & $cmd -RenderMode 'Ansi'
                'hello', ('no', 'newline') | & $cmd -RenderMode 'Ansi' -NoNewline
                & $cmd -Object 'foo', 'bar' -RenderMode 'Ansi' -Separator ';'

                'Hello', 'world' | & $cmd -RenderMode 'ConsoleColor'
                'No', 'NewLine' | & $cmd -RenderMode 'ConsoleColor' -NoNewLine
                'hello', ('foo', 'bar') | & $cmd -RenderMode 'ConsoleColor'
                'hello', ('no', 'newline') | & $cmd -RenderMode 'ConsoleColor' -NoNewline
                & $cmd -Object 'foo', 'bar' -RenderMode 'ConsoleColor' -Separator ';'
            }

            $output = Invoke-InNewProcess -ScriptBlock $sb

            # Output should be same without ANSI escaped sequences
            $ansiOutput = $output[0..4] -replace '\x1b\[[0-9;]*?m' -join "`n"
            $normalOutput = $output[5..9] -join "`n"
            $ansiOutput | Verify-Equal $normalOutput
        }

        t 'Plaintext and ConsoleColor output are equal' {
            $sb = {
                $cmd = & (Get-Module Pester) { Get-Command Write-PesterHostMessage }

                'Hello', 'world' | & $cmd -RenderMode 'Plaintext'
                'No', 'NewLine' | & $cmd -RenderMode 'Plaintext' -NoNewline
                'hello', ('foo', 'bar') | & $cmd -RenderMode 'Plaintext'
                'hello', ('no', 'newline') | & $cmd -RenderMode 'Plaintext' -NoNewline
                & $cmd -RenderMode 'Plaintext' -Object 'foo', 'bar' -Separator ';'

                'Hello', 'world' | & $cmd -RenderMode 'ConsoleColor'
                'No', 'NewLine' | & $cmd -RenderMode 'ConsoleColor' -NoNewLine
                'hello', ('foo', 'bar') | & $cmd -RenderMode 'ConsoleColor'
                'hello', ('no', 'newline') | & $cmd -RenderMode 'ConsoleColor' -NoNewline
                & $cmd -Object 'foo', 'bar' -RenderMode 'ConsoleColor' -Separator ';'
            }

            $output = Invoke-InNewProcess -ScriptBlock $sb

            # Output should be same without ANSI escaped sequences
            $plaintextOutput = $output[0..4] -join "`n"
            $normalOutput = $output[5..9] -join "`n"
            $normalOutput | Verify-Equal $plaintextOutput
        }

        t 'Output is equal to Write-Host' {
            $sb = {
                $cmd = & (Get-Module Pester) { Get-Command Write-PesterHostMessage }

                'Hello', 'world' | Write-Host
                'No', 'NewLine' | Write-Host -NoNewLine
                'hello', ('foo', 'bar') | Write-Host
                'hello', ('no', 'newline') | Write-Host -NoNewLine
                Write-Host -Object 'foo', 'bar' -Separator ';'

                'Hello', 'world' | & $cmd -RenderMode 'ConsoleColor'
                'No', 'NewLine' | & $cmd -RenderMode 'ConsoleColor' -NoNewLine
                'hello', ('foo', 'bar') | & $cmd -RenderMode 'ConsoleColor'
                'hello', ('no', 'newline') | & $cmd -RenderMode 'ConsoleColor' -NoNewline
                & $cmd -Object 'foo', 'bar' -RenderMode 'ConsoleColor' -Separator ';'
            }

            $output = Invoke-InNewProcess -ScriptBlock $sb

            # Output should be same without ANSI escaped sequences
            $writehostOutput = $output[0..4] -join "`n"
            $normalOutput = $output[5..9] -join "`n"
            $normalOutput | Verify-Equal $writehostOutput
        }
    }

    b "Code Coverage output" {
        t "Paths are relative to report root option when set" {
            $sb = [ScriptBlock]::Create(('
                $c = New-PesterConfiguration
                $c.Run.Path = "tst/testProjectsForMissingCoverage/CoverageTestFile.Missing.Tests.ps1"
                $c.Run.PassThru = $true
                $c.CodeCoverage.Enabled = $true
                $c.CodeCoverage.ExcludeTests = $true # default
                $c.Output.Verbosity = "Detailed"
                $c.Output.RenderMode = "Plaintext"

                $c.CodeCoverage.ReportRoot = "#currentDir#/testProjectsForMissingCoverage"

                $null = Invoke-Pester -Configuration $c
            ' -replace '#currentDir#', $PSScriptRoot))

            $output = Invoke-InNewProcess $sb
            $output | Write-Host

            $uncoveredLine = $output | where { $_ -like "*not covered*" }

            $uncoveredLine | Verify-Like 'CoverageTestFile.Missing.ps1*not covered*'
        }

        t "Paths are relative to repo root option when report root is not set" {
            $sb = {
                $c = New-PesterConfiguration
                $c.Run.Path = "tst/testProjectsForMissingCoverage/CoverageTestFile.Missing.Tests.ps1"
                $c.Run.PassThru = $true
                $c.CodeCoverage.Enabled = $true
                $c.CodeCoverage.ExcludeTests = $true # default
                $c.CodeCoverage.Path = "tst/testProjectsForMissingCoverage/CoverageTestFile.Missing.ps1"
                $c.Output.Verbosity = 'Detailed'
                $c.Output.RenderMode = 'Plaintext'

                $null = Invoke-Pester -Configuration $c
            }

            $output = Invoke-InNewProcess $sb
            $output | Write-Host

            $uncoveredLine = $output | where { $_ -like "*not covered*" }

            $uncoveredLine | Verify-Like ('tst/testProjectsForMissingCoverage/CoverageTestFile.Missing.ps1*not covered*' -replace '/', [System.IO.Path]::DirectorySeparatorChar)
        }
    }
}
