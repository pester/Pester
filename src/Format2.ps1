# Default recursion budget for formatting. A depth of 10 is never useful in an assertion message and
# is well below PowerShell's own call-depth limit, so it is fixed here rather than exposed as a
# configuration. MaxDepth counts *down* as we recurse; formatting stops once it reaches 0.
$maximumFormatDepth = 10

# How long the value's own string form may be before it is dropped in favour of the type name. The
# string form goes into a test name or an assertion message, both of which are read line by line, so
# a value that overrides ToString with something long is worse than its type. The types this is for
# return far less: 5 characters for a Version, 21 for a Uri, 33 for a Process. (#3102)
$script:maximumToStringLength = 100

# Types that are too big, slow, or self-referential to expand in full, matched by base type so a single
# entry covers every subtype. For these Get-DisplayProperty2 returns a short list of representative
# properties, so Format-Nicely2 renders a compact summary (e.g. 'FunctionInfo{Name=Invoke-Pester}')
# instead of walking the whole object. Ordered from the most concrete type to the least concrete.
$script:representativePropertyByBaseType = @(
    # A CommandInfo (function, cmdlet, alias, external script, ...) expands into an enormous, deeply
    # nested tree that looks like a hang (#2865); its Name is the one useful thing to show.
    @{ Type = [System.Management.Automation.CommandInfo]; Property = @('Name') }
)

function Format-Collection2 ($Value, [switch]$Pretty, [int]$MaxDepth = $maximumFormatDepth) {
    $length = 0
    $o = foreach ($v in $Value) {
        $formatted = Format-Nicely2 -Value $v -Pretty:$Pretty -MaxDepth ($MaxDepth - 1)
        $length += $formatted.Length + 1 # 1 is for the separator
        $formatted
    }

    # An item that is already multi-line has to go on its own line whatever the total length, or its
    # newlines land in the middle of the one-line form: '@(@{<newline>    a=1;<newline>}, ...)'.
    $multiLineItem = $false
    foreach ($formatted in $o) {
        if ($formatted -like "*`n*") {
            $multiLineItem = $true
            break
        }
    }

    $prettyLimit = 50
    if ($Pretty -and ($multiLineItem -or ($length + 3) -gt $prettyLimit)) {
        # 3 is for the '@()'
        # Indent each item's own line breaks as well, so nested collections and
        # objects are shown at increasing depth instead of all at one level.
        $indented = foreach ($formatted in $o) { $formatted -replace "`n", "`n    " }
        "@(`n    $($indented -join ",`n    ")`n)"
    }
    else {
        "@($($o -join ', '))"
    }
}

function Format-Object2 ($Value, $Property, [switch]$Pretty, [int]$MaxDepth = $maximumFormatDepth) {
    if ($null -eq $Property) {
        $Property = foreach ($p in $Value.PSObject.Properties) { $p.Name }
    }
    $orderedProperty = foreach ($p in $Property | & $SafeCommands['Sort-Object']) {
        # force the values to be strings for powershell v2
        "$p"
    }

    $valueType = Get-ShortType $Value
    $items = foreach ($p in $orderedProperty) {
        $v = ([PSObject]$Value.$p)
        $f = Format-Nicely2 -Value $v -Pretty:$Pretty -MaxDepth ($MaxDepth - 1)
        "$p=$f"
    }

    if (0 -eq $Property.Length ) {
        $o = "$valueType{}"
    }
    elseif ($Pretty) {
        # Indent each item's own line breaks as well, so nested objects are shown at
        # increasing depth instead of all at one level.
        $indented = foreach ($i in $items) { $i -replace "`n", "`n    " }
        $o = "$valueType{`n    $($indented -join ";`n    ");`n}"
    }
    else {
        $o = "$valueType{$($items -join '; ')}"
    }

    $o
}

function Format-String2 ($Value) {
    # Use .Length instead of '' -eq $Value because PowerShell's -eq operator
    # considers some control characters (NUL, BEL, BS, ESC) equal to empty string.
    if ($null -eq $Value -or $Value.Length -eq 0) {
        return '<empty>'
    }

    # Escape ASCII control characters (0x00..0x1F) to the Unicode "Control
    # Pictures" block (U+2400..U+241F) so they remain visible in error messages.
    # See https://github.com/pester/Pester/issues/2561. Hot loop lives in C#
    # (Pester.Formatter) for speed.
    "'" + [Pester.Formatter]::EscapeControlChars($Value) + "'"
}

function Format-Null2 {
    '$null'
}

function Format-Boolean2 ($Value) {
    '$' + $Value.ToString().ToLower()
}

function Format-ScriptBlock2 ($Value) {
    '{' + $Value + '}'
}

function Format-Number2 ($Value) {
    [string]$Value
}

function Format-Hashtable2 ($Value, [switch]$Pretty, [int]$MaxDepth = $maximumFormatDepth) {
    Format-KeyValue2 -Value $Value -Head '@{' -Tail '}' -Pretty:$Pretty -MaxDepth $MaxDepth
}

function Format-Dictionary2 ($Value, [switch]$Pretty, [int]$MaxDepth = $maximumFormatDepth) {
    Format-KeyValue2 -Value $Value -Head 'Dictionary{' -Tail '}' -Pretty:$Pretty -MaxDepth $MaxDepth
}

function Format-KeyValue2 ($Value, [string]$Head, [string]$Tail, [switch]$Pretty, [int]$MaxDepth = $maximumFormatDepth) {
    # A hashtable and a dictionary print the same, only the head differs. Both honour -Pretty the
    # way Format-Object2 does: without it a nested hashtable came out on one long line while the
    # same data as an object was indented, which made the same failure much harder to read (#3055).
    # PSBase and the indexer, because a hashtable resolves its own keys before its members: for
    # @{ Keys = 'k' }, $Value.Keys is the string 'k' and $Value.$key reads the key named 'k'.
    $entries = @(foreach ($key in $Value.PSBase.Keys | & $SafeCommands['Sort-Object']) {
            $formattedValue = Format-Nicely2 -Value $Value[$key] -Pretty:$Pretty -MaxDepth ($MaxDepth - 1)
            "$key=$formattedValue"
        })

    if (0 -eq $entries.Count) {
        return $Head + $Tail
    }

    if ($Pretty) {
        # Indent each entry's own line breaks as well, so nested hashtables are shown at
        # increasing depth instead of all at one level.
        $indented = foreach ($entry in $entries) { $entry -replace "`n", "`n    " }
        return "$Head`n    $($indented -join ";`n    ");`n$Tail"
    }

    $Head + ($entries -join '; ') + $Tail
}

function Format-Nicely2 ($Value, [switch]$Pretty, [int]$MaxDepth = $maximumFormatDepth) {
    if ($null -eq $Value) {
        return Format-Null2 -Value $Value
    }

    if ($Value -is [bool]) {
        return Format-Boolean2 -Value $Value
    }

    if ($Value -is [string]) {
        return Format-String2 -Value $Value
    }

    if ($value -is [type]) {
        return Format-Type2 -Value $Value
    }

    if ((Is-IntegralNumber -Value $Value) -or (Is-DecimalNumber -Value $Value)) {
        return Format-Number2 -Value $Value
    }

    if (Is-ScriptBlock -Value $Value) {
        return Format-ScriptBlock2 -Value $Value
    }

    # Budget exhausted. Deeply nested or self-referential values (e.g. SMO stubs or DirectoryInfo,
    # whose Parent/Root point back up the tree) would otherwise recurse until PowerShell throws
    # "The script failed due to call depth overflow" (#2828, #2474). Once the budget runs out stop
    # expanding and just print the value's type, which cannot recurse further. Scalars above are
    # always fully formatted; only the container/object branches below recurse, so the guard sits in
    # front of them.
    if ($MaxDepth -le 0) {
        return Format-CollapsedValue2 -Value $Value
    }

    if (Is-Collection -Value $Value) {
        return Format-Collection2 -Value $Value -Pretty:$Pretty -MaxDepth $MaxDepth
    }

    if (Is-Value -Value $Value) {
        return $Value
    }

    if (Is-Hashtable -Value $Value) {
        return Format-Hashtable2 -Value $Value -Pretty:$Pretty -MaxDepth $MaxDepth
    }

    if (Is-Dictionary -Value $Value) {
        return Format-Dictionary2 -Value $Value -Pretty:$Pretty -MaxDepth $MaxDepth
    }

    if ((Is-DataTable -Value $Value) -or (Is-DataRow -Value $Value)) {
        return Format-DataTable2 -Value $Value -Pretty:$Pretty
    }

    # Some types are too big, slow or self-referential to expand in full (e.g. CommandInfo fans out into
    # a huge, deeply nested tree that is so slow to format it looks like a hang, #2865). For those the
    # registry returns a short list of representative properties, so we render a compact summary like
    # 'FunctionInfo{Name=Invoke-Pester}' that adds real information (the name) rather than a giant dump.
    # This is bounded and cannot explode, so it is used at any depth and in both detailed assertion
    # messages and shallow callers such as test-name templates.
    $displayProperty = Get-DisplayProperty2 $Value.GetType()
    if ($null -ne $displayProperty) {
        return Format-Object2 -Value $Value -Property $displayProperty -Pretty:$Pretty -MaxDepth $MaxDepth
    }

    # Any other object is expanded property by property. Unlike scalars and containers such an object
    # needs a whole extra level of budget to expand: with only one level left it collapses to just its
    # type. That keeps detailed assertion messages (which start with the full budget) while letting
    # shallow callers such as test-name templates render an unknown complex object as little text like
    # '[SomeType]' instead of walking a giant, slow property tree.
    if ($MaxDepth -le 1) {
        return Format-CollapsedValue2 -Value $Value
    }

    Format-Object2 -Value $Value -Pretty:$Pretty -MaxDepth $MaxDepth
}

function Format-NicelyForTemplate ($Value) {
    # Used to render a <> template value into an expanded test or block name (#2744). Everything
    # goes through Format-Nicely2 so $null, booleans, arrays and hashtables read nicely (e.g.
    # '$null', '@(1, 2, 3)', "@{Name='x'}") instead of PowerShell's bare interpolation. A top-level
    # string is passed through unquoted though, so the common '<user.name>' case stays clean ('Jakub'
    # rather than "'Jakub'"). Nested strings still get their quotes from Format-Nicely2.
    if ($Value -is [string]) {
        return $Value
    }

    # Test/block names should stay short, so use a shallow budget (#2865). Scalars, a single level of
    # arrays and hashtables still render nicely (e.g. '@(1, 2, 3)', "@{Name='x'}"). A registered type
    # renders its compact representative summary (e.g. a CommandInfo referenced whole via '<cmd>'
    # instead of '<cmd.Name>' becomes 'FunctionInfo{Name=Invoke-Pester}'), and any other complex object
    # collapses to just its type like '[SomeType]' instead of expanding into an enormous, slow property
    # dump. Either way the result is little text and hints the author to reference a specific property.
    Format-Nicely2 -Value $Value -MaxDepth 1
}

function Get-DisplayProperty2 ([Type]$Type) {
    # rename to Get-DisplayProperty?

    <# Some objects are simply too big, slow, or self-referential to show all of their properties, so we
    keep a small registry of representative properties to show instead. This both keeps assertion
    messages readable and stops complex objects that are referenced whole in a test-name template from
    expanding into an enormous, slow property dump (#2865, #2474). To tame a new type, add one entry.

    maybe the default info from Get-FormatData could be utilized here somehow so we show only stuff that
    would normally show in format-table view, leveraging the work the PS team already did. #>

    # Exact type -> representative properties. Fast, and does not affect subtypes.
    $propertyMap = @{
        'System.Diagnostics.Process'  = 'Id', 'Name'
        # DirectoryInfo and FileInfo have circular references (Root, Directory) that cause infinite recursion
        'System.IO.DirectoryInfo'     = 'Name', 'FullName'
        # No Length. It is what the file holds right now, so a test name built from a FileInfo
        # changed whenever the file did, and a name that is not stable across runs cannot be matched
        # to the same test's earlier results (#3102).
        'System.IO.FileInfo'          = 'Name', 'FullName'
    }

    $exact = $propertyMap[$Type.FullName]
    if ($null -ne $exact) {
        return $exact
    }

    # Base type -> representative properties, matched by assignability so a single entry covers every
    # subtype (e.g. CommandInfo covers FunctionInfo, CmdletInfo, AliasInfo, ExternalScriptInfo, ...).
    # Ordered from the most concrete type to the least concrete; the first assignable entry wins.
    foreach ($entry in $script:representativePropertyByBaseType) {
        if ($entry.Type.IsAssignableFrom($Type)) {
            return $entry.Property
        }
    }
}

function Format-CollapsedValue2 ($Value) {
    # The recursion budget is used up, so this value cannot be expanded property by property. Print
    # what the value says about itself rather than its bare type name: [version]'1.2.3' reads as
    # '1.2.3', which is what the author of a test name wrote and what Pester 5 printed, while
    # '[version]' is the same string for every version and makes three data-driven tests share one
    # name (#3102).
    $ownText = Get-ShortToString2 -Value $Value
    if ($null -ne $ownText) {
        return $ownText
    }

    Get-ShortType2 -Value $Value
}

function Get-ShortToString2 ($Value) {
    # The value's own string form, when there is one worth printing: short, on one line, and not just
    # the type name again. $null when there is not, and the caller prints the type instead.
    $type = $Value.GetType()

    # A ToString that comes from Object or ValueType only prints the type name, which the caller
    # already prints in a nicer form. This is also what keeps a hashtable, an array or a List out:
    # none of them has a string form of its own.
    $toString = $type.GetMethod('ToString', [Type]::EmptyTypes)
    if ($null -eq $toString -or [object] -eq $toString.DeclaringType -or [System.ValueType] -eq $toString.DeclaringType) {
        return $null
    }

    # PowerShell's own conversion, not the ToString method found above. PSCustomObject declares
    # ToString and returns an empty string from it, while the conversion gives '@{A=1; B=two}'. For
    # every other type here the two are the same.
    $text = $null
    try {
        $text = "$Value"
    }
    catch {
        return $null
    }

    if ([string]::IsNullOrWhiteSpace($text) -or $script:maximumToStringLength -lt $text.Length) {
        return $null
    }

    if (0 -le $text.IndexOf("`n") -or 0 -le $text.IndexOf("`r")) {
        return $null
    }

    if ($text -eq $type.FullName -or $text -eq $type.Name) {
        return $null
    }

    $text
}

function Get-ShortType2 ($Value) {
    if ($null -ne $value) {
        Format-Type2 $Value.GetType()
    }
    else {
        Format-Type2 $null
    }
}

function Format-Type2 ([Type]$Value) {
    if ($null -eq $Value) {
        return '[null]'
    }

    $type = [string]$Value

    $typeFormatted = $type `
        -replace "^System\." `
        -replace "^Management\.Automation\.PSCustomObject$", "PSObject" `
        -replace "^PSCustomObject$", "PSObject"

    "[$($typeFormatted)]"
}

function Format-DataTable2 ($Value) {
    return "$Value"
}

