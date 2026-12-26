#requires -Version 7.4
[CmdletBinding()]
param(
    [Parameter(Position=0)]
    [ValidateSet('Menu','Status','CodexNative','CodexRouted','ClaudeNative','ClaudeRouted',
        'DesktopNative','DesktopSaved','Magpie','StartGateway','Diagnose','Recover','Versions')]
    [string]$Mode = 'Menu',
    [ValidateRange(1,65535)][int]$Port = 3425,
    [string]$Model,
    [ValidateSet('Native','Economy','Balanced','Frontier','Adaptive')][string]$Policy,
    [string]$Inventory,
    [ValidateSet('Unknown','Simple','Complex','Release','Audit','Refactor','HighRisk')][string]$Task = 'Unknown',
    [ValidateRange(1,10000000)][int]$ContextTokens = 32000,
    [ValidateRange(1,1000000)][int]$OutputTokens = 4000,
    [switch]$Image, [switch]$Reasoning,
    [ValidateSet('Off','Focused','Review')][string]$Preset = 'Off',
    [ValidateSet('low','medium','high','xhigh','max')][string]$Effort,
    [string]$ResearchModel, [switch]$CompactHook, [switch]$Rtk, [switch]$DisableSkills,
    [string]$Project,
    [string]$UsageDirectory,
    [ValidateSet('Codex','Claude')][string]$UsageAgent = 'Codex',
    [switch]$StartGateway, [switch]$TasksStopped, [switch]$Launch,
    [string]$TransactionId, [switch]$DryRun, [switch]$Json
)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot/adapters/Magpie.ps1"
. "$PSScriptRoot/adapters/Clients.ps1"
. "$PSScriptRoot/adapters/Efficiency.ps1"

function Write-Report($Data) {
    if ($Json) { $Data | ConvertTo-Json -Depth 8 }
    else { $Data | Format-List | Out-Host }
}

function Get-LauncherStatus {
    Import-Module "$PSScriptRoot/CodexModeSwitcher.psd1"
    $info = (Test-CodexEnvironment).Diagnostics
    $gateway = Get-GatewayState $Port
    [ordered]@{
        cdswitch = (Import-PowerShellDataFile "$PSScriptRoot/CodexModeSwitcher.psd1").ModuleVersion
        PowerShell = $PSVersionTable.PSVersion.ToString()
        CodexCLI = [bool](Get-AgentBinary codex)
        ClaudeCode = [bool](Get-AgentBinary claude)
        Desktop = $info.DesktopState
        DesktopProvider = $info.Provider
        DesktopModel = $info.Model
        RtkInstalled = [bool](Get-AgentBinary rtk)
        Magpie = [bool](Get-AgentBinary magpie)
        Gateway = $gateway.State
        Route = 'Native by default'
        Optimizations = 'Off'
        Usage = 'Unknown'
        Cost = 'Unknown'
        ConfigurationLoaded = 'NotVerified'
        Inference = 'NotRun'
        Catalog = $gateway
    }
}

try {
    if ($Mode -eq 'Menu' -and ($Json -or [Console]::IsInputRedirected)) { $Mode = 'Status' }
    if ($Mode -in 'Menu','Status') {
        $status = Get-LauncherStatus
        if ($UsageDirectory) {
            if ($Policy -eq 'Native') { throw 'RouteOptionsConflict' }
            $comparison = if ($Policy) { $Policy } else { 'Adaptive' }
            $usage = @(& "$PSScriptRoot/benchmarks/Invoke-Ceb.ps1" Report $UsageDirectory -Policy $comparison -Agent $UsageAgent)
            $status.Usage = $usage
            $status.Cost = 'CEB pair, USD'
            if ($Mode -eq 'Menu') { $usage | Format-Table arm,agent,inputTokens,outputTokens,costKind,costUsd | Out-Host }
        }
        if ($Mode -eq 'Status') { Write-Report $status; exit 0 }
        Write-Host "cdswitch $($status.cdswitch)   |   PowerShell $($status.PowerShell)" -ForegroundColor Cyan
        Write-Host "Codex CLI $($status.CodexCLI)   Claude Code $($status.ClaudeCode)   Magpie $($status.Magpie) / $($status.Gateway)"
        Write-Host "Desktop $($status.Desktop)   $($status.DesktopProvider) / $($status.DesktopModel)"
        Write-Host "Native by default   |   Optimizations off   |   Cost $($status.Cost)"
        $choices = 'CodexNative','CodexRouted','ClaudeNative','ClaudeRouted','Magpie','Diagnose','Recover','DesktopNative','DesktopSaved','StartGateway','Versions','ClaudeNative','ClaudeNative','CodexRouted'
        Write-Host '1 Codex Native      2 Codex Routed      3 Claude Code Native   4 Claude Code Routed'
        Write-Host '5 Magpie Manager    6 Diagnose          7 Recover              8 Desktop Native'
        Write-Host '9 Desktop Saved    10 Start gateway    11 Versions             0 Exit'
        Write-Host '12 Claude Focused  13 Claude Review    14 Adaptive route'
        $choice = Read-Host 'Choose'
        if ($choice -notmatch '^(?:[1-9]|1[0-4])$') { exit 0 }
        $Mode = $choices[[int]$choice - 1]
        if ($choice -eq '12') { $Preset = 'Focused' }
        if ($choice -eq '13') { $Preset = 'Review' }
        if ($choice -eq '14') {
            $Policy = 'Adaptive'
            $Inventory = Read-Host 'Path to your authorized route inventory'
        }
        if ($Mode -like '*Routed' -and !$Policy) {
            Write-Host ($status.Catalog.Models -join '  ')
            $Model = Read-Host 'Magpie provider/model or group/name'
        }
        if ($Mode -eq 'Recover') { $TransactionId = Read-Host 'Pending transaction ID' }
        if ($Mode -like 'Desktop*') { $Launch = $true }
        if ($Mode -in 'Recover','DesktopNative','DesktopSaved') {
            if ((Read-Host 'All tasks stopped and Desktop closed? Type APPLY to continue') -cne 'APPLY') { exit 0 }
            $TasksStopped = $true
        }
    }
    if ($Mode -in 'DesktopNative','DesktopSaved','Diagnose','Recover') {
        $action = switch ($Mode) { DesktopNative { 'GPT' } DesktopSaved { 'DeepSeek' } default { $Mode } }
        $options = @{NonInteractive=$true; DryRun=$DryRun; Json=$Json; TasksStopped=$TasksStopped}
        if ($Mode -like 'Desktop*') { $options.Launch = $Launch }
        if ($Mode -eq 'Recover') { $options.TransactionId = $TransactionId }
        try { & "$PSScriptRoot/codex-mode.ps1" $action @options }
        catch { if ($Json) { exit 2 }; throw }
        exit 0
    }
    if ($Mode -eq 'Versions') {
        $versions = [ordered]@{}
        foreach ($name in 'codex','claude','magpie','rtk') {
            $binary = Get-AgentBinary $name
            $versions[$name] = if (!$binary) { 'Missing' } elseif ($DryRun) { 'Found' } else {
                Get-AgentVersion $binary
            }
        }
        Write-Report $versions
        exit 0
    }
    if ($Mode -eq 'StartGateway') {
        $gateway = if ($DryRun) { Get-GatewayState $Port } else { Invoke-MagpieStart $Port }
        Write-Report $gateway
        if (!$DryRun -and $gateway.State -ne 'Ready') { exit 3 }
        exit 0
    }
    $agent = $Mode -replace '(Native|Routed)$',''
    $path = Get-AgentBinary $agent
    $routed = $Mode -like '*Routed'
    $optimize = $Preset -ne 'Off' -or $Effort -or $ResearchModel -or $Rtk -or $CompactHook -or $DisableSkills
    if (($optimize -and $agent -ne 'Claude') -or ($ResearchModel -and $routed -and $ResearchModel -cne 'inherit') -or
        ($routed -and $Policy -eq 'Native') -or (!$routed -and $Policy -and $Policy -ne 'Native') -or
        ($Inventory -and (!$Policy -or !$routed)) -or ($routed -and $Model -and $Policy)) { throw 'RouteOptionsConflict' }
    $selection = $null
    if (!$routed -and ($Model -or $StartGateway)) { throw 'RouteOptionsRequireRoutedMode' }
    if ($Json -and !$DryRun) { throw 'InteractiveClientRequiresConsole' }
    if ($routed) {
        if ($Policy -and !$Inventory) { throw 'RouteInventoryRequired' }
        if (!$Policy -and !(Test-RouteName $Model)) { throw 'InvalidModel' }
        $gateway = if ($StartGateway -and !$DryRun -and $path) { Invoke-MagpieStart $Port } else { Get-GatewayState $Port }
        if ($gateway.State -ne 'Ready') { throw "Gateway$($gateway.State)" }
        if ($Policy) {
            $routes = Get-Content -LiteralPath $Inventory -Raw | ConvertFrom-Json -AsHashtable
            $selection = Get-RouteSelection $routes $gateway.Models $Policy $agent $Task $ContextTokens $OutputTokens $Image $Reasoning
            $Model = $selection.Model
        }
        if ($Model -cnotin $gateway.Models) { throw 'ModelNotListed' }
    }
    $report = [ordered]@{ Agent=$agent; Installed=[bool]$path; Mode=$Mode; Model=$Model
        ProcessStarted=$false; ConfigurationLoaded='NotVerified'; Inference='NotRun' }
    $report.Policy = if ($Policy) { $Policy } elseif ($routed) { 'Manual' } else { 'Native' }
    $report.EstimatedUsd = $selection.EstimatedUsd
    $report.Optimizations = [ordered]@{ Preset=$Preset; Effort=$Effort; ResearchModel=$ResearchModel
        CompactHook=[bool]$CompactHook; Rtk=[bool]$Rtk; DisableSkills=[bool]$DisableSkills }
    $start = Get-AgentStartInfo $agent $path $Model $Port
    if ($Project) {
        if (!(Test-Path -LiteralPath $Project -PathType Container)) { throw 'ProjectMissing' }
        $start.WorkingDirectory = (Resolve-Path -LiteralPath $Project).ProviderPath
    }
    if ($optimize) {
        Add-ClaudeOption $start $Preset $Effort $ResearchModel $CompactHook $Rtk $DisableSkills
        $index = $start.ArgumentList.IndexOf('--effort')
        if ($index -ge 0) { $report.Optimizations.Effort = $start.ArgumentList[$index+1] }
    }
    if ($DryRun) { Write-Report $report; exit 0 }
    if (!$path) { throw 'AgentMissing' }
    if ($agent -eq 'Magpie') {
        & $path
        exit $LASTEXITCODE
    }
    if ($selection) { Write-Host "$Policy  $Model  estimated USD $($selection.EstimatedUsd)" }
    $exitCode = Invoke-AgentProcess $start $Port $routed
    $report.ProcessStarted = $true
    $report.Inference = 'NotVerified'
    $report.ExitCode = $exitCode
    Write-Report $report
    exit $exitCode
} catch {
    $reason = $_.Exception.Message
    if ($reason -cnotmatch '^(Gateway[A-Za-z]+|MagpieMissing|InvalidModel|ModelNotListed|AgentMissing|InteractiveClientRequiresConsole|Route[A-Za-z]+|ProjectMissing|RtkMissingOrUnsafePath)$') {
        $reason = 'LaunchFailed'
    }
    Write-Report ([ordered]@{ Mode=$Mode; Error=$reason; ConfigurationLoaded='NotVerified'; Inference='NotVerified' })
    exit 2
}
