function Get-AgentBinary([string]$Name) {
    $names = switch ($Name) {
        'magpie' { 'magpie.exe','magpie-cli.exe','magpie-cli-windows-amd64.exe','magpie-cli-windows-arm64.exe' }
        default { "$Name.exe" }
    }
    $paths = @()
    if ($env:LOCALAPPDATA) {
        $paths += "$env:LOCALAPPDATA\Programs\cdswitch-tools"
        $paths += "$env:LOCALAPPDATA\Programs\magpie"
    }
    $paths += "$HOME\.local\bin"
    foreach ($dir in $paths) {
        foreach ($file in $names) {
            $candidate = Join-Path $dir $file
            if ([IO.File]::Exists($candidate)) { return $candidate }
        }
    }
    $command = Get-Command -Name $names -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($command) { return $command.Source }
}

function Get-GatewayOwner([int]$Port) {
    $listeners = [Net.NetworkInformation.IPGlobalProperties]::GetIPGlobalProperties().GetActiveTcpListeners()
    if (!($listeners | Where-Object Port -EQ $Port)) { return 'Offline' }
    try {
        $listener = @(Get-NetTCPConnection -LocalPort $Port -State Listen -ErrorAction Stop |
            Where-Object LocalAddress -In '127.0.0.1','0.0.0.0','::')
        if ($listener.Count -ne 1 -or $listener[0].LocalAddress -ne '127.0.0.1') { return 'PortConflict' }
        $ownerPath = (Get-Process -Id $listener[0].OwningProcess -ErrorAction Stop).Path
        if (!$ownerPath -or $ownerPath -ne (Get-AgentBinary magpie)) { return 'PortConflict' }
        return $listener[0].OwningProcess
    } catch { return 'OwnerUnknown' }
}

function Get-GatewayCatalog([int]$Port) {
    $handler = [Net.Http.HttpClientHandler]::new()
    $handler.AllowAutoRedirect = $false
    $handler.UseProxy = $false
    $client = [Net.Http.HttpClient]::new($handler)
    $client.Timeout = [TimeSpan]::FromSeconds(3)
    $client.MaxResponseContentBufferSize = 4MB
    try {
        $response = $client.GetAsync("http://127.0.0.1:$Port/v1/models").GetAwaiter().GetResult()
        if ([int]$response.StatusCode -eq 429) { throw 'RateLimited' }
        if (!$response.IsSuccessStatusCode) { throw 'Unavailable' }
        $catalog = $response.Content.ReadAsStringAsync().GetAwaiter().GetResult() | ConvertFrom-Json -AsHashtable
        if ($catalog.object -cne 'list' -or $catalog.data -isnot [array]) { throw 'InvalidCatalog' }
        foreach ($row in $catalog.data) {
            if (Test-RouteName $row.id) { [string]$row.id }
        }
    } finally { $client.Dispose() }
}

function Test-RouteName([string]$Name) {
    return $Name -cmatch '\A[A-Za-z0-9][A-Za-z0-9_.-]{0,63}/[A-Za-z0-9][A-Za-z0-9_./:+-]{0,150}\z' -and
        $Name -notmatch 'sk-|gh[pousr]_|bearer|token=|api[_-]?key'
}

function Get-GatewayState([int]$Port) {
    $owner = Get-GatewayOwner $Port
    $result = [ordered]@{ State = $owner; Port = $Port; Models = @(); Providers = @(); Groups = @() }
    if ($owner -is [string]) { return $result }
    try {
        $models = @(Get-GatewayCatalog $Port)
        if ($owner -ne (Get-GatewayOwner $Port)) { throw 'GatewayChanged' }
        $result.State = 'Ready'
        $result.Models = $models
        $result.Groups = @($models | Where-Object { $_ -clike 'group/*' })
        $result.Providers = @($models | ForEach-Object { $_.Split('/')[0] } | Where-Object { $_ -cne 'group' } | Sort-Object -Unique)
    } catch [OperationCanceledException] { $result.State = 'Timeout' }
    catch {
        $result.State = if ($_.Exception.Message -in 'RateLimited','Unavailable','GatewayChanged','InvalidCatalog') {
            $_.Exception.Message
        } else { 'ProbeFailed' }
    }
    return $result
}

function Invoke-MagpieStart([int]$Port) {
    $state = Get-GatewayState $Port
    if ($state.State -ne 'Offline') { return $state }
    $path = Get-AgentBinary magpie
    if (!$path) { throw 'MagpieMissing' }
    # Serve uses the port configured in Magpie. Never write its settings.
    $process = Start-Process -FilePath $path -ArgumentList 'serve' -PassThru -WindowStyle Hidden
    for ($i = 0; $i -lt 25; $i++) {
        Start-Sleep -Milliseconds 300
        $state = Get-GatewayState $Port
        if ($state.State -ne 'Offline') { return $state }
        if ($process.HasExited) { throw 'GatewayExited' }
    }
    throw 'GatewayStartTimeout'
}
