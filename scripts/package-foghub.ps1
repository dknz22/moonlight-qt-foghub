#requires -Version 7.4
# Requires vpk 1.2.161, OpenSSL 3 and a clean x64 deployment.
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Version,
    [Parameter(Mandatory)][string]$DeployDir,
    [Parameter(Mandatory)][string]$OutputDir,
    [Parameter(Mandatory)][string]$SigningKey,
    [string]$Vpk = 'vpk',
    [string]$OpenSSL = 'openssl',
    [switch]$TestChannel
)
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
if ($Version -cnotmatch '^(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)$') { throw 'Expected X.Y.Z' }
$exe = Get-Item -LiteralPath (Join-Path $DeployDir 'Moonlight.exe')
if ($exe.VersionInfo.ProductVersion -ne "$Version.0") { throw 'Executable and package versions differ' }
if ((Test-Path $OutputDir) -and (Get-ChildItem -Force $OutputDir)) { throw 'Use an empty release directory' }
$output = (New-Item -ItemType Directory -Force $OutputDir).FullName
$temp = (New-Item -ItemType Directory (Join-Path ([IO.Path]::GetTempPath()) ([guid]::NewGuid()))).FullName
try {
    $stage = (New-Item -ItemType Directory (Join-Path $temp 'app')).FullName
    # Explicit deployment inputs keep portable profiles, logs, caches and signing material out.
    Copy-Item -LiteralPath $exe.FullName -Destination $stage
    Copy-Item "$DeployDir/*.dll","$DeployDir/gamecontrollerdb.txt" $stage
    $voice = New-Item -ItemType Directory -Force "$stage/tools/echowarp"
    foreach ($file in 'EchoWarp.exe','EchoWarp-0.9.1.exe','LICENSE','THIRD_PARTY_NOTICES.md','LICENSE-opus.txt','LICENSE-speexdsp.txt') {
        Copy-Item -LiteralPath "$DeployDir/tools/echowarp/$file" -Destination $voice.FullName
    }
    foreach ($name in 'qml','translations','tls','networkinformation','platforms','iconengines','imageformats','styles','generic','platforminputcontexts','qt.conf') {
        $src = Join-Path $DeployDir $name
        if (Test-Path $src) { Copy-Item -LiteralPath $src -Destination $stage -Recurse }
    }
    # The MSVC import library references the runtime by its unqualified DLL name.
    Copy-Item -LiteralPath "$env:FOGHUB_VELOPACK_SDK/lib/velopack_libc_win_x64_msvc.dll" -Destination "$stage/velopack_libc.dll"
    & $OpenSSL pkey -in $SigningKey -pubout -out "$stage/update-public.pem"
    $id = if ($TestChannel) { 'FoghubCloudPlayTest' } else { 'FoghubCloudPlay' }
    $title = if ($TestChannel) { 'Foghub Cloud Play Test' } else { 'Foghub Cloud Play' }
    & $Vpk pack --packId $id --packTitle $title --packAuthors FogHub --packVersion $Version --runtime win-x64 --channel win-x64 --mainExe Moonlight.exe --icon "$PSScriptRoot/../app/foghub.ico" --packDir $stage --outputDir $output --delta None --noPortable
    $setup = @(Get-ChildItem -LiteralPath $output -Filter '*-Setup.exe')
    if ($setup.Count -ne 1) { throw 'Expected one setup executable' }
    if ($setup[0].Name -cne 'FoghubCloudPlay-Setup.exe') {
        Rename-Item -LiteralPath $setup[0].FullName -NewName 'FoghubCloudPlay-Setup.exe'
        $index = "$output/assets.win-x64.json"
        $assets = @(Get-Content -Raw -LiteralPath $index | ConvertFrom-Json)
        ($assets | Where-Object Type -eq Installer).RelativeFileName = 'FoghubCloudPlay-Setup.exe'
        ConvertTo-Json -InputObject $assets -Compress | Set-Content -Encoding utf8NoBOM $index
    }
    $feed = [IO.File]::ReadAllBytes("$output/releases.win-x64.json")
    [IO.File]::WriteAllBytes("$temp/message", ([byte[]]([Text.Encoding]::ASCII.GetBytes("win-x64`n") + $feed)))
    & $OpenSSL pkeyutl -sign -inkey $SigningKey -rawin -in "$temp/message" -out "$temp/signature"
    & $OpenSSL pkeyutl -verify -pubin -inkey "$stage/update-public.pem" -rawin -in "$temp/message" -sigfile "$temp/signature"
    $signature = [IO.File]::ReadAllBytes("$temp/signature")
    if ($signature.Length -ne 64) { throw 'Expected an Ed25519 signature' }
    @{ feed = [Convert]::ToBase64String($feed); signature = [Convert]::ToBase64String($signature) } |
        ConvertTo-Json -Compress | Set-Content -Encoding utf8NoBOM "$output/signed-win-x64.json"
} finally {
    if ([IO.Path]::GetDirectoryName($temp) -eq [IO.Path]::GetTempPath().TrimEnd('\')) {
        Remove-Item -LiteralPath $temp -Recurse -Force
    }
}
