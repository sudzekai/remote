@echo off
setlocal
set VSLANG=1033
cd /d "%~dp0"
if not defined QTROOT set QTROOT=C:\Langs\Qt
if not defined QTVER set QTVER=6.12.1
if not defined DEPS set DEPS=%CD%\..\..\work\deps\x64-windows
if not defined BUILD set BUILD=%CD%\..\..\work\native
if not defined VSDEV set VSDEV=C:\Program Files\Microsoft Visual Studio\18\Community\Common7\Tools\VsDevCmd.bat
call "%VSDEV%" -arch=x64 -host_arch=x64 || exit /b 1
set PATH=%QTROOT%\Tools\CMake_64\bin;%QTROOT%\Tools\Ninja;%QTROOT%\%QTVER%\msvc2022_64\bin;%PATH%
cmake -S client -B "%BUILD%" -G Ninja -DCMAKE_BUILD_TYPE=Release -DCMAKE_PREFIX_PATH="%QTROOT%\%QTVER%\msvc2022_64" -DDEPS="%DEPS:\=/%" || exit /b 1
cmake --build "%BUILD%" || exit /b 1
go -C updates build -tags client -trimpath -ldflags "-s -w -H=windowsgui" -o "%BUILD%\RemoteUpdate.exe" . || exit /b 1
go -C api build -trimpath -ldflags "-s -w" -o "%BUILD%\RemoteMedia.exe" ./cmd/remote-media || exit /b 1
if "%1"=="quick" exit /b 0
windeployqt --release --qmldir client  --no-translations --no-compiler-runtime "%BUILD%\Remote.exe" || exit /b 1
for %%F in (qmldir qtquickcontrols2plugin.dll) do copy /Y "%QTROOT%\%QTVER%\msvc2022_64\qml\QtQuick\Controls\%%F" "%BUILD%\qml\QtQuick\Controls\" >nul || exit /b 1
for /d %%D in ("%VCToolsRedistDir%x64\Microsoft.VC*.CRT") do copy /Y "%%D\*.dll" "%BUILD%\" >nul
set GOOS=linux
set GOARCH=arm64
set CGO_ENABLED=0
go -C api build -trimpath -o "%BUILD%\remote-api" .
