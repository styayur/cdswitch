function Get-RouteSelection {
    param(
        [System.Collections.IDictionary]$Inventory, [string[]]$Catalog, [string]$Policy, [string]$Agent,
        [string]$Task, [long]$ContextTokens, [long]$OutputTokens, [bool]$Image, [bool]$Reasoning
    )
    if ($Inventory.schema -ne 1 -or $Inventory.routes -isnot [array] -or $Inventory.currency -cne 'USD' -or
        [datetimeoffset]$Inventory.expiresUtc -le [datetimeoffset]::UtcNow) { throw 'RouteInventoryExpired' }
    $critical = $Task -in 'Release','Audit','Refactor','HighRisk','Unknown'
    $minimum = if ($critical -or $Policy -eq 'Frontier') { 3 }
        elseif ($Task -eq 'Complex' -or $Policy -eq 'Balanced') { 2 } else { 1 }
    if ($Policy -eq 'Adaptive' -and ($Image -or $Reasoning -or $ContextTokens -gt 64000)) {
        $minimum = [Math]::Max($minimum,2)
    }
    $seen = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    $choices = foreach ($row in $Inventory.routes) {
        if (!(Test-RouteName $row.id) -or !$seen.Add($row.id)) { throw 'RouteInventoryInvalid' }
        if ($row.clients -isnot [array] -or $row.id -cnotin $Catalog -or $Agent -notin $row.clients) { continue }
        if (![object]::Equals($true,$row.authorized) -or ![object]::Equals($true,$row.available) -or ![object]::Equals($true,$row.verified) -or
            ![object]::Equals($true,$row.tools) -or ![object]::Equals($true,$row.pinned) -or
            ($Image -and ![object]::Equals($true,$row.image)) -or ($Reasoning -and ![object]::Equals($true,$row.reasoning))) { continue }
        foreach ($field in 'tier','context','remainingUsd','input','output','cached','cacheFraction','retryFraction','upgradeUsd') {
            if ($row[$field] -isnot [ValueType] -or $row[$field] -is [bool] -or
                ![double]::IsFinite($row[$field]) -or $row[$field] -lt 0) { throw 'RouteInventoryInvalid' }
        }
        if ($row.tier -notin 1,2,3 -or $row.cacheFraction -gt 1 -or $row.retryFraction -gt 1) {
            throw 'RouteInventoryInvalid'
        }
        if ($row.tier -lt $minimum -or $row.context -lt ($ContextTokens + $OutputTokens)) { continue }
        $blended = $row.input * (1 - $row.cacheFraction) + $row.cached * $row.cacheFraction
        $base = ($blended * $ContextTokens + $row.output * $OutputTokens) / 1e6
        $cost = $base * (1 + $row.retryFraction) + $row.upgradeUsd
        if ($row.remainingUsd -lt $cost -or $row.remainingUsd -le 0) { continue }
        [pscustomobject]@{ Model=$row.id; EstimatedUsd=$cost; Tier=$row.tier; Policy=$Policy }
    }
    $choice = $choices | Sort-Object EstimatedUsd,Model | Select-Object -First 1
    if (!$choice) { throw 'RouteUnavailable' }
    return $choice
}

function Add-ClaudeOption {
    param($StartInfo, [string]$Preset, [string]$Effort, [string]$ResearchModel,
        [bool]$CompactHook, [bool]$Rtk, [bool]$DisableSkills)
    $settings = @{ hooks=@{} }
    $options = $StartInfo.ArgumentList
    if ($Preset -ne 'Off') {
        $config = Get-Content -LiteralPath "$PSScriptRoot/../profiles/claude.json" -Raw | ConvertFrom-Json -AsHashtable
        $presetData = $config[$Preset]
        if (!$Effort) { $Effort = $presetData.effort }
        $StartInfo.Environment['ENABLE_TOOL_SEARCH'] = $presetData.toolSearch
        $options.Add('--append-system-prompt')
        $options.Add($presetData.context)
        if ($Preset -eq 'Review') {
            if ($Rtk) { throw 'RouteOptionsConflict' }
            $options.Add('--permission-mode')
            $options.Add('plan')
            $options.Add('--disallowedTools')
            $options.Add('Bash,Edit,Write,NotebookEdit,mcp__*')
        }
    }
    if ($Effort) { $options.Add('--effort'); $options.Add($Effort) }
    if ($DisableSkills) { $options.Add('--disable-slash-commands') }
    if ($ResearchModel) {
        if ($ResearchModel -cnotin 'haiku','sonnet','opus','inherit') { throw 'InvalidModel' }
        $agents = @{ 'cdswitch-reader' = @{
            description='Read-only repository research on request'
            prompt='Return relevant paths and concise findings. Do not modify files.'
            model=$ResearchModel
            tools=@('Read','Grep','Glob')
        }}
        $options.Add('--agents')
        $options.Add(($agents | ConvertTo-Json -Compress -Depth 6))
    }
    if ($CompactHook) {
        $settings.hooks.PreCompact = @(@{ hooks=@(@{
            type='command'; command='echo Preserve decisions, paths, failing tests and outstanding risks.'; timeout=5
        }) })
    }
    if ($Rtk) {
        $rtkPath = Get-AgentBinary rtk
        if (!$rtkPath -or $rtkPath -notmatch '\A[A-Za-z]:[\\/][\w. \\/-]+\.exe\z') { throw 'RtkMissingOrUnsafePath' }
        $settings.hooks.PreToolUse = @(@{ matcher='Bash'; hooks=@(@{
            type='command'; command='"' + $rtkPath.Replace('\','/') + '" hook claude'; timeout=10
        }) })
    }
    if ($settings.hooks.Count) {
        $options.Add('--settings')
        $options.Add(($settings | ConvertTo-Json -Compress -Depth 8))
    }
}
