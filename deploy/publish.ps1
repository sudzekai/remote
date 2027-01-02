param(
 [string]$Work=(Join-Path $PSScriptRoot '../../../work'),
 [string]$Key,
 [string]$Build=$env:BUILD,
 [string]$Target,
 [switch]$Deploy
)
$ErrorActionPreference='Stop'
$root=(Resolve-Path "$PSScriptRoot/..").Path
$Work=(Resolve-Path $Work).Path
if(!$Key){$Key=Join-Path $Work 'private/release.key'}
$v=(Get-Content "$root/api/VERSION" -Raw).Trim()
if($v -notmatch '^\d+\.\d+\.\d+$'){throw 'Invalid version'}
$release=Join-Path $Work "releases/$v"
$archive='Remote-Windows-x64.zip'
if(!$Deploy){
 $utf8=[Text.UTF8Encoding]::new($false,$true)
 $uiFiles = Get-ChildItem "$root/client/ui","$root/client/app","$root/client/chat" -Recurse -File -Include *.qml,*.cpp,*.h
 $uiFiles += Get-Item "$root/client/Main.qml","$root/client/main.cpp","$root/api/web/attachments.js","$root/api/web/winter.js","$root/api/web/app.js","$root/api/web/index.html"
 foreach($file in $uiFiles.FullName){
  $ui=[IO.File]::ReadAllText($file,$utf8)
  if($ui -cmatch '\uFFFD|(?:[РС][\u0400-\u045f\u2010-\u203a°·…]){3}|В·|Г—|вЂ|\u0432\u20AC\u2019'){throw "Invalid UI text in $file"}
 }
 if(!$Build){$Build=Join-Path $Work 'voice'}
 $Build=(Resolve-Path $Build).Path
 $pack=Join-Path $Work ("pack-"+[guid]::NewGuid().ToString("N"))
 # Rebuild Go artifacts from these sources and compare them before signing.
 $verify=Join-Path $pack 'verify'
 New-Item $verify -ItemType Directory | Out-Null
 $oldOS,$oldArch,$oldCgo=$env:GOOS,$env:GOARCH,$env:CGO_ENABLED
 try {
  go -C "$root/updates" build -tags client -trimpath -ldflags '-s -w -H=windowsgui' -o "$verify/RemoteUpdate.exe" .
  if($LASTEXITCODE){throw 'Update helper build'}
  go -C "$root/api" build -trimpath -ldflags '-s -w' -o "$verify/RemoteMedia.exe" ./cmd/remote-media
  if($LASTEXITCODE){throw 'Media helper build'}
  $env:GOOS='linux'
  $env:GOARCH='arm64'
  $env:CGO_ENABLED=0
  go -C "$root/api" build -trimpath -o "$verify/remote-api" .
  if($LASTEXITCODE){throw 'ARM64 build'}
 } finally {
  $env:GOOS,$env:GOARCH,$env:CGO_ENABLED=$oldOS,$oldArch,$oldCgo
 }
 foreach($binary in 'RemoteUpdate.exe','RemoteMedia.exe','remote-api'){
  if((Get-FileHash "$verify/$binary").Hash -ne (Get-FileHash "$Build/$binary").Hash){throw "Stale build: $binary"}
 }
 $stage=Join-Path $pack 'Remote-Windows-x64'
 New-Item $stage -ItemType Directory | Out-Null
 $runtime=(Resolve-Path "$Work/ship/Remote-Windows-x64").Path
 foreach($file in Get-ChildItem -LiteralPath $runtime -Force -Recurse){
  if($file.Attributes -band [IO.FileAttributes]::ReparsePoint){throw 'Link in runtime'}
  if($file.PSIsContainer){continue}
  $relative=$file.FullName.Substring($runtime.Length+1).Replace('\','/')
  if($relative -match '^(Remote(Update|Media)?\.exe|CHANGELOG\.md|README\.md|RemoteMedia-LICENSES\.txt|(cmark-gfm|gemoji)-LICENSE\.txt)$'){continue}
  if($relative -notmatch '^(Remote\.exe\.manifest|[^/]+\.dll|licenses/[^/]+\.(txt|html)|(generic|iconengines|imageformats|multimedia|networkinformation|platforms|tls)/[^/]+\.dll|qml/(.*/)?(qmldir|[^/]+\.(qml|qmltypes|dll)))$'){throw "Unexpected runtime file $relative"}
  $dest=Join-Path $stage $relative
  New-Item (Split-Path $dest) -ItemType Directory -Force | Out-Null
  Copy-Item -LiteralPath $file.FullName -Destination $dest
 }
 Copy-Item "$Build/cmark-gfm-LICENSE.txt","$Build/gemoji-LICENSE.txt" $stage -Force
 $modules=go -C "$root/api" list -deps -f '{{with .Module}}{{.Path}}|{{.Dir}}{{end}}' ./cmd/remote-media | Sort-Object -Unique
 if($LASTEXITCODE -or !$modules){throw 'Missing media dependencies'}
 $notices=foreach($module in $modules){
  $name,$dir=$module.Split('|')
  if($name -eq 'remote'){continue}
  $name
  Get-Content -LiteralPath (Join-Path $dir 'LICENSE') -Raw
 }
 $notices | Set-Content "$stage/RemoteMedia-LICENSES.txt" -Encoding utf8
 if((Get-Item "$Build/Remote.exe").VersionInfo.ProductVersion -ne $v){throw 'Version mismatch'}
 Copy-Item "$Build/Remote.exe","$verify/RemoteMedia.exe","$verify/RemoteUpdate.exe","$root/client/README.md","$root/CHANGELOG.md" $stage -Force
 if((Test-Path "$stage/Data") -or (Get-ChildItem $stage -Recurse -File -Include *.ini,*.key,*.pem,state.json,*.db,admin-password,*.pdb,remote-api,remote-web)){throw 'Private data in staging'}
 New-Item $release -ItemType Directory -Force | Out-Null
 tar.exe -a -cf "$release/$archive" --exclude Remote-Windows-x64/Remote-Linux-arm64.tar.gz --exclude Remote-Windows-x64/Data -C $pack Remote-Windows-x64
 if($LASTEXITCODE){throw 'Packaging failed'}
 $arm=Join-Path $pack "Remote-Linux-arm64"
 New-Item $arm -ItemType Directory | Out-Null
 Copy-Item "$verify/remote-api","$root/api/VERSION","$root/README.md","$root/MIGRATION-3.md","$root/CHANGELOG.md","$root/LICENSE","$PSScriptRoot/http.conf","$PSScriptRoot/tls.conf","$PSScriptRoot/remote.service","$PSScriptRoot/install.sh" $arm
 Copy-Item "$stage/RemoteMedia-LICENSES.txt" $arm
 Copy-Item (Join-Path (go env GOROOT) "LICENSE") "$arm/Go-LICENSE.txt"
 tar.exe -czf "$release/Remote-Linux-arm64.tar.gz" -C $pack Remote-Linux-arm64
 if($LASTEXITCODE){throw 'ARM64 packaging failed'}
 go -C "$root/updates" run . sign $Key $v $release
 if($LASTEXITCODE){throw 'Signing failed'}
 return
}

$manifest=Get-Content "$release/latest.json" -Raw|ConvertFrom-Json
if($manifest.version -ne $v -or (Get-FileHash "$release/$archive").Hash -ne $manifest.sha256){throw 'Version or digest mismatch'}
go -C "$root/updates" run . check-linux $v "$release/latest.json" "$release/Remote-Linux-arm64.tar.gz"
if($LASTEXITCODE){throw 'ARM64 verification failed'}
$ErrorActionPreference='Stop'
if(!$Target){throw 'Use -Target user@host'}
& "$PSScriptRoot/publish-web.ps1" -Work $Work -Target $Target
