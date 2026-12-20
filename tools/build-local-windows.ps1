# Windows x64 candidate. Run only on a trusted Windows build host.
# Example: .\tools\build-local-windows.ps1 -InnoSetupCompiler 'C:\Program Files (x86)\Inno Setup 6\ISCC.exe' -Build
# Use a fresh clone in an x64 Visual Studio Native Tools environment.
# Set registered Telegram API parameters privately as environment variables.
[CmdletBinding()]
param(
    [Parameter(Mandatory=$true)][string]$InnoSetupCompiler,
    [switch]$Build
)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
if ($env:OS -ne 'Windows_NT') { throw 'Windows x64 is required.' }
$root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$iscc = (Resolve-Path -LiteralPath $InnoSetupCompiler).Path
foreach ($command in @('git.exe','bash.exe','cl.exe','cmake.exe','ninja.exe','python.exe','cmd.exe')) {
    if (!(Get-Command $command -ErrorAction SilentlyContinue)) { throw "Required tool missing: $command" }
}
if ($env:VSCMD_ARG_TGT_ARCH -ne 'x64') { throw 'Open an x64 Visual Studio Native Tools environment.' }
if ($env:ARIGRAM_TELEGRAM_API_ID -notmatch '^[1-9][0-9]{0,9}$' -or
    [long]$env:ARIGRAM_TELEGRAM_API_ID -gt 2147483647 -or
    $env:ARIGRAM_TELEGRAM_API_HASH -match '^0{32}$' -or
    $env:ARIGRAM_TELEGRAM_API_HASH -notmatch '^[0-9a-fA-F]{32}$') {
    throw 'Set registered Telegram API ID and hash privately; never print them.'
}
if ($env:ARIGRAM_SERVICE_ORIGIN -and $env:ARIGRAM_SERVICE_ORIGIN -notmatch '^https://[a-zA-Z0-9][a-zA-Z0-9.-]*$') {
    throw 'Invalid service origin: HTTPS DNS host only.'
}
if (!(Test-Path -LiteralPath $iscc -PathType Leaf)) { throw 'Inno Setup compiler missing.' }
$upstream = Join-Path $root 'upstream'
$artifacts = Join-Path $root 'artifacts'
if (Test-Path -LiteralPath $upstream) { throw 'Use a fresh clone with no upstream directory.' }
if (Test-Path -LiteralPath $artifacts) { throw 'Preserve existing artifacts and use a fresh clone.' }

function Assert-CleanProject {
    & git.exe -C $root diff --quiet
    if ($LASTEXITCODE -ne 0) { throw 'Commit tracked changes before building.' }
    & git.exe -C $root diff --cached --quiet
    if ($LASTEXITCODE -ne 0) { throw 'Commit staged changes before building.' }
}
function Assert-Exit([string]$Step) {
    if ($LASTEXITCODE -ne 0) { throw "$Step failed; inspect private build logs." }
}
function Get-PeMachine([string]$Path) {
    $stream = [System.IO.File]::OpenRead($Path)
    try {
        $reader = [System.IO.BinaryReader]::new($stream)
        if ($stream.Length -lt 64 -or $reader.ReadUInt16() -ne 0x5A4D) { throw 'Missing DOS header.' }
        $stream.Position = 60
        $offset = $reader.ReadUInt32()
        if ($offset -lt 64 -or $offset -gt ($stream.Length - 24)) { throw 'Invalid PE offset.' }
        $stream.Position = $offset
        if ($reader.ReadUInt32() -ne 0x4550) { throw 'Missing PE signature.' }
        return $reader.ReadUInt16()
    } finally { $stream.Dispose() }
}
Assert-CleanProject
$commit = (& git.exe -C $root rev-parse HEAD)
Assert-Exit 'Resolve project revision'
if ($commit -notmatch '^[a-f0-9]{40}$') { throw 'Invalid source commit.' }
$locked = (Get-Content -LiteralPath (Join-Path $root 'upstream.lock'))[1].Trim()
if ($locked -notmatch '^[a-f0-9]{40}$') { throw 'Invalid upstream lock.' }
Write-Host 'Preflight passed. Registered credentials and signing identity have not been independently verified.'
if (!$Build) { return }

$stage = Join-Path $root ('.candidate-' + [guid]::NewGuid().ToString('N'))
$previousTrace = $env:GIT_TRACE
$previousCurlTrace = $env:GIT_CURL_VERBOSE
$clientId = $env:ARIGRAM_TELEGRAM_API_ID
$clientHash = $env:ARIGRAM_TELEGRAM_API_HASH
$env:ARIGRAM_TELEGRAM_API_ID = $null
$env:ARIGRAM_TELEGRAM_API_HASH = $null
$env:GIT_TRACE = '0'
$env:GIT_CURL_VERBOSE = '0'
try {
    Push-Location $root
    try {
        & bash.exe ./checkout-upstream.sh upstream --submodules
        Assert-Exit 'Checkout and patch upstream'
    } finally { Pop-Location }
    $actual = (& git.exe -C $upstream rev-parse HEAD)
    Assert-Exit 'Resolve upstream revision'
    if ($actual -ne $locked) { throw 'Upstream revision differs from lock.' }
    Push-Location $upstream
    try {
        & cmd.exe /d /c 'call Telegram\build\prepare\win.bat silent'
        Assert-Exit 'Prepare dependencies'
        Push-Location (Join-Path $upstream 'Telegram')
        try {
            $env:ARIGRAM_TELEGRAM_API_ID = $clientId
            $env:ARIGRAM_TELEGRAM_API_HASH = $clientHash
            & cmd.exe /d /c 'call configure.bat -G "Ninja Multi-Config" -D CMAKE_CONFIGURATION_TYPES=Release -D DESKTOP_APP_ENABLE_LTO=OFF -D DESKTOP_APP_DISABLE_AUTOUPDATE=ON -D DESKTOP_APP_DISABLE_CRASH_REPORTS=ON'
            Assert-Exit 'Configure Windows x64'
        } finally { Pop-Location }
        & cmake.exe --build out --config Release --target Telegram --parallel 2
        Assert-Exit 'Compile Telegram target'
    } finally { Pop-Location }

    $env:ARIGRAM_TELEGRAM_API_ID = $null
    $env:ARIGRAM_TELEGRAM_API_HASH = $null
    $exe = Join-Path $upstream 'out/Release/AriGram.exe'
    if (!(Test-Path -LiteralPath $exe -PathType Leaf)) { throw 'Full native AriGram executable not produced.' }
    if ((Get-PeMachine $exe) -ne 0x8664) { throw 'Expected AMD64 executable.' }
    Assert-CleanProject
    $currentCommit = (& git.exe -C $root rev-parse HEAD)
    Assert-Exit 'Recheck project revision'
    if ($currentCommit -ne $commit) { throw 'Project revision changed during compilation.' }

    New-Item -ItemType Directory -Path $stage | Out-Null
    Copy-Item -LiteralPath $exe -Destination (Join-Path $stage 'AriGram.exe')
    Copy-Item -LiteralPath (Join-Path $root 'LICENSE') -Destination $stage
    Copy-Item -LiteralPath (Join-Path $root 'LEGAL') -Destination $stage
    & $iscc "/O$stage" (Join-Path $root 'AriGram.iss')
    Assert-Exit 'Compile installer'
    $installer = Join-Path $stage 'AriGram-Setup-x64.exe'
    if (!(Test-Path -LiteralPath $installer -PathType Leaf)) { throw 'Installer not produced.' }
    $null = Get-PeMachine $installer
    & git.exe -C $root archive --format=zip "--output=$stage/AriGram-Desktop-patch-sources.zip" $commit
    Assert-Exit 'Archive committed patch sources'
    $files = @(Get-ChildItem -LiteralPath $stage -File | Sort-Object Name | ForEach-Object {
        @{file=$_.Name; bytes=$_.Length; sha256=(Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash.ToLowerInvariant()}
    })
    $appSignature = Get-AuthenticodeSignature -LiteralPath (Join-Path $stage 'AriGram.exe')
    $setupSignature = Get-AuthenticodeSignature -LiteralPath $installer
    foreach ($signature in @($appSignature, $setupSignature)) {
        if ($signature.Status.ToString() -notin 'Valid','NotSigned') { throw 'Unexpected Authenticode status.' }
    }
    @{
        product='AriGram'; platform='windows-x64'; project_commit=$commit; upstream_commit=$locked;
        source_archive_kind='patches-and-upstream-lock'; pe_x64_verified=$true;
        app_authenticode=$appSignature.Status.ToString(); installer_authenticode=$setupSignature.Status.ToString();
        device_runtime_tested=$false; files=$files
    } | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath (Join-Path $stage 'manifest.json') -Encoding UTF8
    $sums = @(Get-ChildItem -LiteralPath $stage -File | Sort-Object Name | ForEach-Object {
        '{0}  {1}' -f (Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash.ToLowerInvariant(), $_.Name
    })
    $sums | Set-Content -LiteralPath (Join-Path $stage 'SHA256SUMS') -Encoding ASCII
    if (Test-Path -LiteralPath $artifacts) { throw 'Output directory appeared during build; preserve existing artifacts.' }
    Move-Item -LiteralPath $stage -Destination $artifacts
    Write-Host "Candidate staged at $artifacts. Native acceptance and release signing are still required."
} finally {
    $env:ARIGRAM_TELEGRAM_API_ID = $clientId
    $env:ARIGRAM_TELEGRAM_API_HASH = $clientHash
    $env:GIT_TRACE = $previousTrace
    $env:GIT_CURL_VERBOSE = $previousCurlTrace
    if (Test-Path -LiteralPath $stage) { Remove-Item -LiteralPath $stage -Recurse -Force }
}
