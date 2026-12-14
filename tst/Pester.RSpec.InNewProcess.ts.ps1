param ([switch] $PassThru, [switch] $NoBuild)

Get-Module P, PTestHelpers, Pester, Axiom | Remove-Module

Import-Module $PSScriptRoot\p.psm1 -DisableNameChecking
Import-Module $PSScriptRoot\axiom\Axiom.psm1 -DisableNameChecking
Import-Module $PSScriptRoot\PTestHelpers.psm1 -DisableNameChecking

if (-not $NoBuild) { & "$PSScriptRoot\..\build.ps1" }
Import-Module $PSScriptRoot\..\bin\Pester.psd1

$global:PesterPreference = @{
    Debug = @{
        ShowFullErrors = $true
    }
}
$PSDefaultParameterValues = @{}

i -PassThru:$PassThru {
    b "Interactive execution" {
        t "Works with directly invoked testfile using Describe" {
            # https://github.com/pester/Pester/issues/1771

            $temp = [IO.Path]::GetTempPath()
            $testpath = Join-Path $temp "$([Guid]::NewGuid().Guid).tests.ps1"

            try {
                $c = 'Describe "d" { It "i" { 1 | Should -Be 1 } }'
                Set-Content -Path $testpath -Value $c

                $sb = [scriptblock]::Create("`$global:PesterPreference = [PesterConfiguration]@{Output=@{Verbosity='Detailed';RenderMode='ConsoleColor'}}; & $testpath")

                $output = Invoke-InNewProcess -ScriptBlock $sb

                $passedTests = $output | Select-String -SimpleMatch -Pattern '[+]' -Context 1, 0
                $passedTests | Verify-NotNull
                @($passedTests).Count | Verify-Equal 1
                $passedTests.Context.PreContext | Verify-Equal "Describing d"
            }
            finally {
                Remove-Item -Path $testpath
            }
        }

        t "Works with directly invoked testfile using Context" {
            $temp = [IO.Path]::GetTempPath()
            $testpath = Join-Path $temp "$([Guid]::NewGuid().Guid).tests.ps1"

            try {
                $c = 'Context "c" { It "i" { 1 | Should -Be 1 } }'
                Set-Content -Path $testpath -Value $c

                $sb = [scriptblock]::Create("`$global:PesterPreference = [PesterConfiguration]@{Output=@{Verbosity='Detailed';RenderMode='ConsoleColor'}}; & $testpath")

                $output = Invoke-InNewProcess -ScriptBlock $sb

                $passedTests = $output | Select-String -SimpleMatch -Pattern '[+]' -Context 1, 0
                $passedTests | Verify-NotNull
                @($passedTests).Count | Verify-Equal 1
                $passedTests.Context.PreContext | Verify-Equal "Context c"
            }
            finally {
                Remove-Item -Path $testpath
            }
        }

        t "Works with directly invoked testfile with root-level BeforeDiscovery" {
            # Making sure variables in root-level BeforeDiscovery aren't set in session scope = available in Run-phase
            # https://github.com/pester/Pester/issues/2092
            $temp = [IO.Path]::GetTempPath()
            $testpath = Join-Path $temp "$([Guid]::NewGuid().Guid).tests.ps1"

            try {
                $c = 'BeforeDiscovery { $myDiscoveryVar = 123 }; Describe "d" { It "i" { $myDiscoveryVar | Should -BeNullOrEmpty; 1 | Should -Be 1 } }'
                Set-Content -Path $testpath -Value $c

                $sb = [scriptblock]::Create("`$global:PesterPreference = [PesterConfiguration]@{Output=@{Verbosity='Detailed';RenderMode='ConsoleColor'}}; & $testpath")

                $output = Invoke-InNewProcess -ScriptBlock $sb

                $passedTests = $output | Select-String -SimpleMatch -Pattern '[+]' -Context 1, 0
                $passedTests | Verify-NotNull
                @($passedTests).Count | Verify-Equal 1
                $passedTests.Context.PreContext | Verify-Equal "Describing d"
            }
            finally {
                Remove-Item -Path $testpath
            }
        }

        t "Works with directly invoked parameterized testfile using Describe" {
            # https://github.com/pester/Pester/issues/1784

            $temp = [IO.Path]::GetTempPath()
            $testpath = Join-Path $temp "$([Guid]::NewGuid().Guid).tests.ps1"

            try {
                $c = 'param([Parameter(Mandatory)]$File, $MyValue = 1) Describe "d - <File>" { It "i" { $MyValue | Should -Be 1 } }'
                Set-Content -Path $testpath -Value $c

                $sb = [scriptblock]::Create("`$global:PesterPreference = [PesterConfiguration]@{Output=@{Verbosity='Detailed';RenderMode='ConsoleColor'}}; & $testpath -File 'demo.ps1'")

                $output = Invoke-InNewProcess -ScriptBlock $sb

                $passedTests = $output | Select-String -SimpleMatch -Pattern '[+]' -Context 1, 0
                $passedTests | Verify-NotNull
                @($passedTests).Count | Verify-Equal 1
                $passedTests.Context.PreContext | Verify-Equal "Describing d - demo.ps1"
            }
            finally {
                Remove-Item -Path $testpath
            }
        }

        t "Works with directly invoked parameterized testfile using Context" {
            $temp = [IO.Path]::GetTempPath()
            $testpath = Join-Path $temp "$([Guid]::NewGuid().Guid).tests.ps1"

            try {
                $c = 'param([Parameter(Mandatory)]$File, $MyValue = 1) Context "c - <File>" { It "i" { $MyValue | Should -Be 1 } }'
                Set-Content -Path $testpath -Value $c

                $sb = [scriptblock]::Create("`$global:PesterPreference = [PesterConfiguration]@{Output=@{Verbosity='Detailed';RenderMode='ConsoleColor'}}; & $testpath -File 'demo.ps1'")

                $output = Invoke-InNewProcess -ScriptBlock $sb

                $passedTests = $output | Select-String -SimpleMatch -Pattern '[+]' -Context 1, 0
                $passedTests | Verify-NotNull
                @($passedTests).Count | Verify-Equal 1
                $passedTests.Context.PreContext | Verify-Equal "Context c - demo.ps1"
            }
            finally {
                Remove-Item -Path $testpath
            }
        }

        t "Works with directly invoked parameterized testfile with root-level BeforeDiscovery" {
            # Also making sure variables in root-level BeforeDiscovery aren't set in session scope = available in Run-phase
            # https://github.com/pester/Pester/issues/2092
            $temp = [IO.Path]::GetTempPath()
            $testpath = Join-Path $temp "$([Guid]::NewGuid().Guid).tests.ps1"

            try {
                $c = 'param([Parameter(Mandatory)]$File, $MyValue = 1) BeforeDiscovery { $myDiscoveryVar = 123 }; Describe "d - <File>" { It "i" { $myDiscoveryVar | Should -BeNullOrEmpty; $MyValue | Should -Be 1 } }'
                Set-Content -Path $testpath -Value $c

                $sb = [scriptblock]::Create("`$global:PesterPreference = [PesterConfiguration]@{Output=@{Verbosity='Detailed';RenderMode='ConsoleColor'}}; & $testpath -File 'demo.ps1'")

                $output = Invoke-InNewProcess -ScriptBlock $sb

                $passedTests = $output | Select-String -SimpleMatch -Pattern '[+]' -Context 1, 0
                $passedTests | Verify-NotNull
                @($passedTests).Count | Verify-Equal 1
                $passedTests.Context.PreContext | Verify-Equal "Describing d - demo.ps1"
            }
            finally {
                Remove-Item -Path $testpath
            }
        }

        t "Invokes Pester only once for testfile with multiple root-level blocks" {
            $temp = [IO.Path]::GetTempPath()
            $testpath = Join-Path $temp "$([Guid]::NewGuid().Guid).tests.ps1"

            try {
                $c = 'Describe "d1" { It "i" { 1 | Should -Be 1 } }; Describe "d2" { It "i2" { 1 | Should -Be 1 } }'
                Set-Content -Path $testpath -Value $c

                $sb = [scriptblock]::Create("`$global:PesterPreference = [PesterConfiguration]@{Output=@{Verbosity='Detailed';RenderMode='ConsoleColor'}}; & $testpath")

                $output = Invoke-InNewProcess -ScriptBlock $sb

                # file is executed once so two describe blocks should be reported, not four.
                $passedTests = $output | Select-String -SimpleMatch -Pattern '[+]' -Context 1, 0
                $passedTests | Verify-NotNull
                @($passedTests).Count | Verify-Equal 2
                $passedTests[0].Context.PreContext | Verify-Equal "Describing d1"
                $passedTests[1].Context.PreContext | Verify-Equal "Describing d2"
            }
            finally {
                Remove-Item -Path $testpath
            }
        }

        t "Works when invoking multiple files from a parent script" {
            $temp = [IO.Path]::GetTempPath()
            $testpath = Join-Path $temp "$([Guid]::NewGuid().Guid).tests.ps1"
            $testpath2 = Join-Path $temp "$([Guid]::NewGuid().Guid).tests.ps1"
            $scriptPath = Join-Path $temp "$([Guid]::NewGuid().Guid).ps1"

            try {
                # setup testfiles
                $c = 'Describe "d1" { It "i" { 1 | Should -Be 1 } }'
                Set-Content -Path $testpath -Value $c
                $c = 'Describe "d2" { It "i" { 1 | Should -Be 1 } }'
                Set-Content -Path $testpath2 -Value $c
                # setup parent script
                $c = "'before'; . '$testpath'; . '$testpath2'; 'after'"
                Set-Content -Path $scriptPath -Value $c

                $sb = [scriptblock]::Create("`$global:PesterPreference = [PesterConfiguration]@{Output=@{Verbosity='Detailed';RenderMode='ConsoleColor'}}; & $scriptPath")
                $output = Invoke-InNewProcess -ScriptBlock $sb

                # assert that both files were executed once
                $passedTests = $output | Select-String -SimpleMatch -Pattern '[+]' -Context 1, 0
                $passedTests | Verify-NotNull
                @($passedTests).Count | Verify-Equal 2
                $passedTests[0].Context.PreContext | Verify-Equal "Describing d1"
                $passedTests[1].Context.PreContext | Verify-Equal "Describing d2"

                # assert that end of parent script was executed because parent script should not be exited
                $output[-1] | Verify-Equal 'after'
            }
            finally {
                Remove-Item -Path $testpath
                Remove-Item -Path $testpath2
                Remove-Item -Path $scriptPath
            }
        }

        t "Does not invoke remaining code in file after interactive execution" {
            $temp = [IO.Path]::GetTempPath()
            $testpath = Join-Path $temp "$([Guid]::NewGuid().Guid).tests.ps1"

            try {
                $c = 'Describe "d" { It "i" { 1 | Should -Be 1 } }; "DONOTSHOWME"'
                Set-Content -Path $testpath -Value $c

                $sb = [scriptblock]::Create("`$global:PesterPreference = [PesterConfiguration]@{Output=@{Verbosity='Detailed';RenderMode='ConsoleColor'}}; & $testpath")

                $output = Invoke-InNewProcess -ScriptBlock $sb

                # assert it run successfully
                $passedTests = $output | Select-String -SimpleMatch -Pattern '[+]' -Context 1, 0
                $passedTests | Verify-NotNull
                @($passedTests).Count | Verify-Equal 1
                $passedTests.Context.PreContext | Verify-Equal "Describing d"

                # assert that last line is from Pester, not DONOTSHOWME
                $output[-1] -notmatch 'DONOTSHOWME' | Verify-True
                $output[-1] -match 'Tests Passed' | Verify-True
            }
            finally {
                Remove-Item -Path $testpath
            }
        }

        t "Keeps original exit code from Invoke-Pester" {
            $temp = [IO.Path]::GetTempPath()
            $testpath = Join-Path $temp "$([Guid]::NewGuid().Guid).tests.ps1"

            try {
                $c = 'Describe "d" { It "i" { 1 | Should -Be 2 }; It "i2" { 1 | Should -Be 2 } }'
                Set-Content -Path $testpath -Value $c

                $sb = [scriptblock]::Create("`$global:PesterPreference = [PesterConfiguration]@{Output=@{Verbosity='Detailed'}}; & $testpath; `"ExitCode=`$LASTEXITCODE`"")

                $output = Invoke-InNewProcess -ScriptBlock $sb

                # assert it run as expected
                $failedTests = $output | Select-String -SimpleMatch -Pattern '[-]'
                $failedTests | Verify-NotNull
                @($failedTests).Count | Verify-Equal 2

                # assert that exit code from script was 2 (number of failing tests) which is set by Invoke-Pester
                $output[-1] | Verify-Equal 'ExitCode=2'
            }
            finally {
                Remove-Item -Path $testpath
            }
        }
    }

    b "Exit codes" {

        t "Exitcode is -1 when the test path is invalid" {
            $temp = [IO.Path]::GetTempPath()
            $testpath = Join-Path $temp "$([Guid]::NewGuid().Guid).txt"

            try {
                # Use an existing non-ps1 file to fail before test execution starts.
                Set-Content -Path $testpath -Value 'not a PowerShell test file'
                $sb = [scriptblock]::Create("
                    `$global:LASTEXITCODE = 42
                    Invoke-Pester -Path '$testpath' -Output None 2>`$null
                    `"ExitCode=`$LASTEXITCODE`"
                ")

                $output = Invoke-InNewProcess -ScriptBlock $sb

                $output[-1] | Verify-Equal 'ExitCode=-1'
            }
            finally {
                Remove-Item -Path $testpath
            }
        }

        t "Exitcode is -1 when an end plugin fails after a successful run" {
            $sb = {
                $pesterModule = Get-Module Pester
                $plugin = & $pesterModule {
                    # Fail after the passing test has completed.
                    New-PluginObject -Name 'FailOnEnd' -End {
                        throw 'Internal failure after a successful run.'
                    }
                }
                & $pesterModule { param($p) $script:additionalPlugins = $p } $plugin

                $global:LASTEXITCODE = 42
                Invoke-Pester -Configuration ([PesterConfiguration]@{
                        Run    = @{ ScriptBlock = { Describe 'd' { It 'i' { 1 | Should -Be 1 } } } }
                        Output = @{ Verbosity = 'None' }
                    }) 2>$null
                "ExitCode=$LASTEXITCODE"
            }

            $output = Invoke-InNewProcess -ScriptBlock $sb

            $output[-1] | Verify-Equal 'ExitCode=-1'
        }

        t "Exitcode is set to 0 without exiting the process when tests pass, even when some executable fails within test" {
            $temp = [IO.Path]::GetTempPath()
            $testpath = Join-Path $temp "$([Guid]::NewGuid().Guid).tests.ps1"
            $powershell = (Get-Process -Id $pid).Path

            try {
                $c = "
                Describe 'd' {
                    It 'i' {
                        # an executable exits with 99 (we use powershell as the executable, because we know it will work cross platform)
                        & '$powershell' -Command { exit 99 }
                        `$LASTEXITCODE | Should -Be 99
                    }
                }"
                Set-Content -Path $testpath -Value $c

                $sb = [scriptblock]::Create("
                try {
                    Invoke-Pester -Configuration ([PesterConfiguration]@{ Run = @{ Path = '$testpath'; Exit = `$true } })
                    `$exitCode = `$LASTEXITCODE
                }
                finally {
                    # exitcode was set to 99 in the test because the test passed,
                    # BUT after the run the exit code should be 0 because all tests pass
                    # AND we should NOT exit the process even though Run.Exit is enabled
                    # to allow running multiple successful runs in the same process.
                    # So to ensure we did not exit too early we set exitcode and
                    # check it in finally.

                    if (`$null -eq `$exitCode) {
                        throw 'Pester exited the process prematurely, `$exitcode variable was not set.'
                    }

                    if (0 -ne `$exitCode) {
                        throw `"`$exitCode is not 0.`"
                    }
                }
                ")

                $output = Invoke-InNewProcess -ScriptBlock $sb

                $passedTests = $output | Select-String -SimpleMatch -Pattern '[+]'
                $passedTests | Verify-NotNull
                @($passedTests).Count | Verify-Equal 1
                $LASTEXITCODE | Verify-Equal 0
            }
            finally {
                Remove-Item -Path $testpath
            }
        }

        t "Exitcode is set to the number of failed tests and the process exits when tests fail, even when some executable fails within test" {
            $temp = [IO.Path]::GetTempPath()
            $testpath = Join-Path $temp "$([Guid]::NewGuid().Guid).tests.ps1"
            $powershell = (Get-Process -Id $pid).Path

            try {
                $c = "
                Describe 'd' {
                    It 'i' {
                        # an executable exits with 99 (we use powershell as the executable, because we know it will work cross platform)
                        # we use this to fail the test
                        & '$powershell' -Command { exit 99 }
                        `$LASTEXITCODE | Should -Be 0
                    }
                }"
                Set-Content -Path $testpath -Value $c

                $sb = [scriptblock]::Create("
                try {
                    Invoke-Pester -Configuration ([PesterConfiguration]@{ Run = @{ Path = '$testpath'; Exit = `$true } })
                    `$codeAfterPester = `$true
                }
                finally {
                    # exitcode was set to 99 because one test failed in the test
                    # but some test failed we should immediately fail and the codeAfterPester should not run

                    if (`$codeAfterPester) {
                        throw 'Pester did not exit the process immediately, `$codeAfterPester should not run.'
                    }
                }
                ")

                $output = Invoke-InNewProcess -ScriptBlock $sb

                $passedTests = $output | Select-String -SimpleMatch -Pattern '[-]'
                $passedTests | Verify-NotNull
                @($passedTests).Count | Verify-Equal 1
                $LASTEXITCODE | Verify-Equal 1
            }
            finally {
                Remove-Item -Path $testpath
            }
        }
    }

    b 'Running in PSHost without UI' {
        # Making sure Pester works in a custom host
        t 'Executes successfully without errors' {
            $pesterPath = Get-Module Pester | Select-Object -ExpandProperty Path
            try {
                $ps = [PowerShell]::Create()
                $ps.AddCommand('Set-StrictMode').AddParameter('Version', 'Latest') > $null
                $ps.AddStatement().AddScript("Import-Module '$pesterPath' -Force") > $null
                $ps.AddStatement().AddScript("Invoke-Pester -Container (New-PesterContainer -ScriptBlock { Describe 'd' { It 'i' { 1 | Should -Be 1 } } }) -PassThru") > $null
                $res = $ps.Invoke()

                "$($ps.Streams.Error)" | Verify-Equal ''
                $ps.HadErrors | Verify-False
                $res.PassedCount | Verify-Equal 1
                # Information-stream introduced in PSv5 for Write-Host output
                if ($PSVersionTable.PSVersion.Major -ge 5) { $ps.Streams.Information -match '<ScriptBlock>' | Verify-NotNull }
            }
            finally {
                $ps.Dispose()
            }
        }
    }

    b '$WhatIfPreference does not break Pester' {
        t 'Invoke-Pester succeeds when $WhatIfPreference is $true' {
                $sb = {
                    $WhatIfPreference = $true

                    $PesterPreference = [PesterConfiguration]::Default
                    $PesterPreference.Output.Verbosity = 'None'

                    $container = New-PesterContainer -ScriptBlock {
                        Describe 'd1' {
                            It 'i1' {
                                1 | Should -Be 1
                            }
                        }
                    }
                    $r = Invoke-Pester -Container $container -PassThru
                    if ($r.FailedCount -ne 0) { throw "Expected 0 failures, got $($r.FailedCount)" }
                    if ($r.PassedCount -ne 1) { throw "Expected 1 passed, got $($r.PassedCount)" }
                }

                $output = Invoke-InNewProcess $sb
                $whatIfLines = $output | Select-String -Pattern 'What if:'
                @($whatIfLines).Count | Verify-Equal 0
        }
    }

    b 'User alias shadowing internal helper does not break Pester' {
        # https://github.com/pester/Pester/issues/2113
        # A user module (for example ListFunctions) can export an alias whose name collides with
        # one of Pester's short internal helpers (like 'any'). PowerShell resolves aliases before
        # functions and walks the scope chain up to global, so the alias shadowed our helper and
        # Invoke-Pester crashed with a ParameterBindingException before running any test.
        t 'Invoke-Pester succeeds when a global alias shadows the internal any helper' {
            $sb = {
                # Mimic ListFunctions' Assert-AnyObject: a command with a mandatory
                # [ScriptBlock] $Condition parameter, exposed through the alias 'any'.
                function Assert-AnyObject {
                    param([Parameter(Mandatory)][ScriptBlock] $Condition)
                }
                Set-Alias -Name any -Value Assert-AnyObject -Scope Global

                $PesterPreference = [PesterConfiguration]::Default
                $PesterPreference.Output.Verbosity = 'None'

                $container = New-PesterContainer -ScriptBlock {
                    Describe 'd1' {
                        It 'i1' {
                            1 | Should -Be 1
                        }
                    }
                }
                $r = Invoke-Pester -Container $container -PassThru
                if ($r.FailedCount -ne 0) { throw "Expected 0 failures, got $($r.FailedCount)" }
                if ($r.PassedCount -ne 1) { throw "Expected 1 passed, got $($r.PassedCount)" }

                # Reached only if Invoke-Pester ran to completion instead of crashing.
                'REGRESSION-2113-OK'
            }

            $output = Invoke-InNewProcess $sb
            $output | Select-String -SimpleMatch -Pattern 'REGRESSION-2113-OK' | Verify-NotNull
        }
    }

    b 'Knows the required assembly version however it was imported' {
        # The required version comes from the manifest PrivateData, which PowerShell only fills in
        # when the module is imported through its manifest. Imported by the root module instead,
        # which is the path Get-Module reports and the path Invoke-InNewProcess re-imports, the
        # required version was unset, the check compared the loaded version against $null, and that
        # is always False, so the assembly version check silently did nothing. The manifest is read
        # only when a check has something to report, so this calls the function that reads it.
        t 'Rejects an older assembly when Pester is imported by its root module' {
            $pesterRootModule = Get-Module Pester | Select-Object -ExpandProperty Path
            $powershell = Get-Process -Id $pid | Select-Object -ExpandProperty Path

            # Single quotes only, and one line. On Windows PowerShell the arguments of a native
            # command are passed with the legacy rules, which mangle embedded double quotes.
            $command = "Import-Module '$pesterRootModule' -Force; & (Get-Module Pester) { `$v = Get-RequiredAssemblyVersion; 'required=' + `$v + ' olderIsRejected=' + ([version]'5.9.1.0' -lt `$v) }"
            $output = & $powershell -NoProfile -Command $command 2>&1

            # The comparison is the thing that silently returned False. It can only be True when the
            # required version was read, so this covers both the read and the comparison.
            $output -join "`n" | Verify-Like '*olderIsRejected=True*'
        }
    }

    b 'Refuses to load next to Pester 4' {
        # https://github.com/pester/Pester/issues/3103
        # Pester 4 has no Pester.dll, so the assembly version check has nothing to look at. Both
        # majors loaded into one session made a Pester 4 run print two summaries that disagree and
        # report zero tests, with a corrupted TestGroups stack written as a non-terminating error.
        t 'Import fails and names the loaded Pester 4 version' {
            # The manifest, not the psm1 that Get-Module reports as Path. The version in the message
            # comes from the manifest, and importing the psm1 directly leaves it unset.
            $pesterPath = Join-Path (Get-Module Pester | Select-Object -ExpandProperty ModuleBase) 'Pester.psd1'
            $powershell = Get-Process -Id $pid | Select-Object -ExpandProperty Path
            $root = Join-Path ([IO.Path]::GetTempPath()) "$([Guid]::NewGuid().Guid)"
            $fakePesterManifest = Join-Path $root 'Pester.psd1'

            try {
                $null = New-Item -Path $root -ItemType Directory -Force
                # A stand-in for Pester 4, because the check only reads the version of the loaded
                # module. Installing the real Pester 4 on every CI image buys nothing here.
                Set-Content -Path (Join-Path $root 'Pester.psm1') -Value 'function Describe { }'
                Set-Content -Path $fakePesterManifest -Value "@{ ModuleVersion = '4.10.0'; RootModule = 'Pester.psm1'; FunctionsToExport = @('Describe') }"

                # Single quotes only, and one line. On Windows PowerShell the arguments of a native
                # command are passed with the legacy rules, which mangle embedded double quotes.
                $command = "Import-Module '$fakePesterManifest' -Force; try { Import-Module '$pesterPath' -Force; 'IMPORT-SUCCEEDED' } catch { 'IMPORT-FAILED: ' + `$_.Exception.Message }"
                $output = & $powershell -NoProfile -Command $command 2>&1

                $output -join "`n" | Verify-Like '*IMPORT-FAILED*Pester 6 cannot be loaded side by side with Pester 4 or older*Pester 4.10.0 is already loaded*'
            }
            finally {
                Remove-Item -Path $root -Recurse -Force
            }
        }
    }
}
