Set-StrictMode -Version Latest
BeforeAll {
    $PSDefaultParameterValues = @{ 'Should:ErrorAction' = 'Stop' }
    function FunctionUnderTest {
        [CmdletBinding()]
        param (
            [Parameter(Mandatory = $false)]
            [string]
            $param1
        )

        return "I am a real world test"
    }

    function FunctionUnderTestWithoutParams([string]$param1) {
        return "I am a real world test with no params"
    }

    filter FilterUnderTest {
        $_
    }

    function CommonParamFunction (
        [string] ${Uncommon},
        [switch]
        ${Verbose},
        [switch]
        ${Debug},
        [System.Management.Automation.ActionPreference]
        ${ErrorAction},
        [System.Management.Automation.ActionPreference]
        ${WarningAction},
        [System.String]
        ${ErrorVariable},
        [System.String]
        ${WarningVariable},
        [System.String]
        ${OutVariable},
        [System.Int32]
        ${OutBuffer} ) {
        return "Please strip me of my common parameters. They are far too common."
    }
}

Describe "When the caller mocks a command Pester uses internally" {
    Context "Context run when Write-Host is mocked" {
        BeforeAll {
            Mock Write-Host { }
        }

        It "does not make extra calls to the mocked command" {
            Write-Host 'Some String'
            Should -Invoke 'Write-Host' -Exactly 1
        }

        It "retains the correct mock count after the first test completes" {
            Should -Invoke 'Write-Host' -Exactly 1 -Scope Context
        }
    }
}

Describe "When calling Mock on existing cmdlet" {
    BeforeAll {
        Mock Get-Process { return "I am not Get-Process" }
        $result = Get-Process
    }

    It "Should Invoke the mocked script" {
        $result | Should-BeString "I am not Get-Process"
    }

    It 'Should not resolve $args to the parent scope' {
        { $args = 'From', 'Parent', 'Scope'; Get-Process SomeName } | Should -Not -Throw
    }
}

Describe 'When calling Mock on an alias' {

    BeforeAll {
        (Get-Item Env:PATH).Value

        $originalPath = $env:path

        # Our TeamCity server has a dir.exe on the system path, and PowerShell v2 apparently finds that instead of the PowerShell alias first.
        # This annoying bit of code makes sure our test works as intended even when this is the case.

        $dirExe = Get-Command dir -CommandType Application -ErrorAction SilentlyContinue
        if ($null -ne $dirExe) {
            foreach ($app in $dirExe) {
                $parent = (Split-Path $app.Path -Parent).TrimEnd('\')
                $pattern = "^$([regex]::Escape($parent))\\?"

                $env:path = $env:path -split ';' -notmatch $pattern -join ';'
            }
        }

        Mock dir { return 'I am not dir' }

        $result = dir
    }

    It 'Should Invoke the mocked script' {
        $result | Should-BeString 'I am not dir'
    }

    AfterAll {
        $env:path = $originalPath
    }
}

Describe 'When calling Mock on an alias that refers to a function Pester can''t see' {
    It 'Mocks the aliased command successfully' {
        # This function is defined in a non-global scope; code inside the Pester module can't see it directly.
        function orig {
            'orig'
        }
        New-Alias 'ali' orig

        ali | Should-BeString 'orig'

        { mock ali { 'mck' } } | Should -Not -Throw

        ali | Should-BeString 'mck'
    }
}

Describe 'When calling Mock on a filter' {
    BeforeAll {
        Mock FilterUnderTest { return 'I am not FilterUnderTest' }
        $result = 'Yes I am' | FilterUnderTest
    }

    It 'Should Invoke the mocked script' {
        $result | Should-BeString 'I am not FilterUnderTest'
    }
}

Describe 'When calling Mock on an external script' {
    BeforeAll {
        $ps1File = New-Item 'TestDrive:\tempExternalScript.ps1' -ItemType File -Force
        $ps1File | Set-Content -Value "'I am tempExternalScript.ps1'"

        Mock 'TestDrive:\tempExternalScript.ps1' { return 'I am not tempExternalScript.ps1' }

        <#
        # Invoking the script using its absolute path is not supported

        $result = TestDrive:\tempExternalScript.ps1
        It 'Should Invoke the absolute-path-qualified mocked script using just the script name' {
            $result | Should-BeString 'I am not tempExternalScript.ps1'
        }

        $result = & TestDrive:\tempExternalScript.ps1
        It 'Should Invoke the absolute-path-qualified mocked script using the command-invocation operator (&)' {
            $result | Should-BeString 'I am not tempExternalScript.ps1'
        }

        $result = . TestDrive:\tempExternalScript.ps1
        It 'Should Invoke the absolute-path-qualified mocked script using dot source notation' {
            $result | Should-BeString 'I am not tempExternalScript.ps1'
        }
    #>

        Push-Location TestDrive:\

        $result = tempExternalScript.ps1
    }

    It 'Should Invoke the mocked script using just the script name' {
        $result | Should-BeString 'I am not tempExternalScript.ps1'
    }


    It 'Should Invoke the mocked script using the command-invocation operator' {
        #the command invocation operator is (&). Moved this to comment because it breaks the continuous builds.
        #there is issue for this on GH
        $result = & tempExternalScript.ps1
        $result | Should-BeString 'I am not tempExternalScript.ps1'
    }


    It 'Should Invoke the mocked script using dot source notation' {
        $result = . tempExternalScript.ps1
        $result | Should-BeString 'I am not tempExternalScript.ps1'
    }

    <#
        # Invoking the script using only its relative path is not supported

        $result = .\tempExternalScript.ps1
        It 'Should Invoke the relative-path-qualified mocked script' {
            $result | Should-BeString 'I am not tempExternalScript.ps1'
        }
    #>

    AfterAll {
        Pop-Location

        Remove-Item $ps1File -Force -ErrorAction SilentlyContinue
    }
}

InModuleScope -ModuleName Pester {
    Describe 'When calling Mock on an application command' {

        if ((GetPesterOs) -ne 'Windows') {
            It 'Should Invoke the mocked script' {
                Mock id { return "I am not 'id'" }
                $result = id
                $result | Should-BeString "I am not 'id'"
            }

        }
        else {
            It 'Should Invoke the mocked script' {
                Mock schtasks.exe { return 'I am not schtasks.exe' }
                $result = schtasks.exe
                $result | Should-BeString 'I am not schtasks.exe'
            }
        }
    }
}

Describe "When calling Mock in the Describe block" {
    It "Should mock Out-File successfully" {
        Mock Out-File { return "I am not Out-File" }
        $outfile = "test" | Out-File "TestDrive:\testfile.txt"
        $outfile | Should-BeString "I am not Out-File"
    }
}

Describe "When calling Mock on existing cmdlet to handle pipelined input" {
    It "Should process the pipeline in the mocked script" {
        Mock Get-ChildItem {
            if ($_ -eq 'a') {
                return "AA"
            }
            if ($_ -eq 'b') {
                return "BB"
            }
        }

        $result = ''
        "a", "b" | Get-ChildItem | ForEach { $result += $_ }

        $result | Should-BeString "AABB"
    }
}

Describe "When calling Mock on existing cmdlet with Common params" {
    BeforeAll {
        Mock CommonParamFunction
        $result = [string](Get-Alias CommonParamFunction).ResolvedCommand.ScriptBlock
    }

    It "Should strip verbose" {
        $result.contains("`${Verbose}") | Should-BeFalse
    }
    It "Should strip Debug" {
        $result.contains("`${Debug}") | Should-BeFalse
    }
    It "Should strip ErrorAction" {
        $result.contains("`${ErrorAction}") | Should-BeFalse
    }
    It "Should strip WarningAction" {
        $result.contains("`${WarningAction}") | Should-BeFalse
    }
    It "Should strip ErrorVariable" {
        $result.contains("`${ErrorVariable}") | Should-BeFalse
    }
    It "Should strip WarningVariable" {
        $result.contains("`${WarningVariable}") | Should-BeFalse
    }
    It "Should strip OutVariable" {
        $result.contains("`${OutVariable}") | Should-BeFalse
    }
    It "Should strip OutBuffer" {
        $result.contains("`${OutBuffer}") | Should-BeFalse
    }
    It "Should not strip an Uncommon param" {
        $result.contains("`${Uncommon}") | Should-BeTrue
    }
}

Describe "When calling Mock on non-existing function" {


    It "Should throw correct error" {
        try {
            Mock NotFunctionUnderTest { return }
        }
        catch {
            $result = $_
        }
        $result.Exception.Message | Should-BeString "Could not find command NotFunctionUnderTest"
    }
}

Describe "When calling Mock on non existent module" {

    It "Should throw correct error" {
        $params = @{
            CommandName = 'Invoke-MyMethod'
            ModuleName  = 'MyNonExistentModule'
        }

        { Mock @params -MockWith { write-host "my mock called!" } } | Should-Throw -ExceptionMessage "No modules named 'MyNonExistentModule' are currently loaded."
    }

}

Describe 'When calling Mock, StrictMode is enabled, and variables are used in the ParameterFilter' {
    BeforeAll {
        Set-StrictMode -Version Latest

        $result = $null
        $testValue = 'test'

        try {
            Mock FunctionUnderTest { 'I am the mock' } -ParameterFilter { $param1 -eq $testValue }
        }
        catch {
            $result = $_
        }
    }

    It 'Does not throw an error when testing the parameter filter' {
        $result | Should-BeNull
    }

    It 'Calls the mock properly' {
        FunctionUnderTest $testValue | Should-BeString 'I am the mock'
    }

    It 'Properly asserts the mock was called when there is a variable in the parameter filter' {
        Should -Invoke FunctionUnderTest -Exactly 1 -ParameterFilter { $param1 -eq $testValue } -Scope Describe
    }
}

Describe 'When a bound parameter value has a ToString that throws' {
    # The parameter filter serializer only builds diagnostic text, so a value whose ToString throws
    # (e.g. a mocked SMO type) must not make the mock throw when the value is not even referenced by
    # the filter. See #2953.
    BeforeAll {
        function Get-Thing {
            param (
                [object] $InputObject,
                [switch] $Other
            )
        }
    }

    It 'Does not throw when a non-matching parameter filter is present' {
        $throwingToString = [pscustomobject]@{ Name = 'demo' }
        $throwingToString | Add-Member -MemberType ScriptMethod -Name ToString -Value { throw 'ToString should not be called by the parameter filter serializer' } -Force

        Mock Get-Thing { 'default' }
        Mock Get-Thing -ParameterFilter { $Other.IsPresent } { 'other' }

        { Get-Thing -InputObject $throwingToString } | Should -Not -Throw
    }
}

Describe "When calling Mock on existing function without matching bound params" {
    It "Should throw because no parameter filter matched the call" {
        Mock FunctionUnderTest { return "fake results" } -parameterFilter { $param1 -eq "test" }
        { FunctionUnderTest "badTest" } | Should-Throw -ExceptionMessage "*no default mock to fall back to*"
    }
}

Describe "When calling Mock on existing function with matching bound params" {
    It "Should return mocked result" {
        Mock FunctionUnderTest { return "fake results" } -parameterFilter { $param1 -eq "badTest" }
        $result = FunctionUnderTest "badTest"
        $result | Should-BeString "fake results"
    }
}

Describe  "When calling Mock on existing function without matching unbound arguments" {
    It "Should throw because no parameter filter matched the call" {
        Mock FunctionUnderTestWithoutParams { return "fake results" } -parameterFilter { $param1 -eq "test" -and $args[0] -eq 'notArg0' }
        { FunctionUnderTestWithoutParams -param1 "test" "arg0" } | Should-Throw -ExceptionMessage "*no default mock to fall back to*"
    }
}

Describe "When calling Mock on existing function with matching unbound arguments" {
    It "Should return mocked result" {
        Mock FunctionUnderTestWithoutParams { return "fake results" } -parameterFilter { $param1 -eq "badTest" -and $args[0] -eq 'arg0' }
        $result = FunctionUnderTestWithoutParams "badTest" "arg0"
        $result | Should-BeString "fake results"
    }
}

Describe 'When calling Mock on a function that has no parameters' {
    BeforeAll {
        function Test-Function { }
        Mock Test-Function { return $args.Count }
    }
    It 'Sends the $args variable properly with 2+ elements' {
        Test-Function 1 2 3 4 5 | Should-Be 5
    }

    It 'Sends the $args variable properly with 1 element' {
        Test-Function 1 | Should-Be 1
    }

    It 'Sends the $args variable properly with 0 elements' {
        Test-Function | Should-Be 0
    }
}

Describe "When calling Mock on cmdlet Used by Mock" {
    It "Should Invoke the mocked script" {
        Mock Set-Item { return "I am not Set-Item" }
        Mock Set-Item { return "I am not Set-Item" }

        $result = Set-Item "mypath" -value "value"
        $result | Should-BeString "I am not Set-Item"
    }
}

Describe "When calling Mock on More than one command" {
    BeforeAll {
        Mock Invoke-Command { return "I am not Invoke-Command" }
        Mock FunctionUnderTest { return "I am the mock test" }

        $result = Invoke-Command { return "yes I am" }
        $result2 = FunctionUnderTest
    }

    It "Should Invoke the mocked script for the first Mock" {
        $result | Should-BeString "I am not Invoke-Command"
    }
    It "Should Invoke the mocked script for the second Mock" {
        $result2 | Should-BeString "I am the mock test"
    }
}

Describe 'When calling Mock on a module-internal function.' {
    BeforeAll {
        New-Module -Name TestModule {
            function InternalFunction {
                'I am the internal function'
            }
            function PublicFunction {
                InternalFunction
            }
            function PublicFunctionThatCallsExternalCommand {
                Start-Sleep 0
            }

            function FuncThatOverwritesExecutionContext {
                param ($ExecutionContext)

                InternalFunction
            }

            Export-ModuleMember -Function PublicFunction, PublicFunctionThatCallsExternalCommand, FuncThatOverwritesExecutionContext
        } | Import-Module -Force

        New-Module -Name TestModule2 {
            function InternalFunction {
                'I am the second module internal function'
            }
            function InternalFunction2 {
                'I am the second module, second function'
            }
            function PublicFunction {
                InternalFunction
            }
            function PublicFunction2 {
                InternalFunction2
            }

            function FuncThatOverwritesExecutionContext {
                param ($ExecutionContext)

                InternalFunction
            }

            function ScopeTest {
                return Get-CallerModuleName
            }

            function Get-CallerModuleName {
                [CmdletBinding()]
                param ( )

                return $PSCmdlet.SessionState.Module.Name
            }

            Export-ModuleMember -Function PublicFunction, PublicFunction2, FuncThatOverwritesExecutionContext, ScopeTest
        } | Import-Module -Force
    }

    It 'Should fail to call the internal module function' {
        { TestModule\InternalFunction } | Should-Throw
    }

    It 'Should call the actual internal module function from the public function' {
        TestModule\PublicFunction | Should-BeString 'I am the internal function'
    }

    Context 'Using Mock -ModuleName "ModuleName" "CommandName" syntax' {
        BeforeAll {
            Mock -ModuleName TestModule InternalFunction { 'I am the mock test' }
            Mock -ModuleName TestModule Start-Sleep { }
            Mock -ModuleName TestModule2 Get-Content { }
        }

        It 'Should call the mocked InternalFunction' {
            TestModule\PublicFunction | Should-BeString 'I am the mock test'
        }

        It 'Should be able to count the call to the InternalFunction' {
            # using fully qualified call because PublicFunction resolves to TestModule2 and
            # that is not mocked
            TestModule\PublicFunction # that calls InternalFunction

            Should -Invoke -ModuleName TestModule -CommandName InternalFunction -Exactly 1
        }

        It 'Should mock calls to external functions from inside the module' {
            PublicFunctionThatCallsExternalCommand

            Should -Invoke -ModuleName TestModule -CommandName Start-Sleep -Exactly 1
        }

        It 'Should only call mocks within the same module' {
            TestModule2\PublicFunction | Should-BeString 'I am the second module internal function'
        }

        It 'Should work even if the function is weird and steps on the automatic $ExecutionContext variable.' {
            TestModule2\FuncThatOverwritesExecutionContext | Should-BeString 'I am the second module internal function'
            TestModule\FuncThatOverwritesExecutionContext | Should-BeString 'I am the mock test'
        }

        It 'Does not trigger the mocked Get-Content from Pester internals' {
            Should -Invoke -ModuleName TestModule2 -CommandName Get-Content -Times 0 -Scope It
        }
    }

    AfterAll {
        Remove-Module TestModule -Force
        Remove-Module TestModule2 -Force
    }
}

Describe "When Applying multiple Mocks on a single command" {
    BeforeAll {
        Mock FunctionUnderTest { return "I am the first mock test" } -parameterFilter { $param1 -eq "one" }
        Mock FunctionUnderTest { return "I am the Second mock test" } -parameterFilter { $param1 -eq "two" }

        $result = FunctionUnderTest "one"
        $result2 = FunctionUnderTest "two"
    }

    It "Should Invoke the mocked script for the first Mock" {
        $result | Should-BeString "I am the first mock test"
    }
    It "Should Invoke the mocked script for the second Mock" {
        $result2 | Should-BeString "I am the Second mock test"
    }
}

Describe "When Applying multiple Mocks with filters on a single command where both qualify" {
    BeforeAll {
        Mock FunctionUnderTest { return "I am the first mock test" } -parameterFilter { $param1.Length -gt 0 }
        Mock FunctionUnderTest { return "I am the Second mock test" } -parameterFilter { $param1 -gt 1 }

        $result = FunctionUnderTest "one"
    }

    It "The last Mock should win" {
        $result | Should-BeString "I am the Second mock test"
    }
}

Describe "When Applying multiple Mocks on a single command where one has no filter" {
    BeforeAll {
        Mock FunctionUnderTest { return "I am the first mock test" } -parameterFilter { $param1 -eq "one" }
        Mock FunctionUnderTest { return "I am the paramless mock test" }
        Mock FunctionUnderTest { return "I am the Second mock test" } -parameterFilter { $param1 -eq "two" }

        $result = FunctionUnderTest "one"
        $result2 = FunctionUnderTest "three"
    }

    It "The parameterless mock is evaluated last" {
        $result | Should-BeString "I am the first mock test"
    }

    It "The parameterless mock will be applied if no other wins" {
        $result2 | Should-BeString "I am the paramless mock test"
    }
}

Describe "When Creating Verifiable Mock that is not called" {
    Context "In the test script's scope" {
        It "Should throw" {
            Mock FunctionUnderTest { return "default" }
            Mock FunctionUnderTest { return "I am a verifiable test" } -Verifiable -parameterFilter { $param1 -eq "one" }
            FunctionUnderTest "three" | Out-Null
            $result = $null
            try {
                Should -InvokeVerifiable
            }
            catch {
                $result = $_
            }

            $result.Exception.Message | Should-BeString "$([System.Environment]::NewLine)Expected all verifiable mocks to be called, but these were not:$([System.Environment]::NewLine) Command FunctionUnderTest with { `$param1 -eq `"one`" }"
        }
    }

    Context "In a module's scope" {
        BeforeAll {
            New-Module -Name TestModule -ScriptBlock {
                function ModuleFunctionUnderTest {
                    return 'I am the function under test in a module'
                }
            } | Import-Module -Force

            Mock -ModuleName TestModule ModuleFunctionUnderTest { return "default" }
            Mock -ModuleName TestModule ModuleFunctionUnderTest { return "I am a verifiable test" } -Verifiable -parameterFilter { $param1 -eq "one" }
            TestModule\ModuleFunctionUnderTest "three" | Out-Null

            try {
                Should -InvokeVerifiable
            }
            Catch {
                $result = $_
            }
        }

        It "Should throw" {
            $result.Exception.Message | Should-BeString "$([System.Environment]::NewLine)Expected all verifiable mocks to be called, but these were not:$([System.Environment]::NewLine) Command ModuleFunctionUnderTest from inside module TestModule with { `$param1 -eq `"one`" }"
        }

        AfterAll {
            Remove-Module TestModule -Force
        }
    }
}

Describe "When Creating multiple Verifiable Mocks that are not called" {
    BeforeAll {
        Mock FunctionUnderTest { return "I am a verifiable test" } -Verifiable -ParameterFilter { $param1 -eq "one" }
        Mock FunctionUnderTest { return "I am another verifiable test" } -Verifiable -ParameterFilter { $param1 -eq "two" }
        Mock FunctionUnderTest { return "I am probably called" } -Verifiable -ParameterFilter { $param1 -eq "three" }
        FunctionUnderTest "three" | Out-Null
        $result = $null
        try {
            Should -InvokeVerifiable
        }
        catch {
            $result = $_
        }
    }

    It "Should throw and list all commands" {
        $result.Exception.Message | Should-BeString "$([System.Environment]::NewLine)Expected all verifiable mocks to be called, but these were not:$([System.Environment]::NewLine) Command FunctionUnderTest with { `$param1 -eq `"one`" }$([System.Environment]::NewLine) Command FunctionUnderTest with { `$param1 -eq `"two`" }"
    }

    It 'Should include reason when -Because is used' {
        try {
            Should -InvokeVerifiable -Because 'of reasons'
        }
        Catch {
            $failure = $_
        }
        $failure.Exception.Message | Should-BeString "$([System.Environment]::NewLine)Expected all verifiable mocks to be called, because of reasons, but these were not:$([System.Environment]::NewLine) Command FunctionUnderTest with { `$param1 -eq `"one`" }$([System.Environment]::NewLine) Command FunctionUnderTest with { `$param1 -eq `"two`" }"
    }
}

Describe "When Creating a Verifiable Mock that is called" {
    BeforeAll {
        Mock FunctionUnderTest -Verifiable -parameterFilter { $param1 -eq "one" }
        FunctionUnderTest "one"
    }

    It "Should -InvokeVerifiable Should not throw" {
        { Should -InvokeVerifiable } | Should -Not -Throw
    }
}

Describe "When calling Should -Not -InvokeVerifiable" {
    Context 'All Verifiable Mocks are called' {
        BeforeAll {
            Mock FunctionUnderTest -Verifiable -parameterFilter { $param1 -eq "one" }
            FunctionUnderTest "one"

            try {
                Should -Not -InvokeVerifiable
            }
            Catch {
                $result = $_
            }
        }

        It "Should throw" {
            $result.Exception.Message | Should-BeString "$([System.Environment]::NewLine)Expected no verifiable mocks to be called, but these were:$([System.Environment]::NewLine) Command FunctionUnderTest with { `$param1 -eq `"one`" }"
        }

        It 'Should include reason when -Because is used' {
            try {
                Should -Not -InvokeVerifiable -Because 'of reasons'
            }
            Catch {
                $failure = $_
            }
            $failure.Exception.Message | Should-BeString "$([System.Environment]::NewLine)Expected no verifiable mocks to be called, because of reasons, but these were:$([System.Environment]::NewLine) Command FunctionUnderTest with { `$param1 -eq `"one`" }"
        }
    }

    Context 'Some Verifiable Mocks are called' {
        BeforeAll {
            Mock FunctionUnderTest -Verifiable -parameterFilter { $param1 -eq "one" }
            Mock FunctionUnderTest -Verifiable
            FunctionUnderTest "one"

            try {
                Should -Not -InvokeVerifiable
            }
            Catch {
                $result = $_
            }
        }

        It "Should throw" {
            $result.Exception.Message | Should-BeString "$([System.Environment]::NewLine)Expected no verifiable mocks to be called, but these were:$([System.Environment]::NewLine) Command FunctionUnderTest with { `$param1 -eq `"one`" }"
        }
    }

    Context 'No Verifiable Mocks exists' {
        BeforeAll {
            Mock FunctionUnderTest -Verifiable -parameterFilter { $param1 -eq "one" }
        }

        It "Should not throw" {
            { Should -Not -InvokeVerifiable } | Should -Not -Throw
        }
    }

    Context 'None of the Verifiable Mocks is called' {
        BeforeAll {
            Mock FunctionUnderTest -Verifiable -parameterFilter { $param1 -eq "one" }
        }

        It "Should not throw" {
            { Should -Not -InvokeVerifiable } | Should -Not -Throw
        }
    }
}

Describe "When Calling Should -Invoke 0 without exactly" {
    BeforeAll {
        Mock FunctionUnderTest {}
        FunctionUnderTest "one"

        try {
            Should -Invoke FunctionUnderTest 0
        }
        Catch {
            $result = $_
        }
    }

    It "Should throw if mock was called" {
        $result.Exception.Message | Should-BeLikeString 'Expected FunctionUnderTest to be called 0 times exactly, but was called 1 time*'
    }

    It "Should not throw if mock was not called" {
        Should -Invoke FunctionUnderTest 0 -ParameterFilter { $param1 -eq "stupid" }
    }

    It 'Should include reason when -Because is used' {
        try {
            Should -Invoke FunctionUnderTest 0  -Scope Describe -Because 'of reasons'
        }
        Catch {
            $failure = $_
        }
        $failure.Exception.Message | Should-BeLikeString 'Expected FunctionUnderTest to be called 0 times exactly, because of reasons, but was called 1 time*'
    }
}

Describe "When Calling Should -Not -Invoke without exactly" {
    BeforeAll {
        Mock FunctionUnderTest {}
        FunctionUnderTest "one"

        try {
            Should -Not -Invoke FunctionUnderTest
        }
        Catch {
            $result = $_
        }
    }

    It "Should throw if mock was called once" {
        $result.Exception.Message | Should-BeLikeString "Expected FunctionUnderTest not to be called, but it was called 1 time*"
    }

    It "Should throw and report the call count using plural 'times' when called more than once" {
        Mock FunctionUnderTest {}
        FunctionUnderTest "one"
        FunctionUnderTest "two"

        try {
            Should -Not -Invoke FunctionUnderTest
        }
        Catch {
            $failure = $_
        }

        $failure.Exception.Message | Should-BeLikeString "Expected FunctionUnderTest not to be called, but it was called 2 times*"
    }

    It 'Should include reason when -Because is used' {
        Mock FunctionUnderTest {}
        FunctionUnderTest "one"

        try {
            Should -Not -Invoke FunctionUnderTest -Because 'of reasons'
        }
        Catch {
            $failure = $_
        }

        $failure.Exception.Message | Should-BeLikeString 'Expected FunctionUnderTest not to be called, because of reasons, but it was called 1 time*'
    }

    It "Should not throw if mock was not called" {
        Should -Not -Invoke FunctionUnderTest -ParameterFilter { $param1 -eq "stupid" }
    }
}

Describe "When Calling Should -Not -Invoke [Times] without exactly" {
    BeforeEach {
        Mock FunctionUnderTest {}
    }

    It "Should not throw if the mock was called less (<MockCalls>) than the number of times specified (<Times>)" -TestCases @(
        @{ MockCalls = 3; Times = 15 }
        @{ MockCalls = 2; Times = 5 }
        @{ MockCalls = 0; Times = 1 }
    ) {
        for ($i = 0; $i -lt $MockCalls; $i++) {
            FunctionUnderTest "one"
        }

        Should -Not -Invoke FunctionUnderTest $Times
    }

    It "Should throw if the mock was called (<MockCalls>) at least the number of times specified (<Times>)" -TestCases @(
        @{ MockCalls = 15; Times = 3 }
        @{ MockCalls = 3; Times = 3 }
        @{ MockCalls = 1; Times = 1 }
        @{ MockCalls = 0; Times = 0 }
    ) {
        for ($i = 0; $i -lt $MockCalls; $i++) {
            FunctionUnderTest "one"
        }

        try {
            Should -Not -Invoke FunctionUnderTest $Times
        }
        Catch {
            $result = $_
        }

        $timesText = if ($Times -eq 1) { '1 time' } else { "$Times times" }
        $callsText = if ($MockCalls -eq 1) { '1 time' } else { "$MockCalls times" }
        $result.Exception.Message | Should-BeLikeString "Expected FunctionUnderTest to be called less than $timesText, but was called $callsText*"
    }

    It 'Should include reason when -Because is used' {
        FunctionUnderTest
        FunctionUnderTest

        try {
            Should -Not -Invoke FunctionUnderTest -Times 1 -Because 'of reasons'
        }
        Catch {
            $failure = $_
        }
        $failure.Exception.Message | Should-BeLikeString 'Expected FunctionUnderTest to be called less than 1 time, because of reasons, but was called 2 times*'
    }
}

Describe "When Calling Should -Invoke with exactly" {
    BeforeAll {
        Mock FunctionUnderTest {}
        FunctionUnderTest "one"
        FunctionUnderTest "one"

        try {
            Should -Invoke FunctionUnderTest -exactly 3
        }
        catch {
            $result = $_
        }
    }

    It "Should throw if mock was not called the number of times specified" {
        $result.Exception.Message | Should-BeLikeString "Expected FunctionUnderTest to be called 3 times exactly, but was called 2 times*"
    }

    It "Should not throw if mock was called the number of times specified" {
        Should -Invoke FunctionUnderTest -Exactly 2 -ParameterFilter { $param1 -eq "one" } -Scope Describe
    }
}

Describe "When Calling Should -Not -Invoke with exactly" {
    BeforeAll {
        Mock FunctionUnderTest {}
        FunctionUnderTest "one"

        try {
            Should -Not -Invoke FunctionUnderTest -Exactly
        }
        Catch {
            $result = $_
        }
    }

    It "Should throw if mock was called" {
        $result.Exception.Message | Should-BeLikeString "Expected FunctionUnderTest not to be called exactly 1 time, but it was*"
    }

    It "Should not throw if mock was not called" {
        Should -Not -Invoke FunctionUnderTest -ParameterFilter { $param1 -eq "stupid" }
    }

    It 'Should include reason when -Because is used' {
        try {
            Should -Not -Invoke FunctionUnderTest -Exactly -Scope Describe -Because 'of reasons'
        }
        Catch {
            $failure = $_
        }
        $failure.Exception.Message | Should-BeLikeString 'Expected FunctionUnderTest not to be called exactly 1 time, because of reasons, but it was*'
    }
}

Describe "When Calling Should -Not -Invoke [Times] with exactly" {
    BeforeEach {
        Mock FunctionUnderTest {}
    }

    It "Should not throw if the mock is called (<MockCalls>) less or more than the number of times specified (<Times>)" -TestCases @(
        @{ MockCalls = 3; Times = 15 }
        @{ MockCalls = 15; Times = 3 }
        @{ MockCalls = 2; Times = 5 }
        @{ MockCalls = 0; Times = 1 }
        @{ MockCalls = 1; Times = 0 }
    ) {
        for ($i = 0; $i -lt $MockCalls; $i++) {
            FunctionUnderTest "one"
        }

        Should -Not -Invoke FunctionUnderTest $Times -Exactly
    }

    It "Should throw if mock was called at exactly the number of times specified (<Times>)" -TestCases @(
        @{ MockCalls = 3; Times = 3 }
        @{ MockCalls = 1; Times = 1 }
        @{ MockCalls = 0; Times = 0 }
    ) {
        for ($i = 0; $i -lt $MockCalls; $i++) {
            FunctionUnderTest "one"
        }

        try {
            Should -Not -Invoke FunctionUnderTest $Times -Exactly
        }
        Catch {
            $result = $_
        }

        $timesText = if ($Times -eq 1) { '1 time' } else { "$Times times" }
        $result.Exception.Message | Should-BeLikeString "Expected FunctionUnderTest not to be called exactly $timesText, but it was*"
    }
}

Describe "When Calling Should -Invoke without exactly" {
    BeforeAll {
        Mock FunctionUnderTest {}
        FunctionUnderTest "one"
        FunctionUnderTest "one"
        FunctionUnderTest "two"
    }

    It "Should throw if mock was not called at least the number of times specified" {
        $scriptBlock = { Should -Invoke FunctionUnderTest 4 -Scope Describe }
        $scriptBlock | Should-Throw -ExceptionMessage "Expected FunctionUnderTest to be called at least 4 times, but was called 3 times*"
    }

    It "Should not throw if mock was called at least the number of times specified" {
        Should -Invoke FunctionUnderTest -Scope Describe
    }

    It "Should not throw if mock was called at exactly the number of times specified" {
        Should -Invoke FunctionUnderTest 2 -ParameterFilter { $param1 -eq "one" } -Scope Describe
    }

    It "Should throw an error if any non-matching calls to the mock are made, and the -ExclusiveFilter parameter is used" {
        $scriptBlock = { Should -Invoke FunctionUnderTest -ExclusiveFilter { $param1 -eq 'one' } -Scope Describe }
        $scriptBlock | Should-Throw -ExceptionMessage '*1 non-matching calls were made*'
    }

    It 'Should include reason when -Because is used' {
        try {
            Should -Invoke FunctionUnderTest 4 -Scope Describe -Because 'of reasons'
        }
        Catch {
            $failure = $_
        }
        $failure.Exception.Message | Should-BeLikeString 'Expected FunctionUnderTest to be called at least 4 times, because of reasons, but was called 3 times*'
    }

    It 'Should include reason when -Because is used with -ExclusiveFilter' {
        try {
            Should -Invoke FunctionUnderTest -ExclusiveFilter { $param1 -eq 'one' } -Scope Describe -Because 'of reasons'
        }
        Catch {
            $failure = $_
        }
        $failure.Exception.Message | Should-BeLikeString 'Expected FunctionUnderTest to only be called with with parameters matching the specified filter, because of reasons, but 1 non-matching calls were made*'
    }
}

Describe "Mock call history in Should -Invoke failure messages" {
    It "Shows all calls as non-matching when filter matches 0 out of 3" {
        Mock FunctionUnderTest { }
        FunctionUnderTest "one"
        FunctionUnderTest "two"
        FunctionUnderTest "three"

        try {
            Should -Invoke FunctionUnderTest -ParameterFilter { $param1 -eq 'four' }
        }
        catch {
            $failure = $_
        }

        $failure.Exception.Message | Should-BeLikeString ("Expected FunctionUnderTest*was called 0 times
Performed invocations:
  [[] ] FunctionUnderTest -param1 'one' from *Mock.Tests.ps1:*
  [[] ] FunctionUnderTest -param1 'two' from *Mock.Tests.ps1:*
  [[] ] FunctionUnderTest -param1 'three' from *Mock.Tests.ps1:*" -replace "`r`n", "`n")
    }

    It "Shows matching and non-matching calls when filter matches 1 out of 3 but expected 2" {
        Mock FunctionUnderTest { }
        FunctionUnderTest "one"
        FunctionUnderTest "two"
        FunctionUnderTest "one"

        try {
            Should -Invoke FunctionUnderTest -Exactly 2 -ParameterFilter { $param1 -eq 'two' }
        }
        catch {
            $failure = $_
        }

        $failure.Exception.Message | Should-BeLikeString ("Expected FunctionUnderTest*was called 1 time*
Performed invocations:
  [[] ] FunctionUnderTest -param1 'one' from *Mock.Tests.ps1:*
  [[]*] FunctionUnderTest -param1 'two' from *Mock.Tests.ps1:*
  [[] ] FunctionUnderTest -param1 'one' from *Mock.Tests.ps1:*" -replace "`r`n", "`n")
    }

    It "Shows all calls as matching when all 3 match but expected 4" {
        Mock FunctionUnderTest { }
        FunctionUnderTest "one"
        FunctionUnderTest "one"
        FunctionUnderTest "one"

        try {
            Should -Invoke FunctionUnderTest -Exactly 4 -ParameterFilter { $param1 -eq 'one' }
        }
        catch {
            $failure = $_
        }

        $failure.Exception.Message | Should-BeLikeString ("Expected FunctionUnderTest*was called 3 times*
Performed invocations:
  [[]*] FunctionUnderTest -param1 'one' from *Mock.Tests.ps1:*
  [[]*] FunctionUnderTest -param1 'one' from *Mock.Tests.ps1:*
  [[]*] FunctionUnderTest -param1 'one' from *Mock.Tests.ps1:*" -replace "`r`n", "`n")
    }

    It 'Shows the line of each call site, and names the scriptblock when there is no file' {
        Mock FunctionUnderTest { }
        FunctionUnderTest "one"
        FunctionUnderTest "two"
        # No file behind this one, so the line is the line inside the created scriptblock.
        & ([scriptblock]::Create('FunctionUnderTest "created"'))

        try {
            Should -Invoke FunctionUnderTest -Exactly 0
        }
        catch {
            $failure = $_
        }

        $historyLines = @(($failure.Exception.Message -split "`n") | Where-Object { $_ -like '  [[]*] FunctionUnderTest*' })
        $historyLines.Count | Should-Be 3

        # A call with no file is named the way the rest of Pester names a location with no file,
        # rather than reporting the line the Mock was defined on in the shape of a real call site,
        # where it reads as a plausible one.
        $historyLines[2] | Should-BeLikeString "*FunctionUnderTest -param1 'created' from <ScriptBlock>:1"

        $callSites = @(foreach ($line in $historyLines[0], $historyLines[1]) {
                [int] ([regex]::Match($line, ':(\d+)\s*$').Groups[1].Value)
            })

        # The two direct calls are on consecutive lines. Before this, every entry reported the
        # Mock's own line, so the difference was 0.
        ($callSites[1] - $callSites[0]) | Should-Be 1
    }

    It 'Shows empty marker when mock was never called' {
        Mock FunctionUnderTest { }

        try {
            Should -Invoke FunctionUnderTest -Exactly 1
        }
        catch {
            $failure = $_
        }

        $failure.Exception.Message | Should-Be ('Expected FunctionUnderTest to be called 1 time exactly, but was called 0 times
Performed invocations:
  <none>' -replace "`r`n", "`n")
    }
}

Describe "When Calling Should -Not -Invoke -ExclusiveFilter" {
    BeforeAll {
        Mock FunctionUnderTest {}
        FunctionUnderTest "one"
    }

    It "Should throw an error" {
        $scriptBlock = { Should -Not -Invoke FunctionUnderTest -ExclusiveFilter { $param1 -eq 'one' } -Scope Describe }
        $scriptBlock | Should-Throw -ExceptionMessage 'Cannot use -ExclusiveFilter when -Not is specified. Use -ParameterFilter instead.'
    }
}

Describe 'When Calling Should -Invoke with invalid -Scope' {
    Context 'Using -Scope It outside of It block' {
        BeforeAll {
            Mock FunctionUnderTest {}

            try {
                Should -Not -Invoke FunctionUnderTest -Scope It
            }
            Catch {
                $result = $_
            }
        }
        It 'Should throw' {
            $result.Exception.Message | Should-BeString 'Assertion is placed outside of an It block, but -Scope It is specified.'
        }
    }

    It 'Should throw when negative number' {
        $scriptBlock = { Should -Not -Invoke FunctionUnderTest -Scope -1 }
        $scriptBlock | Should-Throw -ExceptionMessage "Parameter Scope must be one of 'Describe', 'Context', 'It' or a non-negative number."
    }

    It 'Should throw when unknown named block' {
        $scriptBlock = { Should -Not -Invoke FunctionUnderTest -Scope SomethingElse }
        $scriptBlock | Should-Throw -ExceptionMessage "Parameter Scope must be one of 'Describe', 'Context', 'It' or a non-negative number."
    }
}

Context 'When Calling Should -Invoke -Scope Describe while not inside Describe' {
    BeforeAll {
        Mock FunctionUnderTest {}
    }
    It 'Should throw' {
        $scriptBlock = { Should -Not -Invoke FunctionUnderTest -Scope Describe }
        $scriptBlock | Should-Throw -ExceptionMessage 'Assertion is not placed directly nor nested inside a Describe block, but -Scope Describe is specified.'
    }
}

Describe 'When Calling Should -Invoke -Scope Context while not inside Context' {
    BeforeAll {
        Mock FunctionUnderTest {}
    }
    It 'Should throw' {
        $scriptBlock = { Should -Not -Invoke FunctionUnderTest -Scope Context }
        $scriptBlock | Should-Throw -ExceptionMessage 'Assertion is not placed directly nor nested inside a Context block, but -Scope Context is specified.'
    }
}

Describe "When Calling Should -Invoke with pipeline-input or -ActualValue" {
    It "Should throw an error on pipeline-input" {
        $scriptBlock = { "value" | Should -Invoke -CommandName "ABC" -Scope Describe }
        $scriptBlock | Should-Throw -ExceptionMessage 'Should -Invoke does not take pipeline input or ActualValue.'
    }

    It "Should throw an error on ActualInput-value" {
        $scriptBlock = { Should -Invoke -CommandName "ABC" -ActualValue "value" -Scope Describe }
        $scriptBlock | Should-Throw -ExceptionMessage 'Should -Invoke does not take pipeline input or ActualValue.'
    }
}

Describe "Using Pester Scopes (Describe,Context,It)" {
    BeforeAll {
        Mock FunctionUnderTest { return "I am the first mock test" } -parameterFilter { $param1 -eq "one" }
        Mock FunctionUnderTest { return "I am the paramless mock test" }
    }

    Context "When in the first context" {
        It "should mock Describe scoped paramless mock" {
            FunctionUnderTest | Should-BeString "I am the paramless mock test"
        }
        It "should mock Describe scoped single param mock" {
            FunctionUnderTest "one" | Should-BeString "I am the first mock test"
        }
    }

    Context "When in the second context" {
        It "should mock Describe scoped paramless mock again" {
            FunctionUnderTest | Should-BeString "I am the paramless mock test"
        }
        It "should mock Describe scoped single param mock again" {
            FunctionUnderTest "one" | Should-BeString "I am the first mock test"
        }
    }

    Context "When using mocks in both scopes" {
        BeforeAll {
            Mock FunctionUnderTestWithoutParams { return "I am the other function" }
        }

        It "should mock Describe scoped mock." {
            FunctionUnderTest | Should-BeString "I am the paramless mock test"
        }
        It "should mock Context scoped mock." {
            FunctionUnderTestWithoutParams | Should-BeString "I am the other function"
        }
    }

    Context "When context hides a describe mock" {
        BeforeAll {
            Mock FunctionUnderTest { return "I am the context mock" }
            Mock FunctionUnderTest { return "I am the parameterized context mock" } -parameterFilter { $param1 -eq "one" }
        }

        It "should use the context paramless mock" {
            FunctionUnderTest | Should-BeString "I am the context mock"
        }
        It "should use the context parameterized mock" {
            FunctionUnderTest "one" | Should-BeString "I am the parameterized context mock"
        }
    }

    Context  "When context no longer hides a describe mock" {
        It "should use the describe mock" {
            FunctionUnderTest | Should-BeString "I am the paramless mock test"
        }

        It "should use the describe parameterized mock" {
            FunctionUnderTest "one" | Should-BeString "I am the first mock test"
        }
    }

    Context 'When someone calls Mock from inside an It block' {
        BeforeAll {
            Mock FunctionUnderTest { return 'I am the context mock' }
        }

        It 'Sets the mock' {
            Mock FunctionUnderTest { return 'I am the It mock' }
        }

        It 'Does not leave the mock active in the parent scope' {
            FunctionUnderTest | Should-BeString 'I am the context mock'
        }
    }
}

Describe 'Testing mock history behavior from each scope' {
    BeforeAll {
        function MockHistoryChecker { }
        Mock MockHistoryChecker { 'I am the describe mock.' }
    }

    Context 'Without overriding the mock in lower scopes' {
        It "Reports that zero calls have been made to in the describe scope" {
            Should -Invoke MockHistoryChecker -Exactly 0 -Scope Describe
        }

        It 'Calls the describe mock' {
            MockHistoryChecker | Should-BeString 'I am the describe mock.'
        }

        It "Reports that zero calls have been made in an It block, after a context-scoped call" {
            Should -Invoke MockHistoryChecker -Exactly 0 -Scope It
        }

        It "Reports one Context-scoped call" {
            Should -Invoke MockHistoryChecker -Exactly 1 -Scope Context
        }

        It "Reports one Describe-scoped call" {
            Should -Invoke MockHistoryChecker -Exactly 1 -Scope Describe
        }
    }

    Context 'After exiting the previous context' {
        It 'Reports zero context-scoped calls in the new context.' {
            Should -Invoke MockHistoryChecker -Exactly 0
        }

        It 'Reports one describe-scoped call from the previous context' {
            Should -Invoke MockHistoryChecker -Exactly 1 -Scope Describe
        }
    }

    Context 'While overriding mocks in lower scopes' {
        BeforeAll {
            Mock MockHistoryChecker { 'I am the context mock.' }
        }

        It 'Calls the context mock' {
            MockHistoryChecker | Should-BeString 'I am the context mock.'
        }

        It 'Reports one context-scoped call' {
            Should -Invoke MockHistoryChecker -Exactly 1 -Scope Context
        }

        It 'Reports two describe-scoped calls, even when one is an override mock in a lower scope' {
            Should -Invoke MockHistoryChecker -Exactly 2 -Scope Describe
        }

        It 'Calls an It-scoped mock' {
            Mock MockHistoryChecker { 'I am the It mock.' }
            MockHistoryChecker | Should-BeString 'I am the It mock.'
        }

        It 'Reports 2 context-scoped calls' {
            Should -Invoke MockHistoryChecker -Exactly 2 -Scope Context
        }

        It 'Reports 3 describe-scoped calls' {
            Should -Invoke MockHistoryChecker -Exactly 3 -Scope Describe
        }
    }

    It 'Reports 3 describe-scoped calls using the default scope in a Describe block' {
        Should -Invoke MockHistoryChecker -Exactly 3  -Scope Describe
    }
}

Describe "Using a single no param Describe" {
    BeforeAll {
        Mock FunctionUnderTest { return "I am the describe mock test" }
    }

    Context "With a context mocking the same function with no params" {
        BeforeAll {
            Mock FunctionUnderTest { return "I am the context mock test" }
        }

        It "Should use the context mock" {
            FunctionUnderTest | Should-BeString "I am the context mock test"
        }
    }
}

Describe 'Dot Source Test' {
    # This test is only meaningful if this test file is dot-sourced in the global scope.  If it's executed without
    # dot-sourcing or run by Invoke-Pester, there's no problem.

    BeforeAll {
        function TestFunction {
            Test-Path -Path 'Test'
        }
        Mock Test-Path { }

        $null = TestFunction
    }

    It "Calls the mock with parameter 'Test'" {
        Should -Invoke Test-Path -Exactly 1 -ParameterFilter { $Path -eq 'Test' } -Scope Describe
    }

    It "Doesn't call the mock with any other parameters" {
        Should -Invoke Test-Path -Exactly 0 -ParameterFilter { $Path -ne 'Test' } -Scope Describe
    }
}


Describe 'Mocking Cmdlets with dynamic parameters' {

    if ((InModuleScope -ModuleName Pester { GetPesterOs }) -ne 'Windows') {
        BeforeAll {
            $mockWith = { if (-not $Hidden) {
                    throw 'Hidden variable not found, or set to false!'
                } }
            Mock Get-ChildItem -MockWith $mockWith -ParameterFilter { [bool]$Hidden }
        }

        It 'Allows calls to be made with dynamic parameters (including parameter filters)' {
            { Get-ChildItem -Path / -Hidden } | Should -Not -Throw
            Should -Invoke Get-ChildItem
        }
    }
    else {
        BeforeAll {
            $mockWith = { if (-not $CodeSigningCert) {
                    throw 'CodeSigningCert variable not found, or set to false!'
                } }
            Mock Get-ChildItem -MockWith $mockWith -ParameterFilter { [bool]$CodeSigningCert }
        }

        It 'Allows calls to be made with dynamic parameters (including parameter filters)' {
            Get-ChildItem -Path Cert:\ -CodeSigningCert
            Should -Invoke Get-ChildItem
        }
    }
}

Describe 'Mocking Cmdlets with typed provider dynamic parameters' {
    # Copy-Item gets the ToSession and FromSession dynamic parameters from the FileSystem provider,
    # and those only exist on Windows. Mocking Copy-Item used to drop them, so calling the mock with
    # -ToSession / -FromSession failed with "A parameter cannot be found that matches parameter name".
    # https://github.com/pester/Pester/issues/1137
    if ((InModuleScope -ModuleName Pester { GetPesterOs }) -eq 'Windows') {
        BeforeAll {
            Mock Copy-Item { 'mocked' }
        }

        It 'Exposes the <Name> dynamic parameter on the mocked cmdlet' -ForEach @(
            @{ Name = 'ToSession' }
            @{ Name = 'FromSession' }
        ) {
            # Bind a value of the wrong type to the dynamic parameter. When the parameter is present on
            # the mock we get a type-conversion binding error; when it is missing (the #1137 bug) we get
            # a NamedParameterNotFound error instead. We assert the former to prove the parameter exists.
            $splat = @{ Path = 'TestDrive:\a'; Destination = 'TestDrive:\b'; $Name = 'not-a-session' }
            $err = { Copy-Item @splat } | Should-Throw
            $err.FullyQualifiedErrorId | Should-NotBeLikeString 'NamedParameterNotFound*' -Because "the $Name dynamic parameter should be available on the mocked Copy-Item (#1137)"
        }
    }
}

Describe 'Mocking functions with dynamic parameters' {
    Context 'Dynamicparam block that uses the variables of static parameters in its logic' {
        # Get-Greeting sample function borrowed and modified from Bartek Bielawski's
        # blog at http://becomelotr.wordpress.com/2012/05/10/using-and-abusing-dynamic-parameters/

        BeforeAll {
            function Get-Greeting {
                [CmdletBinding()]
                param (
                    [string] $Name
                )

                DynamicParam {
                    if ($Name -cmatch '\b[a-z]') {
                        $Attributes = New-Object Management.Automation.ParameterAttribute
                        $Attributes.ParameterSetName = "__AllParameterSets"
                        $Attributes.Mandatory = $false

                        $AttributeCollection = New-Object Collections.ObjectModel.Collection[Attribute]
                        $AttributeCollection.Add($Attributes)

                        $Dynamic = New-Object System.Management.Automation.RuntimeDefinedParameter('Capitalize', [switch], $AttributeCollection)

                        $ParamDictionary = New-Object System.Management.Automation.RuntimeDefinedParameterDictionary
                        $ParamDictionary.Add("Capitalize", $Dynamic)
                        $ParamDictionary
                    }
                }

                end {
                    if ($PSBoundParameters.Capitalize) {
                        $Name = [regex]::Replace(
                            $Name,
                            '\b\w',
                            { $args[0].Value.ToUpper() }
                        )
                    }

                    "Welcome $Name!"
                }
            }

            $mockWith = { if (-not $Capitalize) {
                    throw 'Capitalize variable not found, or set to false!'
                } }
            Mock Get-Greeting -MockWith $mockWith -ParameterFilter { [bool]$Capitalize }
        }

        It 'Allows calls to be made with dynamic parameters (including parameter filters)' {
            { Get-Greeting -Name lowercase -Capitalize } | Should -Not -Throw
            Should -Invoke Get-Greeting
        }

        It 'Sets the dynamic parameter variable properly' {
            $Capitalize = $false
            { Get-Greeting -Name lowercase -Capitalize } | Should -Not -Throw
            Should -Invoke Get-Greeting -Scope It
        }
    }

    Context 'When the mocked command is in a module' {
        BeforeAll {
            New-Module -Name TestModule {
                function PublicFunction {
                    Get-Greeting -Name lowercase -Capitalize
                }

                $script:DoDynamicParam = $true

                # Get-Greeting sample function borrowed and modified from Bartek Bielawski's
                # blog at http://becomelotr.wordpress.com/2012/05/10/using-and-abusing-dynamic-parameters/

                function script:Get-Greeting {
                    [CmdletBinding()]
                    param (
                        [string] $Name
                    )

                    DynamicParam {
                        # This check is here to make sure the mocked version can still work if the
                        # original function's dynamicparam block relied on script-scope variables.
                        if (-not $script:DoDynamicParam) {
                            return
                        }

                        if ($Name -cmatch '\b[a-z]') {
                            $Attributes = New-Object Management.Automation.ParameterAttribute
                            $Attributes.ParameterSetName = "__AllParameterSets"
                            $Attributes.Mandatory = $false

                            $AttributeCollection = New-Object Collections.ObjectModel.Collection[Attribute]
                            $AttributeCollection.Add($Attributes)

                            $Dynamic = New-Object System.Management.Automation.RuntimeDefinedParameter('Capitalize', [switch], $AttributeCollection)

                            $ParamDictionary = New-Object System.Management.Automation.RuntimeDefinedParameterDictionary
                            $ParamDictionary.Add("Capitalize", $Dynamic)
                            $ParamDictionary
                        }
                    }

                    end {
                        if ($PSBoundParameters.Capitalize) {
                            $Name = [regex]::Replace(
                                $Name,
                                '\b\w',
                                { $args[0].Value.ToUpper() }
                            )
                        }

                        "Welcome $Name!"
                    }
                }
            } | Import-Module -Force

            $mockWith = { if (-not $Capitalize) {
                    throw 'Capitalize variable not found, or set to false!'
                } }
            Mock Get-Greeting -MockWith $mockWith -ModuleName TestModule -ParameterFilter { [bool]$Capitalize }
        }

        It 'Allows calls to be made with dynamic parameters (including parameter filters)' {
            { TestModule\PublicFunction } | Should -Not -Throw
            Should -Invoke Get-Greeting -ModuleName TestModule -Scope Describe
        }

        AfterAll {
            Remove-Module TestModule -Force
        }
    }

    Context 'When the mocked command has mandatory parameters that are passed in via the pipeline' {
        BeforeAll {
            # Get-Greeting sample function borrowed and modified from Bartek Bielawski's
            # blog at http://becomelotr.wordpress.com/2012/05/10/using-and-abusing-dynamic-parameters/

            function Get-Greeting2 {
                [CmdletBinding()]
                param (
                    [Parameter(Mandatory = $true, ValueFromPipeline = $true)]
                    [string] $MandatoryParam,

                    [string] $Name
                )

                DynamicParam {
                    if ($Name -cmatch '\b[a-z]') {
                        $Attributes = New-Object Management.Automation.ParameterAttribute
                        $Attributes.ParameterSetName = "__AllParameterSets"
                        $Attributes.Mandatory = $false

                        $AttributeCollection = New-Object Collections.ObjectModel.Collection[Attribute]
                        $AttributeCollection.Add($Attributes)

                        $Dynamic = New-Object System.Management.Automation.RuntimeDefinedParameter('Capitalize', [switch], $AttributeCollection)

                        $ParamDictionary = New-Object System.Management.Automation.RuntimeDefinedParameterDictionary
                        $ParamDictionary.Add("Capitalize", $Dynamic)
                        $ParamDictionary
                    }
                }

                end {
                    if ($PSBoundParameters.Capitalize) {
                        $Name = [regex]::Replace(
                            $Name,
                            '\b\w',
                            { $args[0].Value.ToUpper() }
                        )
                    }

                    "Welcome $Name!"
                }
            }

            Mock Get-Greeting2 { 'Mocked' } -ParameterFilter { [bool]$Capitalize }
            $hash = @{ Result = $null }
            $scriptBlock = { $hash.Result = 'Mandatory' | Get-Greeting2 -Name test -Capitalize }
        }

        It 'Should successfully call the mock and generate the dynamic parameters' {
            $scriptBlock | Should -Not -Throw
            $hash.Result | Should-BeString 'Mocked'
        }
    }

    Context 'When the mocked command has parameter sets that are ambiguous at the time the dynamic param block is executed' {
        BeforeAll {
            # Get-Greeting sample function borrowed and modified from Bartek Bielawski's
            # blog at http://becomelotr.wordpress.com/2012/05/10/using-and-abusing-dynamic-parameters/

            function Get-Greeting3 {
                [CmdletBinding()]
                param (
                    [Parameter(Mandatory = $true, ValueFromPipelineByPropertyName = $true, ParameterSetName = 'One')]
                    [string] $One,

                    [Parameter(Mandatory = $true, ValueFromPipelineByPropertyName = $true, ParameterSetName = 'Two')]
                    [string] $Two,

                    [string] $Name
                )

                DynamicParam {
                    if ($Name -cmatch '\b[a-z]') {
                        $Attributes = New-Object Management.Automation.ParameterAttribute
                        $Attributes.ParameterSetName = "__AllParameterSets"
                        $Attributes.Mandatory = $false

                        $AttributeCollection = New-Object Collections.ObjectModel.Collection[Attribute]
                        $AttributeCollection.Add($Attributes)

                        $Dynamic = New-Object System.Management.Automation.RuntimeDefinedParameter('Capitalize', [switch], $AttributeCollection)

                        $ParamDictionary = New-Object System.Management.Automation.RuntimeDefinedParameterDictionary
                        $ParamDictionary.Add("Capitalize", $Dynamic)
                        $ParamDictionary
                    }
                }

                end {
                    if ($PSBoundParameters.Capitalize) {
                        $Name = [regex]::Replace(
                            $Name,
                            '\b\w',
                            { $args[0].Value.ToUpper() }
                        )
                    }

                    "Welcome $Name!"
                }
            }

            Mock Get-Greeting3 { 'Mocked' } -ParameterFilter { [bool]$Capitalize }
            $hash = @{ Result = $null }
            $scriptBlock = { $hash.Result = New-Object psobject -Property @{ One = 'One' } | Get-Greeting3 -Name test -Capitalize }
        }

        It 'Should successfully call the mock and generate the dynamic parameters' {
            $scriptBlock | Should -Not -Throw
            $hash.Result | Should-BeString 'Mocked'
        }
    }

    Context 'When the mocked command''s dynamicparam block depends on the contents of $PSBoundParameters' {
        BeforeAll {
            # Get-Greeting sample function borrowed and modified from Bartek Bielawski's
            # blog at http://becomelotr.wordpress.com/2012/05/10/using-and-abusing-dynamic-parameters/

            function Get-Greeting4 {
                [CmdletBinding()]
                param (
                    [string] $Name
                )

                DynamicParam {
                    if ($PSBoundParameters['Name'] -cmatch '\b[a-z]') {
                        $Attributes = New-Object Management.Automation.ParameterAttribute
                        $Attributes.ParameterSetName = "__AllParameterSets"
                        $Attributes.Mandatory = $false

                        $AttributeCollection = New-Object Collections.ObjectModel.Collection[Attribute]
                        $AttributeCollection.Add($Attributes)

                        $Dynamic = New-Object System.Management.Automation.RuntimeDefinedParameter('Capitalize', [switch], $AttributeCollection)

                        $ParamDictionary = New-Object System.Management.Automation.RuntimeDefinedParameterDictionary
                        $ParamDictionary.Add("Capitalize", $Dynamic)
                        $ParamDictionary
                    }
                }

                end {
                    if ($PSBoundParameters.Capitalize) {
                        $Name = [regex]::Replace(
                            $Name,
                            '\b\w',
                            { $args[0].Value.ToUpper() }
                        )
                    }

                    "Welcome $Name!"
                }
            }

            Mock Get-Greeting4 { 'Mocked' } -ParameterFilter { [bool]$Capitalize }
            $hash = @{ Result = $null }
            $scriptBlock = { $hash.Result = Get-Greeting4 -Name test -Capitalize }
        }

        It 'Should successfully call the mock and generate the dynamic parameters' {
            $scriptBlock | Should -Not -Throw
            $hash.Result | Should-BeString 'Mocked'
        }
    }

    Context 'When the mocked command''s dynamicparam block depends on the contents of $PSCmdlet.ParameterSetName' {
        BeforeAll {
            # Get-Greeting sample function borrowed and modified from Bartek Bielawski's
            # blog at http://becomelotr.wordpress.com/2012/05/10/using-and-abusing-dynamic-parameters/

            function Get-Greeting5 {
                [CmdletBinding(DefaultParameterSetName = 'One')]
                param (
                    [string] $Name,

                    [Parameter(ParameterSetName = 'Two')]
                    [string] $Two
                )

                DynamicParam {
                    if ($PSCmdlet.ParameterSetName -eq 'Two' -and $Name -cmatch '\b[a-z]') {
                        $Attributes = New-Object Management.Automation.ParameterAttribute
                        $Attributes.ParameterSetName = "__AllParameterSets"
                        $Attributes.Mandatory = $false

                        $AttributeCollection = New-Object Collections.ObjectModel.Collection[Attribute]
                        $AttributeCollection.Add($Attributes)

                        $Dynamic = New-Object System.Management.Automation.RuntimeDefinedParameter('Capitalize', [switch], $AttributeCollection)

                        $ParamDictionary = New-Object System.Management.Automation.RuntimeDefinedParameterDictionary
                        $ParamDictionary.Add("Capitalize", $Dynamic)
                        $ParamDictionary
                    }
                }

                end {
                    if ($PSBoundParameters.Capitalize) {
                        $Name = [regex]::Replace(
                            $Name,
                            '\b\w',
                            { $args[0].Value.ToUpper() }
                        )
                    }

                    "Welcome $Name!"
                }
            }

            Mock Get-Greeting5 { 'Mocked' } -ParameterFilter { [bool]$Capitalize }
            $hash = @{ Result = $null }
            $scriptBlock = { $hash.Result = Get-Greeting5 -Two 'Two' -Name test -Capitalize }
        }

        It 'Should successfully call the mock and generate the dynamic parameters' {
            $scriptBlock | Should -Not -Throw
            $hash.Result | Should-BeString 'Mocked'
        }
    }

    Context 'When the mocked command''s dynamicparam block cannot produce its dynamic parameters (#619)' {
        It 'falls back to no dynamic parameters instead of failing the mock' {
            # Mimics Set-PSRepository, whose -Location dynamic parameter is built (and validated) from the
            # package provider and throws while resolving when the command is mocked.
            function Get-ThingWithFailingDynamicParam {
                [CmdletBinding()]
                param ()
                dynamicparam { throw 'dynamic parameters are not available here' }
                process { 'real' }
            }

            Mock Get-ThingWithFailingDynamicParam { 'mocked' }
            { Get-ThingWithFailingDynamicParam } | Should -Not -Throw
            Get-ThingWithFailingDynamicParam | Should-BeString 'mocked'
        }
    }

    Context 'When a dynamic parameter has an alias (#1275)' {
        BeforeAll {
            function Get-DynamicAliasThing {
                [CmdletBinding()]
                param ()

                DynamicParam {
                    $Attributes = New-Object Management.Automation.ParameterAttribute
                    $Attributes.ParameterSetName = '__AllParameterSets'
                    $Attributes.Mandatory = $false

                    $AliasAttribute = New-Object System.Management.Automation.AliasAttribute('Location')

                    $AttributeCollection = New-Object Collections.ObjectModel.Collection[Attribute]
                    $AttributeCollection.Add($Attributes)
                    $AttributeCollection.Add($AliasAttribute)

                    $Dynamic = New-Object System.Management.Automation.RuntimeDefinedParameter('Path', [string], $AttributeCollection)

                    $ParamDictionary = New-Object System.Management.Automation.RuntimeDefinedParameterDictionary
                    $ParamDictionary.Add('Path', $Dynamic)
                    $ParamDictionary
                }

                end { 'real' }
            }
        }

        It 'matches the parameter filter using the alias of a dynamic parameter' {
            Mock Get-DynamicAliasThing { 'mocked' } -ParameterFilter { $Location -eq 'Here' }
            Get-DynamicAliasThing -Location 'Here' | Should-BeString 'mocked'
        }

        It 'matches the parameter filter using the name of a dynamic parameter' {
            Mock Get-DynamicAliasThing { 'mocked' } -ParameterFilter { $Path -eq 'Here' }
            Get-DynamicAliasThing -Location 'Here' | Should-BeString 'mocked'
        }

        It 'uses the dynamic-parameter alias to choose between behaviors' {
            Mock Get-DynamicAliasThing { 'default' }
            Mock Get-DynamicAliasThing { 'matched' } -ParameterFilter { $Location -eq 'Here' }
            Get-DynamicAliasThing -Location 'Here'  | Should-BeString 'matched'
            Get-DynamicAliasThing -Location 'There' | Should-BeString 'default'
        }

        It 'matches Should -Invoke -ParameterFilter using the alias of a dynamic parameter' {
            Mock Get-DynamicAliasThing { 'mocked' }
            $null = Get-DynamicAliasThing -Location 'Here'
            Should -Invoke Get-DynamicAliasThing -Times 1 -Exactly -ParameterFilter { $Location -eq 'Here' }
        }
    }
}


Describe 'Mocking Cmdlets with dynamic parameters in a module' {
    BeforeAll {
        if ((InModuleScope -ModuleName Pester { GetPesterOs }) -ne 'Windows') {
            New-Module -Name TestModule {
                function PublicFunction {
                    Get-ChildItem -Path \ -Hidden
                }
            } | Import-Module -Force

            $mockWith = { if (-not $Hidden) {
                    throw 'Hidden variable not found, or set to false!'
                } }
            Mock Get-ChildItem -MockWith $mockWith -ModuleName TestModule -ParameterFilter { [bool]$Hidden }
        }
        else {
            New-Module -Name TestModule {
                function PublicFunction {
                    Get-ChildItem -Path Cert:\ -CodeSigningCert
                }
            } | Import-Module -Force

            $mockWith = { if (-not $CodeSigningCert) {
                    throw 'CodeSigningCert variable not found, or set to false!'
                } }
            Mock Get-ChildItem -MockWith $mockWith -ModuleName TestModule -ParameterFilter { [bool]$CodeSigningCert }
        }
    }

    It 'Allows calls to be made with dynamic parameters (including parameter filters)' {
        { TestModule\PublicFunction } | Should -Not -Throw
        Should -Invoke Get-ChildItem -ModuleName TestModule
    }

    AfterAll {
        Remove-Module TestModule -Force
    }
}

Describe 'DynamicParam blocks in other scopes' {
    BeforeAll {
        if ((InModuleScope -ModuleName Pester { GetPesterOs }) -ne 'Windows') {
            New-Module -Name TestModule1 {
                $script:DoDynamicParam = $true

                function DynamicParamFunction {
                    [CmdletBinding()]
                    param ( )

                    DynamicParam {
                        if ($script:DoDynamicParam) {

                            $flags = [System.Reflection.BindingFlags]'Instance,NonPublic'
                            $params = $PSBoundParameters.GetType().GetConstructor($flags, $null, @(), $null).Invoke(@())

                            $params['Path'] = [string[]]'/'
                            $gmdp = InModuleScope -ModuleName Pester { Get-Command Get-MockDynamicParameter }
                            & $gmdp -CmdletName Get-ChildItem -Parameters $params
                        }
                    }

                    end {
                        'I am the original function'
                    }
                }
            } | Import-Module -Force

            New-Module -Name TestModule2 {
                function CallingFunction {
                    DynamicParamFunction -Hidden
                }

                function CallingFunction2 {
                    [CmdletBinding()]
                    param (
                        [ValidateScript( { [bool](DynamicParamFunction -Hidden) })]
                        [string]
                        $Whatever
                    )
                }
            } | Import-Module -Force

            Mock DynamicParamFunction { if ($Hidden) {
                    'I am the mocked function'
                } } -ModuleName TestModule2
        }
        else {
            New-Module -Name TestModule1 {
                $script:DoDynamicParam = $true

                function DynamicParamFunction {
                    [CmdletBinding()]
                    param ( )

                    DynamicParam {
                        if ($script:DoDynamicParam) {
                            if ($PSVersionTable.PSVersion.Major -ge 3) {
                                # -Parameters needs to be a PSBoundParametersDictionary object to work properly, due to internal
                                # details of the PS engine in v5.  Naturally, this is an internal type and we need to use reflection
                                # to make a new one.

                                $flags = [System.Reflection.BindingFlags]'Instance,NonPublic'
                                $params = $PSBoundParameters.GetType().GetConstructor($flags, $null, @(), $null).Invoke(@())
                            }
                            else {
                                $params = @{}
                            }

                            $params['Path'] = [string[]]'Cert:\'
                            $gmdp = InModuleScope -ModuleName Pester { Get-Command Get-MockDynamicParameter }
                            & $gmdp -CmdletName Get-ChildItem -Parameters $params
                        }
                    }

                    end {
                        'I am the original function'
                    }
                }
            } | Import-Module -Force

            New-Module -Name TestModule2 {
                function CallingFunction {
                    DynamicParamFunction -CodeSigningCert
                }

                function CallingFunction2 {
                    [CmdletBinding()]
                    param (
                        [ValidateScript( { [bool](DynamicParamFunction -CodeSigningCert) })]
                        [string]
                        $Whatever
                    )
                }
            } | Import-Module -Force

            Mock DynamicParamFunction { if ($CodeSigningCert) {
                    'I am the mocked function'
                } } -ModuleName TestModule2
        }
    }

    It 'Properly evaluates dynamic parameters when called from another scope' {
        CallingFunction | Should-BeString 'I am the mocked function'
    }

    It 'Properly evaluates dynamic parameters when called from another scope when the call is from a ValidateScript block' {
        CallingFunction2 -Whatever 'Whatever'
    }

    AfterAll {
        Remove-Module TestModule1 -Force
        Remove-Module TestModule2 -Force
    }
}

Describe 'Parameter Filters and Common Parameters' {
    & {
        BeforeAll {
            # set this setting in this scope in case the preference
            # around is different
            $VerbosePreference = 'Continue'

            function Test-Function {
                [CmdletBinding()] param ( )
            }

            Mock Test-Function { } -ParameterFilter { $VerbosePreference -eq 'Continue' }
        }

        It 'Applies common parameters correctly when testing the parameter filter' {
            { Test-Function -Verbose } | Should -Not -Throw
            Should -Invoke Test-Function
            Should -Invoke Test-Function -ParameterFilter { $VerbosePreference -eq 'Continue' }
        }
    }
}

Describe "Mocking Get-ItemProperty" {
    BeforeAll {
        Mock Get-ItemProperty { New-Object -typename psobject -property @{ Name = "fakeName" } }
    }

    It "Does not fail with NotImplementedException" {
        Get-ItemProperty -Path "HKLM:\Software\Key\" -Name "Property" | Select-Object -ExpandProperty Name | Should-Be fakeName
    }
}

Describe 'When mocking a command with parameters that match internal variable names' {

    BeforeAll {
        function Test-Function {
            [CmdletBinding()]
            param (
                [string] $ArgumentList,
                [int] $FunctionName,
                [double] $ModuleName
            )
        }

        Mock Test-Function { return 'Mocked!' }
    }

    It 'Should execute the mocked command successfully' {
        { Test-Function } | Should -Not -Throw
        Test-Function | Should-BeString 'Mocked!'
    }
}

Describe 'Mocking commands with potentially ambiguous parameter sets' {
    BeforeAll {
        function SomeFunction {
            [CmdletBinding()]
            param
            (
                [parameter(ParameterSetName = 'ps1',
                    ValueFromPipelineByPropertyName = $true)]
                [string]
                $p1,

                [parameter(ParameterSetName = 'ps2',
                    ValueFromPipelineByPropertyName = $true)]
                [string]
                $p2
            )
            process {
                return $true
            }
        }

        Mock SomeFunction { }
    }

    It 'Should call the function successfully, even with delayed parameter binding' {
        $object = New-Object psobject -Property @{ p1 = 'Whatever' }
        { $object | SomeFunction } | Should -Not -Throw
        Should -Invoke SomeFunction -ParameterFilter { $p1 -eq 'Whatever' }
    }
}

Describe 'Mocking a cmdlet with multiple non-default parameter sets and no DefaultParameterSetName (#1531)' {
    # Get-PackageSource has two provider-specific parameter sets (NuGet and PowerShellGet) with no
    # default, and its dynamic parameters introduce those sets. Without a DefaultParameterSetName in
    # the generated bootstrap proxy, PowerShell cannot resolve the parameter set when the mock is
    # called with no arguments, producing "Parameter set cannot be resolved". The fix injects
    # DefaultParameterSetName='__AllParameterSets' into the proxy [CmdletBinding()] for any cmdlet
    # whose metadata has an empty DefaultParameterSetName.

    It 'Can mock Get-PackageSource and call it with no arguments' -Skip:($null -eq (Get-Command Get-PackageSource -ErrorAction SilentlyContinue)) {
        Mock Get-PackageSource { [PSCustomObject]@{ Name = 'MockedSource'; ProviderName = 'NuGet' } }

        $result = Get-PackageSource
        $result.Name | Should-BeString 'MockedSource'
        Should -Invoke Get-PackageSource -Times 1
    }
}

Describe 'When mocking a command that has an ArgumentList parameter with validation' {
    BeforeAll {
        Mock Start-Process { return 'mocked' }
    }

    It 'Calls the mock properly' {
        $hash = @{ Result = $null }
        $scriptBlock = { $hash.Result = Start-Process -FilePath cmd.exe -ArgumentList '/c dir c:\' }

        $scriptBlock | Should -Not -Throw
        $hash.Result | Should-BeString 'mocked'
    }
}

# These assertions won't actually "fail"; we had an infinite recursion bug in Get-DynamicParametersForCmdlet
# if the caller mocked New-Object.  It should be fixed by making that call to New-Object module-qualified,
# and this test will make sure it's working properly.  If this test fails, it'll take a really long time
# to execute, and then will throw a stack overflow error.

Describe 'Mocking New-Object' {
    It 'Works properly' {
        Mock New-Object

        $result = New-Object -TypeName Object
        $result | Should-BeNull
        Should -Invoke New-Object
    }
}

Describe 'Mocking module-qualified calls' {

    BeforeAll {
        $alias = Get-Alias -Name 'Microsoft.PowerShell.Management\Get-Content' -ErrorAction SilentlyContinue

        $mockFile = 'TestDrive:\TestFile'
        $mockResult = 'Mocked'

        Mock Get-Content { return $mockResult } -ParameterFilter { $Path -eq $mockFile }
        'The actual file' | Set-Content TestDrive:\TestFile
    }

    It 'Mock alias should not exist before the mock is defined' {
        $alias | Should-BeNull
    }

    It 'Creates the alias while the mock is in effect' {
        $alias = Get-Alias -Name 'Microsoft.PowerShell.Management\Get-Content' -ErrorAction SilentlyContinue
        $alias | Should-NotBe $null
    }

    It 'Calls the mock properly even if the call is module-qualified' {
        $result = Microsoft.PowerShell.Management\Get-Content -Path $mockFile
        $result | Should-Be $mockResult
    }
}

Describe 'After a mock goes out of scope' {
    It 'Removes the alias after the mock goes out of scope' {
        $alias = Get-Alias -Name 'Microsoft.PowerShell.Management\Get-Content' -ErrorAction SilentlyContinue
        $alias | Should-BeNull
    }
}

Describe 'Should -Invoke with Aliases' {
    AfterEach {
        if (Test-Path alias:PesterTF) {
            Remove-Item Alias:PesterTF
        }
    }

    It 'Allows calls to Should -Invoke to use both aliases and the original command name' {
        function TestFunction {
        }
        Set-Alias -Name PesterTF -Value TestFunction
        Mock PesterTF
        $null = PesterTF

        { Should -Invoke PesterTF } | Should -Not -Throw
        { Should -Invoke TestFunction } | Should -Not -Throw
    }
}

Describe 'Mocking Get-Command' {
    # This was reported as a bug in 3.3.12; we were relying on Get-Command to safely invoke other commands.
    # Mocking Get-Command, though, would result in infinite recursion.

    It 'Does not break when Get-Command is mocked' {
        { Mock Get-Command } | Should -Not -Throw
    }
}

Describe 'Mocks with closures' {
    BeforeAll {
        $closureVariable = 'from closure'
        $scriptBlock = { "Variable resolved $closureVariable" }
        $closure = $scriptBlock.GetNewClosure()
        $closureVariable = 'from script'

        function TestClosure([switch] $Closure) {
            'Not mocked'
        }

        Mock TestClosure $closure -ParameterFilter { $Closure }
        Mock TestClosure $scriptBlock
    }

    It 'Resolves variables in the closure rather than Pester''s current scope' {
        TestClosure | Should-BeString 'Variable resolved from script'
        TestClosure -Closure | Should-BeString 'Variable resolved from closure'
    }
}

Describe '$args handling' {
    BeforeAll {
        function AdvancedFunction {
            [CmdletBinding()]
            param()
            'orig'
        }
        function SimpleFunction {
            . AdvancedFunction
        }
        function AdvancedFunctionWithArgs {
            [CmdletBinding()]
            param($Args)
            'orig'
        }
        Add-Type -TypeDefinition '
            using System.Management.Automation;
            [Cmdlet(VerbsLifecycle.Invoke, "CmdletWithArgs")]
            public class InvokeCmdletWithArgs : Cmdlet {
                public InvokeCmdletWithArgs() { }
                [Parameter]
                public object Args {
                    set { }
                }
                protected override void EndProcessing() {
                    WriteObject("orig");
                }
            }
        ' -PassThru | Select-Object -ExpandProperty Assembly | Import-Module

        Mock AdvancedFunction { 'mock' }
        Mock AdvancedFunctionWithArgs { 'mock' }
        Mock Invoke-CmdletWithArgs { 'mock' }
    }

    It 'Advanced function mock should be callable with dot operator' {
        SimpleFunction garbage | Should-Be mock
    }
    It 'Advanced function with Args parameter should be mockable' {
        AdvancedFunctionWithArgs -Args garbage | Should-Be mock
    }
    It 'Cmdlet with Args parameter should be mockable' {
        Invoke-CmdletWithArgs -Args garbage | Should-Be mock
    }

    AfterAll {
        Get-Command Invoke-CmdletWithArgs -CommandType Cmdlet |
            Select-Object -ExpandProperty Module |
            Remove-Module
    }
}

Describe 'Mocking advanced function' {
    It 'Avanced functions can be mocked with advanced function' {
        # https://github.com/pester/Pester/issues/1554
        function Get-Something {
            [CmdletBinding()]
            param
            (
                $MyParam1
            )
        }

        Mock Get-Something -MockWith {
            param(
                [Parameter()]
                [System.String]
                $MyParam1
            )

            return $MyParam1
        }

        Get-Something -MyParam1 'SomeValue' | Should-BeString 'SomeValue'
    }
}

Describe 'Single quote in command/module name' {
    BeforeAll {
        $module = New-Module "Module '‘’‚‛" {
            Function NormalCommandName {
                'orig'
            }
            New-Item "Function::Command '‘’‚‛" -Value { 'orig' }
        } | Import-Module -PassThru
    }

    AfterAll {
        if ($module) {
            Remove-Module $module; $module = $null
        }
    }

    It 'Command with single quote in module name should be mockable' {
        Mock NormalCommandName { 'mock' }
        NormalCommandName | Should-Be mock
    }

    It 'Command with single quote in name should be mockable' {
        Mock "Command '‘’‚‛" { 'mock' }
        & "Command '‘’‚‛" | Should-Be mock
    }

}


Describe 'Mocking cmdlet without positional parameters' {
    BeforeAll {

        Add-Type -TypeDefinition '
            using System.Management.Automation;
            [Cmdlet(VerbsLifecycle.Invoke, "CmdletWithoutPositionalParameters")]
            public class InvokeCmdletWithoutPositionalParameters : Cmdlet {
                public InvokeCmdletWithoutPositionalParameters() { }
                [Parameter]
                public object Parameter {
                    set { }
                }
            }
            [Cmdlet(VerbsLifecycle.Invoke, "CmdletWithValueFromRemainingArguments")]
            public class InvokeCmdletWithValueFromRemainingArguments : Cmdlet {
                private string parameter;
                private string[] remainings;
                public InvokeCmdletWithValueFromRemainingArguments() { }
                [Parameter]
                public string Parameter {
                    set {
                        parameter=value;
                    }
                }
                [Parameter(ValueFromRemainingArguments=true)]
                public string[] Remainings {
                    set {
                        remainings=value;
                    }
                }
                protected override void EndProcessing() {
                    WriteObject(string.Concat(parameter, "; ", string.Join(", ", remainings)));
                }
            }
        ' -PassThru | Select-Object -First 1 -ExpandProperty Assembly | Import-Module
    }

    It 'Original cmdlet does not have positional parameters' {
        { Invoke-CmdletWithoutPositionalParameters garbage } | Should-Throw
    }

    It 'Mock of cmdlet should not make parameters to be positional' {
        Mock Invoke-CmdletWithoutPositionalParameters
        { Invoke-CmdletWithoutPositionalParameters garbage } | Should-Throw
    }

    It 'Original cmdlet bind all to Remainings' {
        Invoke-CmdletWithValueFromRemainingArguments asd fgh jkl | Should-BeString '; asd, fgh, jkl'
    }
    It 'Mock of cmdlet should bind all to Remainings' {
        Mock Invoke-CmdletWithValueFromRemainingArguments { -join ($Parameter, '; ', ($Remainings -join ', ')) }
        Invoke-CmdletWithValueFromRemainingArguments asd fgh jkl | Should-BeString '; asd, fgh, jkl'
    }

}

Describe 'Nested Mock calls' {
    BeforeAll {
        $testDate = New-Object DateTime(2012, 6, 13)

        Mock Get-Date -ParameterFilter { $Date -eq $testDate -and $Format -eq 'o' } {
            '2012-06-13T00:00:00.0000000'
        }
        Mock Get-Date -ParameterFilter { $null -eq $Date } {
            Get-Date -Date $testDate -Format o
        }
    }

    It 'Properly handles nested mocks' {
        $result = @(Get-Date)
        $result.Count | Should-Be 1
        $result[0] | Should-BeString '2012-06-13T00:00:00.0000000'
    }
}

Describe 'Globbing characters in command name' {
    BeforeAll {
        function f[f]f {
            'orig1'
        }
        function f?f {
            'orig2'
        }
        function f*f {
            'orig3'
        }
        function fff {
            'orig4'
        }
    }

    It 'Command with globbing characters in name should be mockable' {
        Mock f[f]f { 'mock1' }
        Mock f?f { 'mock2' }
        Mock f*f { 'mock3' }
        f[f]f | Should-Be mock1
        f?f | Should-Be mock2
        f*f | Should-Be mock3
        fff | Should-Be orig4
    }

}

Describe 'Naming conflicts in mocked functions' {
    Context 'parameter named Metadata' {
        BeforeAll {
            function Sample {
                param( [string] ${Metadata} )
            }
            function Wrapper {
                Sample -Metadata 'test'
            }

            Mock Sample { 'mocked' }
        }

        It 'Works with commands with parameter named Metadata' {
            Wrapper | Should-BeString 'mocked'
        }
    }
    Context 'parameter named Keys' {
        BeforeAll {
            function g {
                [CmdletBinding()] param($Keys, $H)
            }
            function Wrapper {
                g -Keys 'value'
            }

            Mock g { $Keys }
        }

        It 'Works with command with parameter named Keys' {
            $r = Wrapper
            $r | Should-BeString 'value'
        }
    }
}

Describe 'Passing unbound script blocks as mocks' {
    BeforeAll {
        function TestMe {
            'Original'
        }
    }
    It 'Does not produce an error' {
        $scriptBlock = [scriptblock]::Create('"Mocked"')

        { Mock TestMe $scriptBlock } | Should -Not -Throw
        TestMe | Should-Be Mocked
    }

    It 'Should not execute in Pester internal state' {
        $filter = [scriptblock]::Create('if ("pester" -eq $ExecutionContext.SessionState.Module) { throw "executed parameter filter in internal state" } else { $true }')
        $scriptBlock = [scriptblock]::Create('if ("pester" -eq $ExecutionContext.SessionState.Module) { throw "executed mock in internal state" } else { "Mocked" }')

        { Mock -CommandName TestMe -ParameterFilter $filter -MockWith $scriptBlock } | Should -Not -Throw
        TestMe -SomeParam | Should-Be Mocked
    }
}

Describe 'Should -Invoke when mock called outside of It block' {
    BeforeAll {
        function TestMe {
            'Original '
        }
        mock TestMe { 'Mocked' }

        $null = TestMe
    }

    Context 'Context' {
        BeforeAll {
            $null = TestMe
        }

        It 'Should log the correct number of calls' {
            TestMe | Should-Be Mocked
            Should -Invoke TestMe -Scope It -Exactly -Times 1
            Should -Invoke TestMe -Scope Context -Exactly -Times 2
            Should -Invoke TestMe -Scope Describe -Exactly -Times 3
        }

        It 'Should log the correct number of calls (second test)' {
            TestMe | Should-Be Mocked
            Should -Invoke TestMe -Scope It -Exactly -Times 1
            Should -Invoke TestMe -Scope Context -Exactly -Times 3
            Should -Invoke TestMe -Scope Describe -Exactly -Times 4
        }
    }
}

Describe "Restoring original commands when mock scopes exit" {
    BeforeAll {
        function a () { }
    }
    Context "first context" {
        BeforeAll {
            Mock a { "mock" }
        }

        # Deliberately not using "Should Exist" here because that executes in
        # Pester's module scope, where function:\a does not exist
        It "original function exists" {
            $function:a | Should-NotBe $null
        }

        It "passes in first context" {
            a | Should-BeString "mock"
        }
    }

    Context "second context" {
        BeforeAll {
            Mock a { "mock" }
        }

        It "original function exists" {
            $function:a | Should-NotBe $null
        }

        It "passes in second context" {
            a | Should-BeString "mock"
        }
    }
}

Describe "Mocking functions with conflicting parameters" {
    InModuleScope -ModuleName Pester {
        Context "Faked conflicting parameter" {
            BeforeAll {
                Mock Get-ConflictingParameterNames { @("ParamToAvoid") }

                function Get-ExampleTest {
                    param(
                        [Parameter(Mandatory = $true)]
                        [string]
                        $ParamToAvoid
                    )

                    $ParamToAvoid
                }

                Mock Get-ExampleTest { "default mock" }
                Mock Get-ExampleTest { "World" } -ParameterFilter { $_ParamToAvoid -eq "Hello" }
            }

            It 'executes the mock' {
                Get-ExampleTest -ParamToAvoid "Hello" | Should-BeString "World"
            }

            It 'falls back to the default mock when no parameter filter matches' {
                Get-ExampleTest -ParamToAvoid "Bye" | Should-BeString "default mock"
            }

            Context "Should -Invoke" {

                It 'simple Should -Invoke' {
                    Get-ExampleTest -ParamToAvoid "Hello"

                    Should -Invoke Get-ExampleTest -Exactly 1 -Scope It
                }

                It 'with parameterfilter' {
                    Get-ExampleTest -ParamToAvoid "Another"
                    Get-ExampleTest -ParamToAvoid "Hello"

                    Should -Invoke Get-ExampleTest -ParameterFilter { $_ParamToAvoid -eq "Hello" } -Exactly 1 -Scope It
                }
            }
        }
    }

    Context "Get-Module" {
        BeforeAll {
            function f { Get-Module foo }
        }
        It 'mocks Get-Module properly' {
            Mock Get-Module -Verifiable { 'mocked' }
            f
            Should -Invoke Get-Module
        }
    }
}

if ($PSVersionTable.PSVersion.Major -ge 3) {
    Describe "Usage of Alias in Parameter Filters" {
        Context 'Mock definition' {

            Context 'Get-Content' {
                BeforeAll {
                    Mock Get-Content { "default-get-content" }
                    Mock Get-Content -ParameterFilter {
                        # -Last is alias of -Tail so they should both have the same value
                        $Last -eq 100 -and $Tail -eq 100
                    } -MockWith { "aliased-parameter-name" }
                }

                It "returns mock that matches parameter filter block when using alias in the call" {
                    Get-Content -Path "c:\temp.txt" -Last 100 | Should-BeString "aliased-parameter-name"
                }

                It "returns mock that matches parameter filter block when using the real parameter name in call" {
                    Get-Content -Path "c:\temp.txt" -Tail 100 | Should-BeString "aliased-parameter-name"
                }

                It 'returns default mock' {
                    Get-Content -Path "c:\temp.txt" | Should-BeString "default-get-content"
                }
            }

            Context "Alias rewriting works when alias and parameter name differ in length" {

                It 'calls the mock' {
                    Mock New-Item { throw "default mock should not run" }
                    Mock New-Item { return "nic" } -ParameterFilter { $Type -ne $null -and $Type.StartsWith("nic") }
                    New-Item -Path 'Hello' -Type "nic" | Should-BeString "nic"
                }
            }

            if ($PSVersionTable.PSVersion -ge 5.1) {
                Context 'Get-Module' {
                    It 'works with read-only/constant automatic variables' {

                        function f { Get-Module foo -ListAvailable -PSEdition 'Desktop' }
                        Mock Get-Module -Verifiable { 'mocked' } -ParameterFilter { $_PSEdition -eq 'Desktop' }

                        f

                        Should -Invoke Get-Module
                    }
                }
            }
        }

        Context 'Should -Invoke' {
            It "Uses parameter aliases in ParameterFilter" {
                function f { Get-Content -Path 'temp.txt' -Tail 10 }
                Mock Get-Content { }

                f

                Should -Invoke Get-Content -ParameterFilter { $Last -eq 10 } -Exactly 1 -Scope It
            }
        }

    }
}


InModuleScope -ModuleName Pester {
    Describe 'Alias for external commands' {
        Context 'Without extensions' {
            $case = @(
                @{Command = 'notepad' }
            )

            if ((GetPesterOs) -ne 'Windows') {
                $case = @(
                    @{Command = 'ls' }
                )
            }

            It 'mocks <Command> command' -TestCases $case {
                Mock $Command { 'I am being mocked' }

                & $Command | Should-BeString 'I am being mocked'

                Should -Invoke $Command -Scope It -Exactly 1
            }
        }

        if ((GetPesterOs) -eq 'Windows') {
            Context 'With extensions' {
                It 'mocks notepad command with extension' {
                    Mock notepad.exe { 'I am being mocked' }

                    notepad.exe | Should-BeString 'I am being mocked'

                    Should -Invoke notepad.exe -Scope It -Exactly 1
                }
            }

            Context 'Mixed usage' {
                It 'mocks with extension and calls it without ext' {
                    Mock notepad.exe { 'I am being mocked' }

                    notepad | Should-BeString 'I am being mocked'

                    Should -Invoke notepad.exe -Scope It -Exactly 1
                }

                It 'mocks without extension and calls with extension' {
                    Mock notepad { 'I am being mocked' }

                    notepad.exe | Should-BeString 'I am being mocked'
                }

                It 'assert that alias to mock works' {
                    Set-Alias note notepad

                    Mock notepad.exe { 'I am being mocked' }

                    notepad | Should-BeString 'I am being mocked'

                    Should -Invoke note -Scope It -Exactly 1
                }
            }
        }
    }
}

Describe "Mock definition output" {
    It "Outputs nothing" {

        function a () {}
        $output = Mock a { }
        $output | Should-BeNull
    }
}

Describe 'Mocking using ParameterFilter' {
    Context 'Should-* assertions used in ParameterFilter' {
        It 'matches a filter that uses Should-Be' {
            function Get-MockFilterValue {
                param ([string] $Name)

                $Name
            }

            Mock Get-MockFilterValue { 'fallback' }
            Mock Get-MockFilterValue { 'mocked' } -ParameterFilter { $Name | Should-BeString 'foo' }

            Get-MockFilterValue -Name 'foo' | Should-BeString 'mocked'
        }

        It 'matches a filter that uses Should-BeString' {
            function Get-MockFilterText {
                param ([string] $Name)

                $Name
            }

            Mock Get-MockFilterText { 'fallback' }
            Mock Get-MockFilterText { 'mocked' } -ParameterFilter { $Name | Should-BeString 'foo' }

            Get-MockFilterText -Name 'foo' | Should-BeString 'mocked'
        }
    }

    Context 'Scriptblock [Scriptblock]::Create() passed to ParameterFilter as var' {
        BeforeAll {
            $filter = [scriptblock]::Create( ('$Path -eq ''C:\Windows''') )
            Mock Test-Path { $True }
            Mock Test-Path -ParameterFilter $filter -MockWith { $False }
        }

        It "Returns default mock" {
            Test-Path -Path C:\AwesomePath | Should-BeTrue
        }

        It "returns mock that matches parameter filter block" {
            Test-Path -Path C:\Windows | Should-BeFalse
        }
    }

    Context 'Scriptblock expression $( [Scriptblock]::Create() ) passed to ParameterFilter' {
        BeforeAll {
            $filter = [scriptblock]::Create( ('$Path -eq ''C:\Windows''') )
            Mock Test-Path { $True }
            Mock Test-Path -ParameterFilter $( [scriptblock]::Create(('$Path -eq ''C:\Windows''')) ) -MockWith { $False }
        }

        It "Returns default mock" {
            Test-Path -Path C:\AwesomePath | Should-BeTrue
        }

        It "returns mock that matches parameter filter block" {
            Test-Path -Path C:\Windows | Should-BeFalse
        }
    }

    Context 'Scriptblock {} passed to ParameterFilter' {
        BeforeAll {
            Mock Test-Path { $True }
            Mock Test-Path -ParameterFilter { $Path -eq "C:\Windows" } -MockWith { $False }
        }

        It "Returns default mock" {
            Test-Path -Path C:\AwesomePath | Should-BeTrue
        }

        It "returns mock that matches parameter filter block" {
            Test-Path -Path C:\Windows | Should-BeFalse
        }
    }
    Context 'Scriptblock {} passed to ParameterFilter as var' {
        BeforeAll {
            $filter = {
                $Path -eq "C:\Windows"
            }
            Mock Test-Path { $True }
            Mock Test-Path -ParameterFilter $filter -MockWith { $False }
        }

        It "Returns default mock" {
            Test-Path -Path C:\AwesomePath | Should-BeTrue
        }

        It "returns mock that matches parameter filter block" {
            Test-Path -Path C:\Windows | Should-BeFalse
        }
    }

    Context 'Function Definition ${} passed to ParameterFilter' {
        BeforeAll {
            Function ParamFilter {
                $Path -eq "C:\Windows"
            }
            Mock Test-Path { $True }
            Mock Test-Path -ParameterFilter ${function:ParamFilter} -MockWith { $False }
        }

        It "Returns default mock" {
            Test-Path -Path C:\AwesomePath | Should-BeTrue
        }

        It "returns mock that matches parameter filter block" {
            Test-Path -Path C:\Windows | Should-BeFalse
        }
    }
}


if ($PSVersionTable.PSVersion.Major -ge 3) {
    Describe "-RemoveParameterType" {

        It 'removes parameter type for simple function' {
            function f ([int]$Count, [string]$Name) {
                $Count + 1
            }

            Mock f { "result" } -RemoveParameterType 'Count'
            [Diagnostics.Process] $currentProcess = Get-Process -id $pid

            $currentProcess -as [int] -eq $null | Should-BeTrue -Because "Process is not convertible to int"
            f -Name 'Hello' -Count $currentProcess | Should-BeString "result" -Because "we successfuly provided a process to parameter defined as int"
        }

        if ($PSVersionTable.PSVersion.Major -eq 5) {
            Context 'NetAdapter example' {
                It 'passes pscustomobject to a parameter defined as CimSession[]' {
                    Mock Get-NetAdapter { [pscustomobject]@{ Name = 'Mocked' } }
                    Mock Set-NetAdapter -RemoveParameterType 'InputObject'

                    $adapter = Get-NetAdapter
                    $adapter | Set-NetAdapter

                    Should -Invoke Set-NetAdapter -ParameterFilter { $InputObject.Name -eq 'Mocked' }
                }
            }

            Context "Get-PhysicalDisk example" {
                It "should return 'hello'" {
                    Mock Get-PhysicalDisk -RemoveParameterType Usage, HealthStatus { return "hello" }
                    Get-PhysicalDisk | Should-BeString "hello"
                }
            }
        }
    }
}

Describe 'RemoveParameterValidation' {
    BeforeAll {
        function Test-Validation {
            param(
                [Parameter()]
                [ValidateRange(1, 10)]
                [int]
                $Count
            )
            $Count
        }
    }

    It 'throws when number is not in the valid range' {
        { Test-Validation -Count -1 } | Should-Throw -FullyQualifiedErrorId '*ParameterArgumentValidationError*'
    }

    It 'passes when mock removes the validation' {
        Mock Test-Validation -RemoveParameterValidation Count { "mock" }

        Test-Validation -Count -1 | Should-BeString "mock"
    }

    Context 'When the validated parameter is a dynamic parameter (#1557)' {
        BeforeAll {
            # Mimics commands such as Get-AzContext, whose -Name parameter is a dynamic parameter
            # carrying a (dynamic) ValidateSet. Repair-ConflictingParameters skips dynamic parameters,
            # so -RemoveParameterValidation has to reach them through Get-MockDynamicParameter.
            function Test-DynamicValidation {
                [CmdletBinding()]
                param ()

                dynamicparam {
                    $dictionary = [System.Management.Automation.RuntimeDefinedParameterDictionary]::new()

                    foreach ($paramName in 'Name', 'Color') {
                        $attributes = [System.Collections.ObjectModel.Collection[System.Attribute]]::new()
                        $attributes.Add([System.Management.Automation.ParameterAttribute]::new())
                        $attributes.Add([System.Management.Automation.ValidateSetAttribute]::new(@('a', 'b')))
                        $dictionary.Add($paramName, [System.Management.Automation.RuntimeDefinedParameter]::new($paramName, [string], $attributes))
                    }

                    $dictionary
                }

                end { 'real' }
            }
        }

        It 'still validates the dynamic parameter when validation is not removed' {
            Mock Test-DynamicValidation { 'mock' }
            { Test-DynamicValidation -Name 'zzz' } | Should-Throw -FullyQualifiedErrorId '*ParameterArgumentValidationError*'
        }

        It 'passes when mock removes the validation from the dynamic parameter' {
            Mock Test-DynamicValidation { 'mock' } -RemoveParameterValidation Name
            Test-DynamicValidation -Name 'zzz' | Should-BeString 'mock'
        }

        It 'only removes validation from the named dynamic parameter' {
            Mock Test-DynamicValidation { 'mock' } -RemoveParameterValidation Name
            Test-DynamicValidation -Name 'zzz' | Should-BeString 'mock'
            { Test-DynamicValidation -Color 'zzz' } | Should-Throw -FullyQualifiedErrorId '*ParameterArgumentValidationError*'
        }
    }
}

Describe 'Removing multiple attributes for same parameter' {
    It 'Removes parameter type and validation for simple function' {
        # Making sure attributes are removed correctly regardless of order
        function t {
            param(
                [Alias('Number2')]
                [ValidateSet(1)]
                [PSTypeName('SomeType')]
                $Number1
            )
            $Number1
        }
        Mock t -RemoveParameterType 'Number1' -RemoveParameterValidation 'Number1'
        { t -Number1 2 } | Should -Not -Throw
    }
}

Describe 'Mocking command with ValidateRange-attributes' {
    # https://github.com/pester/Pester/issues/1496
    # https://github.com/PowerShell/PowerShell/issues/17546
    # Bug in PowerShell. ProxyCommand-generation breaks ValidateRange-attributes for enum-parameters

    It 'mocked function does not throw when param is <Name>' -TestCases @(
        @{
            # min and max are enum-values -> affected by bug, needs Repair-EnumParameters
            Name      = 'typed using enum min max'
            Attribute = '[ValidateRange([Microsoft.PowerShell.ExecutionPolicy]::Unrestricted, [Microsoft.PowerShell.ExecutionPolicy]::Undefined)]'
            Parameter = '[Microsoft.PowerShell.ExecutionPolicy]$TypedBroken'
        },
        @{
            # min and max are enum-values -> affected by bug, needs Repair-EnumParameters
            Name      = 'untyped using enum min max'
            Attribute = '[ValidateRange([Microsoft.PowerShell.ExecutionPolicy]::Unrestricted, [Microsoft.PowerShell.ExecutionPolicy]::Undefined)]'
            Parameter = '$UntypedBroken'
        },
        @{
            # min and max are enum-values -> affected by bug, needs Repair-EnumParameters. make sure regex didn't match partial (Clear)
            Name      = 'untyped using enum min max with similar valuenames'
            Attribute = '[ValidateRange([System.ConsoleKey]::Clear, [System.ConsoleKey]::OemClear)]'
            Parameter = '[Parameter()][System.ConsoleKey]$TypedBrokenWithSimilarAttributeArgNames'
        },
        @{
            # int Min, enum Max -> Both are set as int in command metadata -> unaffected by bug
            Name      = 'typed using int min enum max'
            Attribute = '[ValidateRange(0, [Microsoft.PowerShell.ExecutionPolicy]::Undefined)]'
            Parameter = '[Microsoft.PowerShell.ExecutionPolicy]$Works'
        },
        @{
            # enum Min, int Max -> Both are set as int in command metadata -> unaffected by bug
            Name      = 'typed using enum min max'
            Attribute = '[ValidateRange([Microsoft.PowerShell.ExecutionPolicy]::Unrestricted, 0)]'
            Parameter = '[Microsoft.PowerShell.ExecutionPolicy]$Works2'
        }
    ) {
        Set-Item -Path 'function:Test-EnumValidation' -Value ('param ( {0}{1} )' -f $Attribute, $Parameter)

        Mock -CommandName 'Test-EnumValidation' -MockWith { 'mock' }
        Test-EnumValidation | Should-BeString 'mock'
    }

    if ($PSVersionTable.PSVersion.Major -ge '7') {
        # ValidateRangeKind -> unaffected by bug but verify nothing broke
        It 'mocked function does not throw when param is type using ValidateRangeKind' {
            $Name = 'typed using RangeKind'
            $Attribute = '[ValidateRange([System.Management.Automation.ValidateRangeKind]::Positive)]'
            $Parameter = '[int]$Works2'

            Set-Item -Path 'function:Test-EnumValidation' -Value ('param ( {0}{1} )' -f $Attribute, $Parameter)

            Mock -CommandName 'Test-EnumValidation' -MockWith { 'mock' }
            Test-EnumValidation | Should-BeString 'mock'
        }
    }

    # Only built-in cmdlet with affected parameters are Start/Set-BitsTransfer. Only available on Windows
    if ((Get-Module BitsTransfer -ErrorAction SilentlyContinue)) {
        It 'mocked cmdlet does not throw' {
            Mock -CommandName 'Start-BitsTransfer' -MockWith { 'mock' }
            Start-BitsTransfer -Source "/nonexistingpath" | Should-BeString 'mock'
        }
    }
}

Describe 'Mocking command with OrderedDictionary-parameters' {
    # https://github.com/pester/Pester/issues/2370
    # Bug in PowerShell. ProxyCommand-generation serializes [System.Collections.Specialized.OrderedDictionary]
    # parameters using the [ordered] type accelerator on PowerShell 7+, which is invalid as a parameter type
    # constraint and makes the mock bootstrap function fail to compile. Needs Repair-OrderedType.

    It 'mocked function does not throw when param is <Name>' -TestCases @(
        @{
            Name      = 'a scalar OrderedDictionary'
            Parameter = '[System.Collections.Specialized.OrderedDictionary]$Context'
        },
        @{
            Name      = 'an OrderedDictionary with other params'
            Parameter = '[string]$Name, [System.Collections.Specialized.OrderedDictionary]$Context, [int]$Count'
        },
        @{
            Name      = 'an OrderedDictionary array'
            Parameter = '[System.Collections.Specialized.OrderedDictionary[]]$Contexts'
        }
    ) {
        Set-Item -Path 'function:Test-OrderedParameter' -Value ('param ( {0} )' -f $Parameter)

        Mock -CommandName 'Test-OrderedParameter' -MockWith { 'mock' }
        Test-OrderedParameter | Should-BeString 'mock'
    }

    It 'mocked function is invoked and captures the OrderedDictionary argument' {
        function Get-OrderedThing { param([System.Collections.Specialized.OrderedDictionary]$Context) 'real' }
        function Invoke-OrderedWrapper { Get-OrderedThing -Context ([ordered]@{ a = 1 }) }

        Mock -CommandName 'Get-OrderedThing' -MockWith { 'mock' }

        Invoke-OrderedWrapper | Should-BeString 'mock'
        Should -Invoke Get-OrderedThing -Times 1 -Exactly
    }
}

Describe 'Mocking command with an Encoding parameter' {
    # https://github.com/pester/Pester/issues/1877
    # On PowerShell 6+ Out-File (and Export-Csv, Import-Csv, Export-Clixml, ...) declare -Encoding
    # as [System.Text.Encoding] and rely on an internal transformation attribute to convert friendly
    # names such as 'utf8NoBOM' into a System.Text.Encoding value. ProxyCommand-generation cannot
    # reproduce that internal attribute, so mocking such a command and calling it with a friendly
    # encoding name used to throw a ParameterBindingArgumentTransformationException. Repair-EncodingParameters
    # relaxes the parameter type to [object] so the mock accepts any value the real command accepts.

    # Self-gating: Windows PowerShell declares -Encoding as an enum, so the bug and fix only apply
    # where Out-File uses [System.Text.Encoding].
    if ((Get-Command Out-File).Parameters['Encoding'].ParameterType -eq [System.Text.Encoding]) {

        It 'does not throw and returns the mock when called with a friendly encoding name' {
            Mock Out-File { 'mocked' }
            ('data' | Out-File -FilePath 'TestDrive:/f.txt' -Encoding utf8NoBOM) | Should-BeString 'mocked'
        }

        It 'records the invocation with the friendly encoding name available to the parameter filter' {
            Mock Out-File { 'mocked' }
            'data' | Out-File -FilePath 'TestDrive:/f.txt' -Encoding utf8NoBOM
            Should -Invoke Out-File -Times 1 -Exactly -ParameterFilter { $Encoding -eq 'utf8NoBOM' }
        }

        It 'still routes to the mock when called with a System.Text.Encoding object' {
            Mock Out-File { 'mocked' }
            ('data' | Out-File -FilePath 'TestDrive:/f.txt' -Encoding ([System.Text.Encoding]::UTF8)) | Should-BeString 'mocked'
            Should -Invoke Out-File -Times 1 -Exactly
        }

        It 'applies to other cmdlets that use the encoding transformation (Export-Csv)' {
            Mock Export-Csv { 'mocked' }
            ([pscustomobject]@{ A = 1 } | Export-Csv -Path 'TestDrive:/f.csv' -Encoding utf8NoBOM) | Should-BeString 'mocked'
        }

        It 'still supports the -RemoveParameterType Encoding workaround' {
            Mock Out-File { 'mocked' } -RemoveParameterType Encoding
            ('data' | Out-File -FilePath 'TestDrive:/f.txt' -Encoding utf8NoBOM) | Should-BeString 'mocked'
        }
    }
}

Describe "Running Mock with ModuleName in test scope" {
    BeforeAll {
        Get-Module "test" -ErrorAction SilentlyContinue | Remove-Module
        New-Module -Name "test" -ScriptBlock {
            $script:v = "module variable"
            function f () { a }
            function a () { "module" }

            Export-ModuleMember -Function f
        } -PassThru | Import-Module
    }

    AfterAll {
        Get-Module "test" -ErrorAction SilentlyContinue | Remove-Module
    }

    It "can mock internal function of the module" {
        Mock -ModuleName test a { "mock" }
        f | Should-BeString "mock"
    }

    It "runs the body in the current scope" {
        Mock -ModuleName test a {
            $ExecutionContext.SessionState
        }
        $actual = f
        $actual | Should-HaveType ([Management.Automation.SessionState])
        $actual.Module | Should-BeNull -Because "we are not running inside of the 'test' module"
    }

    It "runs the parameter filter in the current scope" {
        $script:ss = $null
        Mock -ModuleName test a { } -ParameterFilter { $script:ss = $ExecutionContext.SessionState ; $true }

        $null = f
        $script:ss | Should-HaveType ([Management.Automation.SessionState])
        $script:ss.Module | Should-BeNull -Because "we are not running inside of the 'test' module"
    }
}

Describe "Mock from a module helper without -ModuleName targets the test scope (#2025)" {
    BeforeAll {
        Get-Module "MockTarget2025" -ErrorAction SilentlyContinue | Remove-Module
        Get-Module "MockHelper2025" -ErrorAction SilentlyContinue | Remove-Module

        # The module whose exported command we want to mock from the test.
        New-Module -Name "MockTarget2025" -ScriptBlock {
            function Invoke-Target { 'REAL' }
            Export-ModuleMember -Function Invoke-Target
        } -PassThru | Import-Module

        # A helper module that injects a reusable mock by calling Mock/Should -Invoke from inside a
        # function, without specifying -ModuleName. The mock must land in the caller's (test) scope,
        # not silently in this helper module.
        New-Module -Name "MockHelper2025" -ScriptBlock {
            function Set-TargetMock { Mock Invoke-Target { 'MOCKED' } }
            function Assert-TargetMock { Should -Invoke Invoke-Target -Times 1 -Exactly }
            Export-ModuleMember -Function Set-TargetMock, Assert-TargetMock
        } -PassThru | Import-Module
    }

    AfterAll {
        Get-Module "MockTarget2025" -ErrorAction SilentlyContinue | Remove-Module
        Get-Module "MockHelper2025" -ErrorAction SilentlyContinue | Remove-Module
    }

    It "applies the mock defined by the helper to a call in the test" {
        Set-TargetMock
        Invoke-Target | Should -Be 'MOCKED'
    }

    It "is counted by Should -Invoke called from the test scope" {
        Set-TargetMock
        $null = Invoke-Target
        Should -Invoke Invoke-Target -Times 1 -Exactly
    }

    It "is counted by Should -Invoke called from a helper in the same module" {
        Set-TargetMock
        $null = Invoke-Target
        Assert-TargetMock
    }

    It "InModuleScope without -ModuleName still targets the module, not the test scope" {
        InModuleScope MockTarget2025 {
            Mock Invoke-Target { 'INMODULE' }
            Invoke-Target | Should -Be 'INMODULE'
        }
    }
}

Describe "Mocks can be defined outside of BeforeAll" {

    BeforeAll {
        # this is discouraged but useful for v4 to v5 migration
        function a () { "a" }
        Mock a { "mock" }
    }

    It "Finds the mock" {
        a | Should-BeString "mock"
    }
}

Describe "Debugging mocks" {
    It "Hits breakpoints in mock related scriptblocks" {
        try {
            $line = {}.StartPosition.StartLine
            $sb = @(
                Set-PSBreakpoint -Script $PSCommandPath -Line ($line + 9) -Action { } # mock parameter filter
                Set-PSBreakpoint -Script $PSCommandPath -Line ($line + 11) -Action { } # mock with
                Set-PSBreakpoint -Script $PSCommandPath -Line ($line + 17) -Action { } # should invoke parameter filter
            )
            function f ($Name) { }

            Mock f -ParameterFilter {
                $Name -eq "Jakub"
            } -MockWith {
                [PSCustomObject]@{ Name = "Jakub"; Age = 31 }
            }

            f "Jakub"

            Should -Invoke f -ParameterFilter {
                $Name -eq "Jakub"
            }

            $sb[0].HitCount | Should-Be 1 -Because "breakpoint on line $($sb[0].Line) is hit"
            $sb[1].HitCount | Should-Be 1 -Because "breakpoint on line $($sb[1].Line) is hit"
            $sb[2].HitCount | Should-Be 1 -Because "breakpoint on line $($sb[2].Line) is hit"
        }
        finally {
            $sb | Remove-PSBreakpoint
        }
    }
}

Describe "When inherited variables conflicts with parameters" {
    BeforeAll {
        Mock FunctionUnderTest { 'default' }
        Mock FunctionUnderTest { 'filtered' } -ParameterFilter { $param1 -eq 'abc' } -Verifiable
    }

    It "parameterized mock should not be called due to inherited variable" {
        $param1 = 'abc'
        FunctionUnderTest | Should-BeString 'default'
    }

    It "InvokeVerifiable should not pass due to test variable" {
        # Uses same logic as mock execution, so should not be tricked
        $param1 = 'abc'
        FunctionUnderTest | Should-BeString 'default'
        { Should -InvokeVerifiable } | Should-Throw
    }

    It "Should Invoke ParameterFilter will count false positive for the first FunctionUnderTest call" {
        # https://github.com/pester/Pester/issues/1873
        # this will pass the parameter filter because we define a variable param1 with the same name and value as the expected parameter value
        FunctionUnderTest | Should-BeString 'default'
        FunctionUnderTest -param1 'abc' | Should-BeString 'filtered'
        $param1 = 'abc'

        # This should show warning about conflict when in Diagnostic output (Mock debug message)
        # about already having a variable in the scope that is the same as parameter name
        Should -Invoke FunctionUnderTest -ParameterFilter { $param1 -eq 'abc' } -Times 2 -Exactly
    }

    It "Invoke ParameterFilter works as expected when PesterBoundParamters is used" {
        # Workaround mentioned in debug message warning mentioned in previous test
        FunctionUnderTest | Should-BeString 'default'
        FunctionUnderTest -param1 'abc' | Should-BeString 'filtered'
        $param1 = 'abc'

        # No warning will be shown in debug as there's no conflict
        Should -Invoke FunctionUnderTest -ParameterFilter { $PesterBoundParameters.param1 -eq 'abc' } -Times 1 -Exactly
    }

    It "Calling mock with parameter overrides inherited variable in filter" {
        FunctionUnderTest -param1 '123' | Should-BeString 'default'
        $param1 = 'abc'

        # This should show warning about conflict when in Diagnostic output (Mock debug message)
        Should -Invoke FunctionUnderTest -ParameterFilter { $param1 -eq 'abc' } -Times 0 -Exactly
        Should -Invoke FunctionUnderTest -ParameterFilter { $param1 -eq 123 } -Times 1 -Exactly
    }
}

Describe 'Mocking in manifest modules' {
    BeforeAll {
        $moduleName = 'MockManifestModule'
        $moduleManifestPath = "TestDrive:/$moduleName.psd1"
        $scriptPath = "TestDrive:/$moduleName-functions.ps1"
        Set-Content -Path $scriptPath -Value {
            function myManifestPublicFunction {
                myManifestPrivateFunction
            }

            function myManifestPrivateFunction {
                'real'
            }
        }
        New-ModuleManifest -Path $moduleManifestPath -NestedModules "$moduleName-functions.ps1" -FunctionsToExport 'myManifestPublicFunction'
        Import-Module $moduleManifestPath -Force
    }

    AfterAll {
        Get-Module $moduleName -ErrorAction SilentlyContinue | Remove-Module
        Remove-Item $moduleManifestPath, $scriptPath -Force -ErrorAction SilentlyContinue
    }

    It 'Should be able to mock public function' {
        Mock -CommandName 'myManifestPublicFunction' -MockWith { 'mocked public' }
        myManifestPublicFunction | Should-BeString 'mocked public'
        Should -Invoke -CommandName 'myManifestPublicFunction' -Exactly -Times 1
    }

    It 'Should be able to mock private function' {
        Mock -CommandName 'myManifestPrivateFunction' -ModuleName $moduleName -MockWith { 'mocked private' }
        myManifestPublicFunction | Should-BeString 'mocked private'
        Should -Invoke -CommandName 'myManifestPrivateFunction' -ModuleName $moduleName -Exactly -Times 1
    }
}

Describe "Mocking using 'RootModule/NestedModule' slash notation" {
    # Primary use-case: two simultaneously loaded root modules that each have a nested module
    # with the same name (e.g. two REST clients both exposing a 'Repository' sub-module).
    # Slash notation lets you target the correct one unambiguously.

    BeforeAll {
        $nestedName = 'SlashNotationNested'
        $rootName = 'SlashNotationRoot'
        $manifestPath = "TestDrive:/$rootName.psd1"
        $nestedPath = "TestDrive:/$nestedName.psm1"

        Set-Content -Path $nestedPath -Value {
            function Get-InternalData {
                'real'
            }

            function Get-PublicData {
                Get-InternalData
            }
        }
        New-ModuleManifest -Path $manifestPath -NestedModules ".\$nestedName.psm1" -FunctionsToExport 'Get-PublicData'
        Import-Module $manifestPath -Force
    }

    AfterAll {
        Get-Module $rootName -ErrorAction SilentlyContinue | Remove-Module -Force
    }

    It 'Should mock an internal command in the nested module using slash notation' {
        Mock -CommandName 'Get-InternalData' -ModuleName "$rootName/$nestedName" -MockWith { 'mocked' }
        $result = Get-PublicData
        $result | Should-BeString 'mocked'
    }

    It 'Should-Invoke matches call history when using slash notation' {
        Mock -CommandName 'Get-InternalData' -ModuleName "$rootName/$nestedName" -MockWith { 'mocked' }
        $null = Get-PublicData
        Should -Invoke -CommandName 'Get-InternalData' -ModuleName "$rootName/$nestedName" -Exactly -Times 1
    }

    It 'Should-NotInvoke passes when command was not called' {
        Mock -CommandName 'Get-InternalData' -ModuleName "$rootName/$nestedName" -MockWith { 'mocked' }
        Should -Not -Invoke -CommandName 'Get-InternalData' -ModuleName "$rootName/$nestedName"
    }

    It 'Should-Invoke accepts plain nested module name after mock was set up with slash notation' {
        # The mock was set up targeting the nested module; its TargetModule is the plain nested name.
        Mock -CommandName 'Get-InternalData' -ModuleName "$rootName/$nestedName" -MockWith { 'mocked' }
        $null = Get-PublicData
        Should -Invoke -CommandName 'Get-InternalData' -ModuleName $nestedName -Exactly -Times 1
    }

    It 'Mock cleanup removes the bootstrap function from the nested module session state' {
        # After the It block completes the mock is torn down; calling the real function returns 'real'.
        Get-PublicData | Should-BeString 'real'
    }
}

Describe "Mocking using deep module path notation 'Root/Mid/Leaf'" {
    BeforeAll {
        $rootName = 'DeepSlashRoot'
        $midName = 'DeepSlashMid'
        $leafName = 'DeepSlashLeaf'

        $rootManifestPath = "TestDrive:/$rootName.psd1"
        $midManifestPath = "TestDrive:/$midName.psd1"
        $leafScriptPath = "TestDrive:/$leafName.psm1"

        Set-Content -Path $leafScriptPath -Value {
            function Get-DeepInternalData {
                'real-deep'
            }

            function Get-DeepPublicData {
                Get-DeepInternalData
            }
        }

        New-ModuleManifest -Path $midManifestPath -NestedModules ".\$leafName.psm1"
        New-ModuleManifest -Path $rootManifestPath -NestedModules ".\$midName.psd1"

        Import-Module $rootManifestPath -Force
    }

    AfterAll {
        Get-Module $rootName -ErrorAction SilentlyContinue | Remove-Module -Force
    }

    It 'Should mock an internal command in the deeply nested module using slash notation' {
        Mock -CommandName 'Get-DeepInternalData' -ModuleName "$rootName/$midName/$leafName" -MockWith { 'mocked-deep' }
        $result = InModuleScope "$rootName/$midName/$leafName" { Get-DeepPublicData }
        $result | Should-BeString 'mocked-deep'
    }

    It 'Should-Invoke matches call history when using deep slash notation' {
        Mock -CommandName 'Get-DeepInternalData' -ModuleName "$rootName/$midName/$leafName" -MockWith { 'mocked-deep' }
        $null = InModuleScope "$rootName/$midName/$leafName" { Get-DeepPublicData }
        Should -Invoke -CommandName 'Get-DeepInternalData' -ModuleName "$rootName/$midName/$leafName" -Exactly -Times 1
    }

    It 'Should-Invoke accepts plain leaf module name after deep-path mock setup' {
        Mock -CommandName 'Get-DeepInternalData' -ModuleName "$rootName/$midName/$leafName" -MockWith { 'mocked-deep' }
        $null = InModuleScope "$rootName/$midName/$leafName" { Get-DeepPublicData }
        Should -Invoke -CommandName 'Get-DeepInternalData' -ModuleName $leafName -Exactly -Times 1
    }
}

Describe "Disambiguating nested modules with the same name across two root modules using slash notation" {
    # Scenario from PR #2412: ClientA and ClientB each have a nested module named 'Repository'
    # (same name, loaded from different folders). With two same-named modules loaded a plain
    # -ModuleName 'Repository' throws 'Multiple script or manifest modules named Repository';
    # slash notation targets exactly one of them.

    BeforeAll {
        $sharedName = 'Repository'
        $rootA = 'ClientA'
        $rootB = 'ClientB'

        # Same base name, different folders, so both load as 'Repository'.
        $null = New-Item -ItemType Directory -Path "TestDrive:/A", "TestDrive:/B"
        Set-Content -Path "TestDrive:/A/$sharedName.psm1" -Value {
            function Get-Data { 'dataA' }
            function Invoke-Api { Get-Data }
        }
        Set-Content -Path "TestDrive:/B/$sharedName.psm1" -Value {
            function Get-Data { 'dataB' }
            function Invoke-Api { Get-Data }
        }

        New-ModuleManifest -Path "TestDrive:/$rootA.psd1" -NestedModules ".\A\$sharedName.psm1" -FunctionsToExport 'Invoke-Api'
        New-ModuleManifest -Path "TestDrive:/$rootB.psd1" -NestedModules ".\B\$sharedName.psm1" -FunctionsToExport 'Invoke-Api'
        Import-Module "TestDrive:/$rootA.psd1" -Force
        Import-Module "TestDrive:/$rootB.psd1" -Force
    }

    AfterAll {
        Get-Module $rootA -ErrorAction SilentlyContinue | Remove-Module -Force
        Get-Module $rootB -ErrorAction SilentlyContinue | Remove-Module -Force
    }

    It 'loads both nested modules under the same name, so a plain name is ambiguous' {
        # Guard: confirms the scenario genuinely exercises disambiguation.
        @(Get-Module $sharedName -All).Count | Should-BeGreaterThan 1
    }

    It 'mocks Get-Data in the ClientA copy, leaving the identically-named ClientB copy untouched' {
        Mock -CommandName 'Get-Data' -ModuleName "$rootA/$sharedName" -MockWith { 'mockedA' }
        InModuleScope "$rootA/$sharedName" { Invoke-Api } | Should-BeString 'mockedA'
        # the mock must not bleed into the same-named nested module under ClientB
        InModuleScope "$rootB/$sharedName" { Invoke-Api } | Should-BeString 'dataB'
    }

    It 'Should-Invoke uses slash notation to check the ClientA copy call history' {
        Mock -CommandName 'Get-Data' -ModuleName "$rootA/$sharedName" -MockWith { 'mockedA' }
        InModuleScope "$rootA/$sharedName" { Invoke-Api } | Out-Null
        Should -Invoke 'Get-Data' -ModuleName "$rootA/$sharedName" -Exactly -Times 1
    }
}

Describe 'Mocking in nested Invoke-Pester runs' {
    BeforeAll {
        Mock Get-Date { 1 }

        $innerRun = Invoke-Pester -Container (New-PesterContainer -ScriptBlock {
                Describe 'inner' {
                    It 'local mock works' {
                        Mock Get-Command { 2 }
                        Get-Command | Should-Be 2
                    }

                    It 'outer mock bootstrap leaks but throws instead of falling through' {
                        # The outer Mock Get-Date {1} installs a bootstrap alias in the script
                        # session state that is visible to this nested Invoke-Pester run.
                        # Pester 6 never falls through to the original command, so calling
                        # Get-Date here without mocking it locally throws with a clear message.
                        { Get-Date } | Should-Throw -ExceptionMessage "*No mock for command 'Get-Date' is defined in this scope*"
                    }
                }
            }) -Output None -PassThru
    }

    It 'Mocks in outer run works after nested Invoke-Pester' {
        # https://github.com/pester/Pester/issues/2074
        Get-Date | Should-Be 1
        # Outer mock should not have been called from nested run
        Should -Invoke Get-Date -Exactly -Times 1
    }

    It 'Mocking works in nested run' {
        $innerRun.Result | Should-BeString 'Passed'
        $innerRun.PassedCount | Should-Be 2
    }

    It 'Mocks in nested run do not leak to outside' {
        Get-Command Get-ChildItem | Should-NotBe 2
    }
}

Describe 'Usage of Alias in DynamicParams' {
    # https://github.com/pester/Pester/issues/1274

    BeforeAll {
        function New-DynamicAttr($ParamDictionary, $Name, $Alias = $null) {
            $attr = New-Object -Type System.Management.Automation.ParameterAttribute
            $attr.Mandatory = $false
            $attr.ParameterSetName = '__AllParameterSets'
            $attributeCollection = New-Object -Type System.Collections.ObjectModel.Collection[System.Attribute]
            $attributeCollection.Add($attr)

            if ($null -ne $Alias) {
                $attr = New-Object -Type System.Management.Automation.AliasAttribute -ArgumentList @($Alias)
                $attributeCollection.Add($attr)
            }

            $dynParam1 = New-Object -Type System.Management.Automation.RuntimeDefinedParameter($Name, [string], $attributeCollection)

            $ParamDictionary.Add($Name, $dynParam1)
        }

        function Test-DynamicParam {
            [CmdletBinding()]
            param(
                [String]$Name
            )

            dynamicparam {
                if ($Name.StartsWith("Hello")) {
                    $paramDictionary = New-Object -Type System.Management.Automation.RuntimeDefinedParameterDictionary
                    New-DynamicAttr -ParamDictionary $paramDictionary -Name "PSEdition"

                    return $paramDictionary
                }
            }

            process {
                if ($PSBoundParameters.PSEdition) {
                    Write-Host "PSEdition value: $($PSBoundParameters.PSEdition)"
                }
            }
        }
    }

    Context 'Mocking with ParameterFilter' {
        It 'Mocks Test-DynamicParam with PSEdition set to Desktop' {
            Mock Test-DynamicParam { "World" } -ParameterFilter { $_PSEdition -eq 'Desktop' }

            Test-DynamicParam -Name "Hello" -PSEdition 'Desktop' | Should-BeString 'World'
        }
    }

    Context 'Validating Mock Invocation' {
        It 'Invokes Test-DynamicParam with correct parameters' {
            Mock Test-DynamicParam { "World" }

            Test-DynamicParam -Name "Hello" -PSEdition 'Desktop' | Should-BeString 'World'

            Should -Invoke Test-DynamicParam -Exactly 1 -Scope It
        }
    }
}

Describe 'Calling a mocked command from inside its own MockWith body' {
    # https://github.com/pester/Pester/issues/3097
    # The body used to resolve the mocked command back to the mock, so a body that forwarded to the
    # real command recursed until PowerShell's call depth limit, which took about twelve seconds and
    # reported nothing about the mock. Inside its own body the command now means the real command.
    BeforeAll {
        function Get-Thing { 'real' }
        function Get-ThingTwice { @(Get-Thing; Get-Thing) -join ',' }
    }

    It 'calls the real command instead of recursing' {
        Mock Get-Thing { 'mocked:' + (Get-Thing) }

        Get-Thing | Should -Be 'mocked:real'
    }

    It 'does not count the call the body makes' {
        Mock Get-Thing { 'mocked:' + (Get-Thing) }

        $null = Get-Thing

        # One call from the test. The call the body made went to the real command, so it is not a
        # call on the mock.
        Should -Invoke Get-Thing -Exactly 1 -Scope It
    }

    It 'still mocks the calls that come from outside the body' {
        Mock Get-Thing { 'mocked:' + (Get-Thing) }

        Get-ThingTwice | Should -Be 'mocked:real,mocked:real'
    }

    It 'leaves the mock in place after the body returns' {
        Mock Get-Thing { 'mocked:' + (Get-Thing) }

        $null = Get-Thing
        # The depth is a counter that has to unwind, so a second call still reaches the mock.
        Get-Thing | Should -Be 'mocked:real'
    }

    It 'routes to the real command when the mock was created in a module scope' {
        $module = New-Module -Name ReentryModule {
            function Get-ModuleThing { 'real' }
            function Use-ModuleThing { 'used:' + (Get-ModuleThing) }
        } | Import-Module -PassThru -Force

        try {
            InModuleScope ReentryModule {
                Mock Get-ModuleThing { 'mocked:' + (Get-ModuleThing) }
            }

            Use-ModuleThing | Should -Be 'used:mocked:real'
        }
        finally {
            $module | Remove-Module -Force
        }
    }

    It 'keeps -Scope relative to the caller of the mocked command' {
        function Set-Probe { Set-Variable -Name probe -Value 'set' -Scope 1 }

        $probe = 'unset'
        Set-Probe
        $probe | Should -Be 'set' -Because 'without a mock, -Scope 1 from Set-Probe reaches this scope'

        Mock Set-Variable { Set-Variable @PesterBoundParameters }

        $probe = 'unset'
        Set-Probe
        # Pins the distance between the routed call and the caller of the mocked command. Adding or
        # removing a function between the bootstrap and the invocation in Invoke-Mock breaks this.
        $probe | Should -Be 'set' -Because 'a routed call has to land on the same scope as the real one'
    }

    It 'keeps -Scope relative to the caller for the other commands that count scopes' {
        # -Scope means the same thing on every built-in command that has it, so narrowing the shift to
        # Set-Variable would leave these reading and writing the wrong scope. Measured: with the shift
        # limited to Set-Variable, Get-Variable -Scope 1 returned nothing and Set-Alias -Scope 1 left
        # the alias out of reach.
        function Read-Probe { Get-Variable -Name probe -Scope 1 -ValueOnly -ErrorAction Ignore }
        function Add-ProbeAlias { Set-Alias -Name probealias -Value Get-Date -Scope 1 }

        $probe = 'caller-value'
        Mock Get-Variable { Get-Variable @PesterBoundParameters }
        Mock Set-Alias { Set-Alias @PesterBoundParameters }

        Read-Probe | Should -Be 'caller-value'
        Add-ProbeAlias
        Get-Command probealias -ErrorAction Ignore | Should -Not -BeNullOrEmpty
    }

    It 'does not touch a -Scope that is not a count of scopes' {
        function Get-Scoped { param($Scope) "scope=$Scope" }
        Mock Get-Scoped { 'mocked:' + (Get-Scoped -Scope $Scope) }

        # -Scope outside the built-in modules is not a scope count, for example
        # Install-Module -Scope CurrentUser, so the value reaches the real command as written.
        Get-Scoped -Scope 2 | Should -Be 'mocked:scope=2'
    }

    It 'leaves every other mock in place inside the body' {
        # Only the hook whose body is running is suppressed, because the depth lives on the hook and
        # there is one hook per command. A different mocked command called from the body is still
        # mocked, and its call still counts.
        Mock Invoke-RestMethod { 'mocked-rest' }
        Mock Get-Command { 'rest=' + (Invoke-RestMethod -Uri 'https://example.invalid') + ' self=' + (Get-Command -Name 'Get-Item').Name }

        Get-Command -Name 'Get-Date' | Should -Be 'rest=mocked-rest self=Get-Item'

        Should -Invoke Invoke-RestMethod -Exactly 1 -Scope It
        # One call, from the test. The body's own call to Get-Command went to the real command.
        Should -Invoke Get-Command -Exactly 1 -Scope It
    }

    It 'only routes the command the body is implementing' {
        Mock Get-Thing { 'mocked:' + (Get-Thing) }
        Mock Get-ThingTwice { 'twice:' + (Get-Thing) }

        # Get-Thing is still mocked inside the body of Get-ThingTwice, because that body is not
        # Get-Thing's own body.
        Get-ThingTwice | Should -Be 'twice:mocked:real'
    }
}
