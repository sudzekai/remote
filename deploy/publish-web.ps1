param(
 [Parameter(Mandatory)][string]$Target,
 [string]$Work=(Join-Path $PSScriptRoot '../../../work'),
 [string]$NginxConfig
)
$ErrorActionPreference='Stop'
if($Target -notmatch '^[a-zA-Z0-9._-]+@[a-zA-Z0-9._-]+$'){throw 'Use user@host'}
if($NginxConfig -and $NginxConfig -notmatch '^/etc/nginx/[A-Za-z0-9_./-]+$'){throw 'Invalid config path'}
$root=(Resolve-Path "$PSScriptRoot/..").Path
$Work=(Resolve-Path $Work).Path
$v=(Get-Content "$root/api/VERSION" -Raw).Trim()
if($v -notmatch '^\d+\.\d+\.\d+$'){throw 'Invalid version'}
$dest="$Work/web-stage/$v"
New-Item $dest -ItemType Directory -Force | Out-Null
$names=@('latest.json','Remote-Windows-x64.zip','Remote-Linux-arm64.tar.gz')
foreach($name in $names){ Copy-Item "$Work/releases/$v/$name" $dest -Force }
Copy-Item "$root/CHANGELOG.md","$PSScriptRoot/remote-web.service","$PSScriptRoot/remote-web.conf","$PSScriptRoot/install-web.sh" $dest -Force
[IO.File]::WriteAllText("$dest/VERSION","$v`n")
$oldOS=$env:GOOS
$oldArch=$env:GOARCH
$oldCgo=$env:CGO_ENABLED
try {
 $env:GOOS='linux'
 $env:GOARCH='arm64'
 $env:CGO_ENABLED=0
 go -C "$root/updates" build -tags server -trimpath -ldflags '-s -w' -o "$dest/remote-web" .
 if($LASTEXITCODE){throw 'web build'}
} finally {
 $env:GOOS=$oldOS
 $env:GOARCH=$oldArch
 $env:CGO_ENABLED=$oldCgo
}
$names+=@('remote-web','CHANGELOG.md','remote-web.service','remote-web.conf','install-web.sh','VERSION')
$sums=foreach($name in $names){(Get-FileHash "$dest/$name").Hash.ToLowerInvariant()+'  '+$name}
[IO.File]::WriteAllText("$dest/SHA256SUMS",($sums -join "`n")+"`n")
$files=($names+@('SHA256SUMS'))|ForEach-Object {Join-Path $dest $_}
$stage='remote-web-'+$v+'-'+[guid]::NewGuid().ToString('N')
ssh -n $Target "mkdir -m700 $stage"
if($LASTEXITCODE){throw 'staging failed'}
scp -B -q @files "${Target}:$stage/"
if($LASTEXITCODE){throw 'upload failed'}
ssh -tt $Target "cd $stage && sudo sh ./install-web.sh $NginxConfig"
if($LASTEXITCODE){throw 'web deployment failed; staging preserved'}
$expected=(Get-FileHash "$dest/SHA256SUMS").Hash.ToLowerInvariant()
$verify=[IO.File]::ReadAllText("$PSScriptRoot/verify-upload.sh").Replace([string][char]13,'')
if($verify.Contains("'")){throw 'Unexpected quote in verification script'}
ssh -n $Target "bash -c '$verify' verify $stage $v $expected"
if($LASTEXITCODE){throw "Check published archives and staging directory $stage"}
