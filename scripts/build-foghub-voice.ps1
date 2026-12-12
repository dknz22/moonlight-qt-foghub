[CmdletBinding()]
param([Parameter(Mandatory)][string]$DeployDir, [switch]$Test)
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot
$source = Join-Path $root 'third_party/echowarp'
$stage = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath((Join-Path $DeployDir 'tools/echowarp'))
$work = Join-Path $root 'build/voice'
$primary = '12b6b935a4a2dcfa874bed3452aacabb4c4c9233'
if ((git -C $source rev-parse HEAD) -ne $primary) {
    throw 'Check the EchoWarp pin and protocol version before upgrading'
}
New-Item -ItemType Directory -Force $work,$stage | Out-Null
if ($env:FOGHUB_UCRT64) {
    $env:PATH = "$env:FOGHUB_UCRT64\bin;$env:PATH"
    $env:PKG_CONFIG_PATH = "$env:FOGHUB_UCRT64\lib\pkgconfig"
}
$env:CGO_ENABLED = '1'
$env:CGO_LDFLAGS = '-static'
$env:CC = 'gcc'
function Invoke-VoiceBuild([string]$Commit, [string]$Version, [string]$Name) {
    $tree = Join-Path $work $Commit
    $archive = Join-Path $work "$Version.tar"
    git -C $source archive -o $archive $Commit
    if ($LASTEXITCODE) { throw "Cannot archive EchoWarp $Version. Fetch the full submodule history." }
    New-Item -ItemType Directory -Force "$tree/cmd/foghub" | Out-Null
    tar.exe -xf $archive -C $tree
    if ($LASTEXITCODE) { throw "Cannot extract EchoWarp $Version" }
    # Overlay only adds FogHub files. Never edit or replace tracked upstream files.
    $files = @{}
    foreach ($file in 'main.go','filter.go','filter_test.go','loopback_test.go','bridge.go') {
        $path = if ($file -eq 'bridge.go') { 'internal/app/foghub_voice.go' } else { "cmd/foghub/$file" }
        $dest = Join-Path $tree $path
        if (Test-Path -LiteralPath $dest) { throw "EchoWarp path collision: $path" }
        $files[$dest] = Join-Path $root "tools/voice/$file"
    }
    $overlay = Join-Path $work "overlay-$Version.json"
    [IO.File]::WriteAllText($overlay, (@{Replace=$files} | ConvertTo-Json))
    Push-Location $tree
    try {
        $flags = @('-mod=readonly', '-tags=nolibopusfile', "-overlay=$overlay", '-buildvcs=false')
        if ($Test) {
            go test @flags -count=1 -timeout=40s ./cmd/foghub
            if ($LASTEXITCODE) { throw "Voice tests failed for $Version" }
        }
        go build @flags -trimpath -ldflags "-s -w -X github.com/lHumaNl/echowarp/internal/version.Version=$Version" -o "$stage/$Name.exe" ./cmd/foghub
        if ($LASTEXITCODE) { throw "Voice build failed for $Version" }
    } finally { Pop-Location }
}
Invoke-VoiceBuild $primary '0.9.2' 'EchoWarp'
# Older servers require the exact matching protocol version.
Invoke-VoiceBuild '82e6f010a53cb6b4b91866bd245709694139fc56' '0.9.1' 'EchoWarp-0.9.1'
Copy-Item "$work/$primary/LICENSE","$work/$primary/THIRD_PARTY_NOTICES.md" $stage
$prefix = Split-Path (Split-Path (Get-Command gcc.exe).Source)
Copy-Item "$prefix/share/licenses/opus/COPYING" "$stage/LICENSE-opus.txt"
Copy-Item "$prefix/share/licenses/speexdsp/LICENSE" "$stage/LICENSE-speexdsp.txt"
