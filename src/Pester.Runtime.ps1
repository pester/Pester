# PESTER_BUILD
if (-not (Get-Variable -Name "PESTER_BUILD" -ValueOnly -ErrorAction Ignore)) {
    . "$PSScriptRoot/Pester.Utility.ps1"
    . "$PSScriptRoot/functions/Pester.SafeCommands.ps1"
    . "$PSScriptRoot/Pester.Types.ps1"

    if ($null -eq $PesterPreference) {
        $PesterPreference = [PesterConfiguration]::Default
    }
}
else {
    if ($null -eq $PesterPreference) {
        $PesterPreference = [PesterConfiguration]::Default
    }
}
# end PESTER_BUILD

# interesting commands
# # the core stuff I am mostly sure about
# 'New-PesterState'
# 'New-Block'
# 'New-ParametrizedBlock'
# 'New-Test'
# 'New-ParametrizedTest'
# 'New-EachTestSetup'
# 'New-EachTestTeardown'
# 'New-OneTimeTestSetup'
# 'New-OneTimeTestTeardown'
# 'New-EachBlockSetup'
# 'New-EachBlockTeardown'
# 'New-OneTimeBlockSetup'
# 'New-OneTimeBlockTeardown'
# 'Invoke-Test',
# 'Find-Test',
# 'Invoke-PluginStep'

# # here I have doubts if that is too much to expose
# 'Get-CurrentTest'
# 'Get-CurrentBlock'
# 'Is-Discovery'

# # those need to be refined and probably wrapped to something
# # that is like an object builder
# 'New-FilterObject'
# 'New-PluginObject'
# 'New-BlockContainerObject'

# instances
$flags = [System.Reflection.BindingFlags]'Instance,NonPublic'
$script:SessionStateInternalProperty = [System.Management.Automation.SessionState].GetProperty('Internal', $flags)
$script:ScriptBlockSessionStateInternalProperty = [System.Management.Automation.ScriptBlock].GetProperty('SessionStateInternal', $flags)
$script:ScriptBlockSessionStateProperty = [System.Management.Automation.ScriptBlock].GetProperty("SessionState", $flags)

if (notDefined_ PesterPreference) {
    $PesterPreference = [PesterConfiguration]::Default
}
else {
    $PesterPreference = [PesterConfiguration] $PesterPreference
}

function New-PesterState {
    $o = [PSCustomObject] @{
        # indicate whether or not we are currently
        # running in discovery mode se we can change
        # behavior of the commands appropriately
        Discovery           = $false

        CurrentBlock        = $null
        CurrentTest         = $null

        Plugin              = $null
        PluginSteps         = $null
        PluginConfiguration = $null
        PluginData          = $null
        Configuration       = $null

        TotalStopWatch      = [Diagnostics.Stopwatch]::StartNew()
        UserCodeStopWatch   = [Diagnostics.Stopwatch]::StartNew()
        FrameworkStopWatch  = [Diagnostics.Stopwatch]::StartNew()

        Stack               = [Collections.Stack]@()

        # [System.Random] used to shuffle the order the containers (test files / script blocks)
        # run in when Run.Shuffle is enabled. Seeded from Run.ShuffleSeed so a run can be repeated.
        # Stays $null when Run.Shuffle is disabled.
        ShuffleRandom       = $null

        # The resolved Run.ShuffleSeed, and one [System.Random] per container, derived from that seed
        # and the container's own name. Keeping a container's blocks and tests off the run-wide
        # generator is what lets one file be rerun with the seed from a full run (#3056).
        ShuffleSeed         = 0
        ShuffleRandomByContainer = $null

        # Set of block containers that opt out of shuffling via a '#pester:no-shuffle' comment.
        # Their blocks and tests keep declaration order even when Run.Shuffle is enabled.
        NoShuffleContainers = $null

        # Captured here so the <> template expansion (which runs in the user's session state) can
        # invoke it via "& $____Pester.FormatNicelyForTemplate" while the function itself stays bound
        # to the Pester module session state, where Format-Nicely2 is available (#2744).
        # Format-NicelyForTemplate lives in Format2.ps1, which is not loaded when the runtime is
        # tested in isolation (Pester.Runtime.ts.ps1); fall back to plain interpolation there.
        FormatNicelyForTemplate = $(if ($null -ne ${function:Format-NicelyForTemplate}) { ${function:Format-NicelyForTemplate} } else { { param($____PesterFallbackValue) "$($____PesterFallbackValue)" } })
    }

    $o.TotalStopWatch.Restart()
    $o.FrameworkStopWatch.Restart()
    # user code stopwatch should not be running
    # because we are not in user code
    $o.UserCodeStopWatch.Reset()

    return $o
}

function Reset-PerContainerState {
    param(
        [Parameter(Mandatory = $true)]
        $RootBlock
    )
    if ($PesterPreference.Debug.WriteDebugMessages.Value) {
        Write-PesterDebugMessage -Scope Runtime "Resetting per container state."
    }
    $state.CurrentBlock = $RootBlock
    $state.Stack.Clear()
}

function Find-Test {
    [OutputType([Pester.Container])]
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)]
        [PSObject[]] $BlockContainer,
        $Filter,
        [Parameter(Mandatory = $true)]
        [Management.Automation.SessionState] $SessionState,
        [System.Collections.IDictionary] $BeforeContainerInit
    )

    if ($PesterPreference.Debug.WriteDebugMessages.Value) {
        Write-PesterDebugMessage -Scope DiscoveryCore "Running just discovery."
    }

    # define the state if we don't have it yet, this will happen when we call this function directly
    # but normally the parent invoker (most often Invoke-Pester) will set the state. So we don't want to reset
    # it here.
    if (notDefined_ state) {
        $state = New-PesterState
    }

    $found = Discover-Test -BlockContainer $BlockContainer -Filter $Filter -SessionState $SessionState -BeforeContainerInit $BeforeContainerInit

    foreach ($f in $found) {
        ConvertTo-DiscoveredBlockContainer -Block $f
    }
}

function ConvertTo-DiscoveredBlockContainer {
    [OutputType([Pester.Container])]
    param (
        [Parameter(Mandatory = $true)]
        $Block
    )

    $b = [Pester.Container]::CreateFromBlock($Block)
    $b
}

function ConvertTo-ExecutedBlockContainer {
    [OutputType([Pester.Container])]
    param (
        [Parameter(Mandatory = $true)]
        $Block
    )

    foreach ($b in $Block) {
        [Pester.Container]::CreateFromBlock($b)
    }
}

function New-ParametrizedBlock {
    param (
        [Parameter(Mandatory = $true)]
        [String] $Name,
        [Parameter(Mandatory = $true)]
        [ScriptBlock] $ScriptBlock,
        [int] $StartLine = $MyInvocation.ScriptLineNumber,
        [int] $StartColumn = $MyInvocation.OffsetInLine,
        [String[]] $Tag = @(),
        [HashTable] $FrameworkData = @{ },
        [Switch] $Skip,
        [String] $Reason,
        $Data
    )

    # using the position of Describe/Context as Id to group data-generated blocks. Should be unique enough because it only needs to be unique for the current block
    # TODO: Id is used by NUnit2.5 and 3 testresults to group. A better way to solve this?
    $groupId = "${StartLine}:${StartColumn}"

    foreach ($d in @($Data)) {
        # shallow clone to give every block it's own copy
        $fmwData = $FrameworkData.Clone()
        New-Block -GroupId $groupId -Name $Name -ScriptBlock $ScriptBlock -StartLine $StartLine -Tag $Tag -FrameworkData $fmwData -Skip:$Skip -Reason $Reason -Data $d
    }
}

# endpoint for adding a block that contains tests
# or other blocks
function New-Block {
    param (
        [Parameter(Mandatory = $true)]
        [String] $Name,
        [Parameter(Mandatory = $true)]
        [ScriptBlock] $ScriptBlock,
        [int] $StartLine = $MyInvocation.ScriptLineNumber,
        [String[]] $Tag = @(),
        [HashTable] $FrameworkData = @{ },
        [String] $GroupId,
        [Switch] $Skip,
        [String] $Reason,
        $Data
    )

    # Switch-Timer -Scope Framework
    # $overheadStartTime = $state.FrameworkStopWatch.Elapsed
    # $blockStartTime = $state.UserCodeStopWatch.Elapsed

    $state.Stack.Push($Name)
    $path = @( <# Get full name #> $history = $state.Stack.ToArray(); [Array]::Reverse($history); $history)
    if ($PesterPreference.Debug.WriteDebugMessages.Value) {
        Write-PesterDebugMessage -Scope Runtime "Entering path $($path -join '.')"
    }

    $block = $null
    $previousBlock = $state.CurrentBlock

    if ($PesterPreference.Debug.WriteDebugMessages.Value) {
        Write-PesterDebugMessage -Scope DiscoveryCore "Adding block $Name to discovered blocks"
    }

    # new block
    $block = [Pester.Block]::Create()
    $block.Name = $Name
    # using the non-expanded name as default to fallback to it if we don't
    # reach the point where we expand it, for example because of setup failure
    $block.ExpandedName = $Name

    $block.Path = $Path
    # using the non-expanded path as default to fallback to it if we don't
    # reach the point where we expand it, for example because of setup failure
    $block.ExpandedPath = $Path -join '.'
    $block.Tag = $Tag
    $block.ScriptBlock = $ScriptBlock
    $block.StartLine = $StartLine
    $block.FrameworkData = $FrameworkData
    $block.GroupId = $GroupId
    $block.Skip = $Skip
    $block.Reason = $Reason
    $block.Data = $Data

    # we attach the current block to the parent, and put it to the parent
    # lists
    $block.Parent = $state.CurrentBlock
    $state.CurrentBlock.Order.Add($block)
    $state.CurrentBlock.Blocks.Add($block)

    # and then make it the new current block
    $state.CurrentBlock = $block
    try {
        if ($PesterPreference.Debug.WriteDebugMessages.Value) {
            Write-PesterDebugMessage -Scope DiscoveryCore "Discovering in body of block $Name"
        }

        # Bind the data even when it is $null, as long as this is a data-driven block
        # (it has a GroupId); otherwise -ForEach @($null) would leave $_ at the parent
        # value instead of $null (#2320).
        if ($null -ne $block.Data -or -not [string]::IsNullOrEmpty($block.GroupId)) {
            $context = @{}
            Add-DataToContext -Destination $context -Data $block.Data

            $setVariablesAndRunBlock = {
                param ($private:______parameters)

                foreach ($private:______current in $private:______parameters.Context.GetEnumerator()) {
                    $ExecutionContext.SessionState.PSVariable.Set($private:______current.Key, $private:______current.Value)
                }

                $private:______current = $null

                . $private:______parameters.ScriptBlock
            }

            $parameters = @{
                Context     = $context
                ScriptBlock = $ScriptBlock
            }

            $SessionStateInternal = $script:ScriptBlockSessionStateInternalProperty.GetValue($ScriptBlock, $null)
            $script:ScriptBlockSessionStateInternalProperty.SetValue($setVariablesAndRunBlock, $SessionStateInternal, $null)

            & $setVariablesAndRunBlock $parameters
        }
        else {
            & $ScriptBlock
        }

        if ($PesterPreference.Debug.WriteDebugMessages.Value) {
            Write-PesterDebugMessage -Scope DiscoveryCore "Finished discovering in body of block $Name"
        }
    }
    finally {
        $state.CurrentBlock = $previousBlock
        $null = $state.Stack.Pop()
        if ($PesterPreference.Debug.WriteDebugMessages.Value) {
            Write-PesterDebugMessage -Scope Runtime "Left block $Name"
        }
    }
}

function Invoke-Block ($previousBlock) {
    Switch-Timer -Scope Framework
    $overheadStartTime = $state.FrameworkStopWatch.Elapsed
    $blockStartTime = $state.UserCodeStopWatch.Elapsed

    if ($PesterPreference.Debug.WriteDebugMessages.Value) {
        Write-PesterDebugMessage -Scope Runtime "Entering path $($path -join '.')"
    }

    foreach ($item in $previousBlock.Order) {
        if ('Test' -eq $item.ItemType) {
            Invoke-TestItem -Test $item
        }
        else {
            $block = $item
            $state.CurrentBlock = $block
            try {
                if (-not $block.ShouldRun) {
                    if ($PesterPreference.Debug.WriteDebugMessages.Value) {
                        Write-PesterDebugMessage -Scope Runtime "Block '$($block.Name)' is excluded from run, returning"
                    }
                    continue
                }

                $block.ExecutedAt = [DateTime]::Now
                $block.Executed = $true

                # update ExpandedPath to included expanded parent name in case this fails in setup
                if (-not $block.Parent.IsRoot) { $block.ExpandedPath = "$($block.Parent.ExpandedPath).$($block.Name)" }

                if ($PesterPreference.Debug.WriteDebugMessages.Value) {
                    Write-PesterDebugMessage -Scope Runtime "Executing body of block '$($block.Name)'"
                }

                # no callbacks are provided because we are not transitioning between any states
                $frameworkSetupResult = Invoke-ScriptBlock `
                    -OuterSetup @(
                    if ($block.First) { $state.PluginSteps.OneTimeBlockSetupStart }
                ) `
                    -Setup $state.PluginSteps.EachBlockSetupStart `
                    -Context @{
                    Context = @{
                        # context that is visible to plugins
                        Block         = $block
                        Test          = $null
                        Configuration = $state.PluginConfiguration
                    }
                }

                if ($frameworkSetupResult.Success) {
                    # this craziness makes one extra scope that is bound to the user session state
                    # and inside of it the Invoke-Block is called recursively. Ultimately this invokes all blocks
                    # in their own scope like this:
                    # & { # block 1
                    #     . block 1 setup
                    #     & { # block 2
                    #         . block 2 setup
                    #         & { # block 3
                    #             . block 3 setup
                    #             & { # test one
                    #                 . test 1 setup
                    #                 . test1
                    #             }
                    #         }
                    #     }
                    # }

                    $sb = {
                        param($______pester_invoke_block_parameters)
                        & $______pester_invoke_block_parameters.Invoke_Block -previousBlock $______pester_invoke_block_parameters.Block
                    }

                    $context = @{
                        ______pester_invoke_block_parameters = @{
                            Invoke_Block = ${function:Invoke-Block}
                            Block        = $block
                        }
                        ____Pester                           = $State
                    }

                    # Bind the data even when it is $null, as long as this is a data-driven block
                    # (it has a GroupId); otherwise -ForEach @($null) would leave $_ at the parent
                    # value instead of $null (#2320).
                    if ($null -ne $block.Data -or -not [string]::IsNullOrEmpty($block.GroupId)) {
                        Add-DataToContext -Destination $context -Data $block.Data
                    }

                    $sessionStateInternal = $script:ScriptBlockSessionStateInternalProperty.GetValue($block.ScriptBlock, $null)
                    $script:ScriptBlockSessionStateInternalProperty.SetValue($sb, $SessionStateInternal)

                    $result = Invoke-ScriptBlock `
                        -ScriptBlock $sb `
                        -OuterSetup @(
                        $(if (-not (Is-Discovery) -and (-not $Block.Skip)) {
                                @($previousBlock.EachBlockSetup)
                            })
                        # The name is expanded before BeforeAll runs. Expanding it only afterwards meant
                        # a failing BeforeAll left every iteration of a data-driven block printed as the
                        # template, so three failures all read 'Test <_>' with nothing to tell them apart
                        # (#2571). It is expanded again after BeforeAll, see below.
                        $(if (-not $Block.IsRoot) {
                                # expand block name by evaluating the <> templates, only match templates that have at least 1 character and are not escaped by `<abc`>
                                # the $private:____PesterExpanded* locals below neither leak into nor inherit from the user scope
                                $expandNameSb = {

                                    $____Pester.CurrentBlock.ExpandedName = if ($____Pester.CurrentBlock.Name -like "*<*") {
                                        $private:____PesterExpandedName = [System.Text.StringBuilder]::new($____Pester.CurrentBlock.Name.Length)
                                        $private:____PesterExpandedPos = 0
                                        foreach ($private:____PesterExpandedMatch in [regex]::Matches($____Pester.CurrentBlock.Name, '(?<!`)<([^>`]+)>|`([<>])|([`"$])')) {
                                            $null = $private:____PesterExpandedName.Append($____Pester.CurrentBlock.Name.Substring($private:____PesterExpandedPos, $private:____PesterExpandedMatch.Index - $private:____PesterExpandedPos))
                                            if ($private:____PesterExpandedMatch.Groups[1].Success) {
                                                $private:____PesterExpandedToken = $private:____PesterExpandedMatch.Groups[1].Value
                                                # The variable a template starts with, e.g. 'Foo' in '<Foo.Bar>'. [regex]::Match rather
                                                # than -match, which would write to the user's $Matches.
                                                $private:____PesterExpandedVarMatch = [regex]::Match($private:____PesterExpandedToken, '^[\w:]+')
                                                # A template qualified by something that is neither a scope nor a drive, e.g. the XML tag
                                                # '<w:p>' or '</w:p>' in a name, is text rather than a variable, so keep it as it was written,
                                                # like a variable that does not exist (#3120). It used to expand to $null, or to fail the test
                                                # with a CommandNotFoundException for '$/w:p'. Whether the drive exists is checked in the
                                                # expandable string, in the scope the template itself would resolve in.
                                                $private:____PesterExpandedQualifier = [regex]::Match($private:____PesterExpandedToken, '^(/?)(\w+):(?!:)')
                                                if ($private:____PesterExpandedQualifier.Success -and $private:____PesterExpandedQualifier.Groups[1].Value) {
                                                    $null = $private:____PesterExpandedName.Append('$(''<').Append($private:____PesterExpandedToken.Replace("'", "''")).Append('>'')')
                                                }
                                                elseif ($private:____PesterExpandedQualifier.Success -and $private:____PesterExpandedQualifier.Groups[2].Value -notin 'global', 'local', 'script', 'private', 'using') {
                                                    $null = $private:____PesterExpandedName.Append('$(if ($ExecutionContext.SessionState.Drive.GetAll().Name -contains ''').Append($private:____PesterExpandedQualifier.Groups[2].Value).Append(''') { & $____Pester.FormatNicelyForTemplate ($').Append($private:____PesterExpandedToken).Append(') } else { ''<').Append($private:____PesterExpandedToken.Replace("'", "''")).Append('>'' })')
                                                }
                                                elseif (-not $private:____PesterExpandedVarMatch.Success -or $private:____PesterExpandedVarMatch.Value.Contains(':')) {
                                                    # Not a plain variable: '<(Get-Date)>' is an expression, and '<env:HOME>' or
                                                    # '<variable:gv>' names a provider path that PSVariable.Get does not resolve, so a
                                                    # qualified template is evaluated the way it always was.
                                                    $null = $private:____PesterExpandedName.Append('$(& $____Pester.FormatNicelyForTemplate ($').Append($private:____PesterExpandedToken).Append('))')
                                                }
                                                else {
                                                    # When the variable does not exist there is nothing to put in its place, and printing
                                                    # $null hid the mistake, so keep the template as it was written (#3048). The check is
                                                    # part of the expandable string rather than done here, so it runs in the same scope the
                                                    # variable itself would resolve in. A variable that exists and holds $null still renders
                                                    # as $null.
                                                    $null = $private:____PesterExpandedName.Append('$(if ($null -ne $ExecutionContext.SessionState.PSVariable.Get(''').Append($private:____PesterExpandedVarMatch.Value).Append(''')) { & $____Pester.FormatNicelyForTemplate ($').Append($private:____PesterExpandedToken).Append(') } else { ''<').Append($private:____PesterExpandedToken.Replace("'", "''")).Append('>'' })')
                                                }
                                            }
                                            elseif ($private:____PesterExpandedMatch.Groups[2].Success) { $null = $private:____PesterExpandedName.Append($private:____PesterExpandedMatch.Groups[2].Value) }
                                            else { $null = $private:____PesterExpandedName.Append('`').Append($private:____PesterExpandedMatch.Groups[3].Value) }
                                            $private:____PesterExpandedPos = $private:____PesterExpandedMatch.Index + $private:____PesterExpandedMatch.Length
                                        }
                                        $null = $private:____PesterExpandedName.Append($____Pester.CurrentBlock.Name.Substring($private:____PesterExpandedPos))
                                        # Only the parse is guarded here. An invalid template, e.g. '<Foo/Bar>', does not parse,
                                        # and the ParseException showed Pester's generated expression and its
                                        # FormatNicelyForTemplate call, which says nothing to whoever wrote the name (#3048).
                                        # An error raised while the template is evaluated, e.g. '<(1/0)>' or a property that does
                                        # not exist, still fails the way it did before, so it must not be caught.
                                        $private:____PesterExpandedScript = $null
                                        try {
                                            $private:____PesterExpandedScript = [ScriptBlock]::Create('"' + $private:____PesterExpandedName.ToString() + '"')
                                        }
                                        catch {
                                            $private:____PesterExpandedScript = $null
                                        }
                                        
                                        if ($null -eq $private:____PesterExpandedScript) {
                                            $____Pester.CurrentBlock.Name
                                        }
                                        else {
                                            & $private:____PesterExpandedScript
                                        }
                                    } else { $____Pester.CurrentBlock.Name }

                                    $____Pester.CurrentBlock.ExpandedPath = if ($____Pester.CurrentBlock.Parent.IsRoot) {
                                        # to avoid including Root name in the path
                                        $____Pester.CurrentBlock.ExpandedName
                                    }
                                    else {
                                        "$($____Pester.CurrentBlock.Parent.ExpandedPath).$($____Pester.CurrentBlock.ExpandedName)"
                                    }
                                }

                                $SessionStateInternal = $script:ScriptBlockSessionStateInternalProperty.GetValue($State.CurrentBlock.ScriptBlock, $null)
                                $script:ScriptBlockSessionStateInternalProperty.SetValue($expandNameSb, $SessionStateInternal)

                                # The early pass gives up quietly. Expanding a name evaluates whatever the
                                # templates contain, and a template that only resolves once BeforeAll has run,
                                # e.g. '<($svc.GetType().Name)>' with $svc assigned there, throws. That error
                                # used to surface after BeforeAll, where it is the author's own doing. Failing
                                # the block before BeforeAll runs would break a file that works today, so the
                                # early pass keeps whatever ExpandedName already holds, and the pass after
                                # BeforeAll reports the error, exactly as it did before.
                                $expandNameEarlySb = [ScriptBlock]::Create("try {`n" + $expandNameSb.ToString() + "`n}`ncatch { }")
                                $script:ScriptBlockSessionStateInternalProperty.SetValue($expandNameEarlySb, $SessionStateInternal)

                                $expandNameEarlySb
                            })
                        $(if (-not (Is-Discovery) -and (-not $Block.Skip)) {
                                @($block.OneTimeTestSetup)
                                # Expanded again after BeforeAll, because a name may use a variable that
                                # BeforeAll assigns and the single late expansion resolved those. The
                                # early pass above is only there for the case where BeforeAll throws, so
                                # this one decides the final name, exactly as it did before. The element
                                # above assigns $expandNameSb, and this array evaluates it first.
                                if (-not $Block.IsRoot) { $expandNameSb }
                            })
                    ) `
                        -OuterTeardown $( if (-not (Is-Discovery) -and (-not $Block.Skip)) {
                            # Mirror the setups: the last AfterAll registered runs first.
                            $oneTimeTeardowns = @($block.OneTimeTestTeardown)
                            [Array]::Reverse($oneTimeTeardowns)
                            $eachBlockTeardowns = @($previousBlock.EachBlockTeardown)
                            [Array]::Reverse($eachBlockTeardowns)
                            $oneTimeTeardowns + $eachBlockTeardowns
                        } ) `
                        -Context $context `
                        -MoveBetweenScopes `
                        -Configuration $state.Configuration

                    $block.OwnPassed = $result.Success
                    $block.StandardOutput = $result.StandardOutput

                    $block.ErrorRecord.AddRange($result.ErrorRecord)
                    if ($PesterPreference.Debug.WriteDebugMessages.Value) {
                        Write-PesterDebugMessage -Scope Runtime "Finished executing body of block $Name"
                    }
                }

                # the cached teardown steps are stored already reversed, so they run in the opposite order to setups
                $frameworkEachBlockTeardowns = $state.PluginSteps.EachBlockTeardownEndReversed
                $frameworkOneTimeBlockTeardowns = @( if ($block.Last) { $state.PluginSteps.OneTimeBlockTeardownEndReversed } )

                # setting those values here so they are available for the teardown
                # BUT they are then set again at the end of the block to make them accurate
                # so the value on the screen vs the value in the object is slightly different
                # with the value in the result being the correct one
                $block.UserDuration = $state.UserCodeStopWatch.Elapsed - $blockStartTime
                $block.FrameworkDuration = $state.FrameworkStopWatch.Elapsed - $overheadStartTime
                $frameworkTeardownResult = Invoke-ScriptBlock `
                    -Teardown $frameworkEachBlockTeardowns `
                    -OuterTeardown $frameworkOneTimeBlockTeardowns `
                    -Context @{
                    Context = @{
                        # context that is visible to plugins
                        Block         = $block
                        Test          = $null
                        Configuration = $state.PluginConfiguration
                    }
                }

                if (-not $frameworkSetupResult.Success -or -not $frameworkTeardownResult.Success) {
                    Assert-Success -InvocationResult @($frameworkSetupResult, $frameworkTeardownResult) -Message "Framework failed"
                }
            }
            finally {
                $state.CurrentBlock = $previousBlock
                if ($PesterPreference.Debug.WriteDebugMessages.Value) {
                    Write-PesterDebugMessage -Scope Runtime "Left block $Name"
                }
                $block.UserDuration = $state.UserCodeStopWatch.Elapsed - $blockStartTime
                $block.FrameworkDuration = $state.FrameworkStopWatch.Elapsed - $overheadStartTime
                if ($PesterPreference.Debug.WriteDebugMessages.Value) {
                    Write-PesterDebugMessage -Scope Timing "Block duration $($block.UserDuration.TotalMilliseconds)ms"
                    Write-PesterDebugMessage -Scope Timing "Block framework duration $($block.FrameworkDuration.TotalMilliseconds)ms"
                    Write-PesterDebugMessage -Scope Runtime "Leaving path $($path -join '.')"
                }
            }
        }
    }
}

# endpoint for adding a test
function New-Test {
    param (
        [Parameter(Mandatory = $true, Position = 0)]
        [String] $Name,
        [Parameter(Mandatory = $true, Position = 1)]
        [ScriptBlock] $ScriptBlock,
        [int] $StartLine = $MyInvocation.ScriptLineNumber,
        [String[]] $Tag = @(),
        $Data,
        [String] $GroupId,
        [Switch] $Skip,
        [String] $Reason
    )

    if ($PesterPreference.Debug.WriteDebugMessages.Value) {
        Write-PesterDebugMessage -Scope DiscoveryCore "Entering test $Name"
    }

    if ($state.CurrentBlock.IsRoot) {
        throw "Test cannot be directly in the root."
    }

    # The test's path is its parent block's path plus the test name. The parent is always the current
    # block (a test cannot be directly in the root, guarded above), and CurrentBlock.Path already holds
    # the reversed stack captured when the block was entered, so reuse it instead of rebuilding the path
    # from the stack (Stack.ToArray() + [Array]::Reverse) on every one of the many New-Test calls.
    $path = @($state.CurrentBlock.Path) + $name

    if ($PesterPreference.Debug.WriteDebugMessages.Value) {
        Write-PesterDebugMessage -Scope Runtime "Entering path $($path -join '.')"
    }

    $test = [Pester.Test]::Create()
    $test.GroupId = $GroupId
    $test.ScriptBlock = $ScriptBlock
    $test.Name = $Name
    # using the non-expanded name as default to fallback to it if we don't
    # reach the point where we expand it, for example because of setup failure
    $test.ExpandedName = $Name
    $test.Path = $path
    # using the non-expanded path as default to fallback to it if we don't
    # reach the point where we expand it, for example because of setup failure
    $test.ExpandedPath = $path -join '.'
    $test.StartLine = $StartLine
    $test.Tag = $Tag
    $test.Skip = $Skip
    $test.Reason = $Reason
    $test.Data = $Data
    $test.FrameworkData.Runtime.Phase = 'Discovery'

    # add test to current block lists
    $state.CurrentBlock.Tests.Add($Test)
    $state.CurrentBlock.Order.Add($Test)

    if ($PesterPreference.Debug.WriteDebugMessages.Value) {
        Write-PesterDebugMessage -Scope DiscoveryCore "Added test '$Name'"
    }
}

function Expand-NameFromData {
    # Expands a <template> name against the -ForEach data alone, without running the test's setup.
    # Invoke-TestItem calls this in two places: for a skipped test, which never runs the setup that
    # normally expands the name and so used to show the raw template, e.g. 'Value <_>' three times
    # instead of 'Value foo' / 'Value bar' / ... (#2427), and, when Debug.ShowStartMarkers is on, for
    # a test that is about to run, before the plugin steps, so the start marker has a name to print
    # (#2635).
    #
    # We expand the same way an executed test does: build the same #2044-safe expandable string and
    # evaluate the <template> expressions against the -ForEach data, in the test's session state, so a
    # skipped test gets the same name it would get when run (<_>, <Name>, but also <_.Length> etc.).
    # The only thing we don't have is the setup state, so if a template refers to something that only
    # setup would define, the expansion throws and we fall back to the raw template name. For a skipped
    # test that is the whole name it gets. For a test that is about to run it is only the name the start
    # marker prints, and the setup expansion that follows fails the same way it does today.
    param (
        [string] $Name,
        $Data,
        # SessionStateInternal of the test's scriptblock, so <template> resolves against user scope
        # exactly like it does when the test runs.
        $SessionStateInternal,
        # The FormatNicelyForTemplate scriptblock captured on the state ($State.FormatNicelyForTemplate),
        # so skipped and executed tests format the same values identically, and so this keeps working
        # when the runtime is tested in isolation without Format2.ps1 loaded.
        $FormatNicelyForTemplate
    )

    if ($Name -notlike '*<*') { return $Name }

    # Build the same expandable string the executed expansion builds: each <template> becomes an
    # evaluated $(& $fmt ($template)) and every other character is escaped so literal backticks, $ and "
    # stay inert and cannot break parsing or inject code (#2044). `< and `> escape a literal bracket.
    $builder = [System.Text.StringBuilder]::new($Name.Length)
    $pos = 0
    foreach ($match in [regex]::Matches($Name, '(?<!`)<([^>`]+)>|`([<>])|([`"$])')) {
        $null = $builder.Append($Name.Substring($pos, $match.Index - $pos))
        if ($match.Groups[1].Success) {
            # Same as the executed expansion: a template whose variable does not exist stays as it
            # was written rather than becoming $null (#3048). The check goes into the expandable
            # string so it runs against the test's session state and the bound data, not against
            # whatever is in scope here.
            $token = $match.Groups[1].Value
            $varMatch = [regex]::Match($token, '^[\w:]+')
            # Same as the executed expansion: a template qualified by something that is neither a
            # scope nor a drive, e.g. '<w:p>' or '</w:p>', stays as it was written (#3120).
            $qualifier = [regex]::Match($token, '^(/?)(\w+):(?!:)')
            if ($qualifier.Success -and $qualifier.Groups[1].Value) {
                $null = $builder.Append('$(''<').Append($token.Replace("'", "''")).Append('>'')')
            }
            elseif ($qualifier.Success -and $qualifier.Groups[2].Value -notin 'global', 'local', 'script', 'private', 'using') {
                $null = $builder.Append('$(if ($ExecutionContext.SessionState.Drive.GetAll().Name -contains ''').Append($qualifier.Groups[2].Value).Append(''') { & $____PesterFormatNicelyForTemplate ($').Append($token).Append(') } else { ''<').Append($token.Replace("'", "''")).Append('>'' })')
            }
            elseif (-not $varMatch.Success -or $varMatch.Value.Contains(':')) {
                # Not a plain variable: '<(Get-Date)>' is an expression, and '<env:HOME>' or
                # '<variable:gv>' names a provider path that PSVariable.Get does not resolve, so a
                # qualified template is evaluated the way it always was.
                $null = $builder.Append('$(& $____PesterFormatNicelyForTemplate ($').Append($token).Append('))')
            }
            else {
                $null = $builder.Append('$(if ($null -ne $ExecutionContext.SessionState.PSVariable.Get(''').Append($varMatch.Value).Append(''')) { & $____PesterFormatNicelyForTemplate ($').Append($token).Append(') } else { ''<').Append($token.Replace("'", "''")).Append('>'' })')
            }
        }
        elseif ($match.Groups[2].Success) { $null = $builder.Append($match.Groups[2].Value) }
        else { $null = $builder.Append('`').Append($match.Groups[3].Value) }
        $pos = $match.Index + $match.Length
    }
    $null = $builder.Append($Name.Substring($pos))

    # An invalid template does not parse. Fall back to the name as written rather than throwing
    # out of the expansion (#3048).
    $expandScriptBlock = $null
    try {
        $expandScriptBlock = [ScriptBlock]::Create('"' + $builder.ToString() + '"')
    }
    catch {
        return $Name
    }
    if ($null -ne $SessionStateInternal) {
        $script:ScriptBlockSessionStateInternalProperty.SetValue($expandScriptBlock, $SessionStateInternal)
    }

    # Bind the -ForEach data ($_ and, for a dictionary, its keys) and the formatter, the same variables
    # the executed expansion sees. Prefixed and private names so they can't shadow user variables.
    $variables = [System.Collections.Generic.List[System.Management.Automation.PSVariable]]::new()
    $variables.Add([System.Management.Automation.PSVariable]::new('____PesterFormatNicelyForTemplate', $FormatNicelyForTemplate))
    $dataContext = @{ }
    Add-DataToContext -Destination $dataContext -Data $Data
    foreach ($pair in $dataContext.GetEnumerator()) {
        $variables.Add([System.Management.Automation.PSVariable]::new($pair.Key, $pair.Value))
    }

    try {
        $expanded = $expandScriptBlock.InvokeWithContext($null, $variables)
        if ($null -ne $expanded -and 0 -lt @($expanded).Count) { [string]$expanded[0] } else { $Name }
    }
    catch {
        # Expanding a name must never fail the run. If a template needs something only setup would
        # provide, keep the raw template rather than throwing.
        $Name
    }
}

function Invoke-TestItem {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)]
        $Test
    )
    # keep this at the top so we report as much time
    # of the actual test run as possible
    $overheadStartTime = $state.FrameworkStopWatch.Elapsed
    $testStartTime = $state.UserCodeStopWatch.Elapsed
    Switch-Timer -Scope Framework

    if ($PesterPreference.Debug.WriteDebugMessages.Value) {
        Write-PesterDebugMessage -Scope Runtime "Entering test $($Test.Name)"
    }

    try {
        if ($PesterPreference.Debug.WriteDebugMessages.Value) {
            Write-PesterDebugMessage -Scope Runtime "Entering path $($Test.Path -join '.')"
        }

        $Test.FrameworkData.Runtime.Phase = 'Execution'
        Set-CurrentTest -Test $Test

        if (-not $Test.ShouldRun) {
            if ($PesterPreference.Debug.WriteDebugMessages.Value) {
                Write-PesterDebugMessage -Scope Runtime "Test is excluded from run, returning"
            }
            return
        }

        $Test.ExecutedAt = [DateTime]::Now
        $Test.Executed = $true

        $block = $Test.Block
        if ($PesterPreference.Debug.WriteDebugMessages.Value) {
            Write-PesterDebugMessage -Scope Runtime "Running test '$($Test.Name)'."
        }

        # <template> names are expanded by a setup scriptblock further down, which runs after the
        # plugin steps below. The start marker is one of those plugin steps, so it printed
        # '[|] Iteration <_>...' for every iteration of a data-driven test (#2635). Expand the name
        # from the -ForEach data here, the same way a skipped test does, so the marker has something
        # to print. The setup expands it again afterwards and that pass decides the final name,
        # because it also sees what the setups defined.
        #
        # Only when the marker is actually printed. Expanding a name costs a parse and an invocation,
        # and for 2000 data-driven tests that is about 200ms, which is not worth paying when nothing
        # reads the name this early.
        if ($PesterPreference.Debug.ShowStartMarkers.Value -and
            ($null -ne $Test.Data -or -not [string]::IsNullOrEmpty($Test.GroupId)) -and ($Test.Name -like '*<*')) {
            $testSessionStateInternal = $script:ScriptBlockSessionStateInternalProperty.GetValue($Test.ScriptBlock, $null)
            $Test.ExpandedName = Expand-NameFromData -Name $Test.Name -Data $Test.Data -SessionStateInternal $testSessionStateInternal -FormatNicelyForTemplate $State.FormatNicelyForTemplate
        }

        # no callbacks are provided because we are not transitioning between any states
        $frameworkSetupResult = Invoke-ScriptBlock `
            -OuterSetup @(
            if ($Test.First) { $state.PluginSteps.OneTimeTestSetupStart }
        ) `
            -Setup $state.PluginSteps.EachTestSetupStart `
            -Context @{
            Context = @{
                # context visible to Plugins
                Block         = $block
                Test          = $Test
                Configuration = $state.PluginConfiguration
            }
        }

        # update ExpandedPath to included expanded parent name in case this fails in setup
        $Test.ExpandedPath = "$($block.ExpandedPath).$($Test.Name)"

        if ($Test.Skip) {
            if ($PesterPreference.Debug.WriteDebugMessages.Value) {
                $path = $Test.Path -join '.'
                Write-PesterDebugMessage -Scope Skip "($path) Test is skipped."
            }

            # A skipped test never runs the setup that expands <template> names, so expand them here
            # against the -ForEach data, the same way an executed test would. Same guard as the executed
            # path uses before binding data (#2427).
            if (($null -ne $Test.Data -or -not [string]::IsNullOrEmpty($Test.GroupId)) -and ($Test.Name -like '*<*')) {
                $testSessionStateInternal = $script:ScriptBlockSessionStateInternalProperty.GetValue($Test.ScriptBlock, $null)
                $Test.ExpandedName = Expand-NameFromData -Name $Test.Name -Data $Test.Data -SessionStateInternal $testSessionStateInternal -FormatNicelyForTemplate $State.FormatNicelyForTemplate
                $Test.ExpandedPath = "$($block.ExpandedPath).$($Test.ExpandedName)"
            }

            # setting the test as passed here, this is by choice
            # skipped test are ultimately passed tests that were not executed
            # I expect that if someone works with the raw result object and
            # filters on .Passed -eq $false they should get the count of failed tests
            # not failed + skipped. It might be wise to revert those booleans to "enum"
            # because they are exclusive, but keeping the info in the object stupid
            # and aggregating it as needed was also a design choice
            $Test.Passed = $true
            $Test.Skipped = $true
            $Test.FrameworkData.Runtime.ExecutionStep = 'Finished'
        }
        else {

            if ($frameworkSetupResult.Success) {
                $context = @{
                    ____Pester = $State
                }

                # Bind the data even when it is $null, as long as this is a data-driven test
                # (it has a GroupId); otherwise -ForEach @($null) would leave $_ at the parent
                # value instead of $null (#2320).
                if ($null -ne $test.Data -or -not [string]::IsNullOrEmpty($test.GroupId)) {
                    Add-DataToContext -Destination $context -Data $test.Data
                }

                # recurse up Recurse-Up $Block { param ($b) $b.EachTestSetup }
                # A block can hold more than one BeforeEach. Emit each block's own setups reversed,
                # because the whole collection is reversed below to make the parent's setups run
                # first, and that would otherwise also flip the order within a single block.
                $i = $Block
                $eachTestSetups = while ($null -ne $i) {
                    $blockSetups = @($i.EachTestSetup)
                    for ($j = $blockSetups.Count - 1; $j -ge 0; $j--) { $blockSetups[$j] }
                    $i = $i.Parent
                }

                # recurse up Recurse-Up $Block { param ($b) $b.EachTestTeardown }
                # Teardowns are not reversed as a whole (the child's run before the parent's), so a
                # block's own teardowns are emitted reversed here to mirror its setups: last
                # AfterEach registered runs first.
                $i = $Block
                $eachTestTeardowns = while ($null -ne $i) {
                    $blockTeardowns = @($i.EachTestTeardown)
                    for ($j = $blockTeardowns.Count - 1; $j -ge 0; $j--) { $blockTeardowns[$j] }
                    $i = $i.Parent
                }

                $result = Invoke-ScriptBlock `
                    -Setup @(
                    if ($null -ne $eachTestSetups -and 0 -lt @($eachTestSetups).Count) {
                        # we collect the child first but want the parent to run first
                        [Array]::Reverse($eachTestSetups)
                        @( { $Test.FrameworkData.Runtime.ExecutionStep = 'EachTestSetup' }) + @($eachTestSetups)
                    }

                    {
                        # setting the execution info here so I don't have to invoke change the
                        # contract of Invoke-ScriptBlock to accept multiple -ScriptBlock, because
                        # that is not needed, and would complicate figuring out in which session
                        # state we should run.
                        # this should run every time.
                        $Test.FrameworkData.Runtime.ExecutionStep = 'Test'
                    }
                    $(
                        # expand block name by evaluating the <> templates, only match templates that have at least 1 character and are not escaped by `<abc`>
                        # the $private:____PesterExpanded* locals below neither leak into nor inherit from the user scope
                        # $ExecutionContext.SessionState.InvokeCommand.ExpandString() has some weird bug in PowerShell 4 and 3, that makes hashtable resolve to null
                        # instead I create a expandable string in a scriptblock and evaluate
                        $sb = {

                            $____Pester.CurrentTest.ExpandedName = if ($____Pester.CurrentTest.Name -like "*<*") {
                                # Expand only the <template> items; escape every other character so literal
                                # backticks, $ and " stay inert and cannot break parsing or inject code (#2044).
                                # `< and `> escape a literal angle bracket. Locals are $private: and $____Pester-prefixed
                                # so they don't leak into the user scope and a <template> referencing a user variable is not shadowed.
                                $private:____PesterExpandedName = [System.Text.StringBuilder]::new($____Pester.CurrentTest.Name.Length)
                                $private:____PesterExpandedPos = 0
                                foreach ($private:____PesterExpandedMatch in [regex]::Matches($____Pester.CurrentTest.Name, '(?<!`)<([^>`]+)>|`([<>])|([`"$])')) {
                                    $null = $private:____PesterExpandedName.Append($____Pester.CurrentTest.Name.Substring($private:____PesterExpandedPos, $private:____PesterExpandedMatch.Index - $private:____PesterExpandedPos))
                                    if ($private:____PesterExpandedMatch.Groups[1].Success) {
                                        $private:____PesterExpandedToken = $private:____PesterExpandedMatch.Groups[1].Value
                                        # The variable a template starts with, e.g. 'Foo' in '<Foo.Bar>'. [regex]::Match rather
                                        # than -match, which would write to the user's $Matches.
                                        $private:____PesterExpandedVarMatch = [regex]::Match($private:____PesterExpandedToken, '^[\w:]+')
                                        # A template qualified by something that is neither a scope nor a drive, e.g. the XML tag
                                        # '<w:p>' or '</w:p>' in a name, is text rather than a variable, so keep it as it was written,
                                        # like a variable that does not exist (#3120). It used to expand to $null, or to fail the test
                                        # with a CommandNotFoundException for '$/w:p'. Whether the drive exists is checked in the
                                        # expandable string, in the scope the template itself would resolve in.
                                        $private:____PesterExpandedQualifier = [regex]::Match($private:____PesterExpandedToken, '^(/?)(\w+):(?!:)')
                                        if ($private:____PesterExpandedQualifier.Success -and $private:____PesterExpandedQualifier.Groups[1].Value) {
                                            $null = $private:____PesterExpandedName.Append('$(''<').Append($private:____PesterExpandedToken.Replace("'", "''")).Append('>'')')
                                        }
                                        elseif ($private:____PesterExpandedQualifier.Success -and $private:____PesterExpandedQualifier.Groups[2].Value -notin 'global', 'local', 'script', 'private', 'using') {
                                            $null = $private:____PesterExpandedName.Append('$(if ($ExecutionContext.SessionState.Drive.GetAll().Name -contains ''').Append($private:____PesterExpandedQualifier.Groups[2].Value).Append(''') { & $____Pester.FormatNicelyForTemplate ($').Append($private:____PesterExpandedToken).Append(') } else { ''<').Append($private:____PesterExpandedToken.Replace("'", "''")).Append('>'' })')
                                        }
                                        elseif (-not $private:____PesterExpandedVarMatch.Success -or $private:____PesterExpandedVarMatch.Value.Contains(':')) {
                                            # Not a plain variable: '<(Get-Date)>' is an expression, and '<env:HOME>' or
                                            # '<variable:gv>' names a provider path that PSVariable.Get does not resolve, so a
                                            # qualified template is evaluated the way it always was.
                                            $null = $private:____PesterExpandedName.Append('$(& $____Pester.FormatNicelyForTemplate ($').Append($private:____PesterExpandedToken).Append('))')
                                        }
                                        else {
                                            # When the variable does not exist there is nothing to put in its place, and printing
                                            # $null hid the mistake, so keep the template as it was written (#3048). The check is
                                            # part of the expandable string rather than done here, so it runs in the same scope the
                                            # variable itself would resolve in. A variable that exists and holds $null still renders
                                            # as $null.
                                            $null = $private:____PesterExpandedName.Append('$(if ($null -ne $ExecutionContext.SessionState.PSVariable.Get(''').Append($private:____PesterExpandedVarMatch.Value).Append(''')) { & $____Pester.FormatNicelyForTemplate ($').Append($private:____PesterExpandedToken).Append(') } else { ''<').Append($private:____PesterExpandedToken.Replace("'", "''")).Append('>'' })')
                                        }
                                    }
                                    elseif ($private:____PesterExpandedMatch.Groups[2].Success) { $null = $private:____PesterExpandedName.Append($private:____PesterExpandedMatch.Groups[2].Value) }
                                    else { $null = $private:____PesterExpandedName.Append('`').Append($private:____PesterExpandedMatch.Groups[3].Value) }
                                    $private:____PesterExpandedPos = $private:____PesterExpandedMatch.Index + $private:____PesterExpandedMatch.Length
                                }
                                $null = $private:____PesterExpandedName.Append($____Pester.CurrentTest.Name.Substring($private:____PesterExpandedPos))
                                # Only the parse is guarded here. An invalid template, e.g. '<Foo/Bar>', does not parse,
                                # and the ParseException showed Pester's generated expression and its
                                # FormatNicelyForTemplate call, which says nothing to whoever wrote the name (#3048).
                                # An error raised while the template is evaluated, e.g. '<(1/0)>' or a property that does
                                # not exist, still fails the way it did before, so it must not be caught.
                                $private:____PesterExpandedScript = $null
                                try {
                                    $private:____PesterExpandedScript = [ScriptBlock]::Create('"' + $private:____PesterExpandedName.ToString() + '"')
                                }
                                catch {
                                    $private:____PesterExpandedScript = $null
                                }
                                
                                if ($null -eq $private:____PesterExpandedScript) {
                                    $____Pester.CurrentTest.Name
                                }
                                else {
                                    & $private:____PesterExpandedScript
                                }
                            }
                            else {
                                $____Pester.CurrentTest.Name
                            }

                            $____Pester.CurrentTest.ExpandedPath = "$($____Pester.CurrentTest.Block.ExpandedPath -join '.').$($____Pester.CurrentTest.ExpandedName)"
                        }

                        $SessionStateInternal = $script:ScriptBlockSessionStateInternalProperty.GetValue($State.CurrentTest.ScriptBlock, $null)
                        $script:ScriptBlockSessionStateInternalProperty.SetValue($sb, $SessionStateInternal)
                        $sb
                    )
                ) `
                    -ScriptBlock $Test.ScriptBlock `
                    -Teardown @(
                    if ($null -ne $eachTestTeardowns -and 0 -lt @($eachTestTeardowns).Count) {
                        @( { $Test.FrameworkData.Runtime.ExecutionStep = 'EachTestTeardown' }) + @($eachTestTeardowns)
                    } ) `
                    -Context $context `
                    -ReduceContextToInnerScope `
                    -MoveBetweenScopes `
                    -NoNewScope `
                    -Configuration $state.Configuration

                $Test.FrameworkData.Runtime.ExecutionStep = 'Finished'

                if (@('PesterTestSkipped', 'PesterTestInconclusive') -contains $Result.ErrorRecord.FullyQualifiedErrorId) {
                    #Same logic as when setting a test block to skip
                    if ($PesterPreference.Debug.WriteDebugMessages.Value) {
                        $path = $Test.Path -join '.'
                        Write-PesterDebugMessage -Scope Skip "($path) Test is skipped."
                    }
                    $Test.Passed = $true

                    # Set-ItResult throws "is skipped" / "is inconclusive", with ", because <reason>"
                    # appended when -Because was used. Keep only the reason itself on .Reason, so it
                    # matches what -Skip -Because puts there and the test result file gets the reason
                    # rather than a sentence about it.
                    $reasonMessage = $result.ErrorRecord.Exception.Message
                    $becauseIndex = $reasonMessage.IndexOf(', because ')
                    if (0 -le $becauseIndex) {
                        $Test.Reason = $reasonMessage.Substring($becauseIndex + ', because '.Length)
                    }

                    if ('PesterTestInconclusive' -eq $Result.ErrorRecord.FullyQualifiedErrorId) {
                        $Test.Inconclusive = $true
                    }
                    else {
                        $Test.Skipped = $true
                    }
                }
                else {
                    $Test.Passed = $result.Success
                }

                $Test.StandardOutput = $result.StandardOutput
                $Test.ErrorRecord.AddRange($result.ErrorRecord)
            }
        }

        # setting those values here so they are available for the teardown
        # BUT they are then set again at the end of the block to make them accurate
        # so the value on the screen vs the value in the object is slightly different
        # with the value in the result being the correct one
        $Test.UserDuration = $state.UserCodeStopWatch.Elapsed - $testStartTime
        $Test.FrameworkDuration = $state.FrameworkStopWatch.Elapsed - $overheadStartTime

        # the cached teardown steps are stored already reversed, so they run in the opposite order to setups
        $frameworkEachTestTeardowns = $state.PluginSteps.EachTestTeardownEndReversed
        $frameworkOneTimeTestTeardowns = @(if ($Test.Last) { $state.PluginSteps.OneTimeTestTeardownEndReversed })

        $frameworkTeardownResult = Invoke-ScriptBlock `
            -Teardown $frameworkEachTestTeardowns `
            -OuterTeardown $frameworkOneTimeTestTeardowns `
            -Context @{
            Context = @{
                # context visible to Plugins
                Test          = $Test
                Block         = $block
                Configuration = $state.PluginConfiguration
            }
        }

        if (-not $frameworkTeardownResult.Success -or -not $frameworkTeardownResult.Success) {
            throw $frameworkTeardownResult.ErrorRecord[-1]
        }

    }
    finally {
        if ($PesterPreference.Debug.WriteDebugMessages.Value) {
            Write-PesterDebugMessage -Scope Runtime "Leaving path $($Test.Path -join '.')"
        }
        $state.CurrentTest = $null
        if ($PesterPreference.Debug.WriteDebugMessages.Value) {
            Write-PesterDebugMessage -Scope Runtime "Left test $($Test.Name)"
        }

        # keep this at the end so we report even the test teardown in the framework overhead for the test
        $Test.UserDuration = $state.UserCodeStopWatch.Elapsed - $testStartTime
        $Test.FrameworkDuration = $state.FrameworkStopWatch.Elapsed - $overheadStartTime
        if ($PesterPreference.Debug.WriteDebugMessages.Value) {
            Write-PesterDebugMessage -Scope Timing -Message "Test duration $($Test.UserDuration.TotalMilliseconds)ms"
            Write-PesterDebugMessage -Scope Timing -Message "Framework duration $($Test.FrameworkDuration.TotalMilliseconds)ms"
        }
    }
}

# endpoint for adding a setup for each test in the block
function New-EachTestSetup {
    param (
        [Parameter(Mandatory = $true)]
        [ScriptBlock] $ScriptBlock
    )

    if (Is-Discovery) {
        $state.CurrentBlock.EachTestSetup.Add($ScriptBlock)
    }
}

# endpoint for adding a teardown for each test in the block
function New-EachTestTeardown {
    param (
        [Parameter(Mandatory = $true)]
        [ScriptBlock] $ScriptBlock
    )

    if (Is-Discovery) {
        $state.CurrentBlock.EachTestTeardown.Add($ScriptBlock)
    }
}

# endpoint for adding a setup for all tests in the block
function New-OneTimeTestSetup {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)]
        [ScriptBlock] $ScriptBlock
    )

    if (Is-Discovery) {
        $state.CurrentBlock.OneTimeTestSetup.Add($ScriptBlock)
    }
}

# endpoint for adding a teardown for all tests in the block
function New-OneTimeTestTeardown {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)]
        [ScriptBlock] $ScriptBlock
    )
    if (Is-Discovery) {
        $state.CurrentBlock.OneTimeTestTeardown.Add($ScriptBlock)
    }
}

# endpoint for adding a setup for each block in the current block
function New-EachBlockSetup {
    param (
        [Parameter(Mandatory = $true)]
        [ScriptBlock] $ScriptBlock
    )
    if (Is-Discovery) {
        $state.CurrentBlock.EachBlockSetup.Add($ScriptBlock)
    }
}

# endpoint for adding a teardown for each block in the current block
function New-EachBlockTeardown {
    param (
        [Parameter(Mandatory = $true)]
        [ScriptBlock] $ScriptBlock
    )
    if (Is-Discovery) {
        $state.CurrentBlock.EachBlockTeardown.Add($ScriptBlock)
    }
}

# endpoint for adding a setup for all blocks in the current block
# endpoint for adding a teardown for all clocks in the current block
function New-OneTimeBlockTeardown {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)]
        [ScriptBlock] $ScriptBlock
    )
    if (Is-Discovery) {
        $state.CurrentBlock.OneTimeBlockTeardown.Add($ScriptBlock)
    }
}

function Get-CurrentBlock {
    [CmdletBinding()]
    param()

    $state.CurrentBlock
}

function Get-CurrentTest {
    [CmdletBinding()]
    param()

    $state.CurrentTest
}

function Set-CurrentTest {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)]
        $Test
    )

    $state.CurrentTest = $Test
}

function Is-Discovery {
    $state.Discovery
}

function Invoke-ContainerDiscovery {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)]
        [PSObject] $Container,
        $Filter,
        [Parameter(Mandatory = $true)]
        [Management.Automation.SessionState] $SessionState,
        # Pester.BeforeContainer.ps1 files that apply to this container, outermost first.
        [String[]] $BeforeContainerFile = @()
    )

    # Discovers the tests in a single container and returns its root block, ready to
    # run. The caller is responsible for setting $state.Discovery = $true before
    # calling. This fires the per-container ContainerDiscoveryStart/ContainerDiscoveryEnd
    # steps and runs PostProcess-DiscoveredBlock; the global DiscoveryStart/DiscoveryEnd
    # steps are fired by the caller (so they fire once for the whole run).
    $perContainerDiscoveryDuration = [Diagnostics.Stopwatch]::StartNew()

    if ($PesterPreference.Debug.WriteDebugMessages.Value) {
        Write-PesterDebugMessage -Scope Discovery "Discovering tests in $($Container.Item)"
    }

    # this is a block object that we add so we can capture
    # OneTime* and Each* setups, and capture multiple blocks in a
    # container
    $root = [Pester.Block]::Create()
    $root.ExpandedName = $root.Name = "Root"

    $root.IsRoot = $true
    $root.ExpandedPath = $root.Path = "Path"

    $root.First = $true
    $root.Last = $true

    # set the data from the container to get them
    # set correctly as if we provided -Data to New-Block
    $root.Data = $Container.Data

    # Record which Pester.BeforeContainer.ps1 files applied, so the result says where a
    # container's setup came from. The folder tree alone does not answer it, #pester:no-inherit
    # can cut the chain short.
    $root.BeforeContainerFile = [System.Collections.Generic.List[string]]@($BeforeContainerFile)

    Reset-PerContainerState -RootBlock $root

    $steps = $state.Plugin.ContainerDiscoveryStart
    if ($null -ne $steps -and 0 -lt @($steps).Count) {
        Invoke-PluginStep -Plugins $state.Plugin -Step ContainerDiscoveryStart -Context @{
            BlockContainer = $Container
            Configuration  = $state.PluginConfiguration
        } -ThrowOnFailure
    }

    try {
        $null = Invoke-BlockContainer -BlockContainer $Container -SessionState $SessionState -BeforeContainerFile $BeforeContainerFile
    }
    catch {
        $root.Passed = $false
        $root.Result = "Failed"
        $root.ErrorRecord.Add($_)
    }

    $steps = $state.Plugin.ContainerDiscoveryEnd
    if ($null -ne $steps -and 0 -lt @($steps).Count) {
        Invoke-PluginStep -Plugins $state.Plugin -Step ContainerDiscoveryEnd -Context @{
            BlockContainer = $Container
            Block          = $root
            Duration       = $perContainerDiscoveryDuration.Elapsed
            Configuration  = $state.PluginConfiguration
        } -ThrowOnFailure
    }

    $root.DiscoveryDuration = $perContainerDiscoveryDuration.Elapsed
    if ($PesterPreference.Debug.WriteDebugMessages.Value) {
        Write-PesterDebugMessage -Scope Discovery -LazyMessage { "Found $(@(View-Flat -Block $root).Count) tests in $([int]$root.DiscoveryDuration.TotalMilliseconds)ms" }
        Write-PesterDebugMessage -Scope DiscoveryCore "Discovery done in this container."
    }

    # link children to parents, filter blocks and tests to determine which should
    # run, etc. This takes non-trivial time, so measure it and add it to the discovery
    # duration to get a more accurate total time.
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    PostProcess-DiscoveredBlock -Block $root -Filter $Filter -BlockContainer $Container -RootBlock $root
    $root.DiscoveryDuration += $sw.Elapsed

    $root
}

function Invoke-ContainerRun {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)]
        [PSObject] $RootBlock,
        [Parameter(Mandatory = $true)]
        [Management.Automation.SessionState] $SessionState
    )

    # Runs a single, already-discovered container (root block) and returns the
    # executed [Pester.Container]. The caller is responsible for setting
    # $state.Discovery = $false before calling. This fires the per-container
    # ContainerRunStart/ContainerRunEnd steps; the global RunStart/RunEnd steps are
    # fired by the caller (so they fire once for the whole run).
    $blockStartTime = $state.UserCodeStopWatch.Elapsed
    $overheadStartTime = $state.FrameworkStopWatch.Elapsed
    Switch-Timer -Scope Framework

    if (-not $RootBlock.ShouldRun) {
        ConvertTo-ExecutedBlockContainer -Block $RootBlock
        return
    }
    # this resets the timers so keep that before measuring the time
    Reset-PerContainerState -RootBlock $RootBlock

    $RootBlock.Executed = $true
    $RootBlock.ExecutedAt = [DateTime]::now

    $steps = $state.Plugin.ContainerRunStart
    if ($null -ne $steps -and 0 -lt @($steps).Count) {
        Invoke-PluginStep -Plugins $state.Plugin -Step ContainerRunStart -Context @{
            Block         = $RootBlock
            Configuration = $state.PluginConfiguration
        } -ThrowOnFailure
    }

    try {
        # if ($null -ne $rootBlock.OneTimeBlockSetup) {
        #    throw "One time block setup is not supported in root (directly in the block container)."
        #}

        # if ($null -ne $rootBlock.EachBlockSetup) {
        #     throw "Each block setup is not supported in root (directly in the block container)."
        # }

        if (0 -lt $RootBlock.EachTestSetup.Count) {
            throw "Each test setup is not supported in root (directly in the block container)."
        }

        if (
            0 -lt $RootBlock.EachTestTeardown.Count
            #-or $null -ne $rootBlock.OneTimeBlockTeardown `
            #-or $null -ne $rootBlock.EachBlockTeardown `
        ) {
            throw "Each test Teardown is not supported in root (directly in the block container)."
        }

        # add OneTimeTestSetup to set variables, by having $setVariables script that will invoke in the user scope
        # and $setVariablesWithContext that carries the data as is closure, this way we avoid having to provide parameters to
        # before all script, but it might be better to make this a plugin, because there we can pass data.

        # When a CI system has its debug switch enabled (e.g. Azure DevOps System.Debug or GitHub
        # Actions runner debug logging) and the user did not opt out, surface Write-Verbose and
        # Write-Debug from tests and setup blocks by raising the preferences in the user's root scope
        # below. This is scoped to the run and does not leak into the caller's session afterwards (#1694).
        $surfaceCIDebugOutput = Test-CIDebugOutputEnabled -PesterPreference $PesterPreference

        $setVariables = {
            param($private:____parameters)

            if ($____parameters.SurfaceCIDebugOutput) {
                $VerbosePreference = 'Continue'
                $DebugPreference = 'Continue'
            }

            if ($null -eq $____parameters.Data) {
                return
            }

            foreach ($private:____d in $____parameters.Data.GetEnumerator()) {
                & $____parameters.Set_Variable -Name $private:____d.Key -Value $private:____d.Value
            }
        }

        $SessionStateInternal = $script:SessionStateInternalProperty.GetValue($SessionState, $null)
        $script:ScriptBlockSessionStateInternalProperty.SetValue($setVariables, $SessionStateInternal, $null)

        $setVariablesAndThenRunOneTimeSetupIfAny = & {
            $action = $setVariables
            # There can be more than one BeforeAll on the root block: the test file's own, plus one
            # from every Pester.BeforeContainer.ps1 that applied to this container. They run in the
            # order they were registered, after the container's parameters have been set.
            $setups = @($RootBlock.OneTimeTestSetup)
            $parameters = @{
                Data                 = $RootBlock.BlockContainer.Data
                Set_Variable         = $SafeCommands["Set-Variable"]
                SurfaceCIDebugOutput = $surfaceCIDebugOutput
            }

            {
                # Pester internal. This wrapper replaces the root block's BeforeAll: it sets the
                # container's parameters first, then runs the BeforeAll blocks registered on this
                # container - the test file's own, plus any that came from a Pester.BeforeContainer.ps1.
                . $action $parameters
                foreach ($private:____setup in $setups) {
                    . $private:____setup
                }
            }.GetNewClosure()
        }

        # Construct rather than cast. PowerShell will not convert an object[] to a type derived
        # from List<ScriptBlock>, it only knows how to build the generic list itself.
        $rootSetups = [Pester.ScriptBlockCollection]::new()
        $rootSetups.Add($setVariablesAndThenRunOneTimeSetupIfAny)
        $RootBlock.OneTimeTestSetup = $rootSetups

        $RootBlock.ScriptBlock = {}
        $SessionStateInternal = $script:SessionStateInternalProperty.GetValue($SessionState, $null)
        $script:ScriptBlockSessionStateInternalProperty.SetValue($RootBlock.ScriptBlock, $SessionStateInternal, $null)

        # we add one more artificial block so the root can run
        # all of it's setups and teardowns
        $Pester___parent = [Pester.Block]::Create()
        $Pester___parent.Name = "ParentBlock"
        $Pester___parent.Path = "Path"

        $Pester___parent.First = $false
        $Pester___parent.Last = $false

        $Pester___parent.Order.Add($RootBlock)

        $wrapper = {
            $null = Invoke-Block -previousBlock $Pester___parent
        }

        Invoke-InNewScriptScope -ScriptBlock $wrapper -SessionState $SessionState
    }
    catch {
        $RootBlock.ErrorRecord.Add($_)
    }

    PostProcess-ExecutedBlock -Block $RootBlock
    $result = ConvertTo-ExecutedBlockContainer -Block $RootBlock
    $result.FrameworkDuration = $state.FrameworkStopWatch.Elapsed - $overheadStartTime
    $result.UserDuration = $state.UserCodeStopWatch.Elapsed - $blockStartTime

    $steps = $state.Plugin.ContainerRunEnd
    if ($null -ne $steps -and 0 -lt @($steps).Count) {
        Invoke-PluginStep -Plugins $state.Plugin -Step ContainerRunEnd -Context @{
            Result        = $result
            Block         = $RootBlock
            Configuration = $state.PluginConfiguration
        } -ThrowOnFailure
    }

    # set this again so the plugins have some data but that we also include the plugin invocation to the
    # overall time to keep the actual timing correct
    $result.FrameworkDuration = $state.FrameworkStopWatch.Elapsed - $overheadStartTime
    $result.UserDuration = $state.UserCodeStopWatch.Elapsed - $blockStartTime
    if ($PesterPreference.Debug.WriteDebugMessages.Value) {
        Write-PesterDebugMessage -Scope Timing "Container duration $($result.UserDuration.TotalMilliseconds)ms"
        Write-PesterDebugMessage -Scope Timing "Container framework duration $($result.FrameworkDuration.TotalMilliseconds)ms"
    }

    $result
}

function Get-BeforeContainerFile {
    # Which Pester.BeforeContainer.ps1 files apply to this container, outermost first. The map is
    # keyed by container path and built once per run by Get-PesterBeforeContainerMap, because which
    # files apply depends on where the container is. A non-file container (a scriptblock) keys on ''.
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)]
        $Container,
        [System.Collections.IDictionary] $BeforeContainerInit
    )

    if ($null -eq $BeforeContainerInit) {
        return @()
    }

    $containerKey = if ('File' -eq $Container.Type) { $Container.Item.FullName } else { '' }
    @($BeforeContainerInit[$containerKey])
}

function Discover-Test {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)]
        [PSObject[]] $BlockContainer,
        [Parameter(Mandatory = $true)]
        [Management.Automation.SessionState] $SessionState,
        $Filter,
        # Pester.BeforeContainer.ps1 files per container, keyed by container path. Same map the
        # interleaved discover -> run path uses, see Invoke-Test.
        [System.Collections.IDictionary] $BeforeContainerInit
    )
    $totalDiscoveryDuration = [Diagnostics.Stopwatch]::StartNew()

    if ($PesterPreference.Debug.WriteDebugMessages.Value) {
        Write-PesterDebugMessage -Scope Discovery -Message "Starting test discovery in $(@($BlockContainer).Length) test containers."
    }

    $steps = $state.Plugin.DiscoveryStart
    if ($null -ne $steps -and 0 -lt @($steps).Count) {
        Invoke-PluginStep -Plugins $state.Plugin -Step DiscoveryStart -Context @{
            BlockContainers = $BlockContainer
            Configuration   = $state.PluginConfiguration
        } -ThrowOnFailure
    }

    $state.Discovery = $true
    $found = foreach ($container in $BlockContainer) {
        $containerSetupFiles = Get-BeforeContainerFile -Container $container -BeforeContainerInit $BeforeContainerInit
        Invoke-ContainerDiscovery -Container $container -Filter $Filter -SessionState $SessionState -BeforeContainerFile $containerSetupFiles
    }

    $steps = $state.Plugin.DiscoveryEnd
    if ($null -ne $steps -and 0 -lt @($steps).Count) {
        Invoke-PluginStep -Plugins $state.Plugin -Step DiscoveryEnd -Context @{
            BlockContainers = $found
            Duration        = $totalDiscoveryDuration.Elapsed
            Configuration   = $state.PluginConfiguration
            Filter          = $Filter
        } -ThrowOnFailure
    }

    if ($PesterPreference.Debug.WriteDebugMessages.Value) {
        Write-PesterDebugMessage -Scope Discovery "Test discovery finished."
    }

    $found
}

function Invoke-PluginStep {
    # [CmdletBinding()]
    param (
        [PSObject[]] $Plugins,
        [Parameter(Mandatory)]
        [ValidateSet('Start', 'DiscoveryStart', 'ContainerDiscoveryStart', 'BlockDiscoveryStart', 'TestDiscoveryStart', 'TestDiscoveryEnd', 'BlockDiscoveryEnd', 'ContainerDiscoveryEnd', 'DiscoveryEnd', 'RunStart', 'ContainerRunStart', 'OneTimeBlockSetupStart', 'EachBlockSetupStart', 'OneTimeTestSetupStart', 'EachTestSetupStart', 'EachTestTeardownEnd', 'OneTimeTestTeardownEnd', 'EachBlockTeardownEnd', 'OneTimeBlockTeardownEnd', 'ContainerRunEnd', 'RunEnd', 'End')]
        [String] $Step,
        $Context = @{ },
        [Switch] $ThrowOnFailure
    )

    # there are actually two ways to invoke plugin steps, this unified cmdlet that allows us to run the steps
    # in isolation, and then another where we are using Invoke-ScriptBlock directly when we need the plugin to run
    # for example as a teardown step of a test.

    # switch-timer framework
    $state.UserCodeStopWatch.Stop()
    $state.FrameworkStopWatch.Start()

    if ($PesterPreference.Debug.WriteDebugMessages.Value) {
        $sw = [Diagnostics.Stopwatch]::StartNew()
    }

    $pluginsWithGivenStep = @(foreach ($p in $Plugins) { if ($null -ne $p.$Step) { $p } })

    if ($null -eq $pluginsWithGivenStep -or 0 -eq @($pluginsWithGivenStep).Count) {
        if ($PesterPreference.Debug.WriteDebugMessages.Value) {
            Write-PesterDebugMessage -Scope PluginCore "No plugins with step $Step were provided"
        }
        return
    }

    # this is end step, we should run all steps no matter if some failed, and we should run them in opposite direction
    # only do this if there is more than 1, to avoid the "expensive" -like check and reverse
    $isEndStep = 1 -lt $pluginsWithGivenStep.Count -and $Step -like "*End"
    if (-not $isEndStep) {
        [Array]::Reverse($pluginsWithGivenStep)
    }

    $err = [Collections.Generic.List[Management.Automation.ErrorRecord]]@()
    $failed = $false
    # the plugins expect -Context and then the actual context in it
    # this was a choice at the start of the project to make it easy to see
    # what is available, not sure if a good choice
    $ctx = @{
        Context = $Context
    }
    $standardOutput =
    foreach ($p in $pluginsWithGivenStep) {
        if ($failed -and -not $isEndStep) {
            if ($PesterPreference.Debug.WriteDebugMessages.Value) {
                Write-PesterDebugMessage -Scope Plugin "Skipping $($p.Name) step $Step because some previous plugin failed"
            }
            continue
        }

        try {
            if ($PesterPreference.Debug.WriteDebugMessages.Value) {
                $stepSw = [Diagnostics.Stopwatch]::StartNew()
                $hasContext = 0 -lt $Context.Count
                $c = if ($hasContext) { $Context | & $script:SafeCommands['Out-String'] }
                Write-PesterDebugMessage -Scope Plugin "Running $($p.Name) step $Step $(if ($hasContext) { "with context: $c" } else { "without any context"})"
            }

            do {
                & $p.$Step @ctx
            } while ($false)

            if ($PesterPreference.Debug.WriteDebugMessages.Value) {
                Write-PesterDebugMessage -Scope Plugin "Success $($p.Name) step $Step in $($stepSw.ElapsedMilliseconds)ms"
            }
        }
        catch {
            $failed = $true
            $err.Add($_)
            if ($PesterPreference.Debug.WriteDebugMessages.Value) {
                Write-PesterDebugMessage -Scope Plugin "Failed $($p.Name) step $Step in $($stepSw.ElapsedMilliseconds)ms" -ErrorRecord $_
            }
        }
    }

    if ($ThrowOnFailure) {
        if ($failed) {
            $r = [Pester.InvocationResult]::Create((-not $failed), $err, $standardOutput)
            Assert-Success $r -Message "Invoking step $step failed"
        }
        else {
            # do nothing, especially don't create or return the result object
        }
    }
    else {
        $r = [Pester.InvocationResult]::Create((-not $failed), $err, $standardOutput)
        return $r
    }
}

function Assert-Success {
    # [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [PSObject[]] $InvocationResult,
        [String] $Message = "Invocation failed"
    )

    $rc = 0
    $anyFailed = $false
    $err = ""
    foreach ($r in $InvocationResult) {
        $rc++
        $ec = 0
        if ($null -ne $r.ErrorRecord -and $r.ErrorRecord.Length -gt 0) {
            $anyFailed = $true
            foreach ($e in $r.ErrorRecord) {
                $err += "$([Environment]::NewLine)Result $rc - Error $((++$ec)):"
                $err += & $SafeCommands["Out-String"] -InputObject $e
                $err += & $SafeCommands["Out-String"] -InputObject $e.ScriptStackTrace
            }
        }
    }

    if ($anyFailed) {
        $Message = $Message + ":$err"
        throw $Message
    }
}

function New-EscapedFlowControlErrorRecord {
    # User code can run `break` or `continue` with a label that matches no enclosing loop,
    # usually a typo. PowerShell raises a flow-control exception (BreakException / ContinueException)
    # that a normal try/catch does not see, and it unwinds past the whole Pester runner and aborts
    # the run with no result (#2669). Invoke-ScriptBlock catches that escape and calls this helper
    # to build a normal terminating error, so the current test or block just fails with a clear
    # message. At that point we cannot recover the label or tell break from continue, so the
    # message names both keywords.
    $message = "A 'break' or 'continue' statement with a label that does not match any enclosing loop escaped from your code. " +
    "This is usually a misspelled or undefined loop label. Left unhandled it silently aborts the whole Pester run with no result (see https://github.com/pester/Pester/issues/2669), so Pester failed this test or block instead."

    $exception = [System.InvalidOperationException]::new($message)
    [Management.Automation.ErrorRecord]::new($exception, 'PesterFlowControlStatementEscaped', [Management.Automation.ErrorCategory]::InvalidOperation, $null)
}

function Invoke-ScriptBlock {
    param(
        [ScriptBlock] $ScriptBlock,
        [ScriptBlock[]] $OuterSetup,
        [ScriptBlock[]] $Setup,
        [ScriptBlock[]] $Teardown,
        [ScriptBlock[]] $OuterTeardown,
        $Context = @{ },
        # define data to be shared in only in the inner scope where e.g eachTestSetup + test run but not
        # in the scope where OneTimeTestSetup runs, on the other hand, plugins want context
        # in all scopes
        [Switch] $ReduceContextToInnerScope,
        # # setup, body and teardown will all run (be-dotsourced into)
        # # the same scope
        # [Switch] $SameScope,
        # will dot-source the wrapper scriptblock instead of invoking it
        # so in combination with the SameScope switch we are effectively
        # running the code in the current scope
        [Switch] $NoNewScope,
        [Switch] $MoveBetweenScopes,
        [ScriptBlock] $OnUserScopeTransition = $null,
        [ScriptBlock] $OnFrameworkScopeTransition = $null,
        $Configuration
    )

    # filter nulls, inlined to avoid overhead of combineNonNull and selectNonNull
    $OuterSetup = if ($null -ne $OuterSetup -and 0 -lt $OuterSetup.Count) {
        foreach ($i in $OuterSetup) {
            if ($null -ne $i) {
                $i
            }
        }
    }

    $Setup = if ($null -ne $Setup -and 0 -lt $Setup.Count) {
        foreach ($i in $Setup) {
            if ($null -ne $i) {
                $i
            }
        }
    }

    $Teardown = if ($null -ne $Teardown -and 0 -lt $Teardown.Count) {
        foreach ($i in $Teardown) {
            if ($null -ne $i) {
                $i
            }
        }
    }

    $OuterTeardown = if ($null -ne $OuterTeardown -and 0 -lt $OuterTeardown.Count) {
        foreach ($i in $OuterTeardown) {
            if ($null -ne $i) {
                $i
            }
        }
    }

    # this is what the code below does
    # . $OuterSetup
    # & {
    #     try {
    #       # import setup to scope
    #       . $Setup
    #       # executed the test code in the same scope
    #       . $ScriptBlock
    #     } finally {
    #       . $Teardown
    #     }
    # }
    # . $OuterTeardown

    $wrapperScriptBlock = {
        # THIS RUNS (MOST OF THE TIME) IN USER SCOPE, BE CAREFUL WHAT YOU PUBLISH AND CONSUME!
        param($______parameters)

        if (-not $______parameters.NoNewScope) {
            # a child runner that will not create a new scope will force itself into the current scope
            # and overwrite our params in the inner scope (denoted by & { below), keep a second reference to it
            # so we can use it for Teardowns and to forward errors that happened after test teardown
            $______parametersForward = $______parameters
        }

        try {
            if ($______parameters.ContextInOuterScope) {
                $______outerSplat = $______parameters.Context
                if ($______parameters.EnableWriteDebug) { &$______parameters.WriteDebug "Setting context variables" }
                foreach ($______current in $______outerSplat.GetEnumerator()) {
                    if ($______parameters.EnableWriteDebug) { &$______parameters.WriteDebug "Setting context variable '$($______current.Key)' with value '$($______current.Value)'" }
                    $ExecutionContext.SessionState.PSVariable.Set($______current.Key, $______current.Value)
                }

                if ($______outerSplat.ContainsKey("_")) {
                    $______outerSplat.Remove("_")
                }

                $______current = $null
            }
            else {
                $______outerSplat = @{ }
            }

            if ($null -ne $______parameters.OuterSetup -and $______parameters.OuterSetup.Length -gt 0) {
                if ($______parameters.EnableWriteDebug) { &$______parameters.WriteDebug "Running outer setups" }
                foreach ($______current in $______parameters.OuterSetup) {
                    if ($______parameters.EnableWriteDebug) { &$______parameters.WriteDebug "Running outer setup { $______current }" }
                    $______parameters.CurrentlyExecutingScriptBlock = $______current
                    . $______current @______outerSplat
                }
                $______current = $null
                $______parameters.OuterSetup = $null
                if ($______parameters.EnableWriteDebug) { &$______parameters.WriteDebug "Done running outer setups" }
            }
            else {
                if ($______parameters.EnableWriteDebug) { &$______parameters.WriteDebug "There are no outer setups" }
            }

            & {
                try {

                    if (-not $______parameters.ContextInOuterScope) {
                        $______innerSplat = $______parameters.Context
                        if ($______parameters.EnableWriteDebug) { &$______parameters.WriteDebug "Setting context variables" }
                        foreach ($______current in $______innerSplat.GetEnumerator()) {
                            if ($______parameters.EnableWriteDebug) { &$______parameters.WriteDebug "Setting context variable '$ ($______current.Key)' with value '$($______current.Value)'" }
                            $ExecutionContext.SessionState.PSVariable.Set($______current.Key, $______current.Value)
                        }

                        if ($______outerSplat.ContainsKey("_")) {
                            $______outerSplat.Remove("_")
                        }

                        $______current = $null
                    }
                    else {
                        $______innerSplat = $______outerSplat
                    }

                    if ($null -ne $______parameters.Setup -and $______parameters.Setup.Length -gt 0) {
                        if ($______parameters.EnableWriteDebug) { &$______parameters.WriteDebug "Running inner setups" }
                        foreach ($______current in $______parameters.Setup) {
                            if ($______parameters.EnableWriteDebug) { &$______parameters.WriteDebug "Running inner setup { $______current }" }
                            $______parameters.CurrentlyExecutingScriptBlock = $______current
                            . $______current @______innerSplat
                        }
                        $______current = $null
                        $______parameters.Setup = $null
                        if ($______parameters.EnableWriteDebug) { &$______parameters.WriteDebug "Done running inner setups" }
                    }
                    else {
                        if ($______parameters.EnableWriteDebug) { &$______parameters.WriteDebug "There are no inner setups" }
                    }

                    if ($null -ne $______parameters.ScriptBlock) {
                        if ($______parameters.EnableWriteDebug) { &$______parameters.WriteDebug "Running scriptblock { $($______parameters.ScriptBlock) }" }
                        $______parameters.CurrentlyExecutingScriptBlock = $______parameters.ScriptBlock
                        . $______parameters.ScriptBlock @______innerSplat

                        if ($______parameters.EnableWriteDebug) { &$______parameters.WriteDebug "Done running scriptblock" }
                    }
                    else {
                        if ($______parameters.EnableWriteDebug) { &$______parameters.WriteDebug "There is no scriptblock to run" }
                    }
                }
                catch {
                    $______parameters.ErrorRecord.Add($_)
                    if ($______parameters.EnableWriteDebug) { &$______parameters.WriteDebug "Fail running setups or scriptblock" -ErrorRecord $_ }
                }
                finally {
                    if ($null -ne $______parameters.Teardown -and $______parameters.Teardown.Length -gt 0) {
                        if ($______parameters.EnableWriteDebug) { &$______parameters.WriteDebug "Running inner teardowns" }
                        if ($______parameters.MoveBetweenScopes) { & $______parameters.SwitchTimerUserCode }
                        foreach ($______current in $______parameters.Teardown) {
                            try {
                                if ($______parameters.EnableWriteDebug) { &$______parameters.WriteDebug "Running inner teardown { $______current }" }
                                $______parameters.CurrentlyExecutingScriptBlock = $______current
                                . $______current @______innerSplat
                                if ($______parameters.EnableWriteDebug) { &$______parameters.WriteDebug "Done running inner teardown" }
                            }
                            catch {
                                $______parameters.ErrorRecord.Add($_)
                                if ($______parameters.EnableWriteDebug) { &$______parameters.WriteDebug "Fail running inner teardown" -ErrorRecord $_ }
                            }
                        }
                        $______current = $null

                        # nulling this variable is important when we run without new scope
                        # then $______parameters.Teardown remains set and EachBlockTeardown
                        # runs twice
                        $______parameters.Teardown = $null
                        if ($______parameters.EnableWriteDebug) { &$______parameters.WriteDebug "Done running inner teardowns" }
                    }
                    else {
                        if ($______parameters.EnableWriteDebug) { &$______parameters.WriteDebug "There are no inner teardowns" }
                    }
                }
            }
        }
        finally {

            if ($null -ne $______parameters.OuterTeardown -and $______parameters.OuterTeardown.Length -gt 0) {
                if ($______parameters.EnableWriteDebug) { &$______parameters.WriteDebug "Running outer teardowns" }
                if ($______parameters.MoveBetweenScopes) { & $______parameters.SwitchTimerUserCode }
                foreach ($______current in $______parameters.OuterTeardown) {
                    try {
                        if ($______parameters.EnableWriteDebug) { &$______parameters.WriteDebug "Running outer teardown { $______current }" }
                        $______parameters.CurrentlyExecutingScriptBlock = $______current
                        . $______current @______outerSplat
                        if ($______parameters.EnableWriteDebug) { &$______parameters.WriteDebug "Done running outer teardown" }
                    }
                    catch {
                        if ($______parameters.EnableWriteDebug) { &$______parameters.WriteDebug "Fail running outer teardown" -ErrorRecord $_ }
                        $______parameters.ErrorRecord.Add($_)
                    }
                }
                $______parameters.OuterTeardown = $null
                $______current = $null
                if ($______parameters.EnableWriteDebug) { &$______parameters.WriteDebug "Done running outer teardowns" }
            }
            else {
                if ($______parameters.EnableWriteDebug) { &$______parameters.WriteDebug "There are no outer teardowns" }
            }

            if ($______parameters.NoNewScope -and $ExecutionContext.SessionState.PSVariable.GetValue('______parametersForward')) {
                $______parameters = $______parametersForward
            }
        }
    }

    if ($MoveBetweenScopes -and $null -ne $ScriptBlock) {
        $SessionStateInternal = $script:ScriptBlockSessionStateInternalProperty.GetValue($ScriptBlock, $null)
        # attach the original session state to the wrapper scriptblock
        # making it invoke in the same scope as $ScriptBlock
        $script:ScriptBlockSessionStateInternalProperty.SetValue($wrapperScriptBlock, $SessionStateInternal, $null)
    }

    $writeDebug = if ($PesterPreference.Debug.WriteDebugMessages.Value) {
        {
            param($Message, [Management.Automation.ErrorRecord] $ErrorRecord)
            Write-PesterDebugMessage -Scope "RuntimeCore" $Message -ErrorRecord $ErrorRecord
        }
    }

    $switchTimerUserCode = if ($MoveBetweenScopes) {
        {
            $state.UserCodeStopWatch.Start()
            $state.FrameworkStopWatch.Stop()
        }
    }

    #$break = $true
    $err = $null
    try {
        $parameters = @{
            ScriptBlock                   = $ScriptBlock
            OuterSetup                    = $OuterSetup
            Setup                         = $Setup
            Teardown                      = $Teardown
            OuterTeardown                 = $OuterTeardown
            CurrentlyExecutingScriptBlock = $null
            ErrorRecord                   = [Collections.Generic.List[Management.Automation.ErrorRecord]]@()
            Context                       = $Context
            ContextInOuterScope           = -not $ReduceContextToInnerScope
            EnableWriteDebug              = $PesterPreference.Debug.WriteDebugMessages.Value
            WriteDebug                    = $writeDebug
            Configuration                 = $Configuration
            NoNewScope                    = $NoNewScope
            MoveBetweenScopes             = $MoveBetweenScopes
            SwitchTimerUserCode           = $switchTimerUserCode
        }

        # here we are moving into the user scope if the provided
        # scriptblock was bound to user scope, so we want to take some actions
        # typically switching between user and framework timer. There are still tiny pieces of
        # framework code running in the scriptblock but we can safely ignore those because they are
        # just logging, so the time difference is miniscule.
        # The code might also run just in framework scope, in that case the callback can remain empty,
        # eg when we are invoking framework setup.
        if ($MoveBetweenScopes) {
            # switch-timer to user scope inlined
            $state.UserCodeStopWatch.Start()
            $state.FrameworkStopWatch.Stop()

            if ($null -ne $OnUserScopeTransition) {
                & $OnUserScopeTransition
            }
        }
        # User code can run `break` or `continue` with a label that matches no enclosing loop,
        # usually a typo. PowerShell raises a flow-control exception (BreakException / ContinueException)
        # that a normal try/catch does not see, and left unhandled it unwinds past the whole Pester
        # runner and aborts the run with no result (#2669).
        #
        # The do/while ($false) below already absorbs a plain, unlabelled break/continue, those just
        # end the scriptblock as before. A labelled break/continue whose label matches no enclosing
        # loop escapes the do/while, and for user code we rethrow it from the finally as a normal
        # terminating error, so the outer catch records it as a failed test or block instead of
        # tearing down the run. Correctly labelled break/continue inside a loop stays in that loop
        # and never reaches here, so it is unaffected. We only guard user code ($MoveBetweenScopes),
        # framework invocations run unchanged.
        $flowControlEscaped = $MoveBetweenScopes
        try {
            do {
                $standardOutput = if ($NoNewScope) {
                    . $wrapperScriptBlock $parameters
                }
                else {
                    & $wrapperScriptBlock $parameters
                }
                # if the code reaches here we did not break
                #$break = $false
            } while ($false)

            # Reached when the wrapper returned normally or a plain unlabelled break/continue
            # was absorbed by the do/while above. A labelled escape skips this assignment.
            $flowControlEscaped = $false
        }
        catch {
            # A real terminating error from user code, which also skips the assignment above. Without
            # clearing the flag here the finally would throw the flow-control error record on top of
            # it and the user would be told their code has a misspelled loop label, whatever it
            # actually threw. A labelled break/continue escape is not catchable, so this only runs
            # for genuine errors.
            $flowControlEscaped = $false
            throw
        }
        finally {
            if ($flowControlEscaped) {
                throw (New-EscapedFlowControlErrorRecord)
            }
        }
    }
    catch {
        $err = $_
    }

    if ($MoveBetweenScopes) {
        # switch-timer to framework scope inlined
        $state.UserCodeStopWatch.Stop()
        $state.FrameworkStopWatch.Start()

        if ($null -ne $OnFrameworkScopeTransition) {
            & $OnFrameworkScopeTransition
        }
    }

    if ($err) {
        $parameters.ErrorRecord.Add($err)
    }

    $r = [Pester.InvocationResult]::Create((0 -eq $parameters.ErrorRecord.Count), $parameters. ErrorRecord, $standardOutput)

    return $r
}

function Switch-Timer {
    param (
        [Parameter(Mandatory)]
        [ValidateSet("Framework", "UserCode")]
        $Scope
    )

    # perf: optimizing away parameter and validate set, and $Scope as int or bool within an if, only brings about 1/3 saving (about 60 ms per 1000 calls)
    # not worth it for the moment
    if ($PesterPreference.Debug.WriteDebugMessages.Value) {
        if ($state.UserCodeStopWatch.IsRunning) {
            Write-PesterDebugMessage -Scope TimingCore "Switching from UserCode to $Scope"
        }

        if ($state.FrameworkStopWatch.IsRunning) {
            Write-PesterDebugMessage -Scope TimingCore "Switching from Framework to $Scope"
        }

        Write-PesterDebugMessage -Scope TimingCore -Message "UserCode total time $($state.UserCodeStopWatch.ElapsedMilliseconds)ms"
        Write-PesterDebugMessage -Scope TimingCore -Message "Framework total time $($state.FrameworkStopWatch.ElapsedMilliseconds)ms"
    }

    switch ($Scope) {
        "Framework" {
            # running in framework code adds time only to the overhead timer
            $state.UserCodeStopWatch.Stop()
            $state.FrameworkStopWatch.Start()
        }
        "UserCode" {
            $state.UserCodeStopWatch.Start()
            $state.FrameworkStopWatch.Stop()
        }
        default { throw [ArgumentException]"" }
    }
}

function Test-HasNoEffectiveTag {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)]
        $Item
    )

    # An item has no effective tag when neither the item itself nor any of its
    # parent blocks has a tag. Tags inherit downwards in Pester (a tag on a block
    # applies to everything inside it), so we walk from the item up to the root
    # block and stop as soon as we find any tag.
    $node = $Item
    while ($null -ne $node -and -not $node.IsRoot) {
        if ($null -ne $node.Tag -and 0 -ne $node.Tag.Count) {
            return $false
        }

        $node = if ('Test' -eq $node.ItemType) { $node.Block } else { $node.Parent }
    }

    return $true
}

function Test-ShouldRun {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)]
        $Item,
        $Filter
    )

    # see https://github.com/pester/Pester/issues/1442 for description of how this filtering works

    $result = @{
        Include  = $false
        Exclude  = $false
        Explicit = $false
    }

    $anyIncludeFilters = $false
    # $fullDottedPath is consumed only by the debug messages and by the FullName filter below,
    # so skip the per-item -join when neither can read it (the common case).
    $fullDottedPath = if ($PesterPreference.Debug.WriteDebugMessages.Value -or ($null -ne $Filter -and $Filter.FullName)) {
        $Item.Path -join "."
    }
    if ($null -eq $Filter) {
        if ($PesterPreference.Debug.WriteDebugMessages.Value) {
            Write-PesterDebugMessage -Scope Filter "($fullDottedPath) $($Item.ItemType) is included, because there is no filters."
        }

        $result.Include = $true
        return $result
    }

    $parent = if ('Test' -eq $Item.ItemType) {
        $Item.Block
    }
    elseif ('Block' -eq $Item.ItemType) {
        # no need to check if we are root, we will not run these rules on Root block
        $Item.Parent
    }

    if ($parent.Exclude) {
        if ($PesterPreference.Debug.WriteDebugMessages.Value) {
            Write-PesterDebugMessage -Scope Filter "($fullDottedPath) $($Item.ItemType) is excluded, because it's parent is excluded."
        }
        $result.Exclude = $true
        return $result
    }

    # item is excluded when any of the exclude tags match
    $tagFilter = $Filter.ExcludeTag
    if ($tagFilter -and 0 -ne $tagFilter.Count) {
        # the special 'None' filter excludes tests that have no tags on themselves
        # or on any of their parent blocks. It only applies to tests (leaf items),
        # so that a tagged test inside an otherwise untagged block is kept.
        if (('Test' -eq $Item.ItemType) -and ($tagFilter -contains 'None') -and (Test-HasNoEffectiveTag -Item $Item)) {
            if ($PesterPreference.Debug.WriteDebugMessages.Value) {
                Write-PesterDebugMessage -Scope Filter "($fullDottedPath) $($Item.ItemType) is excluded, because it has no tags and the exclude tag filter contains 'None'."
            }
            $result.Exclude = $true
            return $result
        }

        foreach ($f in $tagFilter) {
            foreach ($t in $Item.Tag) {
                if ($t -like $f) {
                    if ($PesterPreference.Debug.WriteDebugMessages.Value) {
                        Write-PesterDebugMessage -Scope Filter "($fullDottedPath) $($Item.ItemType) is excluded, because it's tag '$t' matches exclude tag filter '$f'."
                    }
                    $result.Exclude = $true
                    return $result
                }
            }
        }
        if ($PesterPreference.Debug.WriteDebugMessages.Value) {
            Write-PesterDebugMessage -Scope Filter "($fullDottedPath) $($Item.ItemType) did not match the exclude tag filter, moving on to the next filter."
        }
    }

    $excludeLineFilter = $Filter.ExcludeLine
    $lineFilter = $Filter.Line

    # The path:line key is only consumed by the exclude-line and line filters below; building it
    # (a string interpolation plus a regex -replace) on every item when neither filter is set - the
    # common case - is wasted work, so compute it once and only when one of those filters is present.
    $line = if (($excludeLineFilter -and 0 -ne $excludeLineFilter.Count) -or ($lineFilter -and 0 -ne $lineFilter.Count)) {
        "$(if ($Item.ScriptBlock.File) { $Item.ScriptBlock.File } else { $Item.ScriptBlock.Id }):$($Item.StartLine)" -replace '\\', '/'
    }
    if ($excludeLineFilter -and 0 -ne $excludeLineFilter.Count) {
        foreach ($l in $excludeLineFilter -replace '\\', '/') {
            if ($l -eq $line) {
                if ($PesterPreference.Debug.WriteDebugMessages.Value) {
                    Write-PesterDebugMessage -Scope Filter "($fullDottedPath) $($Item.ItemType) is excluded, because its path:line '$line' matches line filter '$excludeLineFilter'."
                }
                $result.Exclude = $true
                $result.Explicit = $true
                return $result
            }
        }
    }

    # - place exclude filters above this line and include below this line

    # use File for saved files or Id for ScriptBlocks without files
    # this filter has the ability to set the test to "explicit" so we can run
    # the test even if it is marked as skipped run this include as first so we figure it out
    # in one place and check if parent was included after this one to short circuit the other
    # filters in case parent already knows that it will run
    # $lineFilter and $line are computed once above, before the exclude-line filter.
    if ($lineFilter -and 0 -ne $lineFilter.Count) {
        $anyIncludeFilters = $true
        foreach ($l in $lineFilter -replace '\\', '/') {
            if ($l -eq $line) {
                if ($PesterPreference.Debug.WriteDebugMessages.Value) {
                    Write-PesterDebugMessage -Scope Filter "($fullDottedPath) $($Item.ItemType) is included, because its path:line '$line' matches line filter '$lineFilter'."
                    Write-PesterDebugMessage -Scope Filter "($fullDottedPath) $($Item.ItemType) is explicitly included, because it matched line filter, and will run even if -Skip is specified on it. Any skipped children will still be skipped."
                }

                $result.Explicit = $true
                $result.Include = $true
                return $result
            }
        }
    }

    if ($parent.Include) {
        if ($PesterPreference.Debug.WriteDebugMessages.Value) {
            Write-PesterDebugMessage -Scope Filter "($fullDottedPath) $($Item.ItemType) is included, because its parent is included."
        }

        $result.Include = $true
        return $result
    }

    # test is included when it has tags and any of the tags match,
    # or when the filter contains the special 'None' value and the test has no
    # tags on itself or on any of its parent blocks
    $tagFilter = $Filter.Tag
    if ($tagFilter -and 0 -ne $tagFilter.Count) {
        $anyIncludeFilters = $true

        # the special 'None' filter includes tests that have no tags on themselves
        # or on any of their parent blocks. It only applies to tests (leaf items),
        # so that an untagged block does not force-include its tagged children.
        if (('Test' -eq $Item.ItemType) -and ($tagFilter -contains 'None') -and (Test-HasNoEffectiveTag -Item $Item)) {
            if ($PesterPreference.Debug.WriteDebugMessages.Value) {
                Write-PesterDebugMessage -Scope Filter "($fullDottedPath) $($Item.ItemType) is included, because it has no tags and the tag filter contains 'None'."
            }
            $result.Include = $true
            return $result
        }

        if ($null -eq $Item.Tag -or 0 -eq $Item.Tag.Count) {
            if ($PesterPreference.Debug.WriteDebugMessages.Value) {
                Write-PesterDebugMessage -Scope Filter "($fullDottedPath) $($Item.ItemType) has no tags, moving to next include filter."
            }
        }
        else {
            foreach ($f in $tagFilter) {
                foreach ($t in $Item.Tag) {
                    if ($t -like $f) {
                        if ($PesterPreference.Debug.WriteDebugMessages.Value) {
                            Write-PesterDebugMessage -Scope Filter "($fullDottedPath) $($Item.ItemType) is included, because it's tag '$t' matches tag filter '$f'."
                        }

                        $result.Include = $true
                        return $result
                    }
                }
            }
        }
    }

    $allPaths = $Filter.FullName
    if ($allPaths -and 0 -ne $allPaths) {
        $anyIncludeFilters = $true
        foreach ($p in $allPaths) {
            if ($fullDottedPath -like $p) {
                $include = $true
                break
            }
        }
        if ($include) {
            if ($PesterPreference.Debug.WriteDebugMessages.Value) {
                Write-PesterDebugMessage -Scope Filter "($fullDottedPath) $($Item.ItemType) is included, because it matches fullname filter '$include'."
            }

            $result.Include = $true
            return $result
        }
        else {
            if ($PesterPreference.Debug.WriteDebugMessages.Value) {
                Write-PesterDebugMessage -Scope Filter "($fullDottedPath) $($Item.ItemType) does not match the dotted path filter, moving to next include filter."
            }
        }
    }

    if ($anyIncludeFilters) {
        if ('Test' -eq $Item.ItemType) {
            if ($PesterPreference.Debug.WriteDebugMessages.Value) {
                Write-PesterDebugMessage -Scope Filter "($fullDottedPath) $($Item.ItemType) did not match any of the include filters, it will not be included in the run."
            }
        }
        elseif ('Block' -eq $Item.ItemType) {
            if ($PesterPreference.Debug.WriteDebugMessages.Value) {
                Write-PesterDebugMessage -Scope Filter "($fullDottedPath) $($Item.ItemType) did not match any of the include filters, but it will still be included in the run, it's children will determine if it will run."
            }
        }
        else {
            throw "Item type $($Item.ItemType) is not supported in filter."
        }
    }
    else {
        if ('Test' -eq $Item.ItemType) {
            if ($PesterPreference.Debug.WriteDebugMessages.Value) {
                Write-PesterDebugMessage -Scope Filter "($fullDottedPath) $($Item.ItemType) will be included in the run, because there were no include filters so all tests are included unless they match exclude rule."
            }

            $result.Include = $true
        } # putting the bool in both to avoid string comparison
        elseif ('Block' -eq $Item.ItemType) {
            if ($PesterPreference.Debug.WriteDebugMessages.Value) {
                Write-PesterDebugMessage -Scope Filter "($fullDottedPath) $($Item.ItemType) will be included in the run, because there were no include filters, and will let its children to determine whether or not it should run."
            }
        }
        else {
            throw "Item type $($Item.ItemType) is not supported in filter."
        }

        return $result
    }

    return $result
}

function Invoke-Test {
    #[CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)]
        [PSObject[]] $BlockContainer,
        [Parameter(Mandatory = $true)]
        [Management.Automation.SessionState] $SessionState,
        $Filter,
        $Plugin,
        $PluginConfiguration,
        $PluginData,
        $Configuration,
        # When set, the global framework steps (DiscoveryStart/DiscoveryEnd/RunStart/RunEnd)
        # are not fired. The parallel orchestrator uses this so the parent fires those
        # global steps once for the whole run while this call handles only the
        # non-parallel containers' per-container/per-test steps.
        [switch] $SkipFrameworkGlobalSteps,
        # Pester.BeforeContainer.ps1 files per container, keyed by container path (empty string for
        # containers that have no path), each list ordered outermost first. Built by
        # Resolve-PesterBeforeContainerMap, because which files apply depends on where the container
        # sits. They are dot-sourced into the container's own scope when it is discovered.
        [System.Collections.IDictionary] $BeforeContainerInit
    )

    # set the incoming value for all the child scopes
    # TODO: revisit this because this will probably act weird as we jump between session states
    $PesterPreference = $Configuration

    # PESTER_BUILD
    if ($null -eq $PesterPreference) {
        $Configuration = $PesterPreference = [PesterConfiguration]::Default
    }
    # end PESTER_BUILD

    # define the state if we don't have it yet, this will happen when we call this function directly
    # but normally the parent invoker (most often Invoke-Pester) will set the state. So we don't want to reset
    # it here.
    if (notDefined_ state) {
        $state = New-PesterState
    }

    $state.Plugin = $Plugin
    # The plugin set cannot change during the run (this is the only assignment to $state.Plugin), so
    # precompute the framework step arrays that Invoke-TestItem and Invoke-Block would otherwise rebuild
    # from it for every test and block via member enumeration. The teardown arrays are stored already
    # reversed - they run in the opposite order to setups - so the per-test [array]::Reverse goes away too.
    $eachTestTeardownEndReversed = @( $Plugin.EachTestTeardownEnd )
    [Array]::Reverse($eachTestTeardownEndReversed)
    $oneTimeTestTeardownEndReversed = @( $Plugin.OneTimeTestTeardownEnd )
    [Array]::Reverse($oneTimeTestTeardownEndReversed)
    $eachBlockTeardownEndReversed = @( $Plugin.EachBlockTeardownEnd )
    [Array]::Reverse($eachBlockTeardownEndReversed)
    $oneTimeBlockTeardownEndReversed = @( $Plugin.OneTimeBlockTeardownEnd )
    [Array]::Reverse($oneTimeBlockTeardownEndReversed)
    $state.PluginSteps = @{
        OneTimeTestSetupStart           = @( $Plugin.OneTimeTestSetupStart )
        EachTestSetupStart              = @( $Plugin.EachTestSetupStart )
        EachTestTeardownEndReversed     = $eachTestTeardownEndReversed
        OneTimeTestTeardownEndReversed  = $oneTimeTestTeardownEndReversed
        OneTimeBlockSetupStart          = @( $Plugin.OneTimeBlockSetupStart )
        EachBlockSetupStart             = @( $Plugin.EachBlockSetupStart )
        EachBlockTeardownEndReversed    = $eachBlockTeardownEndReversed
        OneTimeBlockTeardownEndReversed = $oneTimeBlockTeardownEndReversed
    }
    $state.PluginConfiguration = $PluginConfiguration
    $state.PluginData = $PluginData
    $state.Configuration = $Configuration

    # Shuffled execution order (#2425). The seed is normally resolved once in Invoke-Pester
    # and written back to the configuration so it can be reported and repeated. When Invoke-Test
    # is called directly (e.g. from tests) with Run.Shuffle enabled but no seed, pick one here.
    if ($PesterPreference.Run.Shuffle.Value) {
        $shuffleSeed = $PesterPreference.Run.ShuffleSeed.Value
        if (0 -eq $shuffleSeed) {
            $shuffleSeed = [System.Random]::new().Next(1, [int]::MaxValue)
            $PesterPreference.Run.ShuffleSeed = $shuffleSeed
        }

        $state.ShuffleSeed = $shuffleSeed
        $state.ShuffleRandom = [System.Random]::new($shuffleSeed)
        $state.ShuffleRandomByContainer = [System.Collections.Generic.Dictionary[object, object]]::new()

        # A file or script block can opt out with a '#pester:no-shuffle' comment. Collect those
        # containers so their blocks and tests keep declaration order during discovery post-processing.
        $state.NoShuffleContainers = [System.Collections.Generic.HashSet[object]]::new()
        foreach ($container in $BlockContainer) {
            if (Test-BlockContainerIsNoShuffle -Container $container) {
                $null = $state.NoShuffleContainers.Add($container)
            }
        }

        # Shuffle the order the containers (test files / script blocks) run in. The blocks and
        # tests inside each container are shuffled later, during discovery post-processing.
        if (@($BlockContainer).Count -gt 1) {
            $BlockContainer = Get-ShuffledOrder -Random $state.ShuffleRandom -InputObject $BlockContainer
        }
    }

    # # TODO: this it potentially unreliable, because suppressed errors are written to Error as well. And the errors are captured only from the caller state. So let's use it only as a useful indicator during migration and see how it works in production code.

    # # finding if there were any non-terminating errors during the run, user can clear the array, and the array has fixed size so we can't just try to detect if there is any difference by counts before and after. So I capture the last known error in that state and try to find it in the array after the run
    # $originalErrors = $SessionState.PSVariable.Get("Error").Value
    # $originalLastError = $originalErrors[0]
    # $originalErrorCount = $originalErrors.Count

    if ($PesterPreference.Run.SkipRun.Value) {
        # Discovery-only mode (e.g. populating the VS Code Test Explorer). Run a full
        # batch discovery over all containers and return the discovered tree without
        # executing anything.
        $found = Discover-Test -BlockContainer $BlockContainer -Filter $Filter -SessionState $SessionState -BeforeContainerInit $BeforeContainerInit

        foreach ($f in $found) {
            ConvertTo-DiscoveredBlockContainer -Block $f
        }

        return
    }

    # Interleaved discover -> run. Each container is discovered and then immediately
    # run before moving on to the next one (instead of discovering all containers and
    # only then running them). This is the single run model for both sequential and
    # parallel runs; only the concurrency differs, so the emitted plugin events are
    # identical in both modes. The global Discovery/Run steps still fire exactly once
    # each, but at interleaved times:
    #   DiscoveryStart - once, up front.
    #   per container  - ContainerDiscoveryStart/End then ContainerRunStart/End.
    #   RunStart       - once, right before the first container runs.
    #   DiscoveryEnd   - once, right after the last container finishes discovery (this
    #                    fires late compared to Pester v5, by which time the earlier
    #                    containers have already run).
    #   RunEnd         - once, at the very end.
    $totalDiscoveryDuration = [Diagnostics.Stopwatch]::StartNew()

    $steps = $state.Plugin.DiscoveryStart
    if (-not $SkipFrameworkGlobalSteps -and $null -ne $steps -and 0 -lt @($steps).Count) {
        Invoke-PluginStep -Plugins $state.Plugin -Step DiscoveryStart -Context @{
            BlockContainers = $BlockContainer
            Configuration   = $state.PluginConfiguration
        } -ThrowOnFailure
    }

    $containerCount = @($BlockContainer).Count
    $containerIndex = 0
    $discoveredBlocks = [System.Collections.Generic.List[object]]@()

    $executedContainers = foreach ($container in $BlockContainer) {
        $containerIndex++

        $containerSetupFiles = Get-BeforeContainerFile -Container $container -BeforeContainerInit $BeforeContainerInit

        # --- discover this container ---
        $state.Discovery = $true
        $rootBlock = Invoke-ContainerDiscovery -Container $container -Filter $Filter -SessionState $SessionState -BeforeContainerFile $containerSetupFiles
        $discoveredBlocks.Add($rootBlock)

        if ($containerIndex -eq $containerCount) {
            # the last container just finished discovery, so global discovery is now
            # complete - fire the global DiscoveryEnd once.
            $steps = $state.Plugin.DiscoveryEnd
            if (-not $SkipFrameworkGlobalSteps -and $null -ne $steps -and 0 -lt @($steps).Count) {
                Invoke-PluginStep -Plugins $state.Plugin -Step DiscoveryEnd -Context @{
                    BlockContainers = $discoveredBlocks
                    Duration        = $totalDiscoveryDuration.Elapsed
                    Configuration   = $state.PluginConfiguration
                    Filter          = $Filter
                } -ThrowOnFailure
            }
        }

        if ($containerIndex -eq 1) {
            # about to run the first container - fire the global RunStart once.
            $steps = $state.Plugin.RunStart
            if (-not $SkipFrameworkGlobalSteps -and $null -ne $steps -and 0 -lt @($steps).Count) {
                Invoke-PluginStep -Plugins $state.Plugin -Step RunStart -Context @{
                    Blocks                   = $discoveredBlocks
                    Configuration            = $state.PluginConfiguration
                    Data                     = $state.PluginData
                    WriteDebugMessages       = $PesterPreference.Debug.WriteDebugMessages.Value
                    Write_PesterDebugMessage = if ($PesterPreference.Debug.WriteDebugMessages.Value) { $script:SafeCommands['Write-PesterDebugMessage'] }
                } -ThrowOnFailure
            }
        }

        # --- run this container ---
        $state.Discovery = $false
        Invoke-ContainerRun -RootBlock $rootBlock -SessionState $SessionState
    }

    $steps = $state.Plugin.RunEnd
    if (-not $SkipFrameworkGlobalSteps -and $null -ne $steps -and 0 -lt @($steps).Count) {
        Invoke-PluginStep -Plugins $state.Plugin -Step RunEnd -Context @{
            Blocks                   = $discoveredBlocks
            Configuration            = $state.PluginConfiguration
            Data                     = $state.PluginData
            WriteDebugMessages       = $PesterPreference.Debug.WriteDebugMessages.Value
            Write_PesterDebugMessage = if ($PesterPreference.Debug.WriteDebugMessages.Value) { $script:SafeCommands['Write-PesterDebugMessage'] }
        } -ThrowOnFailure
    }

    $executedContainers
}

function Get-ShuffledOrder {
    # Fisher-Yates shuffle. Returns a new array with the items in a random but
    # deterministic order for a given seeded [System.Random], so a run can be repeated.
    param (
        [Parameter(Mandatory = $true)]
        [System.Random] $Random,
        $InputObject
    )

    $items = [object[]]@($InputObject)
    for ($i = $items.Length - 1; $i -gt 0; $i--) {
        $j = $Random.Next(0, $i + 1)
        if ($i -ne $j) {
            $tmp = $items[$i]
            $items[$i] = $items[$j]
            $items[$j] = $tmp
        }
    }

    # comma to return the array as a single object, preventing pipeline unrolling
    , $items
}

function Get-StableStringHash {
    <#
    .SYNOPSIS
    A non-negative int derived from a string, the same one every time.

    .DESCRIPTION
    String.GetHashCode is randomized per process on .NET Core, so it cannot be used to derive a seed
    that has to come out the same from one run to the next (#3056). The first four bytes of the
    string's SHA-256 are the same on every run, in every process and on every platform. This is not
    used for anything that needs a cryptographic hash, it is used because SHA-256 is specified and
    a rolling multiply-and-mask in PowerShell is not: PowerShell widens an overflowing product to a
    double instead of wrapping it.
    #>
    [OutputType([int])]
    [CmdletBinding()]
    param (
        [Parameter(Mandatory)]
        [AllowEmptyString()]
        [string] $Value
    )

    $sha = [System.Security.Cryptography.SHA256]::Create()
    try {
        $bytes = $sha.ComputeHash([System.Text.Encoding]::UTF8.GetBytes($Value))
    }
    finally {
        $sha.Dispose()
    }

    $hash = ([long] $bytes[0] -shl 24) + ([long] $bytes[1] -shl 16) + ([long] $bytes[2] -shl 8) + [long] $bytes[3]
    [int] ($hash -band 0x7FFFFFFF)
}

function Get-ContainerShuffleKey {
    <#
    .SYNOPSIS
    A name for a container that is the same in every run, so the order of the blocks and tests
    inside it can be derived from it.

    .DESCRIPTION
    The file's name without its folder. Nothing about the path can be used: Run.RepoRoot is resolved
    per run and falls back to the current location when there is no .git above the tests, so the key
    would change with the directory Pester was started from, and a parallel worker is handed
    Run.RepoRoot = '' so a parallel run would disagree with a sequential one. Both are the thing
    #3056 is about, only moved somewhere else.

    Two files with the same name in different folders therefore share a generator. That costs
    nothing: each still shuffles only its own blocks and tests, and each still gets the same order
    from the same seed, which is all the seed promises.

    A script block has no identity beyond where it is written, so it is named by its file's name and
    its first line. Adding a line above it changes its order, and one typed at the console cannot be
    told from any other, which is the best there is for a container with no file.
    #>
    [OutputType([string])]
    [CmdletBinding()]
    param (
        [Parameter(Mandatory)]
        $Container
    )

    if ('ScriptBlock' -eq $Container.Type) {
        $scriptBlock = $Container.Item
        if ($scriptBlock -is [scriptblock] -and -not [string]::IsNullOrWhiteSpace($scriptBlock.File)) {
            return "<ScriptBlock>:$([System.IO.Path]::GetFileName($scriptBlock.File)):$($scriptBlock.StartPosition.StartLine)"
        }

        return '<ScriptBlock>'
    }

    if ('File' -eq $Container.Type) {
        return [System.IO.Path]::GetFileName("$($Container.Item)")
    }

    "$($Container.Name)"
}

function Get-ContainerShuffleRandom {
    <#
    .SYNOPSIS
    The [System.Random] that shuffles the blocks and tests inside one container.

    .DESCRIPTION
    One generator for the whole run was consumed in sequence: the file order first, then each file's
    blocks and tests. A file's order therefore depended on how many values had already been drawn,
    by the file shuffle and by every file shuffled before it, so rerunning one failing file with the
    seed from a full CI run gave a different order and the failure did not have to reproduce. That
    is the workflow the seed exists for (#3056).

    Each container gets its own generator instead, seeded from the run's seed combined with the
    container's own stable name, so its order depends on those two things and nothing else.
    #>
    [OutputType([System.Random])]
    [CmdletBinding()]
    param (
        [Parameter(Mandatory)]
        $State,

        [Parameter(Mandatory)]
        $Container
    )

    if (-not $State.ShuffleRandomByContainer.ContainsKey($Container)) {
        $key = Get-ContainerShuffleKey -Container $Container
        $containerSeed = [int] (($State.ShuffleSeed -bxor (Get-StableStringHash -Value $key)) -band 0x7FFFFFFF)
        $State.ShuffleRandomByContainer[$Container] = [System.Random]::new($containerSeed)
    }

    $State.ShuffleRandomByContainer[$Container]
}

function Test-BlockContainerIsNoShuffle {
    # Returns $true when a container opts out of shuffling (#2425) via a file-level comment directive,
    # parsed similarly to PowerShell's #requires:
    #
    #     #pester:no-shuffle
    #
    # The marker is matched against real comment tokens using the PowerShell tokenizer, so it is
    # recognized only inside comments and never inside strings or here-strings. It may appear anywhere
    # in the file or script block. Blocks and tests in a marked container keep their declaration order.
    [OutputType([bool])]
    param (
        [Parameter(Mandatory = $true)]
        $Container
    )

    $tokens = $null
    $parseErrors = $null

    if ('File' -eq $Container.Type) {
        $null = [System.Management.Automation.Language.Parser]::ParseFile($Container.Item.FullName, [ref] $tokens, [ref] $parseErrors)
    }
    elseif ('ScriptBlock' -eq $Container.Type) {
        $null = [System.Management.Automation.Language.Parser]::ParseInput($Container.Item.ToString(), [ref] $tokens, [ref] $parseErrors)
    }
    else {
        return $false
    }

    foreach ($token in $tokens) {
        if ($token.Kind -eq [System.Management.Automation.Language.TokenKind]::Comment -and
            $token.Text -match '^#\s*pester:no-shuffle\b') {
            return $true
        }
    }

    return $false
}

function PostProcess-DiscoveredBlock {
    param (
        [Parameter(Mandatory = $true)]
        $Block,
        $Filter,
        $BlockContainer,
        [Parameter(Mandatory = $true)]
        $RootBlock
    )

    # pass array of blocks rather than 1 block to cross the function boundary
    # as few times as we can
    foreach ($b in $Block) {
        if ($PesterPreference.Debug.WriteDebugMessages.Value) {
            $path = $b.Path -join "."
        }

        # traverses the block structure after a block was found and
        # link children to their parents, filter blocks and tests to
        # determine which should run, and mark blocks and tests
        # as first or last to know when one time setups & teardowns should run
        $b.IsRoot = $b -eq $RootBlock
        $b.Root = $RootBlock
        $b.BlockContainer = $BlockContainer

        # Shuffle the order of this block's direct children (its child blocks and tests, kept
        # together in .Order) when Run.Shuffle is enabled. This shuffles same-level items only:
        # the Describes in a file, the Describes/Contexts in a Describe, and the Its in a block.
        # We do it here, before First/Last are marked below, and rebuild .Blocks and .Tests to
        # follow the shuffled .Order so the one-time setup/teardown boundaries match the real
        # execution order. Uses this container's own seeded RNG, derived from the run's seed and the
        # container's name, so the order is repeatable whether the file runs alone or with the rest
        # of the suite (#2425, #3056). Containers that opt out with '#pester:no-shuffle' are skipped
        # and keep their declaration order.
        $containerOptedOut = $null -ne $state.NoShuffleContainers -and $state.NoShuffleContainers.Contains($BlockContainer)
        if ($null -ne $state.ShuffleRandom -and -not $containerOptedOut -and $b.Order.Count -gt 1) {
            $containerRandom = Get-ContainerShuffleRandom -State $state -Container $BlockContainer
            $shuffledOrder = Get-ShuffledOrder -Random $containerRandom -InputObject $b.Order
            $b.Order.Clear()
            $b.Blocks.Clear()
            $b.Tests.Clear()
            foreach ($item in $shuffledOrder) {
                $null = $b.Order.Add($item)
                if ('Test' -eq $item.ItemType) {
                    $null = $b.Tests.Add($item)
                }
                else {
                    $null = $b.Blocks.Add($item)
                }
            }
        }

        $tests = $b.Tests

        if ($b.IsRoot) {
            $b.Explicit = $false
            $b.Exclude = $false
            $b.Include = $false
            $b.ShouldRun = $true
        }
        else {
            $shouldRun = (Test-ShouldRun -Item $b -Filter $Filter)
            $b.Explicit = $shouldRun.Explicit

            if (-not $shouldRun.Exclude -and -not $shouldRun.Include) {
                $b.ShouldRun = $true
            }
            elseif ($shouldRun.Include) {
                $b.ShouldRun = $true
            }
            elseif ($shouldRun.Exclude) {
                $b.ShouldRun = $false
            }
            else {
                throw "Unknown combination of include exclude $($shouldRun)"
            }

            $b.Include = $shouldRun.Include -and -not $shouldRun.Exclude
            $b.Exclude = $shouldRun.Exclude
        }

        $parentBlockIsSkipped = (-not $b.IsRoot -and $b.Parent.Skip)

        if ($b.Skip) {
            if ($b.Explicit) {
                if ($PesterPreference.Debug.WriteDebugMessages.Value) {
                    Write-PesterDebugMessage -Scope Skip "($path) Block was marked as skipped, but will not be skipped because it was explicitly requested to run."
                }

                $b.Skip = $false
            }
            else {
                if ($PesterPreference.Debug.WriteDebugMessages.Value) {
                    Write-PesterDebugMessage -Scope Skip "($path) Block is skipped."
                }

                $b.Skip = $true
            }
        }
        elseif ($parentBlockIsSkipped) {
            if ($PesterPreference.Debug.WriteDebugMessages.Value) {
                Write-PesterDebugMessage -Scope Skip "($path) Block is skipped because a parent block was skipped."
            }

            $b.Skip = $true
        }

        $blockShouldRun = $false
        $allTestsSkipped = $true
        if ($tests.Count -gt 0) {
            foreach ($t in $tests) {
                $t.Block = $b

                if ($t.Block.Exclude) {
                    if ($PesterPreference.Debug.WriteDebugMessages.Value) {
                        $path = $t.Path -join "."
                        Write-PesterDebugMessage -Scope Filter "($path) Test is excluded because parent block was excluded."
                    }
                    $t.ShouldRun = $false
                }
                else {
                    # run the exclude filters before checking if the parent is included
                    # otherwise you would include tests that could match the exclude rule
                    $shouldRun = (Test-ShouldRun -Item $t -Filter $Filter)
                    $t.Explicit = $shouldRun.Explicit

                    if ($PesterPreference.Debug.WriteDebugMessages.Value) {
                        $path = $t.Path -join "."
                    }

                    if (-not $shouldRun.Include -and -not $shouldRun.Exclude) {
                        $t.ShouldRun = $false
                    }
                    elseif ($shouldRun.Include) {
                        $t.ShouldRun = $true
                    }
                    elseif ($shouldRun.Exclude) {
                        $t.ShouldRun = $false
                    }
                    else {
                        throw "Unknown combination of ShouldRun $ShouldRun"
                    }
                }

                if ($t.Skip) {
                    if ($t.ShouldRun -and $t.Explicit) {
                        if ($PesterPreference.Debug.WriteDebugMessages.Value) {
                            Write-PesterDebugMessage -Scope Skip "($path) Test was marked as skipped, but will not be skipped because it was explicitly requested to run."
                        }

                        $t.Skip = $false
                    }
                    else {
                        if ($PesterPreference.Debug.WriteDebugMessages.Value) {
                            Write-PesterDebugMessage -Scope Skip "($path) Test is skipped."
                        }

                        $t.Skip = $true
                    }
                }
                elseif ($b.Skip) {
                    if ($t.ShouldRun -and $t.Explicit) {
                        if ($PesterPreference.Debug.WriteDebugMessages.Value) {
                            Write-PesterDebugMessage -Scope Skip "($path) Test was marked as skipped, because its parent was marked as skipped, but will not be skipped because it was explicitly requested to run."
                        }

                        $t.Skip = $false
                    }
                    else {
                        if ($PesterPreference.Debug.WriteDebugMessages.Value) {
                            Write-PesterDebugMessage -Scope Skip "($path) Test is skipped because a parent block was skipped."
                        }

                        $t.Skip = $true
                        $t.Reason = $b.Reason
                    }
                }
            }

            # if we determined that the block should run we can still make it not run if
            # none of it's children will run
            if ($b.ShouldRun) {
                $testsToRun = foreach ($t in $tests) { if ($t.ShouldRun) { $t } }
                if ($testsToRun -and 0 -ne $testsToRun.Count) {
                    $testsToRun[0].First = $true
                    $testsToRun[-1].Last = $true
                    $blockShouldRun = $true
                }

                foreach ($t in $testsToRun) {
                    if (-not $t.Skip) {
                        $allTestsSkipped = $false
                        break
                    }
                }
            }
        }

        $childBlocks = $b.Blocks
        $anyChildBlockShouldRun = $false
        $allChildBlockSkipped = $true
        if ($childBlocks.Count -gt 0) {
            foreach ($cb in $childBlocks) {
                $cb.Parent = $b
            }

            # passing the array as a whole to cross the function boundary as few times as I can
            PostProcess-DiscoveredBlock -Block $childBlocks -Filter $Filter -BlockContainer $BlockContainer -RootBlock $RootBlock

            $childBlocksToRun = foreach ($cb in $childBlocks) { if ($cb.ShouldRun) { $cb } }
            $anyChildBlockShouldRun = $childBlocksToRun -and 0 -ne $childBlocksToRun.Count
            if ($anyChildBlockShouldRun) {
                $childBlocksToRun[0].First = $true
                $childBlocksToRun[-1].Last = $true
            }

            foreach ($cb in $childBlocksToRun) {
                if (-not $cb.Skip) {
                    $allChildBlockSkipped = $false
                    break
                }
            }
        }

        $shouldRunBasedOnChildren = $blockShouldRun -or $anyChildBlockShouldRun
        $shouldSkipBasedOnChildren = $allTestsSkipped -and $allChildBlockSkipped

        if ($b.ShouldRun -and -not $shouldRunBasedOnChildren) {
            if ($PesterPreference.Debug.WriteDebugMessages.Value) {
                Write-PesterDebugMessage -Scope Filter "($($b.Path -join '.')) Block was marked as Should run based on filters, but none of its tests or tests in children blocks were marked as should run. So the block won't run."
            }
        }

        $b.ShouldRun = $shouldRunBasedOnChildren

        if ($b.ShouldRun) {
            if (-not $b.Skip -and $shouldSkipBasedOnChildren) {
                if ($PesterPreference.Debug.WriteDebugMessages.Value) {
                    if ($b.IsRoot) {
                        Write-PesterDebugMessage -Scope Skip "($($b.BlockContainer)) Container will be skipped because all included children are marked as skipped."
                    }
                    else {
                        Write-PesterDebugMessage -Scope Skip "($($b.Path -join '.')) Block will be skipped because all included children are marked as skipped."
                    }
                }
                $b.Skip = $true
            }
            elseif ($b.Skip -and -not $shouldSkipBasedOnChildren) {
                if ($PesterPreference.Debug.WriteDebugMessages.Value) {
                    Write-PesterDebugMessage -Scope Skip "($($b.Path -join '.')) Block was marked as skipped, but one or more children are explicitly requested to be run, so the block itself will not be skipped."
                }
                # This is done to execute setup and teardown before explicitly included tests, e.g. using line filter
                # Remaining children have already inherited block-level Skip earlier in this function as expected
                $b.Skip = $false
            }
        }
    }
}

function PostProcess-ExecutedBlock {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true, ValueFromPipeline = $true)]
        $Block
    )

    # traverses the block structure after a block was executed and
    # and sets the failures correctly so the aggreagatted failures
    # propagate towards the root so if a child test fails it's block
    # aggregated result should be marked as failed

    process {
        foreach ($b in $Block) {
            $thisBlockFailed = -not $b.OwnPassed

            $b.OwnTotalCount = 0
            $b.OwnFailedCount = 0
            $b.OwnPassedCount = 0
            $b.OwnSkippedCount = 0
            $b.OwnInconclusiveCount = 0
            $b.OwnNotRunCount = 0

            $testDuration = [TimeSpan]::Zero

            foreach ($t in $b.Tests) {
                $testDuration += $t.Duration

                $b.OwnTotalCount++
                if (-not $t.ShouldRun) {
                    $b.OwnNotRunCount++
                }
                elseif ($t.ShouldRun -and $t.Inconclusive) {
                    $b.OwnInconclusiveCount++
                }
                elseif ($t.ShouldRun -and $t.Skipped) {
                    $b.OwnSkippedCount++
                }
                elseif (($t.Executed -and -not $t.Passed) -or ($t.ShouldRun -and -not $t.Executed)) {
                    # TODO:  this condition works but needs to be revisited. when the parent fails the test is marked as failed, because it should have run but it did not,and but there is no error in the test result, in such case all tests should probably add error or a flag that indicates that the parent failed, or a log or something, but error is probably the best
                    $b.OwnFailedCount++
                }
                elseif ($t.Executed -and $t.Passed) {
                    $b.OwnPassedCount++
                }
                else {
                    throw "Test '$($t.Name)' is in invalid state. $($t | Format-List -Force * | & $SafeCommands['Out-String'])"
                }
            }

            $anyTestFailed = 0 -lt $b.OwnFailedCount

            $childBlocks = $b.Blocks
            $anyChildBlockFailed = $false
            $aggregatedChildDuration = [TimeSpan]::Zero
            if (none_ $childBlocks) {
                # one thing to consider here is what happens when a block fails, in the current
                # execution model the block can fail when a setup or teardown fails, with failed
                # setup it is easy all the tests in the block are considered failed, with teardown
                # not so much, when all tests pass and the teardown itself fails what should be the result?

                # todo: there are two concepts mixed with the "own", because the duration and the test counts act differently. With the counting we are using own as "the count of the tests in this block", but with duration the "own" means "self", that is how long this block itself has run, without the tests. This information might not be important but this should be cleared up before shipping. Same goes with the relation to failure, ownPassed means that the block itself passed (that is no setup or teardown failed in it), even though the underlying tests might fail.

                $b.OwnDuration = $b.Duration - $testDuration

                $b.Passed = -not ($thisBlockFailed -or $anyTestFailed)

                # we have no child blocks so the own counts are the same as the total counts
                $b.TotalCount = $b.OwnTotalCount
                $b.FailedCount = $b.OwnFailedCount
                $b.PassedCount = $b.OwnPassedCount
                $b.SkippedCount = $b.OwnSkippedCount
                $b.InconclusiveCount = $b.OwnInconclusiveCount
                $b.NotRunCount = $b.OwnNotRunCount
            }
            else {
                # when we have children we first let them process themselves and
                # then we add the results together (the recursion could reach to the parent and add the totals)
                # but that is difficult with the duration, so this way is less error prone
                PostProcess-ExecutedBlock -Block $childBlocks

                foreach ($child in $childBlocks) {
                    # check that no child block failed, the Passed is aggregate failed, so it will be false
                    # when any test fails in the child, or if the block itself fails
                    if ($child.ShouldRun -and -not $child.Passed) {
                        $anyChildBlockFailed = $true
                    }

                    $aggregatedChildDuration += $child.Duration

                    $b.TotalCount += $child.TotalCount
                    $b.PassedCount += $child.PassedCount
                    $b.FailedCount += $child.FailedCount
                    $b.SkippedCount += $child.SkippedCount
                    $b.InconclusiveCount += $child.InconclusiveCount
                    $b.NotRunCount += $child.NotRunCount
                }

                # then we add counts from this block to the counts from the children blocks
                $b.TotalCount += $b.OwnTotalCount
                $b.PassedCount += $b.OwnPassedCount
                $b.FailedCount += $b.OwnFailedCount
                $b.SkippedCount += $b.OwnSkippedCount
                $b.InconclusiveCount += $b.OwnInconclusiveCount
                $b.NotRunCount += $b.OwnNotRunCount

                $b.Passed = -not ($thisBlockFailed -or $anyTestFailed -or $anyChildBlockFailed)
                $b.OwnDuration = $b.Duration - $testDuration - $aggregatedChildDuration
            }
        }
    }
}

function Where-Failed {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true, ValueFromPipeline = $true)]
        $Block
    )

    $Block | View-Flat | & $SafeCommands['Where-Object'] { $_.ShouldRun -and (-not $_.Executed -or -not $_.Passed) }
}

function New-FilterObject {
    [CmdletBinding()]
    param (
        [String[]] $FullName,
        [String[]] $Tag,
        [String[]] $ExcludeTag,
        [String[]] $Line,
        [String[]] $ExcludeLine
    )

    [PSCustomObject] @{
        FullName    = $FullName
        Tag         = $Tag
        ExcludeTag  = $ExcludeTag
        Line        = $Line
        ExcludeLine = $ExcludeLine
    }
}

function New-PluginObject {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)]
        [String] $Name,
        [Hashtable] $Configuration,
        [ScriptBlock] $Start,
        [ScriptBlock] $DiscoveryStart,
        [ScriptBlock] $ContainerDiscoveryStart,
        [ScriptBlock] $BlockDiscoveryStart,
        [ScriptBlock] $TestDiscoveryStart,
        [ScriptBlock] $TestDiscoveryEnd,
        [ScriptBlock] $BlockDiscoveryEnd,
        [ScriptBlock] $ContainerDiscoveryEnd,
        [ScriptBlock] $DiscoveryEnd,
        [ScriptBlock] $RunStart,
        [scriptblock] $ContainerRunStart,
        [ScriptBlock] $OneTimeBlockSetupStart,
        [ScriptBlock] $EachBlockSetupStart,
        [ScriptBlock] $OneTimeTestSetupStart,
        [ScriptBlock] $EachTestSetupStart,
        [ScriptBlock] $EachTestTeardownEnd,
        [ScriptBlock] $OneTimeTestTeardownEnd,
        [ScriptBlock] $EachBlockTeardownEnd,
        [ScriptBlock] $OneTimeBlockTeardownEnd,
        [ScriptBlock] $ContainerRunEnd,
        [ScriptBlock] $RunEnd,
        [ScriptBlock] $End
    )

    [PSCustomObject] @{
        Name                    = $Name
        Configuration           = $Configuration
        Start                   = $Start
        DiscoveryStart          = $DiscoveryStart
        ContainerDiscoveryStart = $ContainerDiscoveryStart
        BlockDiscoveryStart     = $BlockDiscoveryStart
        TestDiscoveryStart      = $TestDiscoveryStart
        TestDiscoveryEnd        = $TestDiscoveryEnd
        BlockDiscoveryEnd       = $BlockDiscoveryEnd
        ContainerDiscoveryEnd   = $ContainerDiscoveryEnd
        DiscoveryEnd            = $DiscoveryEnd
        RunStart                = $RunStart
        ContainerRunStart       = $ContainerRunStart
        OneTimeBlockSetupStart  = $OneTimeBlockSetupStart
        EachBlockSetupStart     = $EachBlockSetupStart
        OneTimeTestSetupStart   = $OneTimeTestSetupStart
        EachTestSetupStart      = $EachTestSetupStart
        EachTestTeardownEnd     = $EachTestTeardownEnd
        OneTimeTestTeardownEnd  = $OneTimeTestTeardownEnd
        EachBlockTeardownEnd    = $EachBlockTeardownEnd
        OneTimeBlockTeardownEnd = $OneTimeBlockTeardownEnd
        ContainerRunEnd         = $ContainerRunEnd
        RunEnd                  = $RunEnd
        End                     = $End
        PSTypeName              = 'Plugin'
    }
}

function Invoke-BlockContainer {
    param (
        [Parameter(Mandatory)]
        $BlockContainer,
        [Parameter(Mandatory = $true)]
        [Management.Automation.SessionState] $SessionState,
        # Pester.BeforeContainer.ps1 files that apply to this container, outermost first.
        [String[]] $BeforeContainerFile = @()
    )

    if ($null -ne $BlockContainer.Data -and 0 -lt $BlockContainer.Data.Count) {
        foreach ($d in $BlockContainer.Data) {
            switch ($BlockContainer.Type) {
                "ScriptBlock" {
                    Invoke-InNewScriptScope -ScriptBlock { foreach ($private:setupFile in $BeforeContainerFile) { . $private:setupFile }; & $BlockContainer.Item @d } -SessionState $SessionState
                }
                "File" { Invoke-File -Path $BlockContainer.Item.PSPath -SessionState $SessionState -Data $d -BeforeContainerFile $BeforeContainerFile }
                default { throw [System.ArgumentOutOfRangeException]"" }
            }
        }
    }
    else {
        switch ($BlockContainer.Type) {
            "ScriptBlock" {
                Invoke-InNewScriptScope -ScriptBlock { foreach ($private:setupFile in $BeforeContainerFile) { . $private:setupFile }; & $BlockContainer.Item } -SessionState $SessionState
            }
            "File" { Invoke-File -Path $BlockContainer.Item.PSPath -SessionState $SessionState -BeforeContainerFile $BeforeContainerFile }
            default { throw [System.ArgumentOutOfRangeException]"" }
        }
    }
}

function New-BlockContainerObject {
    [OutputType([Pester.ContainerInfo])]
    [CmdletBinding()]
    param (
        [Parameter(Mandatory, ParameterSetName = 'ScriptBlock')]
        [ScriptBlock] $ScriptBlock,

        [Parameter(Mandatory, ParameterSetName = 'Path')]
        [String] $Path,

        [Parameter(Mandatory, ParameterSetName = 'File')]
        [System.IO.FileInfo] $File,

        [Parameter(Mandatory, ParameterSetName = 'Container')]
        [Pester.ContainerInfo] $Container,

        $Data
    )

    # Data is null or IDictionary, but all IDictionary does not work with ContainsKey()
    # Contains() requires interface-casting for some types, ex. generic dictionary.
    # Instead we're merging to a controlled data structure to have consistent API internally
    # Also works as a shallow clone to avoid leaking default parameter values between containers with same Data
    $ContainerData = @{ }
    if ($Data -is [System.Collections.IDictionary]) {
        Merge-Hashtable -Destination $ContainerData -Source $Data
    }

    $type, $item = switch ($PSCmdlet.ParameterSetName) {
        'ScriptBlock' { 'ScriptBlock', $ScriptBlock }
        'Path' { 'File', (& $SafeCommands['Get-Item'] $Path) }
        'File' { 'File', $File }
        'Container' { $Container.Type, $Container.Item }
        default { throw [System.ArgumentOutOfRangeException]'' }
    }

    if ($item -is [scriptblock]) {
        Assert-BoundScriptBlockInput -ScriptBlock $item
    }

    $c = [Pester.ContainerInfo]::Create()
    $c.Type = $type
    $c.Item = $item
    $c.Data = $ContainerData
    $c
}

function Invoke-File {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [String]
        $Path,
        [Parameter(Mandatory = $true)]
        [Management.Automation.SessionState] $SessionState,
        [Collections.IDictionary] $Data = @{},
        # Pester.BeforeContainer.ps1 files that apply to this container, outermost first.
        [String[]] $BeforeContainerFile = @()
    )

    $sb = {
        param ($private:p, $private:d, $private:setupFiles)
        # Dot-sourced into the same scope the test file is dot-sourced into, and before it, so the
        # setup behaves as if it were written at the top of the file: code at its top level runs
        # during discovery, and BeforeAll/AfterAll it declares register on this container's root
        # block. The scope goes away with the container, so a folder's setup does not leak sideways
        # into the next container.
        foreach ($private:setupFile in $private:setupFiles) {
            . $private:setupFile
        }
        . $private:p @d
    }

    # set the original session state to the wrapper scriptblock
    # making it invoke in the caller session state
    # TODO: heat this up if we want to keep the first test running accuately
    $SessionStateInternal = $script:SessionStateInternalProperty.GetValue($SessionState, $null)
    $script:ScriptBlockSessionStateInternalProperty.SetValue($sb, $SessionStateInternal, $null)

    & $sb $Path $Data $BeforeContainerFile
}

function New-ParametrizedTest () {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true, Position = 0)]
        [String] $Name,
        [Parameter(Mandatory = $true, Position = 1)]
        [ScriptBlock] $ScriptBlock,
        [int] $StartLine = $MyInvocation.ScriptLineNumber,
        [int] $StartColumn = $MyInvocation.OffsetInLine,
        [String[]] $Tag = @(),
        # do not use [hashtable[]] because that throws away the order if user uses [ordered] hashtable
        [object[]] $Data,
        [Switch] $Skip,
        [String] $Reason
    )

    # using the position of It as Id for the the test so we can join multiple testcases together, this should be unique enough because it only needs to be unique for the current block.
    # TODO: Id is used by NUnit2.5 and 3 testresults to group. A better way to solve this?
    $groupId = "${StartLine}:${StartColumn}"
    foreach ($d in $Data) {
        New-Test -GroupId $groupId -Name $Name -Tag $Tag -ScriptBlock $ScriptBlock -StartLine $StartLine -Data $d -Skip:$Skip -Reason $Reason
    }
}

function Invoke-InNewScriptScope ([ScriptBlock] $ScriptBlock, $SessionState) {
    # running in a script file will push a new script scope up the stack in the provided
    # session state. To do this from a module we need to transport the file invocation into the
    # correct session state, and then invoke the file. We can also pass a script block tied
    # to the current module to invoke internal function in the newly pushed script scope.

    # Invoked as a standalone script file (not Pester.ps1; see Pester.ScriptScope.ps1 for why).
    $Path = "$PSScriptRoot/Pester.ScriptScope.ps1"
    $Data = @{ ScriptBlock = $ScriptBlock }

    $wrapper = {
        param ($private:p, $private:d)
        & $private:p @d
    }

    # set the original session state to the wrapper scriptblock
    $script:SessionStateInternal = $SessionStateInternalProperty.GetValue($SessionState, $null)
    $script:ScriptBlockSessionStateInternalProperty.SetValue($wrapper, $SessionStateInternal, $null)

    # Called, not dot-sourced: dot-sourcing binds $p and $d in the caller's own scope, replacing
    # any $p or $d the caller had. The script file still pushes its new script scope.
    & $wrapper $Path $Data
}

function Add-MissingContainerParameters ($RootBlock, $Container, $CallingFunction) {
    # Adds default values for container parameters not provided by the user.
    # Also adds real parameter name as variable in Run-phase when alias was used, just like normal PowerShell will.

    # Using AST to get parameter-names as $PSCmdLet.MyInvocation.MyCommand only works for advanced functions/scripts/cmdlets.
    # No need to filter on parameter sets OR whether default values are set because Powershell adds all parameters (not aliases) as variables
    # with default value or $null if not specified (probably to avoid error caused by inheritance).
    $Ast = switch ($Container.Type) {
        "ScriptBlock" { $container.Item.Ast }
        "File" {
            $externalScriptInfo = $CallingFunction.SessionState.InvokeCommand.GetCommand($Container.Item.PSPath, [System.Management.Automation.CommandTypes]::ExternalScript)
            $externalScriptInfo.ScriptBlock.Ast
        }
        default { throw [System.ArgumentOutOfRangeException]"" }
    }

    if ($null -ne $Ast -and $null -ne $Ast.ParamBlock -and $Ast.ParamBlock.Parameters.Count -gt 0) {
        $parametersToCheck = foreach ($param in $Ast.ParamBlock.Parameters) { $param.Name.VariablePath.UserPath }

        foreach ($param in $parametersToCheck) {
            $v = $CallingFunction.SessionState.PSVariable.Get($param)
            if ((-not $RootBlock.Data.ContainsKey($param)) -and $v) {
                if ($PesterPreference.Debug.WriteDebugMessages.Value) {
                    Write-PesterDebugMessage -Scope Runtime "Container parameter '$param' is undefined, adding to container Data with default value $(Format-Nicely $v.Value)."
                }
                $RootBlock.Data.Add($param, $v.Value)
            }
        }
    }

    $RootBlock.FrameworkData.MissingParametersProcessed = $true
}

function Assert-BoundScriptBlockInput {
    param(
        [Parameter(Mandatory = $true)]
        [ScriptBlock] $ScriptBlock
    )
    $internalSessionState = $script:ScriptBlockSessionStateInternalProperty.GetValue($ScriptBlock, $null)
    if ($null -eq $internalSessionState) {
        $maxLength = 250
        $prettySb = (Format-Nicely2 $ScriptBlock) -replace '\s{2,}', ' '
        if ($prettySb.Length -gt $maxLength) {
            $prettySb = "$($prettySb.Remove($maxLength))..."
        }

        throw [System.ArgumentException]::new("Unbound scriptblock is not allowed, because it would run inside of Pester session state and produce unexpected results. See https://github.com/pester/Pester/issues/2411 for more details and workarounds. ScriptBlock: '$prettySb'")
    }
}
