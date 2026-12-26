#requires -Version 7.4
[CmdletBinding(SupportsShouldProcess)]
param(
    [Parameter(Mandatory)][ValidateSet('Install','Update','Uninstall')][string]$Action,
    [Parameter(Mandatory)][ValidateSet('magpie','rtk')][string]$Tool,
    [string]$Binary, [string]$Sha256,
    [string]$Directory = "$env:LOCALAPPDATA\Programs\cdswitch-tools"
)
$ErrorActionPreference = 'Stop'
$root = [IO.Path]::GetFullPath($Directory)
$target = Join-Path $root "$Tool.exe"
$receipt = "$target.sha256"
foreach ($item in $root,$target,$receipt) {
    if ((Test-Path -LiteralPath $item) -and ((Get-Item -Force -LiteralPath $item).Attributes -band [IO.FileAttributes]::ReparsePoint)) {
        throw 'Linked tool path refused.'
    }
}
if ($Action -eq 'Install') {
    if ([IO.File]::Exists($target) -or [IO.File]::Exists($receipt)) { throw 'Already present.' }
} elseif (![IO.File]::Exists($receipt) -or (Get-FileHash -LiteralPath $target).Hash -ne [IO.File]::ReadAllText($receipt)) {
    throw 'Unowned or changed binary. Inspect before removal.'
}
if ($Action -eq 'Uninstall') {
    if ($PSCmdlet.ShouldProcess($target,'Remove verified tool')) {
        [IO.File]::Delete($target)
        [IO.File]::Delete($receipt)
    }
    return
}
if ($Sha256 -notmatch '^[a-f0-9]{64}$' -or (Get-FileHash -LiteralPath $Binary).Hash -ne $Sha256) {
    throw 'Supply the independently verified SHA256 of the executable.'
}
if ($PSCmdlet.ShouldProcess($target,$Action)) {
    [void][IO.Directory]::CreateDirectory($root)
    $temp = Join-Path $root ([guid]::NewGuid().ToString('N'))
    try {
        [IO.File]::Copy((Resolve-Path -LiteralPath $Binary).ProviderPath,$temp)
        if ((Get-FileHash -LiteralPath $temp).Hash -ne $Sha256) { throw 'Staging hash mismatch.' }
        [IO.File]::Move($temp,$target,($Action -eq 'Update'))
        [IO.File]::WriteAllText($receipt,$Sha256)
    } finally { if ([IO.File]::Exists($temp)) { [IO.File]::Delete($temp) } }
}
