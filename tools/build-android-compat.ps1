#Requires -Version 7.0
[CmdletBinding()]
param(
    [string]$AndroidSdk = 'D:/tools/android-sdk',
    [string]$Jdk = 'D:/tools/jdk17/jdk17.0.21_1',
    [string]$OutputDirectory,
    [string]$SigningDirectory
)

$ErrorActionPreference = 'Stop'
$repo = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
$compat = Join-Path $repo 'compat/android'
$buildTools = Join-Path $AndroidSdk 'build-tools/35.0.0'
$platform = Join-Path $AndroidSdk 'platforms/android-35/android.jar'
$aapt = Join-Path $buildTools 'aapt2.exe'
$align = Join-Path $buildTools 'zipalign.exe'
$d8 = Join-Path $buildTools 'lib/d8.jar'
$signer = Join-Path $buildTools 'lib/apksigner.jar'
$javac = Join-Path $Jdk 'bin/javac.exe'
$java = Join-Path $Jdk 'bin/java.exe'
$keytool = Join-Path $Jdk 'bin/keytool.exe'
foreach ($required in @($platform, $aapt, $align, $d8, $signer, $javac, $java, $keytool)) {
    if (!(Test-Path -LiteralPath $required -PathType Leaf)) { throw "Missing Android build dependency $required" }
}

if (!$OutputDirectory) { $OutputDirectory = Join-Path $repo 'artifacts/android-compat' }
if (!$SigningDirectory) {
    $localData = [Environment]::GetFolderPath('LocalApplicationData')
    $SigningDirectory = Join-Path $localData 'FlowSpace/android-compat-signing'
}
$SigningDirectory = [IO.Path]::GetFullPath($SigningDirectory, (Get-Location).Path)
if ($SigningDirectory.Equals($repo, [StringComparison]::OrdinalIgnoreCase) -or
    $SigningDirectory.StartsWith($repo + [IO.Path]::DirectorySeparatorChar, [StringComparison]::OrdinalIgnoreCase)) {
    throw 'Store the Android signing files outside the Git worktree.'
}

function Build-Step([string]$Executable, [string[]]$Arguments) {
    & $Executable @Arguments
    if ($LASTEXITCODE -ne 0) { throw "$(Split-Path -Leaf $Executable) failed with exit code $LASTEXITCODE." }
}

$stageParent = (Resolve-Path -LiteralPath ([IO.Path]::GetTempPath())).Path.TrimEnd('\')
$stage = Join-Path $stageParent ('FlowSpace-Compat-' + [Guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $stage | Out-Null
try {
    $assets = Join-Path $stage 'assets'
    $generated = Join-Path $stage 'generated'
    $classes = Join-Path $stage 'classes'
    $dex = Join-Path $stage 'dex'
    New-Item -ItemType Directory -Path $assets, $generated, $classes, $dex | Out-Null

    $html = [IO.File]::ReadAllText((Join-Path $repo 'docs/preview/index.html'))
    $script = '<script src="android-compat.js"></script>'
    if (!$html.Contains('</head>')) { throw 'Could not locate the embedded preview page header.' }
    $html = $html.Replace('</head>', ($script + [char]10 + '</head>'))
    [IO.File]::WriteAllText((Join-Path $assets 'index.html'), $html, [Text.UTF8Encoding]::new($false))
    Copy-Item -LiteralPath (Join-Path $compat 'assets/android-compat.js') -Destination $assets
    Copy-Item -LiteralPath (Join-Path $compat 'res') -Destination $stage -Recurse
    Copy-Item -LiteralPath (Join-Path $compat 'AndroidManifest.xml') -Destination $stage

    $resources = Join-Path $stage 'resources.zip'
    $apk = Join-Path $stage 'unsigned.apk'
    $aligned = Join-Path $stage 'aligned.apk'
    $signed = Join-Path $stage 'signed.apk'
    Build-Step $aapt @('compile', '--dir', (Join-Path $stage 'res'), '-o', $resources)
    Build-Step $aapt @('link', '-I', $platform, '--manifest', (Join-Path $stage 'AndroidManifest.xml'),
        '--min-sdk-version', '26', '--target-sdk-version', '34', '--version-code', '2000001',
        '--version-name', '2.0.1', '--java', $generated, '-A', $assets, '-o', $apk, $resources)

    $sources = @(Get-ChildItem -Recurse -File -Filter '*.java' -LiteralPath @((Join-Path $compat 'src'), $generated) |
        Select-Object -ExpandProperty FullName)
    Build-Step $javac (@('--release', '8', '-encoding', 'UTF-8', '-cp', $platform, '-d', $classes) + $sources)
    $bytecode = @(Get-ChildItem -Recurse -File -Filter '*.class' -LiteralPath $classes | Select-Object -ExpandProperty FullName)
    Build-Step $java (@('-cp', $d8, 'com.android.tools.r8.D8', '--min-api', '26', '--lib', $platform,
        '--output', $dex) + $bytecode)
    $archive = [IO.Compression.ZipFile]::Open($apk, [IO.Compression.ZipArchiveMode]::Update)
    try {
        [IO.Compression.ZipFileExtensions]::CreateEntryFromFile($archive, (Join-Path $dex 'classes.dex'),
            'classes.dex', [IO.Compression.CompressionLevel]::Optimal) | Out-Null
    } finally { $archive.Dispose() }
    Build-Step $align @('-f', '4', $apk, $aligned)

    if (!(Test-Path -LiteralPath $SigningDirectory)) {
        New-Item -ItemType Directory -Path $SigningDirectory | Out-Null
        $acl = Get-Acl -LiteralPath $SigningDirectory
        $acl.SetAccessRuleProtection($true, $false)
        $owner = [Security.Principal.WindowsIdentity]::GetCurrent().User
        $inherit = [Security.AccessControl.InheritanceFlags]::ContainerInherit -bor [Security.AccessControl.InheritanceFlags]::ObjectInherit
        $grant = [Security.AccessControl.FileSystemAccessRule]::new(
            $owner, [Security.AccessControl.FileSystemRights]::FullControl, $inherit,
            [Security.AccessControl.PropagationFlags]::None, [Security.AccessControl.AccessControlType]::Allow)
        $acl.AddAccessRule($grant)
        Set-Acl -LiteralPath $SigningDirectory -AclObject $acl
    }
    $key = Join-Path $SigningDirectory 'flowspace-compat.p12'
    $passFile = Join-Path $SigningDirectory 'signing-password.txt'
    $hasKey = Test-Path -LiteralPath $key -PathType Leaf
    $hasPassword = Test-Path -LiteralPath $passFile -PathType Leaf
    if ($hasKey -ne $hasPassword) { throw 'The signing directory has an incomplete key and password pair.' }
    if (!$hasKey) {
        $tempPassword = Join-Path $stage 'new-key-password.txt'
        $tempKey = Join-Path $stage 'new-key.p12'
        [IO.File]::WriteAllText($tempPassword, [Convert]::ToHexString([Security.Cryptography.RandomNumberGenerator]::GetBytes(32)))
        Build-Step $keytool @('-genkeypair', '-keystore', $tempKey, '-storetype', 'PKCS12', '-alias',
            'flowspace-compat', '-keyalg', 'RSA', '-keysize', '3072', '-validity', '3650',
            '-dname', 'CN=FlowSpace Compatibility', '-storepass:file', $tempPassword, '-keypass:file', $tempPassword)
        Copy-Item -LiteralPath $tempKey -Destination $key
        Copy-Item -LiteralPath $tempPassword -Destination $passFile
    }

    Build-Step $java @('-jar', $signer, 'sign', '--ks', $key, '--ks-key-alias', 'flowspace-compat',
        '--ks-pass', "file:$passFile", '--v1-signing-enabled', 'false',
        '--v4-signing-enabled', 'false', '--out', $signed, $aligned)
    Build-Step $java @('-jar', $signer, 'verify', '--verbose', $signed)
    Build-Step $align @('-c', '4', $signed)

    New-Item -ItemType Directory -Path $OutputDirectory -Force | Out-Null
    $output = Join-Path (Resolve-Path -LiteralPath $OutputDirectory).Path 'FlowSpace-2.0.1-HarmonyOS-4.3.apk'
    Copy-Item -LiteralPath $signed -Destination $output
    [PSCustomObject]@{
        Apk = $output
        Size = (Get-Item -LiteralPath $output).Length
        Sha256 = (Get-FileHash -LiteralPath $output -Algorithm SHA256).Hash.ToLowerInvariant()
    }
} finally {
    $resolvedStage = (Resolve-Path -LiteralPath $stage).Path
    if ($resolvedStage -eq $stage -and (Split-Path -Parent $resolvedStage) -eq $stageParent) {
        Remove-Item -LiteralPath $resolvedStage -Recurse -Force
    }
}
