#requires -Version 7.4
[CmdletBinding()]
param(
    [Parameter(Mandatory)][ValidateSet('Prepare','Report')][string]$Action,
    [Parameter(Mandatory)][string]$Directory,
    [ValidateSet('Economy','Balanced','Frontier','Adaptive')][string]$Policy='Adaptive',
    [ValidateSet('Codex','Claude')][string]$Agent='Codex'
)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
$root = [IO.Path]::GetFullPath($Directory)
$tasks = Get-Content "$PSScriptRoot/tasks.json" -Raw | ConvertFrom-Json
$source = (Get-Content "$PSScriptRoot/source.json" -Raw | ConvertFrom-Json -AsHashtable)
$source['events.tsv'] = (1..6000 | ForEach-Object { "$_`t$(($_ * 31) % 1237)" }) -join "`n"
$sourceDigest = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData(
    [Text.Encoding]::UTF8.GetBytes(($source | ConvertTo-Json -Compress))))
$suite = (Get-FileHash "$PSScriptRoot/tasks.json").Hash
$rows = @()
if ($Action -eq 'Prepare') {
    if (Test-Path -LiteralPath $root) { throw 'Use a fresh run directory.' }
    [void][IO.Directory]::CreateDirectory($root)
}
foreach ($arm in 'Native',$Policy) {
    foreach ($task in $tasks) {
        $run = Join-Path $root "$arm-$($task.id)"
        if ($Action -eq 'Prepare') {
            [void][IO.Directory]::CreateDirectory($run)
            foreach ($name in $source.Keys) { [IO.File]::WriteAllText((Join-Path $run $name),$source[$name]) }
            [ordered]@{ arm=$arm; agent=$Agent; task=$task.id; prompt=$task.prompt; source=$sourceDigest; suite=$suite }
            continue
        }
        $row = Get-Content -LiteralPath "$run.metrics.json" -Raw | ConvertFrom-Json -AsHashtable
        $required = 'arm','agent','task','source','suite','model','provider','inputTokens','outputTokens',
            'cacheReadTokens','cacheWriteTokens','costUsd','costKind','seconds','retries','escalations',
            'testsPassed','testsTotal','success','evidenceSha256'
        if ($row.Count -ne $required.Count -or @($required | Where-Object { !$row.Contains($_) }).Count) {
            throw 'Invalid measurement fields.'
        }
        if ($row.model -isnot [string] -or $row.provider -isnot [string] -or $row.evidenceSha256 -isnot [string] -or
            $row.arm -cne $arm -or $row.agent -cne $Agent -or $row.task -cne $task.id -or
            $row.source -cne $sourceDigest -or $row.suite -cne $suite -or $row.evidenceSha256 -notmatch '^[0-9a-f]{64}$' -or
            $row.success -isnot [bool] -or $row.costKind -cnotin 'Actual','Estimated' -or
            $row.model -notmatch '^[a-z0-9][a-z0-9._/-]{0,79}$' -or $row.provider -notmatch '^[a-z0-9][a-z0-9._-]{0,39}$') {
            throw 'Measurement identity mismatch.'
        }
        foreach ($field in 'inputTokens','outputTokens','cacheReadTokens','cacheWriteTokens','costUsd',
            'seconds','retries','escalations','testsPassed','testsTotal') {
            $value = $row[$field]
            if ($value -isnot [ValueType] -or $value -is [bool] -or ![double]::IsFinite($value) -or
                $value -lt 0 -or ($field -notin 'seconds','costUsd' -and $value -ne [Math]::Floor([double]$value))) {
                throw 'Invalid measurement.'
            }
        }
        if ($row.testsTotal -ne $task.checks.Count -or $row.testsPassed -gt $row.testsTotal -or
            $row.seconds -le 0 -or ($row.success -and $row.testsPassed -ne $row.testsTotal)) { throw 'Invalid acceptance.' }
        $rows += [pscustomobject]$row
    }
}
if ($Action -eq 'Report') {
    if (@($rows.costKind | Sort-Object -Unique).Count -ne 1) { throw 'Separate measured and estimated comparisons.' }
    foreach ($arm in 'Native',$Policy) {
        $samples = @($rows | Where-Object arm -EQ $arm)
        $wins = @($samples | Where-Object success -EQ $true).Count
        $result = [ordered]@{ arm=$arm; agent=$Agent; tasks=$samples.Count; successRate=$wins/$samples.Count
            costKind=$samples[0].costKind }
        foreach ($field in 'inputTokens','outputTokens','cacheReadTokens','cacheWriteTokens','costUsd',
            'seconds','retries','escalations','testsPassed','testsTotal') {
            $result[$field] = ($samples | Measure-Object -Property $field -Sum).Sum
        }
        $result.costPerSuccessUsd = if ($wins) { $result.costUsd/$wins } else { $null }
        $result.testPassRate = $result.testsPassed/$result.testsTotal
        [pscustomobject]$result
    }
}
