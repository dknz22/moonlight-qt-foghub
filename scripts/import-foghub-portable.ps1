[CmdletBinding()]
param([Parameter(Mandatory)][string]$PortableDir, [switch]$TestChannel)
$ErrorActionPreference = 'Stop'
$id = if ($TestChannel) { 'FoghubCloudPlayTest' } else { 'FoghubCloudPlay' }
$relative = 'Moonlight Game Streaming Project\Moonlight.ini'
if (!(Test-Path -LiteralPath (Join-Path $PortableDir 'portable.dat') -PathType Leaf)) { throw 'Missing portable.dat' }
$source = (Get-Item -LiteralPath (Join-Path $PortableDir $relative)).FullName
$destination = Join-Path "$env:LOCALAPPDATA\FogHub\Profiles\$id" $relative
$parentDir = [IO.Path]::GetDirectoryName($destination)
[void][IO.Directory]::CreateDirectory($parentDir)
if (Test-Path -LiteralPath $destination) { throw "Profile already exists: $destination" }
$copy = Join-Path $parentDir ([guid]::NewGuid().ToString() + '.tmp')
try {
    [IO.File]::Copy($source, $copy)
    if ((Get-FileHash -LiteralPath $source).Hash -ne (Get-FileHash -LiteralPath $copy).Hash) { throw 'Copy verification failed' }
    [IO.File]::Move($copy, $destination)
    Write-Output "Imported to $destination"
} finally {
    if (Test-Path -LiteralPath $copy) { Remove-Item -LiteralPath $copy }
}
