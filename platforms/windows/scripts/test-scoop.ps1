$ErrorActionPreference='Stop'
if ($env:GITHUB_ACTIONS -ne 'true') {throw 'Run only on a disposable hosted runner'}
$env:SCOOP=Join-Path $env:RUNNER_TEMP 'rustboard-scoop'
$bootstrap=Join-Path $env:RUNNER_TEMP 'install-scoop.ps1'
Invoke-WebRequest 'https://raw.githubusercontent.com/ScoopInstaller/Install/1e2f334083d609986d8c8bc9e31ae8e87c39fab4/install.ps1' -OutFile $bootstrap
& $bootstrap -RunAsAdmin -ScoopDir $env:SCOOP
$scoop=Join-Path $env:SCOOP 'shims/scoop.ps1'
$bucket=Join-Path $env:RUNNER_TEMP 'rustboard-test-bucket'
New-Item -ItemType Directory -Force "$bucket/bucket" | Out-Null
$manifest=Get-Content target/manifests/bucket/rustboard.json -Raw | ConvertFrom-Json
$archive=Get-ChildItem target/release-assets/*.zip
$manifest.architecture.'64bit'.url="http://127.0.0.1:18765/$($archive.Name)"
$path=Join-Path $bucket 'bucket/rustboard.json'
$manifest | ConvertTo-Json -Depth 16 | Set-Content $path
git -C $bucket init -b main
git -C $bucket -c user.name=CI -c user.email=ci@example.invalid add .
git -C $bucket -c user.name=CI -c user.email=ci@example.invalid commit -m fixture
$server=Start-Process python -ArgumentList '-m','http.server','18765','--bind','127.0.0.1','--directory','target/release-assets' -WindowStyle Hidden -PassThru
try {
    & $scoop bucket add rustboard ([Uri]::new($bucket).AbsoluteUri)
    & $scoop install rustboard/rustboard
    $cli=Join-Path $env:SCOOP 'shims/rustboard.exe'
    $config=Join-Path $env:LOCALAPPDATA 'Rustboard/default/config.json'
    if (Test-Path $config) {throw 'Installation initialized config'}
    if (Get-Process rustboardd -ErrorAction SilentlyContinue) {throw 'Installation started Agent'}
    if (Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run' -Name Rustboard -ErrorAction SilentlyContinue) {throw 'Installation enabled startup'}
    $pairOutput=& $cli pair 2>&1 | Out-String
    if ($LASTEXITCODE -eq 0 -or $pairOutput -notmatch 'rustboard: not running') {throw 'Pair did not require explicit start'}
    if (Test-Path $config) {throw 'Pair initialized config'}
    & $cli start
    if ($LASTEXITCODE) {throw 'First start failed'}
    $startup=Get-ItemPropertyValue 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run' -Name Rustboard
    $expected='"'+(Join-Path $env:LOCALAPPDATA 'Rustboard\bin\rustboardd.exe')+'"'
    if ($startup -cne $expected) {throw 'Autostart command must use a quoted native Windows path'}
    & $cli status --json
    if ($LASTEXITCODE) {throw 'Installed CLI/service not ready'}
    $settings=Get-Content $config -Raw | ConvertFrom-Json
    $settings.peers=@(@{address='127.0.0.1:45453'; fingerprint=('ab' * 32)})
    $settings | ConvertTo-Json -Depth 16 | Set-Content -LiteralPath $config -Encoding utf8NoBOM
    $identity=$settings.identity | ConvertTo-Json -Depth 16 -Compress
    $original=(Get-FileHash $config).Hash
    $agentPath=Join-Path $env:LOCALAPPDATA 'Rustboard\bin\rustboardd.exe'
    $old=Get-Process rustboardd | Where-Object { $_.Path -eq $agentPath }
    if (!$old) {throw 'Agent missing before upgrade'}
    foreach ($version in '998.0.0','999.0.0') {
        $active=$version -eq '998.0.0'
        if (!$active) {
            & $cli stop
            if ($LASTEXITCODE) {throw 'Stop failed'}
        }
        $manifest.version=$version
        $manifest | ConvertTo-Json -Depth 16 | Set-Content $path
        git -C $bucket -c user.name=CI -c user.email=ci@example.invalid commit -am upgrade
        & $scoop update
        & $scoop update rustboard
        if ($LASTEXITCODE) {throw 'Scoop update failed'}
        $installed=Get-Content (Join-Path $env:SCOOP 'apps/rustboard/current/scoop-manifest.json') -Raw | ConvertFrom-Json
        if ($installed.version -ne $version) {throw 'Scoop did not install the new version'}
        if ((Get-FileHash $config).Hash -ne $original) {throw 'Upgrade changed config, identity or peers'}
        $agent=Get-Process rustboardd -ErrorAction SilentlyContinue | Where-Object { $_.Path -eq $agentPath }
        $entry=Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run' -Name Rustboard -ErrorAction SilentlyContinue
        if ($active) {
            if (!$agent -or $agent.Id -eq $old.Id -or $entry.Rustboard -cne $expected) {throw 'Upgrade did not restart the enabled Agent'}
            $status=& $cli status --json | ConvertFrom-Json
            if ($LASTEXITCODE -or $status.peers[0].address -ne '127.0.0.1:45453') {throw 'Upgraded Agent did not load the saved peer'}
        } elseif ($entry -or $agent) {throw 'Upgrade enabled a disabled service'}
    }
    & $cli start
    if ($LASTEXITCODE) {throw 'Restart failed'}
    & $scoop uninstall rustboard
    if (Test-Path $cli) {throw 'Uninstall left CLI shim'}
    if (Test-Path (Join-Path $env:LOCALAPPDATA 'Rustboard/bin/rustboard.exe')) {throw 'Uninstall left installed binary'}
    if (!(Test-Path $config)) {throw 'Uninstall deleted user config'}
    & $scoop install rustboard/rustboard
    $after=(Get-Content $config -Raw | ConvertFrom-Json).identity | ConvertTo-Json -Depth 16 -Compress
    if ($after -cne $identity) {throw 'Reinstall changed device identity'}
    & $scoop uninstall --purge rustboard
    if (Test-Path (Join-Path $env:LOCALAPPDATA 'Rustboard')) {throw 'Purge left user data'}
    if (Test-Path $cli) {throw 'Purge left CLI shim'}
} finally {
    Stop-Process -Id $server.Id -ErrorAction SilentlyContinue
}
