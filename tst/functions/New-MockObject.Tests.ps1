Set-StrictMode -Version Latest

Describe 'New-MockObject' {

    It 'instantiates an object from a class with no public constructors' {
        $type = 'Microsoft.PowerShell.Commands.Language'
        New-MockObject -Type $type | Should-HaveType $type
    }

    It 'Add a property to existing object' {
        $o = New-Object -TypeName 'System.Diagnostics.Process'
        $mockObject = New-MockObject -InputObject $o -Properties @{ Id = 123 }

        $mockObject | Should-Be $o
        $mockObject.Id | Should-Be 123
    }

    It 'User scriptblock can use $this to reference to itself' {
        $o = [PSCustomObject]@{
            Name = 'Jakub'
        }

        $mockObject = New-MockObject -InputObject $o -Methods @{ GetName = {
                $this.Name
            }
        }

        $mockObject | Should-Be $o
        $mockObject.Name | Should-BeString 'Jakub'
        $mockObject.GetName() | Should-BeString 'Jakub'
    }

    It 'Default parameter set is Type for backwards compatibility' {
        $type = 'Microsoft.PowerShell.Commands.Language'
        { New-MockObject $type } | Should -Not -Throw
    }

    It 'Mock using type input' {
        New-MockObject -Type ([System.Diagnostics.Process]) | Should-HaveType ([System.Diagnostics.Process])
    }

    if ($PSVersionTable.PSVersion.Major -ge 5) {
        It 'Mock internal classes using type' {
            # Simulate a internal module class like https://github.com/pester/Pester/issues/2564
            $someObj = & {
                class MyInternalClass {
                    MyInternalClass() { }

                    [string] $Name = 'Default'
                    [string] GetName() { return $this.Name }
                }
                $obj = [MyInternalClass]::new()
                $obj.Name = 'Real'
                $obj
            }

            { [MyInternalClass] } | Should-Throw -FullyQualifiedErrorId 'TypeNotFound'
            $mock = New-MockObject -Type $someObj.GetType() -Properties @{ Name = 'Mocked' }
            $mock.GetType().Name | Should-BeString 'MyInternalClass'
            $mock.GetName() | Should-BeString 'Mocked'
        }
    }

    Context 'Methods' {
        It "Adds a method to the object" {
            $o = New-Object -TypeName 'System.Diagnostics.Process'
            $mockObject = New-MockObject -InputObject $o -Methods @{ Kill = { param() "killed" } }

            $mockObject | Should-Be $o
            $mockObject.Kill() | Should-BeString "killed"
        }

        It "Counts history of the invocation" {
            $o = New-Object -TypeName 'System.Diagnostics.Process'
            $mockObject = New-MockObject -InputObject $o -Methods @{ Kill = { param($entireProcessTree) "killed" } }

            $mockObject | Should-Be $o
            $mockObject.Kill() | Should-BeString "killed"
            $mockObject._Kill[-1].Call | Should-Be 1
            $mockObject._Kill[-1].Arguments | Should-BeNull
            $mockObject.Kill($true) | Should-BeString "killed"
            $mockObject._Kill[-1].Call | Should-Be 2
            $mockObject._Kill[-1].Arguments | Should-BeTrue
        }

        It "Adds 2 methods to the object" {
            $mockObject = New-MockObject -Type 'Net.Sockets.TcpClient' -Methods @{
                Connect = { param($Server, $Port)"connect" };
                Close   = { param($Server, $Port)"close" }
            }

            $mockObject.Connect() | Should-BeString "connect"
            $mockObject.Close() | Should-BeString "close"
        }
    }


    Context 'Modifying readonly-properties' {
        # System.Diagnostics.Process.Id is normally read only, using the
        # Properties switch in New-MockObject should allow us to mock these.
        it 'Fails with just a normal mock' {
            $mockedProcess = New-MockObject -Type 'System.Diagnostics.Process'

            { $mockedProcess.Id = 123 } | Should-Throw
        }

        it 'Works when you mock the property' {
            $mockedProcess = New-MockObject -Type 'System.Diagnostics.Process' -Properties @{ Id = 123 }

            $mockedProcess.Id | Should-Be 123
        }

        it 'Should preserve types' {
            $mockedProcess = New-MockObject -Type 'System.Diagnostics.Process' -Properties @{Id = 123 }
            $mockedProcess.Id | Should-HaveType ([int])
        }
    }

    Context 'Properties and Select-Object' {
        # https://github.com/pester/Pester/issues/2393
        It 'Still keeps a top-level property through Select-Object -ExpandProperty' {
            $mockObject = New-MockObject -Type object -Properties @{ Name = 'Value' }

            $mockObject | Select-Object -ExpandProperty Name | Should-Be 'Value'
        }

        It 'Keeps the property of a nested mock when it is expanded with Select-Object -ExpandProperty' {
            $mockObject = New-MockObject -Type object -Properties @{
                Nested = New-MockObject -Type object -Properties @{ Name = 'Value' }
            }

            $mockObject.Nested.Name | Should-Be 'Value'
            $mockObject | Select-Object -ExpandProperty Nested | Select-Object -ExpandProperty Name | Should-Be 'Value'
        }

        It 'Keeps the type and methods of a typed mock that has properties' {
            $mockObject = New-MockObject -Type ([System.Diagnostics.Process]) -Properties @{ Id = 123 } -Methods @{ Kill = { 'killed' } }

            $mockObject | Should-HaveType ([System.Diagnostics.Process])
            $mockObject.Id | Should-Be 123
            $mockObject.Kill() | Should-Be 'killed'
        }

        It 'Keeps the properties of nested mocks in an array when they are expanded' {
            $mockObject = New-MockObject -Type object -Properties @{
                Items = @(
                    New-MockObject -Type object -Properties @{ Name = 'a' }
                    New-MockObject -Type object -Properties @{ Name = 'b' }
                )
            }

            $mockObject | Select-Object -ExpandProperty Items | Select-Object -ExpandProperty Name | Should-BeCollection @('a', 'b')
        }

        It 'Keeps the methods of a nested mock that has no properties when it is expanded' {
            $mockObject = New-MockObject -Type object -Properties @{
                Nested = New-MockObject -Type object -Methods @{ GetName = { 'Value' } }
            }

            ($mockObject | Select-Object -ExpandProperty Nested).GetName() | Should-Be 'Value'
        }

        It 'Fails when a property cannot be added' {
            # Process.Name is an alias property from the type data, which can't be replaced by a note property.
            { New-MockObject -Type ([System.Diagnostics.Process]) -Properties @{ Name = 'n' } } | Should-Throw
        }

        It 'Accepts an empty Properties hashtable' {
            $mockObject = New-MockObject -Type object -Properties @{}

            $mockObject | Should-HaveType ([object])
        }

        It 'Replaces a property that is already defined' {
            $o = [PSCustomObject]@{ Name = 'Original' }
            $mockObject = New-MockObject -InputObject $o -Properties @{ Name = 'Mocked' }

            $mockObject.Name | Should-Be 'Mocked'
            @($mockObject.PSObject.Properties.Where({ $_.Name -eq 'Name' })).Count | Should-Be 1
        }
    }
}
