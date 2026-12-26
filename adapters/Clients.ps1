function Get-AgentStartInfo([string]$Agent, [string]$Path, [string]$Route, [int]$Port) {
    $start = [Diagnostics.ProcessStartInfo]::new($Path)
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
    $client = [Diagnostics.Process]::Start($StartInfo)
    $lost = $false
    try {
        while (!$client.WaitForExit(3000)) {
            if ($Routed -and !$lost -and (Get-GatewayOwner $Port) -is [string]) {
                $lost = $true
                Write-Warning 'Gateway lost. Pause the client and inspect Magpie. No automatic fallback.'
            }
        }
        if ($Routed -and ($lost -or (Get-GatewayState $Port).State -ne 'Ready')) { throw 'GatewayLost' }
        return $client.ExitCode
    } finally { $client.Dispose() }
}
