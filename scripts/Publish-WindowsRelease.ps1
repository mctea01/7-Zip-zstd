#Requires -Version 7.3
[CmdletBinding(DefaultParameterSetName = 'SignTool')]
param(
    [Parameter(Mandatory)]
    [ValidatePattern('^[0-9]+$')]
    [string]$RunId,

    [Parameter(Mandatory)]
    [ValidateNotNullOrEmpty()]
    [string]$Tag,

    [Parameter(Mandatory, ParameterSetName = 'SignTool')]
    [ValidatePattern('^[0-9a-fA-F]{40}$')]
    [string]$Thumbprint,

    [Parameter(Mandatory, ParameterSetName = 'Custom')]
    [ValidateNotNullOrEmpty()]
    [string]$SigningScript,

    [Parameter(ParameterSetName = 'SignTool')]
    [string]$SignTool = 'signtool.exe',
    [string]$SevenZip = "${env:ProgramFiles}\7-Zip\7z.exe",
    [Parameter(ParameterSetName = 'SignTool')]
    [uri]$TimestampUrl = 'http://timestamp.digicert.com',
    [string]$OutputPath = "windows-release-$RunId",
    [switch]$Upload,
    [switch]$ReplaceAssets
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$PSNativeCommandUseErrorActionPreference = $false
[Console]::OutputEncoding = [System.Text.UTF8Encoding]::new($false)

if (!$IsWindows) { throw 'Run this script on Windows with the YubiKey connected.' }
if ($ReplaceAssets -and !$Upload) { throw '-ReplaceAssets requires -Upload.' }
if ($SigningScript) {
    $scriptFile = Get-Item -LiteralPath $SigningScript
    if ($scriptFile -isnot [IO.FileInfo] -or $scriptFile.Extension -notin '.ps1', '.cmd', '.bat') {
        throw '-SigningScript must point to a .ps1, .cmd or .bat file.'
    }
    $SigningScript = $scriptFile.FullName
    $powerShell = Join-Path $PSHOME 'pwsh.exe'
}
elseif ($TimestampUrl.Scheme -notin 'https', 'http') {
    throw 'Use an HTTP(S) timestamp URL.'
}

$repo = 'mctea01/7-Zip-zstd'
$root = Split-Path -Parent $PSScriptRoot
$output = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutputPath)
if (Test-Path -LiteralPath $output) { throw "Output path already exists: $output" }

$gh = (Get-Command gh -CommandType Application | Select-Object -First 1).Source
$git = (Get-Command git -CommandType Application | Select-Object -First 1).Source
if (!$SigningScript) {
    $SignTool = (Get-Command $SignTool -CommandType Application | Select-Object -First 1).Source
}
$SevenZip = (Get-Command $SevenZip -CommandType Application | Select-Object -First 1).Source

function Invoke-Checked {
    param([string]$Program, [string[]]$Arguments)

    & $Program @Arguments
    if ($LASTEXITCODE -ne 0) {
        throw "$Program $($Arguments[0]) failed with exit code $LASTEXITCODE."
    }
}

function Sign-File {
    param([string]$Path)

    if ($SigningScript -and $scriptFile.Extension -in '.cmd', '.bat') {
        $startInfo = [Diagnostics.ProcessStartInfo]::new()
        $startInfo.FileName = Join-Path ([Environment]::SystemDirectory) 'cmd.exe'
        $startInfo.UseShellExecute = $false
        # Expand paths once in cmd with delayed expansion disabled.
        $startInfo.Arguments = '/d /v:off /s /c ""%Z7_SIGN_SCRIPT%" "%Z7_SIGN_FILE%""'
        $startInfo.Environment['Z7_SIGN_SCRIPT'] = $SigningScript
        $startInfo.Environment['Z7_SIGN_FILE'] = $Path
        $process = [Diagnostics.Process]::Start($startInfo)
        try {
            $process.WaitForExit()
            if ($process.ExitCode -ne 0) {
                throw "$SigningScript failed with exit code $($process.ExitCode) while signing $Path."
            }
        }
        finally {
            $process.Dispose()
        }
    }
    elseif ($SigningScript) {
        Invoke-Checked $powerShell @('-NoProfile', '-File', $SigningScript, '-Path', $Path)
    }
    else {
        Invoke-Checked $SignTool @(
            'sign', '/s', 'My', '/sha1', $Thumbprint, '/fd', 'SHA256',
            '/tr', $TimestampUrl.AbsoluteUri, '/td', 'SHA256', $Path
        )
    }
    if (!$SigningScript) {
        Invoke-Checked $SignTool @('verify', '/pa', '/tw', $Path)
    }
    else {
        $signature = Get-AuthenticodeSignature -LiteralPath $Path
        if ($signature.Status -ne 'Valid' -or $signature.SignatureType -ne 'Authenticode') {
            throw "Embedded Authenticode signature verification failed for ${Path}: $($signature.Status) ($($signature.SignatureType)). $($signature.StatusMessage)"
        }
        if (!$signature.TimeStamperCertificate) {
            throw "Missing Authenticode timestamp for $Path."
        }
    }
}

function New-Archive {
    param([string]$Source, [string]$Archive)

    Push-Location -LiteralPath $Source
    try {
        Invoke-Checked $SevenZip @('a', '-m0=lzma', '-mx9', '-ms=on', '-mf=bcj2', $Archive, '*')
    }
    finally {
        Pop-Location
    }
}

$run = Invoke-Checked $gh @('api', "repos/$repo/actions/runs/$RunId") | ConvertFrom-Json
if ($run.path -ne '.github/workflows/windows-signing.yml' -or
    $run.event -ne 'workflow_dispatch' -or $run.conclusion -ne 'success' -or
    $run.head_branch -cne $Tag) {
    throw 'Select a successful Windows release signing files run for the supplied tag.'
}
$tagRef = [uri]::EscapeDataString("refs/tags/$Tag")
$commit = Invoke-Checked $gh @('api', "repos/$repo/commits/$tagRef", '--jq', '.sha')
$localCommit = Invoke-Checked $git @('-C', $root, 'rev-parse', 'HEAD')
if ($commit -ne $run.head_sha -or $commit -ne $localCommit) {
    throw 'The remote tag, Actions run and local checkout must point to the same commit.'
}

if (!$SigningScript) {
    $cert = Get-Item -LiteralPath "Cert:\CurrentUser\My\$Thumbprint"
    if (!$cert.HasPrivateKey) { throw 'The selected code signing certificate has no accessible private key.' }
}

$targets = 'x86', 'x86-ndm', 'x64', 'x64-ndm', 'arm64', 'arm64-ndm'
$installerFiles = @(
    '7z.dll', '7z.exe', '7z.sfx', '7za.dll', '7za.exe', '7zCon.sfx',
    '7zFM.exe', '7zG.exe', '7-zip.dll', '7zxa.dll', 'Uninstall.exe'
)
$codecFiles = 'brotli.dll', 'flzma2.dll', 'lizard.dll', 'lz4.dll', 'lz5.dll', 'zstd.dll'
$assetNames = @(foreach ($target in $targets) {
    "7z-zstd-$target.exe"
    "Codecs-$target.7z"
})
$assetNames += 'TotalCmd.7z'

$release = $null
if ($Upload) {
    # Query the release list so a missing tag can be distinguished from an API failure.
    $release = Invoke-Checked $gh @(
        'api', '--paginate', "repos/$repo/releases?per_page=100",
        '--jq', ".[] | select(.tag_name == $($Tag | ConvertTo-Json -Compress))"
    ) | ConvertFrom-Json
    if ($release) {
        $existingAssets = @(Invoke-Checked $gh @(
            'api', '--paginate', "repos/$repo/releases/$($release.id)/assets?per_page=100",
            '--jq', '.[].name'
        ))
        $collisions = @($existingAssets | Where-Object { $_ -cin $assetNames })
        if ($collisions.Count -and !$ReplaceAssets) {
            throw "Release already has matching assets: $($collisions -join ', '). Use -ReplaceAssets to replace them."
        }
    }
}

$work = Join-Path ([IO.Path]::GetTempPath()) "7zip-release-$([guid]::NewGuid())"
$downloads = Join-Path $work 'downloads'
$packages = Join-Path $work 'packages'
$bundles = Join-Path $root 'CPP\7zip\Bundles'
New-Item -ItemType Directory -Path $downloads, $packages | Out-Null

try {
    Invoke-Checked $gh @('run', 'download', $RunId, '-R', $repo, '--pattern', 'windows-unsigned-bin-*', '--dir', $downloads)
    # Validate the full set before prompting for signing.
    foreach ($target in $targets) {
        $bin = Join-Path $downloads "windows-unsigned-bin-$target"
        foreach ($name in ($installerFiles + $codecFiles + 'Install.exe')) {
            if (!(Test-Path -LiteralPath (Join-Path $bin $name) -PathType Leaf)) {
                throw "Missing build output: $target/$name"
            }
        }
    }

    foreach ($target in $targets) {
        $bin = Join-Path $downloads "windows-unsigned-bin-$target"
        Copy-Item -LiteralPath (Join-Path $bin 'Install.exe') -Destination (Join-Path $work "stub-$target.exe")
        Get-ChildItem -LiteralPath $bin -File -Recurse |
            Where-Object { $_.Extension -in '.exe', '.dll' } |
            Sort-Object FullName |
            ForEach-Object { Sign-File $_.FullName }
    }

    $skeletonInstaller = Join-Path $work '7z2606.exe'
    $skeleton = Join-Path $work 'skeleton'
    Invoke-WebRequest 'https://github.com/ip7z/7zip/releases/download/26.06/7z2606.exe' -OutFile $skeletonInstaller
    $expectedHash = '5e38f80c3752de43887e7a99ad10668c14bf64dcc929a636510b54616ea7dec7'
    if ((Get-FileHash -LiteralPath $skeletonInstaller -Algorithm SHA256).Hash -ne $expectedHash) {
        throw 'The upstream 7-Zip installer SHA-256 does not match.'
    }
    Invoke-Checked $SevenZip @('x', '-t7z', $skeletonInstaller, "-o$skeleton", '-y')
    Get-ChildItem -LiteralPath $skeleton -Recurse -File |
        Where-Object { $_.Extension -in '.exe', '.dll', '.sfx' } |
        Remove-Item

    foreach ($target in $targets) {
        $bin = Join-Path $downloads "windows-unsigned-bin-$target"
        $payload = Join-Path $work "payload-$target"
        Copy-Item -LiteralPath $skeleton -Destination $payload -Recurse
        foreach ($name in $installerFiles) {
            Copy-Item -LiteralPath (Join-Path $bin $name) -Destination $payload
        }
        if ($target -like 'x64*') {
            $x86 = $target -replace '^x64', 'x86'
            $shellExtension = Join-Path $downloads "windows-unsigned-bin-$x86\7-zip.dll"
            Copy-Item -LiteralPath $shellExtension -Destination (Join-Path $payload '7-zip32.dll')
        }

        $archive = Join-Path $work "$target.7z"
        New-Archive $payload $archive
        $installer = Join-Path $packages "7z-zstd-$target.exe"
        # Sign the complete SFX after appending the archive to the unsigned stub.
        Copy-Item -LiteralPath (Join-Path $work "stub-$target.exe") -Destination $installer
        $stream = [IO.File]::Open($installer, [IO.FileMode]::Append)
        try {
            $inputStream = [IO.File]::OpenRead($archive)
            try { $inputStream.CopyTo($stream) }
            finally { $inputStream.Dispose() }
        }
        finally { $stream.Dispose() }
        Sign-File $installer
        Invoke-Checked $SevenZip @('t', '-t7z', $installer)

        $codecs = Join-Path $work "codecs-$target"
        New-Item -ItemType Directory -Path $codecs | Out-Null
        foreach ($name in $codecFiles) {
            Copy-Item -LiteralPath (Join-Path $bin $name) -Destination $codecs
        }
        Copy-Item -LiteralPath (Join-Path $bundles 'Codecs/LICENSE'), (Join-Path $bundles 'Codecs/README.md') -Destination $codecs
        New-Archive $codecs (Join-Path $packages "Codecs-$target.7z")
    }

    $totalCmd = Join-Path $work 'totalcmd'
    New-Item -ItemType Directory -Path $totalCmd | Out-Null
    $totalCmdFiles = @{ x86 = 'tc7z.dll'; x64 = 'tc7z64.dll'; arm64 = 'tc7zArm64.dll' }
    foreach ($arch in $totalCmdFiles.Keys) {
        $source = Join-Path $downloads "windows-unsigned-bin-$arch-ndm\7za.dll"
        Copy-Item -LiteralPath $source -Destination (Join-Path $totalCmd $totalCmdFiles[$arch])
    }
    Copy-Item -LiteralPath (Join-Path $bundles 'TotalCMD/LICENSE'), (Join-Path $bundles 'TotalCMD/README.md') -Destination $totalCmd
    New-Archive $totalCmd (Join-Path $packages 'TotalCmd.7z')

    New-Item -ItemType Directory -Path $output | Out-Null
    $assets = @(foreach ($name in $assetNames) {
        Copy-Item -LiteralPath (Join-Path $packages $name) -Destination $output -PassThru |
            Select-Object -ExpandProperty FullName
    })
    Write-Host "Signed Windows release packages: $output"

    if ($Upload) {
        if ($release) {
            $arguments = @('release', 'upload', '-R', $repo)
            if ($ReplaceAssets) { $arguments += '--clobber' }
        }
        else {
            $arguments = @('release', 'create', '-R', $repo, '--verify-tag', '--draft', '--title', $Tag)
        }
        Invoke-Checked $gh ($arguments + '--' + $Tag + $assets)
    }
}
finally {
    Remove-Item -LiteralPath $work -Recurse -Force
}