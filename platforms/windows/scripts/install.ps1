param([string]$Source='', [switch]$NoPath)
$ErrorActionPreference='Stop'
if (!$Source) {
    $Source=Join-Path $PSScriptRoot '../../../bin'
    if (!(Test-Path -LiteralPath $Source)) { $Source=Join-Path $PSScriptRoot '../../../target/release' }
}
$Source=(Resolve-Path -LiteralPath $Source).Path
foreach ($name in 'rustboard.exe','rustboardd.exe') {
    if (!(Test-Path -LiteralPath (Join-Path $Source $name))) { throw "Missing $name" }
}
$base=Join-Path $env:LOCALAPPDATA 'Rustboard'
$bin=Join-Path $base 'bin'
New-Item -ItemType Directory -Path $bin -Force | Out-Null
$sid=[Security.Principal.WindowsIdentity]::GetCurrent().User.Value
& icacls.exe $base /inheritance:r /grant:r "*${sid}:(OI)(CI)F" | Out-Null
if ($LASTEXITCODE) { throw 'Cannot protect installation directory' }
$cli=Join-Path $bin 'rustboard.exe'
$agent=Join-Path $bin 'rustboardd.exe'
$running=Get-Process rustboardd -ErrorAction SilentlyContinue | Where-Object { $_.Path -eq $agent }
$stage=New-Item -ItemType Directory -Path (Join-Path $bin ([guid]::NewGuid().ToString()))
try {
    foreach ($name in 'rustboardd.exe','rustboard.exe') {
        Copy-Item -LiteralPath (Join-Path $Source $name) -Destination $stage.FullName
    }
    if ($running) {
        & $cli stop
        if ($LASTEXITCODE) {throw 'Could not stop Rustboard for upgrade'}
    }
    try {
        foreach ($target in $agent,$cli) {
            $new=Join-Path $stage.FullName ([IO.Path]::GetFileName($target))
            if (Test-Path -LiteralPath $target) {
                [IO.File]::Replace($new, $target, "$new.old")
            } else {
                [IO.File]::Move($new, $target)
            }
        }
    } catch {
        $backup=Join-Path $stage.FullName 'rustboardd.exe.old'
        if (Test-Path -LiteralPath $backup) {
            Copy-Item -LiteralPath $backup -Destination $agent -Force
        }
        throw
    } finally {
        if ($running) {
            & $cli start
            if ($LASTEXITCODE) {throw 'Could not restart Rustboard after upgrade'}
        }
    }
} finally {
    foreach ($name in 'rustboardd.exe','rustboard.exe','rustboardd.exe.old','rustboard.exe.old') {
        Remove-Item -LiteralPath (Join-Path $stage.FullName $name) -Force -ErrorAction SilentlyContinue
    }
    Remove-Item -LiteralPath $stage.FullName
}
if (!$NoPath) { & (Join-Path $PSScriptRoot 'path.ps1') -Action Add }
Write-Output "Installed in $bin."
