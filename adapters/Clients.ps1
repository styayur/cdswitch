function Get-AgentVersion([string]$Path) {
    $info = [Diagnostics.ProcessStartInfo]::new($Path)
    $info.UseShellExecute = $false
    $info.CreateNoWindow = $true
    $info.RedirectStandardOutput = $true
    $info.RedirectStandardError = $true
    $info.ArgumentList.Add('--version')
    $child = $null
    try {
        $child = [Diagnostics.Process]::Start($info)
        $stdout = $child.StandardOutput.ReadToEndAsync()
        $stderr = $child.StandardError.ReadToEndAsync()
        if (!$child.WaitForExit(15000) -or !$stdout.Wait(1000) -or !$stderr.Wait(1000)) { return 'Timeout' }
        if ($child.ExitCode -eq 0 -and $stdout.Result -match '\b\d+\.\d+\.\d+\b') { return $Matches[0] }
        return 'Invalid'
    } catch { return 'Invalid' }
    finally { if ($child) { $child.Dispose() } }
}

function Get-AgentStartInfo([string]$Agent, [string]$Path, [string]$Route, [int]$Port) {
    $start = [Diagnostics.ProcessStartInfo]::new()
    $start.FileName = $Path
    $start.UseShellExecute = $false
    $start.WorkingDirectory = (Get-Location).ProviderPath
    $url = "http://127.0.0.1:$Port"
    if ($Agent -eq 'Codex') {
        [void]$start.Environment.Remove('OPENAI_BASE_URL')
        if ($Route) {
            $start.Environment['CDSWITCH_LOOPBACK'] = 'magpie'
            $provider = 'cdswitch_' + [guid]::NewGuid().ToString('N')
            $table = "{name='Magpie',base_url='$url/v1',wire_api='responses',env_key='CDSWITCH_LOOPBACK'}"
            $options = @('-c',"model_provider='$provider'",'-c',"model_providers.$provider=$table",'-m',$Route)
        } else { $options = @('-c','model_provider="openai"') }
    } else {
        foreach ($key in 'ANTHROPIC_BASE_URL','CLAUDE_CODE_USE_BEDROCK','CLAUDE_CODE_USE_VERTEX','CLAUDE_CODE_USE_FOUNDRY') {
            [void]$start.Environment.Remove($key)
        }
        $options = @()
        if ($Route) {
            foreach ($key in 'ANTHROPIC_AUTH_TOKEN','CLAUDE_CODE_OAUTH_TOKEN','ANTHROPIC_CUSTOM_HEADERS') {
                [void]$start.Environment.Remove($key)
            }
            $start.Environment['ANTHROPIC_BASE_URL'] = $url
            $start.Environment['ANTHROPIC_API_KEY'] = 'magpie'
            $options = @('--model',$Route)
        }
    }
    foreach ($option in $options) { $start.ArgumentList.Add($option) }
    return $start
}

function Invoke-AgentProcess($StartInfo, [int]$Port, [bool]$Routed) {
    if ($Routed) {
        $owner = Get-GatewayOwner $Port
        if ($owner -is [string]) { throw 'GatewayLost' }
    }
    $client = [Diagnostics.Process]::Start($StartInfo)
    $lost = $false
    try {
        while (!$client.WaitForExit(3000)) {
            if ($Routed -and !$lost -and (Get-GatewayOwner $Port) -ne $owner) {
                $lost = $true
                Write-Warning 'Gateway lost. Pause the client and inspect Magpie. No automatic fallback.'
            }
        }
        if ($Routed -and ($lost -or (Get-GatewayOwner $Port) -ne $owner -or (Get-GatewayState $Port).State -ne 'Ready')) { throw 'GatewayLost' }
        return $client.ExitCode
    } finally { $client.Dispose() }
}
