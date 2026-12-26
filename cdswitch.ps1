#requires -Version 7.4
[CmdletBinding()]
param(
    [Parameter(Position=0)]
    [ValidateSet('Menu','Status','CodexNative','CodexRouted','ClaudeNative','ClaudeRouted',
        'DesktopNative','DesktopSaved','Magpie','StartGateway','Diagnose','Recover','Versions')]
    [string]$Mode = 'Menu',
    [ValidateRange(1,65535)][int]$Port = 3425,
    [string]$Model,
    [switch]$StartGateway, [switch]$TasksStopped, [switch]$Launch,
    [string]$TransactionId, [switch]$DryRun, [switch]$Json
)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot/adapters/Magpie.ps1"
. "$PSScriptRoot/adapters/Clients.ps1"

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
        if ($Mode -eq 'Status') { Write-Report $status; exit 0 }
        Write-Host "cdswitch $($status.cdswitch)   |   PowerShell $($status.PowerShell)" -ForegroundColor Cyan
        Write-Host "Codex CLI $($status.CodexCLI)   Claude Code $($status.ClaudeCode)   Magpie $($status.Magpie) / $($status.Gateway)"
        Write-Host "Desktop $($status.Desktop)   $($status.DesktopProvider) / $($status.DesktopModel)"
        Write-Host 'Native by default   |   Optimizations off   |   Usage and cost unknown'
        $choices = 'CodexNative','CodexRouted','ClaudeNative','ClaudeRouted','Magpie','Diagnose','Recover','DesktopNative','DesktopSaved','StartGateway','Versions'
        Write-Host '1 Codex Native      2 Codex Routed      3 Claude Code Native   4 Claude Code Routed'
        Write-Host '5 Magpie Manager    6 Diagnose          7 Recover              8 Desktop Native'
        Write-Host '9 Desktop Saved    10 Start gateway    11 Versions             0 Exit'
        $choice = Read-Host 'Choose'
        if ($choice -notmatch '^(?:[1-9]|10|11)$') { exit 0 }
        $Mode = $choices[[int]$choice - 1]
        if ($Mode -like '*Routed') {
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
        & "$PSScriptRoot/codex-mode.ps1" $action @options
        exit 0
    }
    if ($Mode -eq 'Versions') {
        $versions = [ordered]@{}
        foreach ($name in 'codex','claude','magpie') {
            $binary = Get-AgentBinary $name
            $versions[$name] = if (!$binary) { 'Missing' } elseif ($DryRun) { 'Found' } else {
                try {
                    $versionText = & $binary --version 2>$null | Select-Object -First 1
                    if ($LASTEXITCODE -eq 0 -and $versionText -match '\b\d+\.\d+\.\d+\b') { $Matches[0] }
                    else { 'Invalid' }
                } catch { 'Invalid' }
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
    if (!$routed -and ($Model -or $StartGateway)) { throw 'RouteOptionsRequireRoutedMode' }
    if ($routed) {
        if (!(Test-RouteName $Model)) { throw 'InvalidModel' }
        $gateway = if ($StartGateway -and !$DryRun -and $path) { Invoke-MagpieStart $Port } else { Get-GatewayState $Port }
        if ($gateway.State -ne 'Ready') { throw "Gateway$($gateway.State)" }
        if ($Model -cnotin $gateway.Models) { throw 'ModelNotListed' }
    }
    $report = [ordered]@{ Agent=$agent; Installed=[bool]$path; Mode=$Mode; Model=$Model
        ProcessStarted=$false; ConfigurationLoaded='NotVerified'; Inference='NotRun' }
    if ($DryRun) { Write-Report $report; exit 0 }
    if (!$path) { throw 'AgentMissing' }
    if ($Json) { throw 'InteractiveClientRequiresConsole' }
    if ($agent -eq 'Magpie') {
        & $path
        exit $LASTEXITCODE
    }
    $start = Get-AgentStartInfo $agent $path $Model $Port
    $exitCode = Invoke-AgentProcess $start $Port $routed
    $report.ProcessStarted = $true
    $report.Inference = 'NotVerified'
    $report.ExitCode = $exitCode
    Write-Report $report
    exit $exitCode
} catch {
    $reason = $_.Exception.Message
    if ($reason -cnotmatch '^(Gateway[A-Za-z]+|MagpieMissing|InvalidModel|ModelNotListed|AgentMissing|InteractiveClientRequiresConsole|RouteOptionsRequireRoutedMode)$') {
        $reason = 'LaunchFailed'
    }
    Write-Report ([ordered]@{ Mode=$Mode; Error=$reason; ConfigurationLoaded='NotVerified'; Inference='NotVerified' })
    exit 2
}
