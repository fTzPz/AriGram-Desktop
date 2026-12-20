$ErrorActionPreference = 'Stop'
Set-Location (Split-Path -Parent $PSScriptRoot)
$client = 'upstream/out/Release/AriGram.exe'
$installer = 'artifacts/AriGram-Windows-x64-Test.exe'
if (Test-Path $installer) { throw 'Choose a clean build directory.' }

function Read-PortableExecutable([string]$Path) {
    $stream = [IO.File]::OpenRead((Resolve-Path $Path).Path)
    $reader = [IO.BinaryReader]::new($stream)
    try {
        if ($reader.ReadUInt16() -ne 0x5A4D) { throw "Invalid DOS header in $Path" }
        $stream.Position = 0x3c
        $stream.Position = $reader.ReadUInt32()
        if ($reader.ReadUInt32() -ne 0x4550) { throw "Invalid PE header in $Path" }
        $machine = $reader.ReadUInt16()
        $signature = (Get-AuthenticodeSignature -FilePath $Path).Status.ToString()
        if ($signature -notin 'Valid', 'NotSigned') { throw "Invalid signature on $Path" }
        return [ordered]@{
            machine = $machine
            authenticode = $signature
            bytes = $stream.Length
            sha256 = (Get-FileHash -Algorithm SHA256 $Path).Hash.ToLowerInvariant()
        }
    } finally { $reader.Dispose() }
}

$app = Read-PortableExecutable $client
if ($app.machine -ne 0x8664) { throw 'Client is not Windows AMD64.' }
& $env:ARIGRAM_ISCC /Qp /FAriGram-Windows-x64-Test AriGram.iss
if ($LASTEXITCODE -ne 0) { throw 'Inno Setup failed.' }
$setup = Read-PortableExecutable $installer
$upstream = git -C upstream rev-parse HEAD
if ($upstream -ne (Get-Content upstream.lock)[1]) { throw 'Unexpected upstream commit.' }
$revision = git rev-parse HEAD
if ($LASTEXITCODE -or $revision -ne $env:GITHUB_SHA) { throw 'Unexpected client revision.' }
git diff --quiet HEAD --
if ($LASTEXITCODE) { throw 'Tracked files changed during compilation.' }
$source = 'artifacts/AriGram-Desktop-patch-sources.zip'
git archive --format=zip "--output=$source" $revision
if ($LASTEXITCODE) { throw 'Source archive failed.' }
[ordered]@{
    product = 'AriGram Desktop'
    project_commit = $env:GITHUB_SHA
    upstream_commit = $upstream
    client = $app
    installer = $setup
    install_tested = $false
    runtime_tested = $false
    uninstall_tested = $false
} | ConvertTo-Json -Depth 4 | Set-Content artifacts/manifest.json -Encoding utf8
@($installer, $source, 'artifacts/manifest.json') | ForEach-Object {
    '{0}  {1}' -f (Get-FileHash -LiteralPath $_ -Algorithm SHA256).Hash.ToLowerInvariant(), (Split-Path -Leaf $_)
} | Set-Content artifacts/SHA256SUMS -Encoding ascii
