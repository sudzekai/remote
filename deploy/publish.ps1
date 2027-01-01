param(
 [string]$Work=(Join-Path $PSScriptRoot '../../../work'),
 [string]$Key,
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
 $stage=Join-Path $Work 'ship/Remote-Windows-x64'
 Copy-Item "$Work/voice/cmark-gfm-LICENSE.txt","$Work/voice/gemoji-LICENSE.txt" $stage -Force
 $modules=go -C "$root/api" list -deps -f '{{with .Module}}{{.Path}}|{{.Dir}}{{end}}' ./cmd/remote-media | Sort-Object -Unique
 if($LASTEXITCODE -or !$modules){throw 'Missing media dependencies'}
 $notices=foreach($module in $modules){
  $name,$dir=$module.Split('|')
  if($name -eq 'remote'){continue}
  $name
  Get-Content -LiteralPath (Join-Path $dir 'LICENSE') -Raw
 }
 $notices | Set-Content "$stage/RemoteMedia-LICENSES.txt" -Encoding utf8
 if((Get-Item "$Work/voice/Remote.exe").VersionInfo.ProductVersion -ne $v){throw 'Version mismatch'}
 Copy-Item "$Work/voice/Remote.exe","$Work/voice/RemoteMedia.exe","$Work/voice/RemoteUpdate.exe","$root/client/README.md","$root/CHANGELOG.md" $stage -Force
 if((Test-Path "$stage/Data") -or (Get-ChildItem $stage -Recurse -File -Include *.ini,*.key,*.pem,state.json,*.db,admin-password,*.pdb,remote-api,remote-web)){throw 'Private data in staging'}
 New-Item $release -ItemType Directory -Force | Out-Null
 tar.exe -a -cf "$release/$archive" --exclude Remote-Windows-x64/Remote-Linux-arm64.tar.gz --exclude Remote-Windows-x64/Data -C "$Work/ship" Remote-Windows-x64
 if($LASTEXITCODE){throw 'Packaging failed'}
 go -C "$root/updates" run . sign $Key $v $release
 if($LASTEXITCODE){throw 'Signing failed'}
 $pack=Join-Path $Work ("pack-"+[guid]::NewGuid().ToString("N"))
 $arm=Join-Path $pack "Remote-Linux-arm64"
 New-Item $arm -ItemType Directory | Out-Null
 Copy-Item "$Work/remote-api","$root/api/VERSION","$root/README.md","$root/MIGRATION-3.md","$root/CHANGELOG.md","$root/LICENSE","$PSScriptRoot/http.conf","$PSScriptRoot/tls.conf","$PSScriptRoot/remote.service","$PSScriptRoot/install.sh" $arm
 Copy-Item "$stage/RemoteMedia-LICENSES.txt" $arm
 Copy-Item (Join-Path (go env GOROOT) "LICENSE") "$arm/Go-LICENSE.txt"
 tar.exe -czf "$release/Remote-Linux-arm64.tar.gz" -C $pack Remote-Linux-arm64
 if($LASTEXITCODE){throw 'ARM64 packaging failed'}
 return
}

$manifest=Get-Content "$release/latest.json" -Raw|ConvertFrom-Json
if($manifest.version -ne $v -or (Get-FileHash "$release/$archive").Hash -ne $manifest.sha256){throw 'Version or digest mismatch'}
if(!(Test-Path "$release/Remote-Linux-arm64.tar.gz")){throw 'Missing ARM64 API'}
$ErrorActionPreference='Stop'
if(!$Target){throw 'Use -Target user@host'}
& "$PSScriptRoot/publish-web.ps1" -Work $Work -Target $Target
