BeforeAll {
    $script:project = Split-Path $PSScriptRoot
    . "$project/adapters/Clients.ps1"
    . "$project/adapters/Magpie.ps1"
}

Describe 'Session scoped routing' {
    It 'builds independent native and routed <_> processes' -ForEach @('Claude','Codex') {
        $agent = $_
        $before = $env:ANTHROPIC_BASE_URL
        $route = Get-AgentStartInfo $agent 'test.exe' 'group/code' 3425
        $route.ArgumentList | Should -Contain 'group/code'
        $native = Get-AgentStartInfo $agent 'test.exe' '' 3425
        $native.ArgumentList | Should -Not -Contain 'group/code'
        if ($agent -eq 'Claude') {
            $route.Environment['ANTHROPIC_BASE_URL'] | Should -Be 'http://127.0.0.1:3425'
            $native.Environment.ContainsKey('ANTHROPIC_BASE_URL') | Should -BeFalse
        } else {
            ($route.ArgumentList -join ' ') | Should -Match '/v1'
            $native.ArgumentList | Should -Contain 'model_provider="openai"'
        }
        $env:ANTHROPIC_BASE_URL | Should -Be $before
    }
    It 'refuses unsafe model labels' {
        foreach ($bad in 'sk-test/secret','--command','wrong model','a/b"','a/b&c',"a/b$([char]10)") {
            Test-RouteName $bad | Should -BeFalse
        }
    }
    It 'reports missing Magpie without failing native previews' {
        Mock Get-GatewayOwner { 'Offline' }
        Mock Get-AgentBinary { $null }
        { Invoke-MagpieStart 3425 } | Should -Throw 'MagpieMissing'
        (Get-AgentStartInfo Codex 'test.exe' '' 3425).ArgumentList.Count | Should -Be 2
    }
    It 'refuses a real conflicting listener before HTTP' {
        $server = [Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback,0)
        $server.Start()
        try {
            Mock Get-AgentBinary { 'missing.exe' }
            (Get-GatewayState $server.LocalEndpoint.Port).State | Should -Be 'PortConflict'
            $server.Pending() | Should -BeFalse
        } finally { $server.Stop() }
    }
    It 'reuses Magpie and lists providers and groups separately' {
        Mock Get-GatewayOwner { 42 }
        Mock Get-GatewayCatalog { 'vendor/a','group/dev' }
        Mock Start-Process { throw 'Unexpected launch' }
        $state = Invoke-MagpieStart 3425
        $state.State | Should -Be 'Ready'
        $state.Groups | Should -Contain 'group/dev'
        $state.Providers | Should -Contain 'vendor'
        Should -Invoke Start-Process -Times 0
    }
    It 'detects a gateway exit during discovery' {
        $script:observations = 0
        Mock Get-GatewayOwner { if (++$script:observations -eq 1) { 42 } else { 'Offline' } }
        Mock Get-GatewayCatalog { 'vendor/a' }
        (Get-GatewayState 3425).State | Should -Be 'GatewayChanged'
    }
    It 'classifies <code> with a loopback HTTP fixture' -ForEach @(
        @{code=429;expected='RateLimited'}, @{code=503;expected='Unavailable'},
        @{code=200;expected='InvalidCatalog'}, @{code=0;expected='Timeout'}
    ) {
        $server = [Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback,0)
        $server.Start()
        $reply = [PowerShell]::Create()
        try {
            [void]$reply.AddScript({
                param($listener,$status)
                $connection = $listener.AcceptTcpClient()
                try {
                    if (!$status) { Start-Sleep -Seconds 4; return }
                    $stream = $connection.GetStream()
                    $buffer = [byte[]]::new(4096)
                    [void]$stream.Read($buffer,0,$buffer.Length)
                    $stream.Write([Text.Encoding]::ASCII.GetBytes("HTTP/1.1 $status Result`r`nContent-Length: 2`r`n`r`n{}"))
                } finally { $connection.Dispose() }
            }).AddArgument($server).AddArgument($code)
            $pending = $reply.BeginInvoke()
            Mock Get-GatewayOwner { 42 }
            (Get-GatewayState $server.LocalEndpoint.Port).State | Should -Be $expected
            $reply.EndInvoke($pending)
        } finally { $server.Stop(); $reply.Dispose() }
    }
    It 'rejects corrupted optional tools on install and removal' {
        $file = Join-Path $TestDrive 'sample.exe'
        $dir = Join-Path $TestDrive 'optional tools'
        $manager = Join-Path $project 'scripts/Manage-Tool.ps1'
        Set-Content $file 'fixture'
        $hash = (Get-FileHash $file).Hash
        { & $manager Install magpie $file ('0'*64) $dir } | Should -Throw '*SHA256*'
        & $manager Install magpie $file $hash $dir
        Set-Content "$dir/magpie.exe" 'modified'
        { & $manager Uninstall magpie -Directory $dir } | Should -Throw '*changed*'
        Test-Path "$dir/magpie.exe" | Should -BeTrue
    }
}
