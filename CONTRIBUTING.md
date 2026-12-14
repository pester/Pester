# Contributing to Pester

Thanks for taking the time to contribute! We welcome and encourage contributions
to this project.

Please read the [contribution introduction](https://pester.dev/docs/contributing/introduction)
for more information.

## Building Pester

Pester is written in Powershell and C#. The C# solution requires .NET
Framework SDKs and Developer Packs in order to compile, see links below
how to install those prior to building.

The first time the repository is cloned, or when the C# code changes, the
assemblies are built by running the following from the root of the
repository:

```powershell
.\build.ps1 -Clean
```

To build the Pester PowerShell module when the PowerShell code is changed
run the following from the root of the repository:

```powershell
.\build.ps1
```

> ✏ You can also build the module into a single file: `.\build.ps1 -Inline`
> This is how the real build is done, but it is hard to debug and change the code because it runs
> from the Pester.psm1 but you need to change it in it's respective file. Use this only when
> necessary.

To use the built module you can run the below from the root of the
repository.

>**NOTE:** If the assemblies have been changed and a previous version of
>the assemblies exist (loaded) in the session, then a new PowerShell session
>must be started for the new assemblies to be loaded again.

```powershell
Import-Module .\bin\Pester.psd1 -Force
```

To get more information for the parameters that can be used, run the following:

```powershell
Get-Help ./build.ps1 -Detailed
```

## How the source is organized

The module is written as many files in `src/` and shipped as one. `build.ps1 -Inline` merges
every source file into a single `bin/Pester.psm1`, and that merged file is what is published.
The files in `src/` are grouped by what they do, for example `src/functions/assert/String/`
or `src/functions/TestResults.NUnit3.ps1`. Some hold a single function, others hold a whole
area of the code.

There are no `Public` and `Private` folders. `FunctionsToExport` in `src/Pester.psd1` is
written by hand and grouped by topic, so the public surface is defined there and not by the
folder a file sits in.

The order of the files matters, because some of them run code at the top level and not only
define functions. The `$script` list in `build.ps1` names the files whose order matters and
picks up the rest by folder, so a new file in `src/functions/` is merged without changing the
list. `src/functions/Pester.SafeCommands.ps1` is named first, because it defines
`$script:SafeCommands` and the top-level code in nearly every other file calls through it.
`src/Main.ps1` defines `Add-ShouldOperator` and `src/Pester.State.ps1` defines
`$script:AssertionOperators`, so both are named before the files in `src/functions/assertions/`,
which call `Add-ShouldOperator` at the top level to register themselves. `src/Module.ps1` is
last, because it exports the module members. Add a file to the list by name when it has to run
at a particular point, and leave it to the folder when it only defines functions.

A few files declare their own prerequisites in a `# PESTER_BUILD` block at the top, for example
`src/Pester.Runtime.ps1` and `src/Format.ps1`. The block is left out when the module is built,
and it runs when the file is dot-sourced on its own, which is how the P tests load the runtime
without importing the whole module. Keep it current when you add a dependency on another file.
The help for `build.ps1` describes this block and the opposite form, which runs only in the
built module.

## Required Software

Pester has a C# Solution which requires .NET Framework SDKs and Developer Packs in order to compile. The targeted frameworks can be found in `src\csharp\Pester\Pester.csproj`.

### Install .NET 8.0 SDK

[Download Link](https://dotnet.microsoft.com/en-us/download/dotnet/8.0)

## Running Tests

Pester uses two types of tests:

1. P tests (`*.ts.ps1`) written in the P module. These are used for unit testing the runtime itself and running acceptance tests for Pester
2. Pester tests (`*.tests.ps1`) for all functions in the module.

In Powershell, use `test.ps1`. The scripts runs a build and imports required helper-functions like `InPesterModuleScope` before starting.

Afterwards, each test can be run individually using Invoke-Pester.

Test.ps1 and optionally -skipPTests to skip the .ts.ps1 files.

## test.ps1

test.ps1 can be run locally with the following parameters:

```powershell
.\test.ps1 -File <filename>
```

To skip P tests:

```powershell
.\test.ps1 -File <filename> -SkipPTests
```

To get more information for the parameters that can be used, run the following:

```powershell
Get-Help ./test.ps1 -Detailed
```

## Continuous Integration

CI runs on GitHub Actions. `.github/workflows/ci.yml` builds the module once and then runs the test matrix: PS7 and PS5.1, on Windows, Linux (Ubuntu) and MacOS. `.github/workflows/test-report.yml` renders the test results afterwards, so they also show up for pull requests from forks.

Releasing still runs on Azure DevOps (`azure-pipelines-publish.yml`), because it needs the code signing and publishing credentials.

## Documentation

Documentation is available in the repo, the [Pester wiki](https://github.com/pester/Pester/wiki), and at <https://pester.dev>

Documentation is written in Markdown. Comment-based Documentation and parts of the documentation web site are generated using Docusaurus Powershell.

Multi-line examples added to comments should use fenced code.

<https://docusaurus-powershell.netlify.app/docs/faq/multi-line-examples>
