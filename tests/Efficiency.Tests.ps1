BeforeAll {
    $script:root = Split-Path $PSScriptRoot
    . "$root/adapters/Clients.ps1"
    . "$root/adapters/Magpie.ps1"
    . "$root/adapters/Efficiency.ps1"
}

Describe 'Cost and capability selection' {
    BeforeEach {
        $script:data = Get-Content "$root/profiles/routes.example.json" -Raw | ConvertFrom-Json -AsHashtable
        $data.expiresUtc = [datetimeoffset]::UtcNow.AddHours(1)
        foreach ($r in $data.routes) {
            $r.authorized = $r.available = $r.verified = $r.pinned = $true
            $r.remainingUsd = 10
        }
        $script:catalog = $data.routes.id
    }
    It 'chooses <tier> for <policy> <task>' -ForEach @(
        @{tier=1;policy='Economy';task='Simple'}
        @{tier=2;policy='Balanced';task='Simple'}
        @{tier=3;policy='Frontier';task='Simple'}
        @{tier=2;policy='Adaptive';task='Complex'}
        @{tier=3;policy='Economy';task='Audit'}
        @{tier=3;policy='Adaptive';task='Unknown'}
        @{tier=3;policy='Adaptive';task='Release'}
        @{tier=3;policy='Economy';task='Refactor'}
    ) {
        (Get-RouteSelection $data $catalog $policy Codex $task 10000 1000 $false $false).Tier | Should -Be $tier
    }
    It 'accounts for retries, cache and escalation' {
        $data.routes[0].upgradeUsd = 2
        $data.routes[1].cacheFraction = 0.5
        $data.routes[1].retryFraction = 0.5
        $choice = Get-RouteSelection $data $catalog Economy Codex Simple 10000 1000 $false $false
        $choice.Tier | Should -Be 2
        [Math]::Round($choice.EstimatedUsd,5) | Should -Be 0.0285
    }
    It 'rejects stale, unauthorized and insufficient routes even when cheap' {
        $data.routes[0].authorized = 'false'
        $data.routes[1].remainingUsd = 0
        $data.routes[2].verified = $false
        { Get-RouteSelection $data $catalog Economy Codex Simple 1000 1000 $false $false } | Should -Throw 'RouteUnavailable'
        $data.expiresUtc = '2020-01-01T00:00:00Z'
        { Get-RouteSelection $data $catalog Economy Codex Simple 1000 1000 $false $false } | Should -Throw 'RouteInventoryExpired'
    }
    It 'requires sufficient context, image and reasoning support in the live catalog' {
        (Get-RouteSelection $data $catalog Adaptive Claude Simple 90000 4096 $true $true).Tier | Should -Be 3
        { Get-RouteSelection $data @('unlisted/model') Adaptive Claude Simple 90000 4096 $true $true } | Should -Throw 'RouteUnavailable'
    }
}

Describe 'Opt-in Claude options' {
    It 'adds only local transient settings and read tools for Review' {
        $start = Get-AgentStartInfo Claude 'test.exe' '' 3425
        Add-ClaudeOption $start Review '' haiku $true $false $true
        $start.ArgumentList | Should -Contain '--disable-slash-commands'
        $start.ArgumentList | Should -Contain '--agents'
        $start.ArgumentList | Should -Contain 'plan'
        $start.ArgumentList | Should -Contain 'high'
        $start.Environment['ENABLE_TOOL_SEARCH'] | Should -Be 'true'
        ($start.ArgumentList[-1] | ConvertFrom-Json).hooks.PreCompact.Count | Should -Be 1
    }
    It 'attaches RTK only to Bash with a quoted executable path' {
        Mock Get-AgentBinary { 'D:\Tools Here\rtk.exe' }
        $start = Get-AgentStartInfo Claude 'test.exe' '' 3425
        Add-ClaudeOption $start Focused low '' $false $true $false
        $hook = ($start.ArgumentList[-1] | ConvertFrom-Json).hooks.PreToolUse[0]
        $hook.matcher | Should -Be 'Bash'
        $hook.hooks[0].command | Should -Be '"D:/Tools Here/rtk.exe" hook claude'
        $start.ArgumentList | Should -Contain 'low'
    }
}

Describe 'CEB v1 paired measurements' {
    It 'builds equal fixtures, rejects missing rows, counts failures and leaves undefined ratios null' {
        $entry = Join-Path $root 'benchmarks/Invoke-Ceb.ps1'
        $dir = Join-Path $TestDrive 'paired'
        $runs = @(& $entry Prepare $dir)
        $runs.Count | Should -Be 14
        { & $entry Report $dir } | Should -Throw
        $suite = Get-Content "$root/benchmarks/tasks.json" -Raw | ConvertFrom-Json
        foreach ($run in $runs) {
            $case = $suite | Where-Object id -EQ $run.task
            $row = @{
                agent=$run.agent; task=$run.task; source=$run.source; suite=$run.suite; arm=$run.arm
                model='fixture'; provider='synthetic'; inputTokens=42; outputTokens=10
                cacheReadTokens=0; cacheWriteTokens=0; costUsd=1; costKind='Estimated'
                seconds=1; retries=0; escalations=0; testsTotal=$case.checks.Count; testsPassed=$case.checks.Count
                success=($run.arm -eq 'Native' -and $run.task -eq 'repair'); evidenceSha256=('a'*64)
            }
            $row | ConvertTo-Json | Set-Content -LiteralPath "$dir/$($run.arm)-$($run.task).metrics.json"
        }
        $summary = @(& $entry Report $dir)
        $summary[0].costPerSuccessUsd | Should -Be 7
        $summary[1].costPerSuccessUsd | Should -BeNullOrEmpty
        (Get-FileHash "$dir/Native-long/events.tsv").Hash | Should -Be (Get-FileHash "$dir/Adaptive-long/events.tsv").Hash
    }
}

Describe 'Installed version probes' {
    It 'waits for a native version command to exit before accepting its version' {
        Get-AgentVersion (Get-Command pwsh -CommandType Application | Select-Object -First 1).Source |
            Should -Be $PSVersionTable.PSVersion.ToString().Split('-')[0]
    }
    It 'rejects an unreadable executable' {
        Get-AgentVersion (Join-Path $TestDrive 'missing.exe') | Should -Be 'Invalid'
    }
}
