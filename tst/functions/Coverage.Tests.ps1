Set-StrictMode -Version Latest

InModuleScope -ModuleName Pester {
    Describe 'Code Coverage Analysis' {
        BeforeAll {
            function Clear-WhiteSpace ($Text) {
                # clear whitespace in formatted xml so we can keep the XML in the test file
                # formatted and easily see changes in source control
                "$($Text -replace "(`t|`n|`r)"," " -replace "\s+"," " -replace "\s*<","<" -replace ">\s*", ">")".Trim()
            }

            $root = (Get-PSDrive TestDrive).Root

            $rootSubFolder = Join-Path -Path $root -ChildPath TestSubFolder
            $null = New-Item -Path $rootSubFolder -ItemType Directory -ErrorAction SilentlyContinue

            $testScriptPath = Join-Path -Path $root -ChildPath TestScript.ps1
            $testScript2Path = Join-Path -Path $root -ChildPath TestScript2.ps1
            $testScript3Path = Join-Path -Path $rootSubFolder -ChildPath TestScript3.ps1
            $testScriptStatementsPath = Join-Path -Path $root -ChildPath TestScriptStatements.ps1
            $testScriptExitPath = Join-Path -Path $root -ChildPath TestScriptExit.ps1

            $null = New-Item -Path $testScriptPath -ItemType File -ErrorAction SilentlyContinue

            Set-Content -Path $testScriptPath -Value @'
                function FunctionOne
                {
                    function NestedFunction
                    {
                        'I am the nested function.'
                        'I get fully executed.'
                    }

                    if ($true)
                    {
                        'I am functionOne'
                        NestedFunction
                    }

                    if ($false) { 'I cannot get called.' }

                    Invoke-Command { 'I get called.' }
                }

                function FunctionTwo
                {
                    'I am function two. I never get called.'
                }

                FunctionOne

'@
            # Classes have been introduced in PowerShell 5.0
            if ($PSVersionTable.PSVersion.Major -ge 5) {
                Add-Content -Path $testScriptPath -Value @'

                class MyBaseClass {
                    MyBaseClass()
                    {
                        'I am the constructor of base class.'
                    }
                }

                class MyClass : MyBaseClass
                {
                    MyClass() : base()
                    {
                        'I am the constructor.'
                    }

                    MethodOne()
                    {
                        'I am method one.'
                    }

                    hidden static MethodTwo()
                    {
                        'I am method two. I never get called.'
                    }
                }

                $class = [MyClass]::new()
                $class.MethodOne()

'@
            }
            else {
                # Before that, let's just create equivalent commands to above class with exact same line numbers
                Add-Content -Path $testScriptPath -Value @'

                #class MyBaseClass {
                    function MyBaseClass
                    {
                        'I am the constructor of base class.'
                    }
                #}

                #class MyClass
                #{
                    function MyClass
                    {
                        MyBaseClass # call the base constructor
                    }

                    function MethodOne
                    {
                        'I am method one.'
                    }

                    function MethodTwo
                    {
                        'I am method two. I never get called.'
                    }
                #}

                MyClass
                MethodOne

'@
            }

            $null = New-Item -Path $testScript2Path -ItemType File -ErrorAction SilentlyContinue

            Set-Content -Path $testScript2Path -Value @'
                'Some {0} file' `
                    -f `
                    'other'

'@

            $null = New-Item -Path $testScript3Path -ItemType File -ErrorAction SilentlyContinue

            Set-Content -Path $testScript3Path -Value @'
            'Some {0} file' `
                -f `
                'other'

'@

            $null = New-Item -Path $testScriptStatementsPath -ItemType File -ErrorAction SilentlyContinue

            Set-Content -Path $testScriptStatementsPath -Value @'
            try {
                try {
                    throw 'omg'
                }
                catch {
                    throw
                }
            }
            catch { }

            switch (1,2,3) {
                1 { continue; }
                2 { break }
                3 { 'I was skipped because 2 called break in switch.' }
            }

            :myBreakLabel foreach ($i in 1..100) {
                foreach ($o in 1) {
                    break myBreakLabel
                }
                'I was skipped by a labeled break.'
            }

            :myLoopLabel foreach ($i in 1) {
                foreach ($o in 1..100) {
                    continue myLoopLabel
                }
                'I was skipped by a labeled contiune.'
            }

            # These should not be included in code coverage
            & { return }
            & { return 123 }

            # will exit the script
            exit
'@

            $null = New-Item -Path $testScriptExitPath -ItemType File -ErrorAction SilentlyContinue

            Set-Content -Path $testScriptExitPath -Value @'
            # will exit the script, so keep in own file
            exit 123
'@
        }

        Context 'Entire file measured using <description>' -Foreach @(
            @{ UseBreakpoints = $true; Description = "breakpoints" }
            @{ UseBreakpoints = $false; Description = "Profiler based cc" }
        ) {
            BeforeAll {
                # TODO: renaming, breakpoints mean "code point of interests" in most cases here, not actual breakpoints
                # Path deliberately duplicated to make sure the code doesn't produce multiple breakpoints for the same commands
                $breakpoints = Enter-CoverageAnalysis -CodeCoverage $testScriptPath, $testScriptPath, $testScript2Path, $testScript3Path, $testScriptStatementsPath, $testScriptExitPath -UseBreakpoints $UseBreakpoints

                @($breakpoints).Count | Should-Be 40 -Because 'it has the proper number of breakpoints defined'

                $sb = {
                    $null = & $testScriptPath
                    $null = & $testScript2Path
                    $null = & $testScript3Path
                    $null = & $testScriptStatementsPath
                    $null = & $testScriptExitPath
                }

                if ($UseBreakpoints) {
                    # with breakpoints
                    & $sb
                }
                else {
                    $patched, $tracer = Start-TraceScript $breakpoints
                    try { & $sb } finally { Stop-TraceScript -Patched $patched }
                    $measure = $tracer.Hits
                }

                $coverageReport = Get-CoverageReport -CommandCoverage $breakpoints -Measure $measure
            }

            It 'Reports the proper number of executed commands' {
                $coverageReport.NumberOfCommandsExecuted | Should-Be 34
            }

            It 'Reports the proper number of analyzed commands' {
                $coverageReport.NumberOfCommandsAnalyzed | Should-Be 40
            }

            It 'Reports the proper number of analyzed files' {
                $coverageReport.NumberOfFilesAnalyzed | Should-Be 5
            }

            It 'Reports the proper number of missed commands' {
                $coverageReport.MissedCommands.Count | Should-Be 6
            }

            It 'Reports the correct missed command' {
                $coverageReport.MissedCommands[0].Command | Should-BeString "'I cannot get called.'"
                $coverageReport.MissedCommands[1].Command | Should-BeString "'I am function two. I never get called.'"
                $coverageReport.MissedCommands[2].Command | Should-BeString "'I am method two. I never get called.'"
                $coverageReport.MissedCommands[3].Command | Should-BeString "'I was skipped because 2 called break in switch.'"
                $coverageReport.MissedCommands[4].Command | Should-BeString "'I was skipped by a labeled break.'"
                $coverageReport.MissedCommands[5].Command | Should-BeString "'I was skipped by a labeled contiune.'"
            }

            It 'Reports the proper number of hit commands' {
                $coverageReport.HitCommands.Count | Should-Be 34
            }

            It 'Reports the correct hit command' {
                $coverageReport.HitCommands[0].Command | Should-BeString "'I am the nested function.'"
            }

            It 'Reports the correct class names' {
                $coverageReport.HitCommands[0].Class | Should-BeEmptyString
                # Classes have been introduced in PowerShell 5.0
                if ($PSVersionTable.PSVersion.Major -ge 5) {
                    $coverageReport.HitCommands[9].Class | Should-BeString 'MyBaseClass'
                    $coverageReport.HitCommands[10].Class | Should-BeString 'MyClass'
                    $coverageReport.MissedCommands[2].Class | Should-BeString 'MyClass'
                }
                else {
                    $coverageReport.HitCommands[9].Class | Should-BeNull
                    $coverageReport.MissedCommands[2].Class | Should-BeNull
                }
            }

            It 'Reports the correct function names' {
                $coverageReport.HitCommands[0].Function | Should-BeString 'NestedFunction'
                $coverageReport.HitCommands[2].Function | Should-BeString 'FunctionOne'
                $coverageReport.HitCommands[9].Function | Should-BeString 'MyBaseClass'
                $coverageReport.HitCommands[10].Function | Should-BeString 'MyClass'
                $coverageReport.MissedCommands[2].Function | Should-BeString 'MethodTwo'
            }

            It 'JaCoCo report must be correct' {
                [String]$jaCoCoReportXml = Get-JaCoCoReportXml -CommandCoverage $breakpoints -TotalMilliseconds 10000 -CoverageReport $coverageReport -ReportRoot $TestDrive
                $jaCoCoReportXml = $jaCoCoReportXml -replace 'Pester \([^\)]*', 'Pester (date'
                $jaCoCoReportXml = $jaCoCoReportXml -replace 'start="[0-9]*"', 'start=""'
                $jaCoCoReportXml = $jaCoCoReportXml -replace 'dump="[0-9]*"', 'dump=""'
                $jaCoCoReportXml = $jaCoCoReportXml -replace "$([System.Environment]::NewLine)", ''
                $jaCoCoReportXml = $jaCoCoReportXml -replace "$(Split-Path -Path $root -Leaf)", 'CommonRoot'
                $jaCoCoReportXml = $jaCoCoReportXml.Replace($root.Replace('\', '/'), '')
                (Clear-WhiteSpace $jaCoCoReportXml) | Should-Be (Clear-WhiteSpace '
                <?xml version="1.0" encoding="UTF-8" standalone="no"?>
                <!DOCTYPE report PUBLIC "-//JACOCO//DTD Report 1.1//EN" "report.dtd">
                <report name="Pester (date)">
                    <sessioninfo id="this" start="" dump="" />
                    <package name=".">
                        <class name="TestScript" sourcefilename="TestScript.ps1">
                            <method name="NestedFunction" desc="()" line="5">
                                <counter type="INSTRUCTION" missed="0" covered="2" />
                                <counter type="LINE" missed="0" covered="2" />
                                <counter type="METHOD" missed="0" covered="1" />
                            </method>
                            <method name="FunctionOne" desc="()" line="9">
                                <counter type="INSTRUCTION" missed="1" covered="6" />
                                <counter type="LINE" missed="0" covered="5" />
                                <counter type="METHOD" missed="0" covered="1" />
                            </method>
                            <method name="FunctionTwo" desc="()" line="22">
                                <counter type="INSTRUCTION" missed="1" covered="0" />
                                <counter type="LINE" missed="1" covered="0" />
                                <counter type="METHOD" missed="1" covered="0" />
                            </method>
                            <method name="&lt;script&gt;" desc="()" line="25">
                                <counter type="INSTRUCTION" missed="0" covered="3" />
                                <counter type="LINE" missed="0" covered="3" />
                                <counter type="METHOD" missed="0" covered="1" />
                            </method>
                            <method name="MyBaseClass.MyBaseClass" desc="()" line="31">
                                <counter type="INSTRUCTION" missed="0" covered="1" />
                                <counter type="LINE" missed="0" covered="1" />
                                <counter type="METHOD" missed="0" covered="1" />
                            </method>
                            <method name="MyClass.MyClass" desc="()" line="39">
                                <counter type="INSTRUCTION" missed="0" covered="1" />
                                <counter type="LINE" missed="0" covered="1" />
                                <counter type="METHOD" missed="0" covered="1" />
                            </method>
                            <method name="MyClass.MethodOne" desc="()" line="44">
                                <counter type="INSTRUCTION" missed="0" covered="1" />
                                <counter type="LINE" missed="0" covered="1" />
                                <counter type="METHOD" missed="0" covered="1" />
                            </method>
                            <method name="MyClass.MethodTwo" desc="()" line="49">
                                <counter type="INSTRUCTION" missed="1" covered="0" />
                                <counter type="LINE" missed="1" covered="0" />
                                <counter type="METHOD" missed="1" covered="0" />
                            </method>
                            <counter type="INSTRUCTION" missed="3" covered="14" />
                            <counter type="LINE" missed="2" covered="13" />
                            <counter type="METHOD" missed="2" covered="6" />
                            <counter type="CLASS" missed="0" covered="1" />
                        </class>
                        <class name="TestScript2" sourcefilename="TestScript2.ps1">
                            <method name="&lt;script&gt;" desc="()" line="1">
                                <counter type="INSTRUCTION" missed="0" covered="1" />
                                <counter type="LINE" missed="0" covered="1" />
                                <counter type="METHOD" missed="0" covered="1" />
                            </method>
                            <counter type="INSTRUCTION" missed="0" covered="1" />
                            <counter type="LINE" missed="0" covered="1" />
                            <counter type="METHOD" missed="0" covered="1" />
                            <counter type="CLASS" missed="0" covered="1" />
                        </class>
                        <class name="TestScriptExit" sourcefilename="TestScriptExit.ps1">
                            <method name="&lt;script&gt;" desc="()" line="2">
                                <counter type="INSTRUCTION" missed="0" covered="2" />
                                <counter type="LINE" missed="0" covered="1" />
                                <counter type="METHOD" missed="0" covered="1" />
                            </method>
                            <counter type="INSTRUCTION" missed="0" covered="2" />
                            <counter type="LINE" missed="0" covered="1" />
                            <counter type="METHOD" missed="0" covered="1" />
                            <counter type="CLASS" missed="0" covered="1" />
                        </class>
                        <class name="TestScriptStatements" sourcefilename="TestScriptStatements.ps1">
                            <method name="&lt;script&gt;" desc="()" line="3">
                                <counter type="INSTRUCTION" missed="3" covered="16" />
                                <counter type="LINE" missed="3" covered="14" />
                                <counter type="METHOD" missed="0" covered="1" />
                            </method>
                            <counter type="INSTRUCTION" missed="3" covered="16" />
                            <counter type="LINE" missed="3" covered="14" />
                            <counter type="METHOD" missed="0" covered="1" />
                            <counter type="CLASS" missed="0" covered="1" />
                        </class>
                        <sourcefile name="TestScript.ps1">
                            <line nr="5" mi="0" ci="1" mb="0" cb="0" />
                            <line nr="6" mi="0" ci="1" mb="0" cb="0" />
                            <line nr="9" mi="0" ci="1" mb="0" cb="0" />
                            <line nr="11" mi="0" ci="1" mb="0" cb="0" />
                            <line nr="12" mi="0" ci="1" mb="0" cb="0" />
                            <line nr="15" mi="1" ci="1" mb="0" cb="0" />
                            <line nr="17" mi="0" ci="2" mb="0" cb="0" />
                            <line nr="22" mi="1" ci="0" mb="0" cb="0" />
                            <line nr="25" mi="0" ci="1" mb="0" cb="0" />
                            <line nr="31" mi="0" ci="1" mb="0" cb="0" />
                            <line nr="39" mi="0" ci="1" mb="0" cb="0" />
                            <line nr="44" mi="0" ci="1" mb="0" cb="0" />
                            <line nr="49" mi="1" ci="0" mb="0" cb="0" />
                            <line nr="53" mi="0" ci="1" mb="0" cb="0" />
                            <line nr="54" mi="0" ci="1" mb="0" cb="0" />
                            <counter type="INSTRUCTION" missed="3" covered="14" />
                            <counter type="LINE" missed="2" covered="13" />
                            <counter type="METHOD" missed="2" covered="6" />
                            <counter type="CLASS" missed="0" covered="1" />
                        </sourcefile>
                        <sourcefile name="TestScript2.ps1">
                            <line nr="1" mi="0" ci="1" mb="0" cb="0" />
                            <counter type="INSTRUCTION" missed="0" covered="1" />
                            <counter type="LINE" missed="0" covered="1" />
                            <counter type="METHOD" missed="0" covered="1" />
                            <counter type="CLASS" missed="0" covered="1" />
                        </sourcefile>
                        <sourcefile name="TestScriptExit.ps1">
                            <line nr="2" mi="0" ci="2" mb="0" cb="0" />
                            <counter type="INSTRUCTION" missed="0" covered="2" />
                            <counter type="LINE" missed="0" covered="1" />
                            <counter type="METHOD" missed="0" covered="1" />
                            <counter type="CLASS" missed="0" covered="1" />
                        </sourcefile>
                        <sourcefile name="TestScriptStatements.ps1">
                            <line nr="3" mi="0" ci="2" mb="0" cb="0" />
                            <line nr="6" mi="0" ci="1" mb="0" cb="0" />
                            <line nr="11" mi="0" ci="1" mb="0" cb="0" />
                            <line nr="12" mi="0" ci="1" mb="0" cb="0" />
                            <line nr="13" mi="0" ci="1" mb="0" cb="0" />
                            <line nr="14" mi="1" ci="0" mb="0" cb="0" />
                            <line nr="17" mi="0" ci="1" mb="0" cb="0" />
                            <line nr="18" mi="0" ci="1" mb="0" cb="0" />
                            <line nr="19" mi="0" ci="1" mb="0" cb="0" />
                            <line nr="21" mi="1" ci="0" mb="0" cb="0" />
                            <line nr="24" mi="0" ci="1" mb="0" cb="0" />
                            <line nr="25" mi="0" ci="1" mb="0" cb="0" />
                            <line nr="26" mi="0" ci="1" mb="0" cb="0" />
                            <line nr="28" mi="1" ci="0" mb="0" cb="0" />
                            <line nr="32" mi="0" ci="1" mb="0" cb="0" />
                            <line nr="33" mi="0" ci="2" mb="0" cb="0" />
                            <line nr="36" mi="0" ci="1" mb="0" cb="0" />
                            <counter type="INSTRUCTION" missed="3" covered="16" />
                            <counter type="LINE" missed="3" covered="14" />
                            <counter type="METHOD" missed="0" covered="1" />
                            <counter type="CLASS" missed="0" covered="1" />
                        </sourcefile>
                        <counter type="INSTRUCTION" missed="6" covered="33" />
                        <counter type="LINE" missed="5" covered="29" />
                        <counter type="METHOD" missed="2" covered="9" />
                        <counter type="CLASS" missed="0" covered="4" />
                    </package>
                    <package name="TestSubFolder">
                        <class name="TestSubFolder/TestScript3" sourcefilename="TestScript3.ps1">
                            <method name="&lt;script&gt;" desc="()" line="1">
                                <counter type="INSTRUCTION" missed="0" covered="1" />
                                <counter type="LINE" missed="0" covered="1" />
                                <counter type="METHOD" missed="0" covered="1" />
                            </method>
                            <counter type="INSTRUCTION" missed="0" covered="1" />
                            <counter type="LINE" missed="0" covered="1" />
                            <counter type="METHOD" missed="0" covered="1" />
                            <counter type="CLASS" missed="0" covered="1" />
                        </class>
                        <sourcefile name="TestScript3.ps1">
                            <line nr="1" mi="0" ci="1" mb="0" cb="0" />
                            <counter type="INSTRUCTION" missed="0" covered="1" />
                            <counter type="LINE" missed="0" covered="1" />
                            <counter type="METHOD" missed="0" covered="1" />
                            <counter type="CLASS" missed="0" covered="1" />
                        </sourcefile>
                        <counter type="INSTRUCTION" missed="0" covered="1" />
                        <counter type="LINE" missed="0" covered="1" />
                        <counter type="METHOD" missed="0" covered="1" />
                        <counter type="CLASS" missed="0" covered="1" />
                    </package>
                    <counter type="INSTRUCTION" missed="6" covered="34" />
                    <counter type="LINE" missed="5" covered="30" />
                    <counter type="METHOD" missed="2" covered="10" />
                    <counter type="CLASS" missed="0" covered="5" />
                </report>
                ')
            }

            It 'Cobertura report must be correct' {
                [String]$coberturaReportXml = Get-CoberturaReportXml -TotalMilliseconds 10000 -CoverageReport $coverageReport -ReportRoot $TestDrive
                $coberturaReportXml = $coberturaReportXml -replace 'timestamp="[0-9]*"', 'timestamp=""'
                $coberturaReportXml = $coberturaReportXml -replace "$([System.Environment]::NewLine)", ''
                $coberturaReportXml = $coberturaReportXml.Replace($root, 'CommonRoot')
                $coberturaReportXml = $coberturaReportXml.Replace($root.Replace('\', '/'), 'CommonRoot')
                (Clear-WhiteSpace $coberturaReportXml) | Should-Be (Clear-WhiteSpace '
                <?xml version="1.0" ?>
                <!DOCTYPE coverage SYSTEM "coverage-loose.dtd">
                <coverage lines-valid="35" lines-covered="30" line-rate="0.857142857142857" branches-valid="0"
                    branches-covered="0" branch-rate="1" timestamp="" version="0.1">
                    <sources>
                        <source>CommonRoot</source>
                    </sources>
                    <packages>
                        <package name="" line-rate="0.852941176470588" branch-rate="0">
                            <classes>
                                <class name="TestScript.ps1" filename="TestScript.ps1" line-rate="0.866666666666667"
                                    branch-rate="1">
                                    <methods>
                                        <method name="FunctionOne" signature="()">
                                            <lines>
                                                <line number="9" hits="1" />
                                                <line number="11" hits="1" />
                                                <line number="12" hits="1" />
                                                <line number="15" hits="1" />
                                                <line number="17" hits="2" />
                                            </lines>
                                        </method>
                                        <method name="FunctionTwo" signature="()">
                                            <lines>
                                                <line number="22" hits="0" />
                                            </lines>
                                        </method>
                                        <method name="MyBaseClass.MyBaseClass" signature="()">
                                            <lines>
                                                <line number="31" hits="1" />
                                            </lines>
                                        </method>
                                        <method name="MyClass.MethodOne" signature="()">
                                            <lines>
                                                <line number="44" hits="1" />
                                            </lines>
                                        </method>
                                        <method name="MyClass.MethodTwo" signature="()">
                                            <lines>
                                                <line number="49" hits="0" />
                                            </lines>
                                        </method>
                                        <method name="MyClass.MyClass" signature="()">
                                            <lines>
                                                <line number="39" hits="1" />
                                            </lines>
                                        </method>
                                        <method name="NestedFunction" signature="()">
                                            <lines>
                                                <line number="5" hits="1" />
                                                <line number="6" hits="1" />
                                            </lines>
                                        </method>
                                    </methods>
                                    <lines>
                                        <line number="5" hits="1" />
                                        <line number="6" hits="1" />
                                        <line number="9" hits="1" />
                                        <line number="11" hits="1" />
                                        <line number="12" hits="1" />
                                        <line number="15" hits="1" />
                                        <line number="17" hits="2" />
                                        <line number="22" hits="0" />
                                        <line number="25" hits="1" />
                                        <line number="31" hits="1" />
                                        <line number="39" hits="1" />
                                        <line number="44" hits="1" />
                                        <line number="49" hits="0" />
                                        <line number="53" hits="1" />
                                        <line number="54" hits="1" />
                                    </lines>
                                </class>
                                <class name="TestScript2.ps1" filename="TestScript2.ps1" line-rate="1"
                                    branch-rate="1">
                                    <methods />
                                    <lines>
                                        <line number="1" hits="1" />
                                    </lines>
                                </class>
                                <class name="TestScriptExit.ps1" filename="TestScriptExit.ps1" line-rate="1"
                                    branch-rate="1">
                                    <methods />
                                    <lines>
                                        <line number="2" hits="2" />
                                    </lines>
                                </class>
                                <class name="TestScriptStatements.ps1" filename="TestScriptStatements.ps1"
                                    line-rate="0.823529411764706" branch-rate="1">
                                    <methods />
                                    <lines>
                                        <line number="3" hits="2" />
                                        <line number="6" hits="1" />
                                        <line number="11" hits="1" />
                                        <line number="12" hits="1" />
                                        <line number="13" hits="1" />
                                        <line number="14" hits="0" />
                                        <line number="17" hits="1" />
                                        <line number="18" hits="1" />
                                        <line number="19" hits="1" />
                                        <line number="21" hits="0" />
                                        <line number="24" hits="1" />
                                        <line number="25" hits="1" />
                                        <line number="26" hits="1" />
                                        <line number="28" hits="0" />
                                        <line number="32" hits="1" />
                                        <line number="33" hits="2" />
                                        <line number="36" hits="1" />
                                    </lines>
                                </class>
                            </classes>
                        </package>
                        <package name="TestSubFolder" line-rate="1" branch-rate="0">
                            <classes>
                                <class name="TestScript3.ps1" filename="TestSubFolder/TestScript3.ps1" line-rate="1"
                                    branch-rate="1">
                                    <methods />
                                    <lines>
                                        <line number="1" hits="1" />
                                    </lines>
                                </class>
                            </classes>
                        </package>
                    </packages>
                </coverage>
                ')
            }

            It 'Keeps a file that is not under the report root, instead of cutting or throwing (#3138)' {
                # A covered file does not have to be under Run.RepoRoot: a repository in a deep
                # worktree folder can cover a file under /tmp. The name was cut by length, which threw
                # when the root was the longer of the two and cut into the path when it was not a
                # prefix. JaCoCo leaves such a path alone and so does this now.
                $unrelatedRoot = Join-Path $root ('deeper' * 20)
                [String]$xml = Get-CoberturaReportXml -TotalMilliseconds 10000 -CoverageReport $coverageReport -ReportRoot $unrelatedRoot
                $expected = (Join-Path $root 'TestScript.ps1').Replace('\', '/')
                $xml | Should-BeLikeString "*$expected*"
            }

            It 'JaCoCo returns empty string when there are 0 analyzed commands' {
                $coverageReport = [PSCustomObject] @{ NumberOfCommandsAnalyzed = 0 }
                [String]$jaCoCoReportXml = Get-JaCoCoReportXml -CommandCoverage @{} -TotalMilliseconds 10000 -CoverageReport $coverageReport -ReportRoot $TestDrive
                $jaCoCoReportXml | Should-NotBe $null
                $jaCoCoReportXml | Should-BeEmptyString
            }

            It 'Cobertura returns empty string when there are 0 analyzed commands' {
                $coverageReport = [PSCustomObject] @{ NumberOfCommandsAnalyzed = 0 }
                [String]$coberturaReportXml = Get-CoberturaReportXml -CoverageReport $coverageReport -TotalMilliseconds 10000 -ReportRoot $TestDrive
                $coberturaReportXml | Should-NotBe $null
                $coberturaReportXml | Should-BeEmptyString
            }

            It 'Reports the right line numbers' {
                $coverageReport.HitCommands[$coverageReport.NumberOfCommandsExecuted - 1].Line | Should-Be 1
                $coverageReport.HitCommands[$coverageReport.NumberOfCommandsExecuted - 1].StartLine | Should-Be 1
                $coverageReport.HitCommands[$coverageReport.NumberOfCommandsExecuted - 1].EndLine | Should-Be 3
            }

            It 'Reports the right column numbers' {
                $coverageReport.HitCommands[$coverageReport.NumberOfCommandsExecuted - 1].StartColumn | Should-Be 13
                $coverageReport.HitCommands[$coverageReport.NumberOfCommandsExecuted - 1].EndColumn | Should-Be 24
            }

            AfterAll {
                if ($UseBreakpoints) {
                    Exit-CoverageAnalysis -CommandCoverage $breakpoints
                }
            }
        }

        Context 'Single function with missed commands using <description>' -Foreach @(
            @{ UseBreakpoints = $true; Description = "breakpoints" }
            @{ UseBreakpoints = $false; Description = "Profiler based cc" }
        ) {
            BeforeAll {
                $breakpoints = Enter-CoverageAnalysis -CodeCoverage @{Path = $testScriptPath; Function = 'FunctionTwo' } -UseBreakpoints $UseBreakpoints
                @($breakpoints).Count | Should-Be 1 -Because "it has the proper number of breakpoints defined"

                if ($UseBreakpoints) {
                    & $testScriptPath
                }
                else {
                    $patched, $tracer = Start-TraceScript $breakpoints
                    try { & $testScriptPath } finally { Stop-TraceScript -Patched $patched }
                    $measure = $tracer.Hits
                }

                $coverageReport = Get-CoverageReport -CommandCoverage $breakpoints -Measure $measure
            }

            It 'Reports the proper number of executed commands' {
                $coverageReport.NumberOfCommandsExecuted | Should-Be 0
            }

            It 'Reports the proper number of analyzed commands' {
                $coverageReport.NumberOfCommandsAnalyzed | Should-Be 1
            }

            It 'Reports the proper number of missed commands' {
                $coverageReport.MissedCommands.Count | Should-Be 1
            }

            It 'Reports the correct missed command' {
                $coverageReport.MissedCommands[0].Command | Should-BeString "'I am function two. I never get called.'"
            }

            It 'Reports the proper number of hit commands' {
                $coverageReport.HitCommands.Count | Should-Be 0
            }

            AfterAll {
                if ($UseBreakpoints) {
                    Exit-CoverageAnalysis -CommandCoverage $breakpoints
                }
            }
        }

        Context 'Single function with no missed commands using <description>' -Foreach @(
            @{ UseBreakpoints = $true; Description = "breakpoints" }
            @{ UseBreakpoints = $false; Description = "Profiler based cc" }
        ) {
            BeforeAll {

                $breakpoints = Enter-CoverageAnalysis -CodeCoverage @{Path = $testScriptPath; Function = 'FunctionOne' } -UseBreakpoints $UseBreakpoints

                @($breakpoints).Count | Should-Be 9 -Because "it has the proper number of breakpoints defined"

                if ($UseBreakpoints) {
                    & $testScriptPath
                }
                else {
                    $patched, $tracer = Start-TraceScript $breakpoints
                    try { & $testScriptPath } finally { Stop-TraceScript -Patched $patched }
                    $measure = $tracer.Hits
                }

                $coverageReport = Get-CoverageReport -CommandCoverage $breakpoints -Measure $measure
            }

            It 'Reports the proper number of executed commands' {
                $coverageReport.NumberOfCommandsExecuted | Should-Be 8
            }

            It 'Reports the proper number of analyzed commands' {
                $coverageReport.NumberOfCommandsAnalyzed | Should-Be 9
            }

            It 'Reports the proper number of missed commands' {
                $coverageReport.MissedCommands.Count | Should-Be 1
            }

            It 'Reports the proper number of hit commands' {
                $coverageReport.HitCommands.Count | Should-Be 8
            }

            It 'Reports the correct hit command' {
                $coverageReport.HitCommands[0].Command | Should-BeString "'I am the nested function.'"
            }

            AfterAll {
                if ($UseBreakpoints) {
                    Exit-CoverageAnalysis -CommandCoverage $breakpoints
                }
            }
        }

        Context 'Range of lines using <description>' -Foreach @(
            @{ UseBreakpoints = $true; Description = "breakpoints" }
            @{ UseBreakpoints = $false; Description = "Profiler based cc" }
        ) {
            BeforeAll {

                $breakpoints = Enter-CoverageAnalysis -CodeCoverage @{Path = $testScriptPath; StartLine = 11; EndLine = 12 } -UseBreakpoints $UseBreakpoints

                @($breakpoints).Count | Should-Be 2 -Because 'it has the proper number of breakpoints defined'

                if ($UseBreakpoints) {
                    & $testScriptPath
                }
                else {
                    $patched, $tracer = Start-TraceScript $breakpoints
                    try { & $testScriptPath } finally { Stop-TraceScript -Patched $patched }
                    $measure = $tracer.Hits
                }

                $coverageReport = Get-CoverageReport -CommandCoverage $breakpoints -Measure $measure
            }

            It 'Reports the proper number of executed commands' {
                $coverageReport.NumberOfCommandsExecuted | Should-Be 2
            }

            It 'Reports the proper number of analyzed commands' {
                $coverageReport.NumberOfCommandsAnalyzed | Should-Be 2
            }

            It 'Reports the proper number of missed commands' {
                $coverageReport.MissedCommands.Count | Should-Be 0
            }

            It 'Reports the proper number of hit commands' {
                $coverageReport.HitCommands.Count | Should-Be 2
            }

            It 'Reports the correct hit command' {
                $coverageReport.HitCommands[0].Command | Should-BeString "'I am functionOne'"
            }

            AfterAll {
                if ($UseBreakpoints) {
                    Exit-CoverageAnalysis -CommandCoverage $breakpoints
                }
            }
        }

        Context 'Function wildcard resolution using <description>' -Foreach @(
            @{ UseBreakpoints = $true; Description = "breakpoints" }
            @{ UseBreakpoints = $false; Description = "Profiler based cc" }
        ) {
            BeforeAll {
                $breakpoints = Enter-CoverageAnalysis -CodeCoverage @{Path = "$(Join-Path -Path $root -ChildPath *.ps1)"; Function = '*' } -UseBreakpoints $UseBreakpoints

                @($breakpoints).Count | Should-Be 14 -Because 'it has the proper number of breakpoints defined'

                if ($UseBreakpoints) {
                    & $testScriptPath
                }
                else {
                    $patched, $tracer = Start-TraceScript $breakpoints
                    try { & $testScriptPath } finally { Stop-TraceScript -Patched $patched }
                    $measure = $tracer.Hits
                }

                $coverageReport = Get-CoverageReport -CommandCoverage $breakpoints -Measure $measure
            }

            It 'Reports the proper number of executed commands' {
                $coverageReport.NumberOfCommandsExecuted | Should-Be 11
            }

            It 'Reports the proper number of analyzed commands' {
                $coverageReport.NumberOfCommandsAnalyzed | Should-Be 14
            }

            It 'Reports the proper number of analyzed files' {
                $coverageReport.NumberOfFilesAnalyzed | Should-Be 1
            }

            It 'Reports the proper number of missed commands' {
                $coverageReport.MissedCommands.Count | Should-Be 3
            }

            It 'Reports the correct missed command' {
                $coverageReport.MissedCommands[0].Command | Should-BeString "'I cannot get called.'"
                $coverageReport.MissedCommands[1].Command | Should-BeString "'I am function two. I never get called.'"
            }

            It 'Reports the proper number of hit commands' {
                $coverageReport.HitCommands.Count | Should-Be 11
            }

            It 'Reports the correct hit command' {
                $coverageReport.HitCommands[0].Command | Should-BeString "'I am the nested function.'"
            }

            AfterAll {
                if ($UseBreakpoints) {
                    Exit-CoverageAnalysis -CommandCoverage $breakpoints
                }
            }
        }

        # Classes have been introduced in PowerShell 5.0
        if ($PSVersionTable.PSVersion.Major -ge 5) {
            Context 'Single class using <description>' -Foreach @(
                @{ UseBreakpoints = $true; Description = "breakpoints" }
                @{ UseBreakpoints = $false; Description = "Profiler based cc" }
            ) {
                BeforeAll {

                    $breakpoints = Enter-CoverageAnalysis -CodeCoverage @{Path = $testScriptPath; Class = 'MyClass' } -UseBreakpoints $UseBreakpoints

                    @($breakpoints).Count | Should-Be 3 -Because 'it has the proper number of breakpoints defined'

                    if ($UseBreakpoints) {
                        & $testScriptPath
                    }
                    else {
                        $patched, $tracer = Start-TraceScript $breakpoints
                        try { & $testScriptPath } finally { Stop-TraceScript -Patched $patched }
                        $measure = $tracer.Hits
                    }

                    $coverageReport = Get-CoverageReport -CommandCoverage $breakpoints -Measure $measure
                }

                It 'Reports the proper number of executed commands' {
                    $coverageReport.NumberOfCommandsExecuted | Should-Be 2
                }

                It 'Reports the proper number of analyzed commands' {
                    $coverageReport.NumberOfCommandsAnalyzed | Should-Be 3
                }

                It 'Reports the proper number of missed commands' {
                    $coverageReport.MissedCommands.Count | Should-Be 1
                }

                It 'Reports the proper number of hit commands' {
                    $coverageReport.HitCommands.Count | Should-Be 2
                }

                AfterAll {
                    if ($UseBreakpoints) {
                        Exit-CoverageAnalysis -CommandCoverage $breakpoints
                    }
                }
            }

            Context 'Methods with the same name in different classes using <description>' -Foreach @(
                @{ UseBreakpoints = $true; Description = "breakpoints" }
                @{ UseBreakpoints = $false; Description = "Profiler based cc" }
            ) {
                BeforeAll {
                    $sameNameScriptPath = Join-Path -Path $root -ChildPath SameNameMethods.ps1
                    Set-Content -Path $sameNameScriptPath -Value @'
class Person {
    # an explicit constructor avoids PowerShell/PowerShell#16874 in the profiler based run
    Person() { }

    [string] ToString() {
        return 'person'
    }
}

class Employee : Person {
    [string] ToString() {
        return 'employee'
    }
}

$person = [Person]::new()
$null = $person.ToString()
'@

                    $breakpoints = Enter-CoverageAnalysis -CodeCoverage $sameNameScriptPath -UseBreakpoints $UseBreakpoints

                    if ($UseBreakpoints) {
                        & $sameNameScriptPath
                    }
                    else {
                        $patched, $tracer = Start-TraceScript $breakpoints
                        try { & $sameNameScriptPath } finally { Stop-TraceScript -Patched $patched }
                        $measure = $tracer.Hits
                    }

                    $coverageReport = Get-CoverageReport -CommandCoverage $breakpoints -Measure $measure
                }

                It 'JaCoCo reports each method under its class name' {
                    [xml] $jaCoCoReportXml = Get-JaCoCoReportXml -CommandCoverage $breakpoints -TotalMilliseconds 10000 -CoverageReport $coverageReport -ReportRoot $TestDrive
                    $methods = $jaCoCoReportXml.report.package.class.method
                    $methods.name | Should-BeCollection @('Person.ToString', 'Employee.ToString', '<script>')
                    $methods[0].line | Should-BeString '6'
                    ($methods[0].counter | Where-Object type -EQ 'LINE').covered | Should-BeString '1'
                    $methods[1].line | Should-BeString '12'
                    ($methods[1].counter | Where-Object type -EQ 'LINE').missed | Should-BeString '1'
                }

                It 'Cobertura reports each method under its class name' {
                    [xml] $coberturaReportXml = Get-CoberturaReportXml -TotalMilliseconds 10000 -CoverageReport $coverageReport -ReportRoot $TestDrive
                    $methods = $coberturaReportXml.coverage.packages.package.classes.class.methods.method
                    $methods.name | Should-BeCollection @('Employee.ToString', 'Person.ToString')
                    $methods[0].lines.line.number | Should-BeString '12'
                    $methods[0].lines.line.hits | Should-BeString '0'
                    $methods[1].lines.line.number | Should-BeString '6'
                    $methods[1].lines.line.hits | Should-BeString '1'
                }

                AfterAll {
                    if ($UseBreakpoints) {
                        Exit-CoverageAnalysis -CommandCoverage $breakpoints
                    }
                }
            }

            Context 'Class wildcard resolution using <description>' -Foreach @(
                @{ UseBreakpoints = $true; Description = "breakpoints" }
                @{ UseBreakpoints = $false; Description = "Profiler based cc" }
            ) {
                BeforeAll {

                    $breakpoints = Enter-CoverageAnalysis -CodeCoverage @{Path = $testScriptPath; Class = '*' } -UseBreakpoints $UseBreakpoints

                    @($breakpoints).Count | Should-Be 4 -Because 'it has the proper number of breakpoints defined'

                    if ($UseBreakpoints) {
                        & $testScriptPath
                    }
                    else {
                        $patched, $tracer = Start-TraceScript $breakpoints
                        try { & $testScriptPath } finally { Stop-TraceScript -Patched $patched }
                        $measure = $tracer.Hits
                    }

                    $coverageReport = Get-CoverageReport -CommandCoverage $breakpoints -Measure $measure
                }

                It 'Reports the proper number of executed commands' {
                    $coverageReport.NumberOfCommandsExecuted | Should-Be 3
                }

                It 'Reports the proper number of analyzed commands' {
                    $coverageReport.NumberOfCommandsAnalyzed | Should-Be 4
                }

                It 'Reports the proper number of missed commands' {
                    $coverageReport.MissedCommands.Count | Should-Be 1
                }

                It 'Reports the proper number of hit commands' {
                    $coverageReport.HitCommands.Count | Should-Be 3
                }

                AfterAll {
                    if ($UseBreakpoints) {
                        Exit-CoverageAnalysis -CommandCoverage $breakpoints
                    }
                }
            }

            Context 'Class and function filter using <description>' -Foreach @(
                @{ UseBreakpoints = $true; Description = "breakpoints" }
                @{ UseBreakpoints = $false; Description = "Profiler based cc" }
            ) {
                BeforeAll {

                    $breakpoints = Enter-CoverageAnalysis -CodeCoverage @{Path = $testScriptPath; Class = 'MyClass'; Function = 'MethodTwo' } -UseBreakpoints $UseBreakpoints

                    @($breakpoints).Count | Should-Be 1 -Because 'it has the proper number of breakpoints defined'

                    if ($UseBreakpoints) {
                        & $testScriptPath
                    }
                    else {
                        $patched, $tracer = Start-TraceScript $breakpoints
                        try { & $testScriptPath } finally { Stop-TraceScript -Patched $patched }
                        $measure = $tracer.Hits
                    }

                    $coverageReport = Get-CoverageReport -CommandCoverage $breakpoints -Measure $measure
                }

                It 'Reports the proper number of executed commands' {
                    $coverageReport.NumberOfCommandsExecuted | Should-Be 0
                }

                It 'Reports the proper number of analyzed commands' {
                    $coverageReport.NumberOfCommandsAnalyzed | Should-Be 1
                }

                It 'Reports the proper number of missed commands' {
                    $coverageReport.MissedCommands.Count | Should-Be 1
                }

                It 'Reports the proper number of hit commands' {
                    $coverageReport.HitCommands.Count | Should-Be 0
                }

                AfterAll {
                    if ($UseBreakpoints) {
                        Exit-CoverageAnalysis -CommandCoverage $breakpoints
                    }
                }
            }
        }
        else {
            Context 'Single class when not supported using <description>' -Foreach @(
                @{ UseBreakpoints = $true; Description = "breakpoints" }
                @{ UseBreakpoints = $false; Description = "Profiler based cc" }
            ) {
                BeforeAll {

                    $breakpoints = Enter-CoverageAnalysis -CodeCoverage @{ Path = $testScriptPath; Class = 'MyClass' } -UseBreakpoints $UseBreakpoints

                    @($breakpoints).Count | Should-Be 0 -Because 'it has the proper number of breakpoints defined'

                    if ($UseBreakpoints) {
                        & $testScriptPath
                    }
                    else {
                        $patched, $tracer = Start-TraceScript $breakpoints
                        try { & $testScriptPath } finally { Stop-TraceScript -Patched $patched }
                        $measure = $tracer.Hits
                    }

                    $coverageReport = Get-CoverageReport -CommandCoverage $breakpoints -Measure $measure
                }

                It 'Reports the proper number of executed commands' {
                    $coverageReport.NumberOfCommandsExecuted | Should-Be 0
                }

                It 'Reports the proper number of analyzed commands' {
                    $coverageReport.NumberOfCommandsAnalyzed | Should-Be 0
                }

                It 'Reports the proper number of missed commands' {
                    $coverageReport.MissedCommands.Count | Should-Be 0
                }

                It 'Reports the proper number of hit commands' {
                    $coverageReport.HitCommands.Count | Should-Be 0
                }

                AfterAll {
                    if ($UseBreakpoints) {
                        Exit-CoverageAnalysis -CommandCoverage $breakpoints
                    }
                }
            }
        }

        # https://github.com/pester/Pester/issues/1143
        # The '& $wrappedCmd @PSBoundParameters' line inside a steppable-pipeline proxy function
        # must not be reported as missed. PowerShell never fires the breakpoint on that scriptblock
        # (the command runs through the steppable pipeline), so we ignore both the inner command and
        # the scriptblock-literal wrapper it lives in.
        Context 'Steppable-pipeline proxy function using <description>' -Foreach @(
            @{ UseBreakpoints = $true; Description = "breakpoints" }
            @{ UseBreakpoints = $false; Description = "Profiler based cc" }
        ) {
            BeforeAll {
                $proxyScriptPath = Join-Path -Path $root -ChildPath TestScriptProxy.ps1
                Set-Content -Path $proxyScriptPath -Value @'
                function Test-Proxy {
                    [CmdletBinding()]
                    param(
                        [Parameter(Position = 0, ValueFromPipeline, ValueFromRemainingArguments)]
                        [object] $InputObject
                    )
                    begin {
                        $wrappedCmd = $ExecutionContext.InvokeCommand.GetCommand('Microsoft.PowerShell.Utility\Write-Output', [System.Management.Automation.CommandTypes]::Cmdlet)
                        $scriptCmd = { & $wrappedCmd @PSBoundParameters }
                        $steppablePipeline = $scriptCmd.GetSteppablePipeline($myInvocation.CommandOrigin)
                        $steppablePipeline.Begin($PSCmdlet)
                    }
                    process {
                        $steppablePipeline.Process($_)
                    }
                    end {
                        $steppablePipeline.End()
                    }
                }

                Test-Proxy 'hello' | Out-Null
'@

                $breakpoints = Enter-CoverageAnalysis -CodeCoverage @{ Path = $proxyScriptPath; Function = 'Test-Proxy' } -UseBreakpoints $UseBreakpoints

                @($breakpoints).Count | Should-Be 5 -Because 'the & $wrappedCmd call and the scriptblock literal wrapping it are ignored'

                if ($UseBreakpoints) {
                    & $proxyScriptPath | Out-Null
                }
                else {
                    $patched, $tracer = Start-TraceScript $breakpoints
                    try { & $proxyScriptPath | Out-Null } finally { Stop-TraceScript -Patched $patched }
                    $measure = $tracer.Hits
                }

                $coverageReport = Get-CoverageReport -CommandCoverage $breakpoints -Measure $measure
            }

            It 'Reports no missed commands for the steppable-pipeline proxy' {
                $coverageReport.MissedCommands.Count | Should-Be 0
            }

            It 'Reports every analyzed command as executed' {
                $coverageReport.NumberOfCommandsExecuted | Should-Be $coverageReport.NumberOfCommandsAnalyzed
            }

            AfterAll {
                if ($UseBreakpoints) {
                    Exit-CoverageAnalysis -CommandCoverage $breakpoints
                }
            }
        }
    }

    Describe 'Path resolution for test files' {
        BeforeAll {
            $root = (Get-PSDrive TestDrive).Root
            $rootSubFolder = Join-Path -Path $root -ChildPath TestSubFolder

            $null = New-Item -Path $rootSubFolder -ItemType Directory -ErrorAction SilentlyContinue
            $null = New-Item -Path $(Join-Path -Path $root -ChildPath TestScript.psm1) -ItemType File -ErrorAction SilentlyContinue
            $null = New-Item -Path $(Join-Path -Path $root -ChildPath TestScript.ps1) -ItemType File -ErrorAction SilentlyContinue
            $null = New-Item -Path $(Join-Path -Path $root -ChildPath TestScript.tests.ps1) -ItemType File -ErrorAction SilentlyContinue
            $null = New-Item -Path $(Join-Path -Path $root -ChildPath TestScript2.tests.ps1) -ItemType File -ErrorAction SilentlyContinue
            $null = New-Item -Path $(Join-Path -Path $rootSubFolder -ChildPath TestScript3.ps1) -Force -ItemType File -ErrorAction SilentlyContinue
            $null = New-Item -Path $(Join-Path -Path $rootSubFolder -ChildPath TestScript3.tests.ps1) -Force -ItemType File -ErrorAction SilentlyContinue
        }
        Context 'Using Path-input (auto-detect)' {
            It 'Includes script files by default when using wildcard path' {
                $coverageInfo = Get-CoverageInfoFromUserInput "$(Join-Path -Path $root -ChildPath *)"
                $PesterTests = @($coverageInfo |
                        Select-Object -ExpandProperty Path |
                        Where-Object { $_ -notmatch '\.tests.ps1$' })
                $PesterTests.Count | Should-Be 3
                $PesterTests | Should-ContainCollection $(Join-Path -Path $root -ChildPath TestScript.psm1)
                $PesterTests | Should-ContainCollection $(Join-Path -Path $root -ChildPath TestScript.ps1)
                $PesterTests | Should-ContainCollection $(Join-Path -Path $rootSubFolder -ChildPath TestScript3.ps1)
            }
            It 'Excludes test files by default when using wildcard path' {
                $coverageInfo = Get-CoverageInfoFromUserInput "$(Join-Path -Path $root -ChildPath *)"
                $PesterTests = @($coverageInfo |
                        Select-Object -ExpandProperty Path |
                        Where-Object { $_ -match '\.tests.ps1$' })
                $PesterTests | Should-BeNull
            }
            It 'Includes test files when specified in wildcard path' {
                $coverageInfo = Get-CoverageInfoFromUserInput "$(Join-Path -Path $root -ChildPath *.tests.ps1)"
                $PesterTests = @($coverageInfo |
                        Select-Object -ExpandProperty Path |
                        Where-Object { $_ -match '\.tests.ps1$' })
                $PesterTests.Count | Should-Be 2
                $PesterTests | Should-ContainCollection $(Join-Path -Path $root -ChildPath TestScript.tests.ps1)
                $PesterTests | Should-ContainCollection $(Join-Path -Path $root -ChildPath TestScript2.tests.ps1)
            }
            It 'Includes test file when targeted directly using filepath' {
                $path = Join-Path -Path $root -ChildPath TestScript.tests.ps1
                $coverageInfo = Get-CoverageInfoFromUserInput $path
                $PesterTests = $coverageInfo | Select-Object -ExpandProperty Path
                $PesterTests | Should-BeString $path
            }
            It 'Warns and returns no coverage info when a wildcard matches no paths' {
                $missingPath = Join-Path -Path $root -ChildPath *.missing
                $output = @(Get-CoverageInfoFromUserInput $missingPath 3>&1)
                $warnings = @($output | Where-Object { $_ -is [System.Management.Automation.WarningRecord] })
                $warnings.Count | Should-Be 1
                $warnings[0].Message | Should-BeString "CodeCoverage path '$missingPath' matched no paths and will be ignored."
                $coverageInfo = $output | Where-Object { $_ -isnot [System.Management.Automation.WarningRecord] }
                $coverageInfo | Should-BeNull
            }
            It 'Warns for an unmatched wildcard when another coverage path resolves' {
                $missingPath = Join-Path -Path $root -ChildPath *.missing
                $output = @(Get-CoverageInfoFromUserInput @{
                    Path = @(
                        $missingPath
                        "$(Join-Path -Path $root -ChildPath *.psm1)"
                    )
                } 3>&1)
                $warnings = @($output | Where-Object { $_ -is [System.Management.Automation.WarningRecord] })
                $warnings.Count | Should-Be 1
                $warnings[0].Message | Should-BeString "CodeCoverage path '$missingPath' matched no paths and will be ignored."
                $coverageInfo = $output | Where-Object { $_ -isnot [System.Management.Automation.WarningRecord] }
                @($coverageInfo).Count | Should-Be 1
                $coverageInfo.Path | Should-BeString $(Join-Path -Path $root -ChildPath TestScript.psm1)
            }
        }
        Context 'Using object-input' {
            It 'Excludes test files when IncludeTests is not specified' {
                $coverageInfo = Get-CoverageInfoFromUserInput @{ Path = "$(Join-Path -Path $root -ChildPath TestScript.tests.ps1)" }
                $PesterTests = $coverageInfo | Select-Object -ExpandProperty Path
                $PesterTests | Should-BeNull
            }
            It 'Excludes test files when IncludeTests is false' {
                $coverageInfo = Get-CoverageInfoFromUserInput @{ Path = "$(Join-Path -Path $root -ChildPath TestScript.tests.ps1)"; IncludeTests = $false }
                $PesterTests = $coverageInfo | Select-Object -ExpandProperty Path
                $PesterTests | Should-BeNull
            }
            It 'Includes test files when IncludeTests is true' {
                $path = Join-Path -Path $root -ChildPath TestScript.tests.ps1
                $coverageInfo = Get-CoverageInfoFromUserInput @{ Path = $path; IncludeTests = $true }
                $PesterTests = $coverageInfo | Select-Object -ExpandProperty Path
                $PesterTests | Should-BeString $path
            }
            It 'Includes test files when IncludeTests is true and using wildcard path' {
                $coverageInfo = Get-CoverageInfoFromUserInput @{ Path = "$(Join-Path -Path $root -ChildPath *)"; IncludeTests = $true }
                $PesterTests = $coverageInfo | Select-Object -ExpandProperty Path
                $PesterTests.Count | Should-Be 6
                $PesterTests | Should-ContainCollection $(Join-Path -Path $root -ChildPath TestScript.psm1)
                $PesterTests | Should-ContainCollection $(Join-Path -Path $root -ChildPath TestScript.ps1)
                $PesterTests | Should-ContainCollection $(Join-Path -Path $root -ChildPath TestScript.tests.ps1)
                $PesterTests | Should-ContainCollection $(Join-Path -Path $root -ChildPath TestScript2.tests.ps1)
                $PesterTests | Should-ContainCollection $(Join-Path -Path $rootSubFolder -ChildPath TestScript3.ps1)
                $PesterTests | Should-ContainCollection $(Join-Path -Path $rootSubFolder -ChildPath TestScript3.tests.ps1)
            }
        }
    }

    Describe 'Coverage Location Visitor' {
        BeforeAll {
            $testScript = @'
            using namespace System.Diagnostics.CodeAnalysis

            function FunctionIncluded {
                "I am included"
            }

            function FunctionExcluded {
                [ExcludeFromCodeCoverageAttribute()]
                param()

                "I am not included"
            }

            FunctionIncluded
            FunctionExcluded

'@
            $tokens = $null
            $errors = $null
            $ast = [System.Management.Automation.Language.Parser]::ParseInput($testScript, [ref]$tokens, [ref]$errors)
        }

        Context 'Collect coverage locations' {
            BeforeAll {
                $visitor = [Pester.CoverageLocationVisitor]::new()
                $ast.Visit($visitor)
            }

            It 'Skips excluded script blocks' {
                $excludedCommand = $visitor.CoverageLocations | Where-Object {
                    $_ -is [System.Management.Automation.Language.CommandExpressionAst] -and
                    $_.Expression.Value -eq "I am not included"
                }

                $excludedCommand.Count | Should-Be 0 -Because "Command in excluded script blocks should not be collected."
            }

            It 'Processes included script blocks' {
                $includedCommand = $visitor.CoverageLocations | Where-Object {
                    $_ -is [System.Management.Automation.Language.CommandExpressionAst] -and
                    $_.Expression.Value -eq "I am included"
                }

                $includedCommand.Count | Should-Be 1 -Because "Command in included script blocks should be collected."
            }
        }

        Context 'Collect coverage locations for other AST types' {
            It 'Collects all relevant AST types' {
                $script = @'
                foreach ($i in 1..10) { # 1 location
                    break               # 1 location
                    continue            # 1 location
                    if ($i -eq 5) {     # 1 location
                        throw           # 1 location
                    }
                    if ($i -eq 7) {     # 1 location
                        exit            # 1 location
                    }
                    return              # not collected
                }
'@
                $tokens = $null
                $errors = $null
                $ast = [System.Management.Automation.Language.Parser]::ParseInput($script, [ref]$tokens, [ref]$errors)

                $visitor = [Pester.CoverageLocationVisitor]::new()
                $ast.Visit($visitor)

                $visitor.CoverageLocations.Count | Should-Be 7 -Because "Break, Continue, Throw, and Exit statements should be collected."
            }
        }

        Context 'Coverage analysis with exclusion using <description>' -Foreach @(
            @{ UseBreakpoints = $true; Description = "With breakpoints" }
            @{ UseBreakpoints = $false; Description = "Profiler-based coverage collection" }
        ) {
            BeforeAll {
                $root = (Get-PSDrive TestDrive).Root
                $testScriptPath = Join-Path -Path $root -ChildPath TestScript.ps1
                Set-Content -Path $testScriptPath -Value $testScript

                $breakpoints = Enter-CoverageAnalysis -CodeCoverage @{ Path = $testScriptPath } -UseBreakpoints $UseBreakpoints

                @($breakpoints).Count | Should-Be 3 -Because 'The correct number of breakpoints should be defined.'

                if ($UseBreakpoints) {
                    & $testScriptPath
                }
                else {
                    $patched, $tracer = Start-TraceScript $breakpoints
                    try { & $testScriptPath } finally { Stop-TraceScript -Patched $patched }
                    $measure = $tracer.Hits
                }

                $coverageReport = Get-CoverageReport -CommandCoverage $breakpoints -Measure $measure
            }

            It 'Correctly reports executed commands' {
                $coverageReport.NumberOfCommandsExecuted | Should-Be 3 -Because 'The executed commands count should match.'
            }

            It 'Correctly reports analyzed commands' {
                $coverageReport.NumberOfCommandsAnalyzed | Should-Be 3 -Because 'All commands should be analyzed.'
            }

            It 'Correctly reports missed commands' {
                $coverageReport.MissedCommands.Count | Should-Be 0 -Because 'No command should be missed.'
            }

            It 'Correctly reports hit commands' {
                $coverageReport.HitCommands.Count | Should-Be 3 -Because 'Three commands should be hit.'
            }

            AfterAll {
                if ($UseBreakpoints) {
                    Exit-CoverageAnalysis -CommandCoverage $breakpoints
                }
            }
        }
    }

    #     Describe 'Stripping common parent paths' {

    #         If ( (& $SafeCommands['Get-Variable'] -Name IsLinux -Scope Global -ErrorAction SilentlyContinue) -or
    #             (& $SafeCommands['Get-Variable'] -Name IsMacOS -Scope Global -ErrorAction SilentlyContinue)) {

    #             $paths = @(
    #                 Normalize-Path '/usr/lib/Common\Folder\UniqueSubfolder1/File.ps1'
    #                 Normalize-Path '/usr/lib/Common\Folder\UniqueSubfolder2/File2.ps1'
    #                 Normalize-Path '/usr/lib/Common\Folder\UniqueSubfolder3/File3.ps1'

    #                 $expectedCommonPath = Normalize-Path '/usr/lib/Common/Folder'

    #             )

    #         }
    #         Else {

    #             $paths = @(
    #                 Normalize-Path 'C:\Common\Folder\UniqueSubfolder1/File.ps1'
    #                 Normalize-Path 'C:\Common\Folder\UniqueSubfolder2/File2.ps1'
    #                 Normalize-Path 'C:\Common\Folder\UniqueSubfolder3/File3.ps1'

    #                 $expectedCommonPath = Normalize-Path 'C:\Common/Folder'

    #             )

    #         }

    #         $commonPath = Get-CommonParentPath -Path $paths


    #         It 'Identifies the correct parent path' {
    #             $commonPath | Should -Be $expectedCommonPath
    #         }

    #         $expectedRelativePath = Normalize-Path 'UniqueSubfolder1/File.ps1'
    #         $relativePath = Get-RelativePath -Path $paths[0] -RelativeTo $commonPath

    #         It 'Strips the common path correctly' {
    #             $relativePath | Should -Be $expectedRelativePath
    #         }
    #     }

    #     #Workaround for Linux and MacOS - they don't have DSC by default installed with PowerShell - disable tests on these platforms
    #     if ((Get-Module -ListAvailable PSDesiredStateConfiguration) -and $PSVersionTable.PSVersion.Major -ge 4 -and ((GetPesterOS) -eq 'Windows')) {

    #         Describe 'Analyzing coverage of a DSC configuration' {
    #             BeforeAll {
    #                 $root = (Get-PSDrive TestDrive).Root

    #                 $null = New-Item -Path $root\TestScriptWithConfiguration.ps1 -ItemType File -ErrorAction SilentlyContinue

    #                 Set-Content -Path $root\TestScriptWithConfiguration.ps1 -Value @'
    #                     $line1 = $true   # Triggers breakpoint
    #                     $line2 = $true   # Triggers breakpoint

    #                     configuration MyTestConfig   # does NOT trigger breakpoint
    #                     {
    #                         Import-DscResource -ModuleName PSDesiredStateConfiguration # Triggers breakpoint in PowerShell v5 but not in v4

    #                         Node localhost    # Triggers breakpoint
    #                         {
    #                             WindowsFeature XPSViewer   # Triggers breakpoint
    #                             {
    #                                 Name = 'XPS-Viewer'  # does NOT trigger breakpoint
    #                                 Ensure = 'Present'   # does NOT trigger breakpoint
    #                             }
    #                         }

    #                         return # does NOT trigger breakpoint

    #                         $doesNotExecute = $true   # Triggers breakpoint
    #                     }

    #                     $line3 = $true   # Triggers breakpoint

    #                     return   # does NOT trigger breakpoint

    #                     $doesnotexecute = $true   # Triggers breakpoint
    # '@

    #                 Enter-CoverageAnalysis -CodeCoverage "$root\TestScriptWithConfiguration.ps1" -PesterState $testState

    #                 #the AST does not parse Import-DscResource -ModuleName PSDesiredStateConfiguration on PowerShell 4
    #                 $runsInPowerShell4 = $PSVersionTable.PSVersion.Major -eq 4

    #                 if ($runsInPowerShell4) {
    #                     $expected = 7
    #                 }
    #                 else {
    #                     $expected = 8
    #                 }

    #                 @($breakpoints).Count | Should -Be $expected -Because 'it has the proper number of breakpoints defined'

    #                 $null = . "$root\TestScriptWithConfiguration.ps1"

    #                 $coverageReport = Get-CoverageReport -CommandCoverage $breakpoints
    #             }

    #             It 'Reports the proper number of missed commands before running the configuration' {
    #                 if ($runsInPowerShell4) {
    #                     $expected = 4
    #                 }
    #                 else {
    #                     $expected = 5
    #                 }

    #                 $coverageReport.MissedCommands.Count | Should -Be $expected
    #             }
    #             It 'Reports the proper number of missed commands after running the configuration' {

    #                 MyTestConfig -OutputPath $root

    #                 $coverageReport = Get-CoverageReport -CommandCoverage $breakpoints

    #                 if ($runsInPowerShell4) {
    #                     $expected = 2
    #                 }
    #                 else {
    #                     $expected = 3
    #                 }

    #                 $coverageReport.MissedCommands.Count | Should -Be $expected
    #             }

    #             AfterAll {
    #                 Exit-CoverageAnalysis -CommandCoverage $breakpoints
    #             }
    #         }
    #     }

    Describe 'Get-ReportRoot' {
        It 'resolves a relative CodeCoverage.ReportRoot to an absolute path (#2920)' {
            $PesterPreference = [PesterConfiguration]::Default
            $PesterPreference.CodeCoverage.ReportRoot = '.'
            [System.IO.Path]::IsPathRooted((Get-ReportRoot)) | Should -BeTrue
        }

        It 'resolves a relative Run.RepoRoot fallback to an absolute path (#2920)' {
            $PesterPreference = [PesterConfiguration]::Default
            $PesterPreference.Run.RepoRoot = '.'
            [System.IO.Path]::IsPathRooted((Get-ReportRoot)) | Should -BeTrue
        }

        It 'lets a relative ReportRoot still yield relative file paths in the report (#2920)' {
            # Reproduces #2920: with a relative ReportRoot, Get-RelativePath could
            # not strip the prefix from the absolute file paths, so the report kept
            # the absolute paths. Get-ReportRoot now resolves to absolute first.
            $PesterPreference = [PesterConfiguration]::Default
            $PesterPreference.CodeCoverage.ReportRoot = '.'
            $absRoot = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath('.')
            $absFile = Join-Path -Path $absRoot -ChildPath (Join-Path 'sub' 'File.ps1')
            $expected = 'sub{0}File.ps1' -f [System.IO.Path]::DirectorySeparatorChar
            Get-RelativePath -Path $absFile -RelativeTo (Get-ReportRoot) | Should -Be $expected
        }
    }

    Describe 'Get-TracerPoint' {
        BeforeAll {
            $tracerScriptPath = Join-Path -Path (Get-PSDrive TestDrive).Root -ChildPath TracerPointScript.ps1
            Set-Content -Path $tracerScriptPath -Value @'
function Get-Number {
    $a = 1
    return $a
}
'@
            $tracerBreakpoints = Enter-CoverageAnalysis -CodeCoverage $tracerScriptPath -UseBreakpoints $false
        }

        It 'produces the points Start-TraceScript would build itself' {
            $points = Get-TracerPoint -Breakpoints $tracerBreakpoints
            $points.Count | Should -Be $tracerBreakpoints.Count
            $points[0].Path | Should -Be $tracerScriptPath
        }

        It 'keeps the hit coordinates through the text form test.ps1 sends to its child processes' {
            # test.ps1 writes the points to a file and the children rebuild them from it, dropping
            # the command text. The tracer looks up hits by path and 'line:column', so that trip has
            # to leave those untouched, otherwise the children report coordinates the parent cannot
            # merge and their coverage is lost without any error.
            $points = Get-TracerPoint -Breakpoints $tracerBreakpoints
            $tab = [char] 9
            $rebuilt = [System.Collections.Generic.List[Pester.Tracing.CodeCoveragePoint]]::new()
            foreach ($point in $points) {
                $row = @($point.Path, $point.Line, $point.Column, $point.BpLine, $point.BpColumn) -join $tab
                $f = $row.Split($tab)
                $rebuilt.Add([Pester.Tracing.CodeCoveragePoint]::Create($f[0], [int] $f[1], [int] $f[2], [int] $f[3], [int] $f[4], [string]::Empty))
            }

            $original = [Pester.Tracing.CodeCoverageTracer]::Create($points)
            $child = [Pester.Tracing.CodeCoverageTracer]::Create($rebuilt)

            @($child.Hits.Keys) | Should -Be @($original.Hits.Keys)
            foreach ($path in $original.Hits.Keys) {
                @($child.Hits[$path].Keys) | Should -Be @($original.Hits[$path].Keys)
            }
        }
    }

    Describe 'Resolve-CodeCoverageConfiguration report root resolution (#2923)' {
        # A relative ReportRoot (or its Run.RepoRoot fallback) must be captured against the
        # location Invoke-Pester was called from, during configuration validation, not against
        # whatever location a test leaves behind. The report is written after all tests ran, so
        # resolving only then (in Get-ReportRoot) would break when a test changes the location.
        BeforeAll {
            $invocationDir = (New-Item -ItemType Directory -Path (Join-Path $TestDrive 'invocation-dir') -Force).FullName
            $elsewhere = (New-Item -ItemType Directory -Path (Join-Path $TestDrive 'elsewhere') -Force).FullName
        }

        It 'captures a relative CodeCoverage.ReportRoot at configuration time so a later location change does not move it' {
            $PesterPreference = [PesterConfiguration]::Default
            $PesterPreference.CodeCoverage.ReportRoot = '.'

            Push-Location -Path $invocationDir
            try {
                Resolve-CodeCoverageConfiguration
            }
            finally {
                Pop-Location
            }

            # A test changed the current location before the report is written.
            Push-Location -Path $elsewhere
            try {
                Get-ReportRoot | Should -Be $invocationDir
            }
            finally {
                Pop-Location
            }
        }

        It 'captures a relative Run.RepoRoot fallback at configuration time so a later location change does not move it' {
            $PesterPreference = [PesterConfiguration]::Default
            $PesterPreference.Run.RepoRoot = '.'

            Push-Location -Path $invocationDir
            try {
                Resolve-CodeCoverageConfiguration
            }
            finally {
                Pop-Location
            }

            Push-Location -Path $elsewhere
            try {
                Get-ReportRoot | Should -Be $invocationDir
            }
            finally {
                Pop-Location
            }
        }
    }
}
