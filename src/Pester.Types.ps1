function Get-RequiredAssemblyVersion {
    # e.g. "5.1.0.0" -as [version]
    # PowerShell only fills in PrivateData when the module is imported through its manifest.
    # Imported by the root module instead, which is the path Get-Module reports and the path
    # Invoke-InNewProcess re-imports, PrivateData is empty, the checks below compared the loaded
    # version against $null, which is always False, and the whole guard did nothing. Read the
    # manifest next to this file in that case.
    #
    # Only called when there is something to report, so an ordinary import does not read the
    # manifest at all. The read costs about 1 ms against a 400 ms import, and the common case is a
    # fresh session with no other Pester loaded, where neither check below has anything to say.
    $version = $ExecutionContext.SessionState.Module.PrivateData.RequiredAssemblyVersion -as [version]
    if ($null -ne $version) {
        return $version
    }

    # Import-LocalizedData falls back to the base directory when the culture directory does not hold
    # the file, which is the case here.
    $manifestData = $null
    & $SafeCommands['Import-LocalizedData'] -BaseDirectory $PSScriptRoot -FileName 'Pester.psd1' -BindingVariable 'manifestData' -ErrorAction Ignore
    return $manifestData.PrivateData.RequiredAssemblyVersion -as [version]
}

# Check if the type exists, which means we have a conflict because the assembly is already loaded
$configurationType = 'PesterConfiguration' -as [type]
if ($null -ne $configurationType) {
    $loadedVersion = $configurationType.Assembly.GetName().Version
    $minimumVersionRequired = Get-RequiredAssemblyVersion

    # both use just normal version, without prerelease, we can compare them using the normal [Version] type
    if ($loadedVersion -lt $minimumVersionRequired) {
        throw [System.InvalidOperationException]"An incompatible version of the Pester.dll assembly is already loaded. The loaded dll version is $loadedVersion, but at least dll version $minimumVersionRequired is required for this version of Pester to work correctly. This usually happens if you load two versions of Pester into the same PowerShell session, for example after Pester update. To fix this restart your powershell session and load only one version of Pester. It also happens in VSCode if you are developing Pester and load it from a non-standard location. To solve this in VSCode close all *.Tests.ps1 files, to prevent automatic loading of Pester from PSModulePath, and then restart your session."
    }
}

# Pester 4 has no Pester.dll, so the assembly check above has nothing to look at and nothing to
# refuse. Look at the loaded modules as well, because a Pester 4 run that reaches a file using
# Pester 5 syntax, such as BeforeDiscovery, autoloads this version from PSModulePath in the middle
# of the run, and the run then reports zero tests and a corrupted TestGroups stack. See #3103.
$loadedPesterVersions = @(
    foreach ($loadedPesterModule in & $SafeCommands['Get-Module'] -Name 'Pester') {
        if ($loadedPesterModule.Version.Major -lt 5) { $loadedPesterModule.Version }
    }
)
if (0 -lt $loadedPesterVersions.Count) {
    $loadedModuleVersion = $loadedPesterVersions -join ', '
    # The module version is not on the module object yet while this script runs, it still reads 0.0.
    # The major of the required assembly version tracks the module major, so name it from there.
    $requiredAssemblyVersion = Get-RequiredAssemblyVersion
    $thisPester = if ($null -ne $requiredAssemblyVersion) { "Pester $($requiredAssemblyVersion.Major)" } else { 'This version of Pester' }
    throw [System.InvalidOperationException]"$thisPester cannot be loaded side by side with Pester 4 or older, and Pester $loadedModuleVersion is already loaded in this session. This usually happens without anyone importing Pester: a Pester 4 run reaches a test file that calls a Pester 5 command, such as BeforeDiscovery, and PowerShell autoloads this version from PSModulePath in the middle of the run. To fix this restart your powershell session and load only one version of Pester."
}

if ($PSVersionTable.PSVersion.Major -ge 7) {
    $path = "$PSScriptRoot/bin/net8.0/Pester.dll"
    # PESTER_BUILD
    if ((Get-Variable -Name "PESTER_BUILD" -ValueOnly -ErrorAction Ignore)) {
        $path = "$PSScriptRoot/../bin/bin/net8.0/Pester.dll"
    }
    else {
        $path = "$PSScriptRoot/../bin/bin/net8.0/Pester.dll"
    }
    # end PESTER_BUILD
    & $SafeCommands['Add-Type'] -Path $path
}
else {
    $path = "$PSScriptRoot/bin/net462/Pester.dll"
    # PESTER_BUILD
    if ((Get-Variable -Name "PESTER_BUILD" -ValueOnly -ErrorAction Ignore)) {
        $path = "$PSScriptRoot/../bin/bin/net462/Pester.dll"
    }
    else {
        $path = "$PSScriptRoot/../bin/bin/net462/Pester.dll"
    }
    # end PESTER_BUILD
    & $SafeCommands['Add-Type'] -Path $path
}
