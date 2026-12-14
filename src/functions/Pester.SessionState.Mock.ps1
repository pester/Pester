# session state bound functions that act as endpoints,
# so the internal functions can make their session state
# consumption explicit and are testable (also prevents scrolling past
# the whole documentation :D )

function Get-MockPlugin () {
    New-PluginObject -Name "Mock" `
        -ContainerRunStart {
        param($Context)

        $Context.Block.PluginData.Mock = @{
            Hooks       = [System.Collections.Generic.List[object]]@()
            CallHistory = @{}
            Behaviors   = @{}
        }
    } -EachBlockSetupStart {
        param($Context)
        $Context.Block.PluginData.Mock = @{
            Hooks       = [System.Collections.Generic.List[object]]@()
            CallHistory = @{}
            Behaviors   = @{}
        }
    } -EachTestSetupStart {
        param($Context)
        $Context.Test.PluginData.Mock = @{
            Hooks       = [System.Collections.Generic.List[object]]@()
            CallHistory = @{}
            Behaviors   = @{}
        }
    } -EachTestTeardownEnd {
        param($Context)
        # we are defining that table in the setup but the teardowns
        # need to be resilient, because they will run even if the setups
        # did not run
        # TODO: resolve this path safely
        $hooks = $Context.Test.PluginData.Mock.Hooks
        Remove-MockHook -Hooks $hooks
    } -EachBlockTeardownEnd {
        param($Context)
        # TODO: resolve this path safely
        $hooks = $Context.Block.PluginData.Mock.Hooks
        Remove-MockHook -Hooks $hooks
    } -ContainerRunEnd {
        param($Context)
        # TODO: resolve this path safely
        $hooks = $Context.Block.PluginData.Mock.Hooks
        Remove-MockHook -Hooks $hooks
    }
}

# Tracks the modules we are currently executing inside of via InModuleScope, innermost last.
# Used to tell an intentional in-module mock (InModuleScope M { Mock ... }) from a mock that
# merely originates in a helper function that happens to live in a module (#2025).
# The module object, not its name: two loaded modules can share a name, and every other check
# in Resolve-MockCallerScope compares the objects.
$script:PesterInModuleScopeStack = [System.Collections.Generic.Stack[object]]::new()

function Push-InModuleScopeModule {
    param($Module)
    $script:PesterInModuleScopeStack.Push($Module)
}

function Pop-InModuleScopeModule {
    if ($script:PesterInModuleScopeStack.Count -gt 0) {
        $null = $script:PesterInModuleScopeStack.Pop()
    }
}

function Test-InModuleScopeModule {
    # True when we are currently executing directly inside InModuleScope <Module> { ... }.
    param($Module)
    if ($script:PesterInModuleScopeStack.Count -eq 0 -or $null -eq $Module) { return $false }
    return [object]::ReferenceEquals($script:PesterInModuleScopeStack.Peek(), $Module)
}

function Get-CurrentTestOrBlockSessionState {
    # The session state in which the current test/block body was defined and runs. A Mock written
    # directly in the test (not routed through a helper) resolves against exactly this scope, so it
    # is the right place to define a mock that came in through a helper function (#2025).
    $currentTest = Get-CurrentTest
    $scriptBlock = if ($null -ne $currentTest) {
        $currentTest.ScriptBlock
    }
    else {
        $currentBlock = Get-CurrentBlock
        if ($null -ne $currentBlock) { $currentBlock.ScriptBlock } else { $null }
    }

    if ($null -eq $scriptBlock) { return $null }
    return $script:ScriptBlockSessionStateProperty.GetValue($scriptBlock, $null)
}

function Resolve-MockCallerScope {
    # Decides the target ModuleName and session state for a Mock / Should-Invoke call that did not
    # specify -ModuleName.
    #
    # Historically Pester inherited the caller's module whenever the call originated from a module
    # session state. That is correct for InModuleScope (the user intentionally entered the module),
    # but wrong when the call merely comes from a helper function that lives in a module - e.g. a
    # reusable mock-injection helper called from a test - because the mock then silently lands in
    # the helper's module instead of the test scope (#2025).
    #
    # We keep inheriting the module (the historical behavior) when the call is an intentional
    # in-module mock, that is when either:
    #   - we are directly inside InModuleScope <module> { ... }, or
    #   - the current test/block was itself defined in <module> (InModuleScope wrapping a Describe,
    #     or the InPesterModuleScope test helper).
    # Otherwise the mock targets the test/script scope, exactly as a direct Mock in the test would.
    param(
        [Management.Automation.SessionState] $CallerSessionState
    )

    if ($null -eq $CallerSessionState -or $null -eq $CallerSessionState.Module) {
        return [PSCustomObject]@{ ModuleName = $null; SessionState = $CallerSessionState }
    }

    $callerModule = $CallerSessionState.Module
    $bodySessionState = Get-CurrentTestOrBlockSessionState
    $bodyModule = if ($null -ne $bodySessionState) { $bodySessionState.Module } else { $null }

    $intentional = (Test-InModuleScopeModule -Module $callerModule) -or
        ($null -ne $bodyModule -and $bodyModule -eq $callerModule)

    if ($intentional) {
        return [PSCustomObject]@{ ModuleName = $callerModule.Name; SessionState = $CallerSessionState }
    }

    if ($null -ne $bodySessionState) {
        return [PSCustomObject]@{ ModuleName = $null; SessionState = $bodySessionState }
    }

    # No running test/block to anchor to (Mock used at an unusual time); keep historical behavior.
    return [PSCustomObject]@{ ModuleName = $callerModule.Name; SessionState = $CallerSessionState }
}

function Mock {
    <#
    .SYNOPSIS
    Mocks the behavior of an existing command with an alternate
    implementation.

    .DESCRIPTION
    This creates new behavior for any existing command within the scope of a
    Describe or Context block. The function allows you to specify a script block
    that will become the command's new behavior.

    Optionally, you may create a Parameter Filter which will examine the
    parameters passed to the mocked command and will invoke the mocked
    behavior only if the values of the parameter values pass the filter. If
    they do not, and there is no default mock, the call will throw.

    You may create multiple mocks for the same command, each using a different
    ParameterFilter. ParameterFilters will be evaluated in reverse order of
    their creation. The last one created will be the first to be evaluated.
    The mock of the first filter to pass will be used. The exception to this
    rule are Mocks with no filters. They will always be evaluated last since
    they will act as a "catch all" mock.

    Mocks can be marked Verifiable. If so, the Should -InvokeVerifiable command
    can be used to check if all Verifiable mocks were actually called. If any
    verifiable mock is not called, Should -InvokeVerifiable will throw an
    exception and indicate all mocks not called.

    If you wish to mock commands that are called from inside a script or manifest
    module, you can do so by using the -ModuleName parameter to the Mock command.
    This injects the mock into the specified module. If you do not specify a
    module name, the mock will be created in the same scope as the test script.
    You may mock the same command multiple times, in different scopes, as needed.
    Each module's mock maintains a separate call history and verified status.

    .PARAMETER CommandName
    The name of the command to be mocked.

    .PARAMETER MockWith
    A ScriptBlock specifying the behavior that will be used to mock CommandName.
    The default is an empty ScriptBlock.
    NOTE: Do not specify param or dynamicparam blocks in this script block.
    These will be injected automatically based on the signature of the command
    being mocked, and the MockWith script block can contain references to the
    mocked commands parameter variables. The parameters bound on the mocked
    command are also available as a hashtable in the $PesterBoundParameters
    variable, which is convenient for forwarding them to another command. See
    the examples for calling the original command from inside the mock.

    .PARAMETER Verifiable
    When this is set, the mock will be checked when Should -InvokeVerifiable is
    called.

    .PARAMETER ParameterFilter
    An optional filter to limit mocking behavior only to usages of
    CommandName where the values of the parameters passed to the command
    pass the filter.

    This ScriptBlock must return a boolean value. See examples for usage.

    .PARAMETER ModuleName
    Optional string specifying the name of the module where this command
    is to be mocked.  This should be a module that _calls_ the mocked
    command; it doesn't necessarily have to be the same module which
    originally implemented the command. When the experimental Mock.Global
    configuration option is enabled this parameter is used only as a hint to
    resolve the command (for example to find a module-private command), not
    to scope where the mock applies.

    .PARAMETER RemoveParameterType
    Optional list of parameter names that should use Object as the parameter
    type instead of the parameter type defined by the function. This relaxes the
    type requirements and allows some strongly typed functions to be mocked
    more easily.

    .PARAMETER RemoveParameterValidation
    Optional list of parameter names in the original command
    that should not have any validation rules applied. This relaxes the
    validation requirements, and allows functions that are strict about their
    parameter validation to be mocked more easily.

    .PARAMETER Aggregate
    Makes the mock aggregate the whole pipeline and run MockWith once from the end
    block, instead of once per piped item. Use it when the mocked command collects
    pipeline input and produces its result once (a command with a process block that
    accumulates and an end block that returns). Inside MockWith the collected input is
    available as $input, and MockWith may define its own begin/process/end blocks.
    Should -Invoke then counts one call per pipeline, and the parameter filter sees the
    whole collected input bound to the pipeline parameter.

    All mocks for a single command must be the same type. You cannot mix an -Aggregate mock and
    a per-call mock for the same command in the same scope.

    .EXAMPLE
    Mock Get-ChildItem { return @{FullName = "A_File.TXT"} }

    Using this Mock, all calls to Get-ChildItem will return a hashtable with a FullName property returning "A_File.TXT"

    .EXAMPLE
    Mock Get-ChildItem { return @{FullName = "A_File.TXT"} } -ParameterFilter { $Path -and $Path.StartsWith($env:temp) }

    This Mock will only be applied to Get-ChildItem calls within the user's temp directory.

    .EXAMPLE
    Mock Set-Content {} -Verifiable -ParameterFilter { $Path -eq "some_path" -and $Value -eq "Expected Value" }

    When this mock is used, if the Mock is never invoked and Should -InvokeVerifiable is called, an exception will be thrown. The command behavior will do nothing since the ScriptBlock is empty.

    .EXAMPLE
    ```powershell
    Mock Get-ChildItem { return @{FullName = "A_File.TXT"} } -ParameterFilter { $Path -and $Path.StartsWith($env:temp\1) }
    Mock Get-ChildItem { return @{FullName = "B_File.TXT"} } -ParameterFilter { $Path -and $Path.StartsWith($env:temp\2) }
    Mock Get-ChildItem { return @{FullName = "C_File.TXT"} } -ParameterFilter { $Path -and $Path.StartsWith($env:temp\3) }
    ```

    Multiple mocks of the same command may be used. The parameter filter determines which is invoked. Here, if Get-ChildItem is called on the "2" directory of the temp folder, then B_File.txt will be returned.

    .EXAMPLE
    ```powershell
    Mock Get-ChildItem { return @{FullName="B_File.TXT"} } -ParameterFilter { $Path -eq "$env:temp\me" }
    Mock Get-ChildItem { return @{FullName="A_File.TXT"} } -ParameterFilter { $Path -and $Path.StartsWith($env:temp) }

    Get-ChildItem $env:temp\me
    ```

    Here, both mocks could apply since both filters will pass. A_File.TXT will be returned because it was the most recent Mock created.

    .EXAMPLE
    ```powershell
    Mock Get-ChildItem { return @{FullName = "B_File.TXT"} } -ParameterFilter { $Path -eq "$env:temp\me" }
    Mock Get-ChildItem { return @{FullName = "A_File.TXT"} }

    Get-ChildItem c:\windows
    ```

    Here, A_File.TXT will be returned. Since no filter was specified, it will apply to any call to Get-ChildItem that does not pass another filter.

    .EXAMPLE
    ```powershell
    Mock Get-ChildItem { return @{FullName = "B_File.TXT"} } -ParameterFilter { $Path -eq "$env:temp\me" }
    Mock Get-ChildItem { return @{FullName = "A_File.TXT"} }

    Get-ChildItem $env:temp\me
    ```

    Here, B_File.TXT will be returned. Even though the filterless mock was created more recently. This illustrates that filterless Mocks are always evaluated last regardless of their creation order.

    .EXAMPLE
    Mock Get-ChildItem { return @{FullName = "A_File.TXT"} } -ModuleName MyTestModule

    Using this Mock, all calls to Get-ChildItem from within the MyTestModule module
    will return a hashtable with a FullName property returning "A_File.TXT"

    .EXAMPLE
    ```powershell
    Get-Module -Name ModuleMockExample | Remove-Module
    New-Module -Name ModuleMockExample  -ScriptBlock {
        function Hidden { "Internal Module Function" }
        function Exported { Hidden }

        Export-ModuleMember -Function Exported
    } | Import-Module -Force

    Describe "ModuleMockExample" {
        It "Hidden function is not directly accessible outside the module" {
            { Hidden } | Should -Throw
        }

        It "Original Hidden function is called" {
            Exported | Should -Be "Internal Module Function"
        }

        It "Hidden is replaced with our implementation" {
            Mock Hidden { "Mocked" } -ModuleName ModuleMockExample
            Exported | Should -Be "Mocked"
        }
    }
    ```

    This example shows how calls to commands made from inside a module can be
    mocked by using the -ModuleName parameter.

    .EXAMPLE
    ```powershell
    Describe "Get-Date wrapper" {
        BeforeAll {
            # Capture the original command before it is mocked, so it can be
            # called from inside the mock. Use -CommandType Function, Cmdlet or
            # Application to match how the original command is implemented.
            $originalGetDate = Get-Command Get-Date -CommandType Cmdlet
        }

        It "prefixes the original date output" {
            Mock Get-Date {
                # Invoke the original command, forwarding the bound parameters
                # that were passed to the mocked command.
                $date = & $originalGetDate @PesterBoundParameters
                "DATE: $date"
            }

            Get-Date -Date '2000-01-01' -Format 'yyyy-MM-dd' | Should -Be 'DATE: 2000-01-01'
        }
    }
    ```

    Sometimes you want to mock a command but still run the original
    implementation, for example to wrap or inspect its output. Capture the
    original command with Get-Command in a BeforeAll before the mock is defined,
    then invoke it inside the MockWith script block using the call operator (&).
    Forward the caller's arguments with @PesterBoundParameters, a hashtable of
    the parameters that were bound on the mocked command.

    .EXAMPLE
    ```powershell
    # Save-State collects the pipeline and writes once from its end block.
    Mock Save-State { "saved $(@($input).Count) items" } -Aggregate

    1..3 | Save-State | Should -Be "saved 3 items"
    Should -Invoke Save-State -Times 1 -Exactly
    ```

    Without -Aggregate the mock would run once per piped item and return three objects. With
    -Aggregate the whole pipeline is collected and MockWith runs once, matching how a command
    with an aggregating end block behaves, and Should -Invoke counts one call for the
    whole pipeline.

    .LINK
    https://pester.dev/docs/commands/Mock

    .LINK
    https://pester.dev/docs/usage/mocking
    #>
    [CmdletBinding()]
    param(
        [string]$CommandName,
        [ScriptBlock]$MockWith = {},
        [switch]$Verifiable,
        [ScriptBlock]$ParameterFilter,
        [string]$ModuleName,
        [string[]]$RemoveParameterType,
        [string[]]$RemoveParameterValidation,
        [switch]$Aggregate
    )
    if (Is-Discovery) {
        # this is to allow mocks in between Describe and It which is discouraged but common
        # and will make for an easier move to v5
        return
    }

    # a mock is global when the experimental Mock.Global option is on, which makes every mock reach
    # calls of the command from any module or script in the runspace.
    $isGlobalMock = [bool]$PesterPreference.Mock.Global.Value

    $SessionState = $PSCmdlet.SessionState

    # A global mock is not scoped to a single module, it is defined in the caller scope and the
    # engine-level hook routes calls from every module to it. ModuleName is therefore not the
    # destination of the mock - it is still used as a hint to resolve the command though (see the
    # -Global path in Resolve-Command), so a module-private command can be found and mocked. When
    # Mock.Global is on we keep whatever ModuleName the caller passed and do not re-anchor the scope.
    #
    # For a normal (non-global) mock without -ModuleName we resolve where the mock should be defined.
    # Inside InModuleScope (or a test/block defined in a module) we inherit the caller's module, so
    # the mock targets that module - the historical behavior. When the call instead comes from a
    # helper function that merely lives in a module, we target the test/script scope so the mock is
    # not silently scoped to that helper module (#2025). Resolve-MockCallerScope also handles the
    # no-module case, returning a null ModuleName and the caller's session state unchanged.
    if (-not $isGlobalMock -and -not $PSBoundParameters.ContainsKey('ModuleName')) {
        $resolvedScope = Resolve-MockCallerScope -CallerSessionState $SessionState
        $ModuleName = $resolvedScope.ModuleName
        $SessionState = $resolvedScope.SessionState
    }

    if ($PesterPreference.Debug.WriteDebugMessages.Value) {
        Write-PesterDebugMessage -Scope Mock -Message "Setting up $(if ($ParameterFilter) {"parametrized"} else {"default"}) mock for$(if ($ModuleName) {" $ModuleName -"}) $CommandName."
    }

    if ($PesterPreference.Debug.WriteDebugMessages.Value) {
        $null = Set-ScriptBlockHint -Hint "Unbound MockWith - Captured in Mock" -ScriptBlock $MockWith
        $null = if ($ParameterFilter) { Set-ScriptBlockHint -Hint "Unbound ParameterFilter - Captured in Mock" -ScriptBlock $ParameterFilter }
    }

    # takes 0.4 ms max
    $invokeMockCallBack = $ExecutionContext.SessionState.InvokeCommand.GetCommand('Invoke-Mock', 'function')

    $mockData = Get-MockDataForCurrentScope
    $contextInfo = Resolve-Command $CommandName $ModuleName -SessionState $SessionState -Global:$isGlobalMock

    if ($contextInfo.IsMockBootstrapFunction) {
        if ($PesterPreference.Debug.WriteDebugMessages.Value) {
            Write-PesterDebugMessage -Scope Mock -Message "Mock resolves to an existing hook, will only define mock behavior."
        }
        $hook = $contextInfo.Hook
    }
    else {
        if ($PesterPreference.Debug.WriteDebugMessages.Value) {
            Write-PesterDebugMessage -Scope Mock -Message "Mock does not have a hook yet, creating a new one."
        }
        $hook = Create-MockHook -ContextInfo $contextInfo -InvokeMockCallback $invokeMockCallBack
        $mockData.Hooks.Add($hook)
    }

    # register the hook with the runspace-wide command-lookup hook so calls from any module or script
    # are routed to it. This is idempotent, so re-mocking a command that already has a global hook, or
    # promoting an existing non-global hook to global, both work.
    if ($isGlobalMock -and -not $hook.IsGlobal) {
        Register-GlobalMockHook -Hook $hook
    }

    if ($mockData.Behaviors.ContainsKey($contextInfo.Command.Name)) {
        $behaviors = $mockData.Behaviors[$contextInfo.Command.Name]
    }
    else {
        $behaviors = [System.Collections.Generic.List[Object]]@()
        $mockData.Behaviors[$contextInfo.Command.Name] = $behaviors
    }

    # All behaviors for one command must be the same type. A per-call mock records one call per piped
    # item, an -Aggregate mock records one call per pipeline. Mixing them in the same scope would make the
    # call history hold two different granularities and Should -Invoke could not count it coherently,
    # so we reject it at definition time. (#2154)
    if ($behaviors.Count -gt 0 -and [bool]$behaviors[0].Aggregate -ne [bool]$Aggregate) {
        $existingType = if ($behaviors[0].Aggregate) { 'an -Aggregate' } else { 'a per-call' }
        $newType = if ($Aggregate) { 'an -Aggregate' } else { 'a per-call' }
        throw "Cannot add $newType mock for '$($contextInfo.Command.Name)' because $existingType mock is already defined for it in this scope. All mocks for a command must be the same type. Remove -Aggregate from the other mock, or add it here."
    }

    $behavior = New-MockBehavior -ContextInfo $contextInfo -MockWith $MockWith -Verifiable:$Verifiable -ParameterFilter $ParameterFilter -Hook $hook -Aggregate:$Aggregate
    if ($PesterPreference.Debug.WriteDebugMessages.Value) {
        Write-PesterDebugMessage -Scope Mock -Message "Adding a new $(if ($behavior.IsDefault) {"default"} else {"parametrized"})$(if ($behavior.Aggregate) {" aggregate (end)"}) behavior to $(if ($behavior.ModuleName) { "$($behavior.ModuleName) - "})$($behavior.CommandName)."
    }
    $behaviors.Add($behavior)
}

function Get-AllMockBehaviors {
    param(
        [Parameter(Mandatory)]
        [String] $CommandName
    )
    if ($PesterPreference.Debug.WriteDebugMessages.Value) {
        Write-PesterDebugMessage -Scope Mock "Getting all defined mock behaviors in this and parent scopes for command $CommandName."
    }
    # this is used for invoking mocks
    # in there we care about all mocks attached to the current test
    # or any of the mocks above it
    # this does not list mocks in other tests
    $currentTest = Get-CurrentTest
    $inTest = $null -ne $currentTest

    $behaviors = [System.Collections.Generic.List[Object]]@()
    if ($inTest) {
        if ($PesterPreference.Debug.WriteDebugMessages.Value) {
            Write-PesterDebugMessage -Scope Mock "We are in a test. Finding all behaviors in this test."
        }
        $bs = @(if ($currentTest.PluginData.Mock.Behaviors.ContainsKey($CommandName)) {
                $currentTest.PluginData.Mock.Behaviors.$CommandName
            })
        if ($null -ne $bs -and $bs.Count -gt 0) {
            if ($PesterPreference.Debug.WriteDebugMessages.Value) {
                Write-PesterDebugMessage -Scope Mock "Found behaviors for '$CommandName' in the test."
            }
            $bss = @(for ($i = $bs.Count - 1; $i -ge 0; $i--) { $bs[$i] })
            $behaviors.AddRange($bss)
        }
        else {
            if ($PesterPreference.Debug.WriteDebugMessages.Value) {
                Write-PesterDebugMessage -Scope Mock "Found no behaviors for '$CommandName' in this test."
            }
        }
    }
    if ($PesterPreference.Debug.WriteDebugMessages.Value) {
        Write-PesterDebugMessage -Scope Mock "Finding all behaviors in this block and parent blocks."
    }
    $block = Get-CurrentBlock

    # recurse up
    $behaviorsInTestCount = $behaviors.Count
    while ($null -ne $block) {

        # action
        $bs = @(if ($block.PluginData.Mock.Behaviors.ContainsKey($CommandName)) {
                $block.PluginData.Mock.Behaviors.$CommandName
            })

        if ($null -ne $bs -and 0 -lt @($bs).Count) {
            if ($PesterPreference.Debug.WriteDebugMessages.Value) {
                Write-PesterDebugMessage -Scope Mock "Found behaviors for '$CommandName' in '$($block.Name)'."
            }
            $bss = @(for ($i = $bs.Count - 1; $i -ge 0; $i--) { $bs[$i] })
            $behaviors.AddRange($bss)
        }
        # action end

        $block = $block.Parent
    }

    if ($PesterPreference.Debug.WriteDebugMessages.Value -and $behaviorsInTestCount -eq $behaviors.Count) {
        Write-PesterDebugMessage -Scope Mock "Found $($behaviors.Count - $behaviorsInTestCount) behaviors in all parent blocks, and $behaviorsInTestCount behaviors in test."
    }

    $behaviors
}

function Get-VerifiableBehaviors {
    [CmdletBinding()]
    param(
    )
    if ($PesterPreference.Debug.WriteDebugMessages.Value) {
        Write-PesterDebugMessage -Scope Mock "Getting all verifiable mock behaviors in this scope."
    }

    $currentTest = Get-CurrentTest
    $inTest = $null -ne $currentTest

    # Collect the mock-behavior tables from the closest scope (the test) outwards to the root block, so we can
    # walk them in precedence order. A default mock (one without a -ParameterFilter) in a closer scope shadows
    # every behavior for the same command in an outer scope, because the closer default catches all calls and
    # the outer behaviors can never be invoked. A verifiable behavior that is shadowed like that must not be
    # required by Should -InvokeVerifiable, otherwise overriding a verifiable mock in an inner scope always
    # fails verification. (#2672)
    $behaviorTables = [System.Collections.Generic.List[Object]]@()
    if ($inTest) {
        $behaviorTables.Add($currentTest.PluginData.Mock.Behaviors)
    }
    $block = Get-CurrentBlock
    while ($null -ne $block) {
        $behaviorTables.Add($block.PluginData.Mock.Behaviors)
        $block = $block.Parent
    }

    $behaviors = [System.Collections.Generic.List[Object]]@()
    $shadowedCommands = @{}

    foreach ($behaviorTable in $behaviorTables) {
        if ($null -eq $behaviorTable) {
            continue
        }

        $allBehaviors = $behaviorTable.Values
        if ($null -eq $allBehaviors -or $allBehaviors.Count -eq 0) {
            continue
        }

        # Commands that get a default mock in this scope shadow the same command in outer scopes. Gather them
        # and only apply the shadowing after this scope is processed, so behaviors defined together in the same
        # scope (e.g. a default and a parameter-filtered mock) don't shadow each other.
        $defaultedInThisScope = [System.Collections.Generic.List[string]]@()

        foreach ($commandBehaviors in $allBehaviors) {
            if ($null -eq $commandBehaviors -or $commandBehaviors.Count -eq 0) {
                continue
            }

            $key = "$($commandBehaviors[0].ModuleName)||$($commandBehaviors[0].CommandName)"
            $isShadowed = $shadowedCommands.ContainsKey($key)

            foreach ($behavior in $commandBehaviors) {
                # Only a default behavior can be shadowed by a closer default. FindMatchingBehavior tests
                # every parameter-filtered behavior from every scope before it falls back to the default it
                # stored, so an outer filtered behavior is still reachable and still has to be invoked.
                if ($behavior.Verifiable -and -not ($isShadowed -and $behavior.IsDefault)) {
                    $behaviors.Add($behavior)
                }

                if ($behavior.IsDefault) {
                    $defaultedInThisScope.Add($key)
                }
            }
        }

        foreach ($shadowedKey in $defaultedInThisScope) {
            $shadowedCommands[$shadowedKey] = $true
        }
    }

    $behaviors
}

function Get-AssertMockTable {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        $Frame,
        [Parameter(Mandatory)]
        [String] $CommandName,
        [String] $ModuleName
    )
    # frame looks like this
    # [PSCustomObject]@{
    #     Scope = int
    #     Frame = block | test
    #     IsTest = bool
    # }

    $key = "$ModuleName||$CommandName"
    $scope = $Frame.Scope
    $inTest = $Frame.IsTest
    # this is used for assertions, in here we need to collect
    # all call histories for the given command in the scope.
    # if the scope number is bigger than 0 then we need all
    # in the whole scope including all its

    if ($inTest -and 0 -eq $scope) {
        # we are in test and we care only about the test scope,
        # this is easy, we just look for call history of the command

        $history = if ($Frame.Frame.PluginData.Mock.CallHistory.ContainsKey($Key)) {
            # do not enumerate so we get the same thing back
            # even if it is a collection
            $Frame.Frame.PluginData.Mock.CallHistory.$Key
        }

        if ($history) {
            return @{
                "$key" = [Collections.Generic.List[object]]@($history)
            }
        }
        else {
            return @{
                "$key" = [Collections.Generic.List[object]]@()
            }

            # TODO: This figures out if the mock was defined, when there  were 0 calls, it adds overhead
            # and does not work with the current layout of hooks and history
            # $test = $Frame.Frame
            # $mockInTest = tryGetValue $test.PluginData.Mock.Hooks $key
            # if ($mockInTest) {
            #     # the mock was defined in it but it was not called in this scope
            #     return @{
            #         "$key" = @()
            #     }
            # }
            # else {
            #     # try finding the mock definition in upper scopes, because it was not found in the current test
            #     $mockInBlock = Recurse-Up $test.Block {
            #         param ($b)
            #         if ((tryGetProperty $b.PluginData Mock) -and (tryGetProperty $b.PluginData.Mock Hooks)) {
            #             tryGetValue $b.PluginData.Mock.Hooks $key
            #         }
            #     }

            #     if (none $mockInBlock) {
            #         throw "Could not find any mock definition for $CommandName$(if ($ModuleName) { " from module $ModuleName"})."
            #     }
            #     else {
            #         # the mock was defined in some upper scope but it was not called in this it
            #         return @{
            #             "$key" = @()
            #         }
            #     }
            #}
        }
    }

    # this is harder, we have scope and we are in a block, we need to look
    # in this block and any child for mock calls

    $currentBlock = if ($inTest) { $Frame.Frame.Block } else { $Frame.Frame }
    if ($inTest) {
        # we are in test but we only inspect blocks, so getting current block automatically
        # makes us in scope 1, so if we got 1 from the parameter we need to translate it to 0
        $scope -= 1
    }

    if ($scope -eq 0) {
        # in scope 0 the current block is the base block
        $block = $currentBlock
    }
    elseif ($scope -eq 1) {
        # in scope 1 it is the parent
        $block = if ($null -ne $currentBlock.Parent) { $currentBlock.Parent } else { $currentBlock }
    }
    else {
        # otherwise we just walk up as many scopes as needed until
        # we reach the desired scope, or the root of the tree, the above ifs could
        # be replaced by this, but they are easier to write and use for the most common
        # cases
        $i = $currentBlock
        $level = $scope - 1
        while ($level -ge 0 -and ($null -ne $i.Parent)) {
            $level--
            $i = $i.Parent
        }
        $block = $i
    }

    # we have our block so we need to collect all the history for the given mock

    $history = [System.Collections.Generic.List[Object]]@()
    $addToHistory = {
        param($b)

        if (-not $b.pluginData.ContainsKey('Mock')) {
            return
        }

        $mockData = $b.pluginData.Mock

        $callHistory = $mockData.CallHistory

        $v = if ($callHistory.ContainsKey($key)) {
            $callHistory.$key
        }

        if ($null -ne $v -and 0 -ne $v.Count) {
            $history.AddRange([System.Collections.Generic.List[Object]]@($v))
        }
    }

    Fold-Block -Block $Block -OnBlock $addToHistory -OnTest $addToHistory
    if (0 -eq $history.Count) {
        # we did not find any calls, is the mock even defined?
        # TODO: should we look in the scope and the upper scopes for the mock or just assume 0 calls were done?
        return @{
            "$key" = [Collections.Generic.List[object]]@()
        }
    }

    return @{
        "$key" = [Collections.Generic.List[object]]@($history)
    }
}

function Get-MockDataForCurrentScope {
    [CmdletBinding()]
    param(
    )

    # this returns a mock table based on location, that we
    # then use to add the mock into, keep in mind that what we
    # pass must be a reference, so the data can be written in this
    # table

    $location = $currentTest = Get-CurrentTest
    $inTest = $null -ne $currentTest

    if (-not $inTest) {
        $location = $currentBlock = Get-CurrentBlock
    }

    if (none_ @($currentTest, $currentBlock)) {
        throw "I am neither in a test or a block, where am I?"
    }

    if (-not $location.PluginData.Mock) {
        throw "Mock data are not setup for this scope, what happened?"
    }

    if ($inTest) {
        if ($PesterPreference.Debug.WriteDebugMessages.Value) {
            Write-PesterDebugMessage -Scope Mock "We are in a test. Returning mock table from test scope."
        }
    }
    else {
        if ($PesterPreference.Debug.WriteDebugMessages.Value) {
            Write-PesterDebugMessage -Scope Mock "We are in a block, one time setup or similar. Returning mock table from test block."
        }
    }

    $location.PluginData.Mock
}

function Assert-MockAssertionIsInRunPhase {
    <#
    .SYNOPSIS
    Fails a mock assertion that is reached during discovery.

    .DESCRIPTION
    A mock assertion in a Describe or Context body runs during discovery, before any mock is set up
    and before any command is called, so it cannot mean anything there. Pester 4 ran the body in
    order, after the tests in that block, so a file moved from Pester 4 has the assertion at block
    level by construction. Without this check Should -InvokeVerifiable passes silently, because the
    list of verifiable mocks is empty at that point, and Should -Invoke fails on the command name,
    which sends the reader looking for a typo. (#3100)
    #>
    [CmdletBinding()]
    param (
        [Parameter(Mandatory)]
        [string] $AssertionName
    )

    if (-not (Is-Discovery)) {
        return
    }

    throw (New-PesterUserErrorRecord -Message "$AssertionName was called during discovery, where no mock is set up and nothing has been called yet. A call placed directly in a Describe or Context body runs during discovery. Pester 4 ran it after the tests in that block, so move it into an AfterAll or AfterEach block, or into the It that calls the mock.")
}

function Should-InvokeVerifiable ([switch] $Negate, [string] $Because) {
    <#
    .SYNOPSIS
    Checks if any Verifiable Mock has not been invoked. If so, this will throw an exception.

    .DESCRIPTION
    This can be used in tandem with the -Verifiable switch of the Mock
    function. Mock can be used to mock the behavior of an existing command
    and optionally take a -Verifiable switch. When Should -InvokeVerifiable
    is called, it checks to see if any Mock marked Verifiable has not been
    invoked. If any mocks have been found that specified -Verifiable and
    have not been invoked, an exception will be thrown.

    .EXAMPLE
    Mock Set-Content {} -Verifiable -ParameterFilter {$Path -eq "some_path" -and $Value -eq "Expected Value"}

    { ...some code that never calls Set-Content some_path -Value "Expected Value"... }

    Should -InvokeVerifiable

    This will throw an exception and cause the test to fail.

    .EXAMPLE
    Mock Set-Content {} -Verifiable -ParameterFilter {$Path -eq "some_path" -and $Value -eq "Expected Value"}

    Set-Content some_path -Value "Expected Value"

    Should -InvokeVerifiable

    This will not throw an exception because the mock was invoked.
    #>
    Assert-MockAssertionIsInRunPhase -AssertionName 'Should -InvokeVerifiable'

    $behaviors = @(Get-VerifiableBehaviors)
    Should-InvokeVerifiableInternal @PSBoundParameters -Behaviors $behaviors
}

& $script:SafeCommands['Add-ShouldOperator'] -Name InvokeVerifiable `
    -InternalName Should-InvokeVerifiable `
    -Test         ${function:Should-InvokeVerifiable}

Set-ShouldOperatorHelpMessage -OperatorName InvokeVerifiable `
    -HelpMessage 'Checks if any Verifiable Mock has not been invoked. If so, this will throw an exception.'

function Should-InvokeAssertion {
    <#
    .SYNOPSIS
    Checks if a Mocked command has been called a certain number of times
    and throws an exception if it has not.

    .DESCRIPTION
    This command verifies that a mocked command has been called a certain number
    of times.  If the call history of the mocked command does not match the parameters
    passed to Should -Invoke, Should -Invoke will throw an exception.

    .PARAMETER CommandName
    The mocked command whose call history should be checked.

    .PARAMETER ModuleName
    The module where the mock being checked was injected.  This is optional,
    and must match the ModuleName that was used when setting up the Mock.

    .PARAMETER Times
    The number of times that the mock must be called to avoid an exception
    from throwing.

    .PARAMETER Exactly
    If this switch is present, the number specified in Times must match
    exactly the number of times the mock has been called. Otherwise it
    must match "at least" the number of times specified.  If the value
    passed to the Times parameter is zero, the Exactly switch is implied.

    .PARAMETER ParameterFilter
    An optional filter to qualify which calls should be counted. Only those
    calls to the mock whose parameters cause this filter to return true
    will be counted.

    .PARAMETER ExclusiveFilter
    Like ParameterFilter, except when you use ExclusiveFilter, and there
    were any calls to the mocked command which do not match the filter,
    an exception will be thrown.  This is a convenient way to avoid needing
    to have two calls to Should -Invoke like this:

    Should -Invoke SomeCommand -Times 1 -ParameterFilter { $something -eq $true }
    Should -Invoke SomeCommand -Times 0 -ParameterFilter { $something -ne $true }

    .PARAMETER Scope
    An optional parameter specifying the Pester scope in which to check for
    calls to the mocked command. For RSpec style tests, Should -Invoke will find
    all calls to the mocked command in the current Context block (if present),
    or the current Describe block (if there is no active Context), by default. Valid
    values are Describe, Context and It. If you use a scope of Describe or
    Context, the command will identify all calls to the mocked command in the
    current Describe / Context block, as well as all child scopes of that block.

    .EXAMPLE
    Mock Set-Content {}

    {... Some Code ...}

    Should -Invoke Set-Content

    This will throw an exception and cause the test to fail if Set-Content is not called in Some Code.

    .EXAMPLE
    Mock Set-Content -parameterFilter {$path.StartsWith("$env:temp\")}

    {... Some Code ...}

    Should -Invoke Set-Content 2 { $path -eq "$env:temp\test.txt" }

    This will throw an exception if some code calls Set-Content on $path=$env:temp\test.txt less than 2 times

    .EXAMPLE
    Mock Set-Content {}

    {... Some Code ...}

    Should -Invoke Set-Content 0

    This will throw an exception if some code calls Set-Content at all

    .EXAMPLE
    Mock Set-Content {}

    {... Some Code ...}

    Should -Invoke Set-Content -Exactly 2

    This will throw an exception if some code does not call Set-Content Exactly two times.

    .EXAMPLE
    Describe 'Should -Invoke Scope behavior' {
        Mock Set-Content { }

        It 'Calls Set-Content at least once in the It block' {
            {... Some Code ...}

            Should -Invoke Set-Content -Exactly 0 -Scope It
        }
    }

    Checks for calls only within the current It block.

    .EXAMPLE
    Describe 'Describe' {
        Mock -ModuleName SomeModule Set-Content { }

        {... Some Code ...}

        It 'Calls Set-Content at least once in the Describe block' {
            Should -Invoke -ModuleName SomeModule Set-Content
        }
    }

    Checks for calls to the mock within the SomeModule module.  Note that both the Mock
    and Should -Invoke commands use the same module name.

    .EXAMPLE
    Should -Invoke Get-ChildItem -ExclusiveFilter { $Path -eq 'C:\' }

    Checks to make sure that Get-ChildItem was called at least one time with
    the -Path parameter set to 'C:\', and that it was not called at all with
    the -Path parameter set to any other value.

    .NOTES
    The parameter filter passed to Should -Invoke does not necessarily have to match the parameter filter
    (if any) which was used to create the Mock.  Should -Invoke will find any entry in the command history
    which matches its parameter filter, regardless of how the Mock was created.  If a call does not match
    any mock's parameter filter and there is no default mock, the call throws instead of invoking the
    original command, so every tracked call is a call to a mock behavior.
    #>
    [CmdletBinding(DefaultParameterSetName = 'ParameterFilter')]
    param(
        [Parameter(Mandatory = $true, Position = 0)]
        [string]$CommandName,

        [Parameter(Position = 1)]
        [int]$Times = 1,

        [ScriptBlock]$ParameterFilter = { $True },

        [Parameter(ParameterSetName = 'ExclusiveFilter', Mandatory = $true)]
        [scriptblock] $ExclusiveFilter,

        [string] $ModuleName,
        [string] $Scope = 0,
        [switch] $Exactly,

        # built-in variables
        [object] $ActualValue,
        [switch] $Negate,
        [string] $Because,
        [Management.Automation.SessionState] $CallerSessionState,
        # The Should-Invoke / Should-NotInvoke commands pass their own name here so the error
        # messages name the command the user actually called. The legacy Should -Invoke operator
        # does not set it, so we fall back to the operator syntax based on -Negate below.
        [string] $CommandDisplayName
    )

    $assertionName = if (-not [string]::IsNullOrEmpty($CommandDisplayName)) {
        $CommandDisplayName
    }
    elseif ($Negate) {
        'Should -Not -Invoke'
    }
    else {
        'Should -Invoke'
    }

    Assert-MockAssertionIsInRunPhase -AssertionName $assertionName

    if ($null -ne $ActualValue) {
        throw "$assertionName does not take pipeline input or ActualValue."
    }

    # Assert-DescribeInProgress -CommandName Should -Invoke
    if ('Describe', 'Context', 'It' -notcontains $Scope -and $Scope -notmatch "^\d+$") {
        throw "Parameter Scope must be one of 'Describe', 'Context', 'It' or a non-negative number."
    }

    if (-not $PSBoundParameters.ContainsKey("ModuleName")) {
        # Mirror Mock's resolution so Should -Invoke looks the mock up in the same place Mock put it:
        # inherit the caller module only for intentional in-module calls (InModuleScope, or a
        # test/block defined in a module); otherwise resolve against the test/script scope so it
        # matches a mock defined there through a helper function (#2025).
        $resolvedScope = Resolve-MockCallerScope -CallerSessionState $CallerSessionState
        $ModuleName = $resolvedScope.ModuleName
        $CallerSessionState = $resolvedScope.SessionState
    }

    # A global mock is installed in the caller (script) scope and records its calls there, with no
    # target module, no matter which module the call came from. So when a global mock exists for the
    # command, ignore -ModuleName and resolve from the script scope, mirroring how the mock was set
    # up. This lets `Should -Invoke -ModuleName X Command` still find the calls that a `Mock
    # -ModuleName X Command` recorded as a global mock.
    if ([Pester.GlobalMockHook]::IsRegistered($CommandName)) {
        $ModuleName = ''
    }

    if ($PSCmdlet.ParameterSetName -eq 'ExclusiveFilter' -and $Negate) {
        # Using -Not with -ExclusiveFilter makes for a very confusing expectation. For example, given the following mocked function:
        #
        # Mock FunctionUnderTest {}
        #
        # Consider the normal expectation:
        # `Should -Invoke FunctionUnderTest -ExclusiveFilter { $param1 -eq 'one' }`
        #
        # | Invocations               | Should raises an error |
        # | --------------------------| ---------------------- |
        # | FunctionUnderTest "one"   | No                     |
        # | --------------------------| ---------------------- |
        # | FunctionUnderTest "one"   | Yes                    |
        # | FunctionUnderTest "two"   |                        |
        # | --------------------------| ---------------------- |
        # | FunctionUnderTest "two"   | Yes                    |
        #
        # So it follows that if we negate that, using -Not, then we should get the opposite result. That is:
        #
        # `Should -Not -Invoke FunctionUnderTest -ExclusiveFilter { $param1 -eq 'one' }`
        #
        # | Invocations               | Should raises an error |
        # | --------------------------| ---------------------- |
        # | FunctionUnderTest "one"   | Yes                    |
        # | --------------------------| ---------------------- |
        # | FunctionUnderTest "one"   | No                     | <---- Problem!
        # | FunctionUnderTest "two"   |                        |
        # | --------------------------| ---------------------- |
        # | FunctionUnderTest "two"   | No                     |
        #
        # The problem is the second row. Because there was an invocation of `{ $param1 -eq 'one' }` the
        # expectation is not met and Should should raise an error.
        #
        # In fact it can be shown that
        #
        # `Should -Not -Invoke FunctionUnderTest -ExclusiveFilter { ... }`
        #
        # and
        #
        # `Should -Not -Invoke FunctionUnderTest -ParameterFilter { ... }`
        #
        # have the same result.
        throw "Cannot use -ExclusiveFilter when -Not is specified. Use -ParameterFilter instead."
    }

    $isNumericScope = $Scope -match "^\d+$"
    $currentTest = Get-CurrentTest
    $inTest = $null -ne $currentTest
    $currentBlock = Get-CurrentBlock

    $frame = if ($isNumericScope) {
        [PSCustomObject]@{
            Scope  = $Scope
            Frame  = if ($inTest) { $currentTest } else { $currentBlock }
            IsTest = $inTest
        }
    }
    else {
        if ($Scope -eq 'It') {
            if ($inTest) {
                [PSCustomObject]@{
                    Scope  = 0
                    Frame  = $currentTest
                    IsTest = $true
                }
            }
            else {
                throw "Assertion is placed outside of an It block, but -Scope It is specified."
            }
        }
        else {
            # we are not looking for an It scope, so we are looking for a block scope
            # blocks can be chained arbitrarily, so we need to walk up the tree looking
            # for the first match

            # TODO: this is ad-hoc implementation of folding the tree of parents
            # make the normal fold work better, and replace this
            $i = $currentBlock
            $level = 0
            while ($null -ne $i) {
                if ($Scope -eq $i.FrameworkData.CommandUsed) {
                    if ($inTest) {
                        # we are in a test but we looked up the scope based on the block
                        # so we need to add 1 to the scope, because the block is scope 1 for us
                        $level++
                    }

                    [PSCustomObject]@{
                        Scope  = $level
                        Frame  = if ($inTest) { $currentTest } else { $currentBlock }
                        IsTest = $inTest
                    }
                    break
                }
                $level++
                $i = $i.Parent
            }

            if ($null -eq $i) {
                # Reached parent of root-block which means we never called break (got a hit) in the while-loop
                throw "Assertion is not placed directly nor nested inside a $Scope block, but -Scope $Scope is specified."
            }
        }
    }

    $SessionState = $CallerSessionState
    # This resolve happens only because we need to resolve from an alias to the real command
    # name, and we cannot know what all aliases are there for a command in the module, easily,
    # we could short circuit this resolve when we find history, and only resolve if we don't
    # have any history. We could also keep info about the alias from which we originally
    # resolved the command, which would give us another piece of info. But without scanning
    # all the aliases in the module we won't be able to get rid of this, but that would be
    # cost we would have to pay all the time, instead of just doing extra resolve when we find
    # no history.
    $contextInfo = Resolve-Command $CommandName $ModuleName -SessionState $SessionState
    if ($null -eq $contextInfo.Hook) {
        throw "${assertionName}: Could not find Mock for command $CommandName in $(if ([string]::IsNullOrEmpty($ModuleName)){ "script scope" } else { "module $ModuleName" }). Was the mock defined? Did you use the same -ModuleName as on the Mock? When using InModuleScope are InModuleScope, Mock and $assertionName using the same -ModuleName?"
    }
    $resolvedModule = $contextInfo.TargetModule
    $resolvedCommand = $contextInfo.Command.Name

    $mockTable = Get-AssertMockTable -Frame $frame -CommandName $resolvedCommand -ModuleName $resolvedModule

    if ($PSBoundParameters.ContainsKey('Scope')) {
        $PSBoundParameters.Remove('Scope')
    }
    if ($PSBoundParameters.ContainsKey('ModuleName')) {
        $PSBoundParameters.Remove('ModuleName')
    }
    if ($PSBoundParameters.ContainsKey('CommandName')) {
        $PSBoundParameters.Remove('CommandName')
    }
    if ($PSBoundParameters.ContainsKey('ActualValue')) {
        $PSBoundParameters.Remove('ActualValue')
    }
    if ($PSBoundParameters.ContainsKey('CallerSessionState')) {
        $PSBoundParameters.Remove('CallerSessionState')
    }
    if ($PSBoundParameters.ContainsKey('CommandDisplayName')) {
        $PSBoundParameters.Remove('CommandDisplayName')
    }

    $result = Should-InvokeInternal @PSBoundParameters `
        -ContextInfo $contextInfo `
        -MockTable $mockTable `
        -SessionState $SessionState

    return $result
}

& $script:SafeCommands['Add-ShouldOperator'] -Name Invoke `
    -InternalName Should-Invoke `
    -Test         ${function:Should-InvokeAssertion}

Set-ShouldOperatorHelpMessage -OperatorName Invoke `
    -HelpMessage 'Checks if a Mocked command has been called a certain number of times and throws an exception if it has not.'

# The original command runs this many scopes below the code that called the mocked command: the
# bootstrap function, this dispatcher, Invoke-InMockScope, and the script block it invokes. A -Scope
# the caller wrote counts from the caller, so a routed call has to add this distance. Pinned by the
# tests in Mock.Tests.ps1 that assert -Scope 1 reaches the caller, because adding or removing a
# function between the bootstrap and that invocation changes it. (#3097)
$script:RoutedScopeDistance = 5

function Get-RoutedScopeValue {
    # Returns the -Scope value to use for a routed call, or $null to leave the caller's value alone.
    # Only a value that counts scopes is shifted. Global and Script do not count, and a -Scope that
    # is not a PowerShell scope at all, such as Install-Module -Scope CurrentUser or an Azure
    # resource path, must not be touched. (#3097)
    param ($Command, $Scope)

    # Only the built-in modules define -Scope as a count of scopes, and there it is always a string.
    # The ones that mean something else use their own enum, like ConfigScope on
    # Enable-ExperimentalFeature or ExecutionPolicyScope on Set-ExecutionPolicy.
    if ($Command.ModuleName -notlike 'Microsoft.PowerShell.*') {
        return $null
    }

    $scopeParameter = $Command.Parameters['Scope']
    if ($null -eq $scopeParameter -or [string] -ne $scopeParameter.ParameterType) {
        return $null
    }

    if ($Scope -is [int]) {
        return $Scope + $script:RoutedScopeDistance
    }

    $text = "$Scope"
    $number = 0
    if ([int]::TryParse($text, [ref] $number) -and 0 -le $number) {
        return $number + $script:RoutedScopeDistance
    }

    if ('local' -eq $text) {
        # Local is the caller's own scope, which is the same as counting zero scopes up from it.
        return $script:RoutedScopeDistance
    }

    return $null
}

function Invoke-Mock {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)]
        [string]
        $CommandName,

        [Parameter(Mandatory = $true)]
        [hashtable] $MockCallState,

        [string]
        $ModuleName,

        [hashtable]
        $BoundParameters = @{},

        [object[]]
        $ArgumentList = @(),

        [object] $CallerSessionState,

        [ValidateSet('Begin', 'Process', 'End')]
        [string] $FromBlock,

        [object] $InputObject,

        [object] $MockPSCmdlet,

        [string] $CallSiteFile,

        [int] $CallSiteLine,

        $Hook
    )

    # Two situations where this dispatcher behaves as if there were no mock at all and calls the
    # original command.
    $deferralReason = $null
    if ($Hook.IsGlobal -and $Hook.OwnerRunId -ne [Pester.GlobalMockHook]::CurrentRunId) {
        # A global mock is registered runspace-wide but still installs its bootstrap alias in the run that
        # created it. When a nested Invoke-Pester run resolves that leaked alias, this dispatcher runs with the
        # outer run's hook even though the mock does not belong to the nested run. Detect that by comparing the
        # run that created the mock with the run that is currently executing, and defer to the original command
        # so a global mock has no effect outside its own run (full isolation between nested runs).
        $deferralReason = "Global mock for $CommandName belongs to another Pester run (leaked into a nested run via its script-scope alias)"
    }
    elseif (0 -lt $Hook.ExecutingBehaviorDepth) {
        # This mock's own MockWith body is on the stack, so the call came from inside the mock's
        # implementation. Going back into the mock from there recursed until PowerShell's call depth
        # limit, which took about twelve seconds and reported nothing about the mock. Inside its own
        # body the command means the real command. (#3097)
        $deferralReason = "Mock for $CommandName was called from inside its own MockWith body"
    }

    if ($null -ne $deferralReason) {
        if ('Process' -eq $FromBlock) {
            if ($PesterPreference.Debug.WriteDebugMessages.Value) {
                Write-PesterDebugMessage -Scope MockCore "$deferralReason; calling the original command instead."
            }
            # The original command has to run in the session state that called the mocked command. Run
            # it from here and it runs in Pester's own module, whose scopes are a different lineage
            # than the test's, so a -Scope on it never reaches the caller at all, at any number.
            $boundForOriginal = $BoundParameters
            if ($BoundParameters.ContainsKey('Scope')) {
                $shiftedScope = Get-RoutedScopeValue -Command $Hook.OriginalCommand -Scope $BoundParameters['Scope']
                if ($null -ne $shiftedScope) {
                    $boundForOriginal = $BoundParameters.Clone()
                    $boundForOriginal['Scope'] = $shiftedScope
                }
            }

            $callOriginal = {
                param ($______command, $______bound, $______args, $______input, $______pipe)
                if ($______pipe) {
                    # reproduce the original pipeline input; piping an empty collection would suppress the
                    # output of commands that do not take pipeline input (e.g. Get-Date), so only pipe when
                    # there is something to pipe.
                    $______input | & $______command @______bound @______args
                }
                else {
                    & $______command @______bound @______args
                }
            }
            $hasPipelineInput = $null -ne $InputObject -and @($InputObject).Count -gt 0
            Invoke-InMockScope -SessionState $Hook.CallerSessionState -ScriptBlock $callOriginal -Arguments @($Hook.OriginalCommand, $boundForOriginal, $ArgumentList, $InputObject, $hasPipelineInput)
        }
        return
    }

    if ('End' -eq $FromBlock) {
        # -Aggregate mock: the process block collected the pipeline and stashed the resolved
        # behaviors and call history. Forward to the core so the end block can match once and run once
        # over the whole input. (#2154)
        if ($MockCallState['Aggregate']) {
            Invoke-MockInternal @PSBoundParameters -Behaviors $MockCallState['AggregateBehaviors'] -CallHistory $MockCallState['AggregateCallHistory']
            return
        }
        if (-not $MockCallState.MatchedNoBehavior) {
            if ($PesterPreference.Debug.WriteDebugMessages.Value) {
                Write-PesterDebugMessage -Scope MockCore "Mock for $CommandName was invoked from block $FromBlock, and matched at least one behavior, returning."
            }
            return
        }
        else {
            if ($PesterPreference.Debug.WriteDebugMessages.Value) {
                Write-PesterDebugMessage -Scope MockCore "Mock for $CommandName was invoked from block $FromBlock, no behaviors in scope, forwarding to Invoke-MockInternal (will throw)."
            }
            Invoke-MockInternal @PSBoundParameters -Behaviors @() -CallHistory @{}
            return
        }
    }

    if ('Begin' -eq $FromBlock) {
        if ($PesterPreference.Debug.WriteDebugMessages.Value) {
            Write-PesterDebugMessage -Scope MockCore "Mock for $CommandName was invoked from block $FromBlock, no behaviors in scope, forwarding to Invoke-MockInternal (will throw)."
        }
        Invoke-MockInternal @PSBoundParameters -Behaviors @() -CallHistory @{}
        return
    }

    if ($PesterPreference.Debug.WriteDebugMessages.Value) {
        Write-PesterDebugMessage -Scope Mock "Mock for $CommandName was invoked from block $FromBlock, resolving call history and behaviors."
    }

    # this function is called by the mock bootstrap function, so every implementer
    # should implement this (but I keep it separate from the core function so I can
    # test without dependency on scopes)
    $allBehaviors = Get-AllMockBehaviors -CommandName $CommandName

    # there is some conflict that keeps ModuleName constant without throwing. It is not a problem
    # because it does not contain whitespace, but if someone mistypes we won't be able to fix it
    # to be empty string in the below condition.
    $TargetModule = $ModuleName
    $targetingAModule = -not [string]::IsNullOrWhiteSpace($TargetModule)

    $getBehaviorMessage = if ($PesterPreference.Debug.WriteDebugMessages.Value) {
        # output scriptblock that we can call later
        {
            param ($b)
            "     Target module: $(if ($b.ModuleName) { $b.ModuleName } else { '$null' })`n"
            "    Body: { $($b.ScriptBlock.ToString().Trim()) }`n"
            "    Filter: $(if (-not $b.IsDefault) { "{ $($b.Filter.ToString().Trim()) }" } else { '$null' })`n"
            "    Default: $(if ($b.IsDefault) { '$true' } else { '$false' })`n"
            "    Verifiable: $(if ($b.Verifiable) { '$true' } else { '$false' })"
        }
    }

    if ($PesterPreference.Debug.WriteDebugMessages.Value) {
        Write-PesterDebugMessage -Scope Mock -Message "Filtering behaviors for command $CommandName, for target module $(if ($targetingAModule) { $TargetModule } else { '$null' }) (Showing all behaviors for this command, actual filtered list is further in the log, look for 'Filtered parametrized behaviors:' and 'Filtered default behaviors:'):"
    }

    $moduleBehaviors = [System.Collections.Generic.List[Object]]@()
    $moduleDefaultBehavior = $null
    $nonModuleBehaviors = [System.Collections.Generic.List[Object]]@()
    $nonModuleDefaultBehavior = $null
    foreach ($b in $allBehaviors) {
        # sort behaviors into filtered and default behaviors for the targeted module
        # other modules and no-modules. The behaviors for other modules we don't care about so we
        # don't collect them. For the behaviors for the target module and no module we split them
        # to filtered and default. When we target a module mock, we select the filtered + the most recent default, but when
        # there is no default we take the most recent default from non-module behaviors, to allow fallback to it, because that is
        # how it was historically done, and makes it a bit more safe.
        if ($b.IsInModule) {
            if ($TargetModule -eq $b.ModuleName) {
                if ($b.IsDefault) {
                    # keep the first found (the last one defined)
                    if ($null -eq $moduleDefaultBehavior) {
                        if ($PesterPreference.Debug.WriteDebugMessages.Value) {
                            Write-PesterDebugMessage -Scope Mock -Message "Behavior is a default behavior from the target module $TargetModule, saving it:`n$(& $getBehaviorMessage $b)"
                        }
                        $moduleDefaultBehavior = $b
                    }
                    else {
                        if ($PesterPreference.Debug.WriteDebugMessages.Value) {
                            Write-PesterDebugMessage -Scope Mock -Message "Behavior is a default behavior from the target module $TargetModule, but we already have one that was defined more recently it, skipping it:`n$(& $getBehaviorMessage $b)"
                        }
                    }
                }
                else {
                    if ($PesterPreference.Debug.WriteDebugMessages.Value) {
                        Write-PesterDebugMessage -Scope Mock -Message "Behavior is a parametrized behavior from the target module $TargetModule, adding it to parametrized behavior list:`n$(& $getBehaviorMessage $b)"
                    }
                    $moduleBehaviors.Add($b)
                }
            }
            else {
                # not the targeted module, skip it
                if ($PesterPreference.Debug.WriteDebugMessages.Value) {
                    Write-PesterDebugMessage -Scope Mock -Message "Behavior is not from the target module $(if ($targetingAModule) { $TargetModule } else { '$null' }), skipping it:`n$(& $getBehaviorMessage $b)"
                }
            }
        }
        else {
            if ($b.IsDefault) {
                # keep the first found (the last one defined)
                if ($null -eq $nonModuleDefaultBehavior) {
                    $nonModuleDefaultBehavior = $b
                    if ($targetingAModule -and $PesterPreference.Debug.WriteDebugMessages.Value) {
                        Write-PesterDebugMessage -Scope Mock -Message "Behavior is a default behavior from script scope, saving it to use as a fallback if default behavior for module $TargetModule is not found:`n$(& $getBehaviorMessage $b)"
                    }

                    if (-not $targetingAModule -and $PesterPreference.Debug.WriteDebugMessages.Value) {
                        Write-PesterDebugMessage -Scope Mock -Message "Behavior is a default behavior from script scope, saving it:`n$(& $getBehaviorMessage $b)"
                    }
                }
                else {
                    if ($PesterPreference.Debug.WriteDebugMessages.Value) {
                        Write-PesterDebugMessage -Scope Mock -Message "Behavior is a default behavior from script scope, but we already have one that was defined more recently it, skipping it:`n$(& $getBehaviorMessage $b)"
                    }
                }
            }
            else {
                if ($targetingAModule -and $PesterPreference.Debug.WriteDebugMessages.Value) {
                    Write-PesterDebugMessage -Scope Mock -Message "Behavior is a parametrized behavior from script scope, skipping it. (Parametrized script scope behaviors are not used as fallback for module scoped mocks.):`n$(& $getBehaviorMessage $b)"
                }

                if (-not $targetingAModule -and $PesterPreference.Debug.WriteDebugMessages.Value) {
                    Write-PesterDebugMessage -Scope Mock -Message "Behavior is a parametrized behavior from script scope, adding it to non-module parametrized behavior list:`n$(& $getBehaviorMessage $b)"
                }

                $nonModuleBehaviors.Add($b)
            }
        }
    }

    # if we are targeting a module use the behaviors for the current module, but if there is no default the fall back to the non-module default behavior.
    # do not fallback to non-module filtered behaviors. This is here for safety, and for compatibility when doing Mock Remove-Item {}, and then mocking in module
    # then the default mock for Remove-Item should be effective.

    # using @() to always get array. This avoids null error in Invoke-MockInternal when no behaviors where found (if-else unwraps the lists)
    $behaviors = @(if ($targetingAModule) {
            # we have default module behavior add it to the filtered behaviors if there are any
            if ($null -ne $moduleDefaultBehavior) {
                $moduleBehaviors.Add($moduleDefaultBehavior)
            }
            else {
                # we don't have default module behavior add the default non-module behavior if we have any
                if ($null -ne $nonModuleDefaultBehavior) {
                    $moduleBehaviors.Add($nonModuleDefaultBehavior)
                }
            }

            $moduleBehaviors
        }
        else {
            # we are not targeting a mock in a module use the non module behaviors
            if ($null -ne $nonModuleDefaultBehavior) {
                # add the default non-module behavior if we have any
                $nonModuleBehaviors.Add($nonModuleDefaultBehavior)
            }

            $nonModuleBehaviors
        })

    $callHistory = (Get-MockDataForCurrentScope).CallHistory

    if ($PesterPreference.Debug.WriteDebugMessages.Value) {
        $any = $false
        $message = foreach ($b in $behaviors) {
            if (-not $b.IsDefault) {
                $any = $true
                & $getBehaviorMessage $b
            }
        }
        if (-not $any) {
            $message = '$null'
        }
        Write-PesterDebugMessage -Scope Mock -Message "Filtered parametrized behaviors:`n$message"

        $default = foreach ($b in $behaviors) {
            if ($b.IsDefault) {
                $b
                break
            }
        }
        $message = if ($null -ne $default) { & $getBehaviorMessage $b } else { '$null' }
        $fallBack = if ($null -ne $default -and $targetingAModule -and [string]::IsNullOrEmpty($b.ModuleName) ) { " (fallback to script scope default behavior)" } else { $null }
        Write-PesterDebugMessage -Scope Mock -Message "Filtered default behavior$($fallBack):`n$message"
    }

    Invoke-MockInternal @PSBoundParameters -Behaviors $behaviors -CallHistory $callHistory
}

