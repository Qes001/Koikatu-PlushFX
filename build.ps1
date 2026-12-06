param(
    [string]$UnityPath = "",
    [string]$OutName = "KK_PlushFX.zipmod",
    [string]$GameRoot = "E:\game\GDAkk\Koikatu",
    [switch]$SkipBundle,
    [switch]$SkipPlugin,
    [switch]$Deploy
)

# NOTE: keep this file ASCII-only (Windows PowerShell 5.1 reads BOM-less .ps1 as ANSI).

$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $MyInvocation.MyCommand.Path
$proj = Join-Path $root "UnityProject"

if (-not $SkipBundle) {
    if (-not $UnityPath) {
        $candidates = @(
            "E:\Unity\5.6.2f1\Editor\Unity.exe",
            "C:\Program Files\Unity\Editor\Unity.exe",
            "C:\Program Files\Unity\Hub\Editor\5.6.2f1\Editor\Unity.exe"
        )
        $UnityPath = $candidates | Where-Object { Test-Path $_ } | Select-Object -First 1
    }
    if (-not $UnityPath -or -not (Test-Path $UnityPath)) {
        throw "Unity.exe not found. Pass -UnityPath (Unity 5.6.2f1 required)."
    }

    Write-Host "==> Building shader bundle with Unity"
    $log = Join-Path $root "unity_build.log"
    # Unity.exe is a GUI subsystem app: plain "&" returns before it finishes, must wait explicitly.
    $uargs = @(
        "-quit", "-batchmode", "-nographics",
        "-projectPath", $proj,
        "-executeMethod", "BuildPlushFX.Build",
        "-logFile", $log
    )
    $proc = Start-Process -FilePath $UnityPath -ArgumentList $uargs -Wait -PassThru -NoNewWindow
    if ($proc.ExitCode -ne 0) { throw "Unity build failed, exit code $($proc.ExitCode), see $log" }

    $done = Select-String -Path $log -Pattern "\[PlushFX\]" -Encoding UTF8 -ErrorAction SilentlyContinue
    if ($done) { $done | ForEach-Object { Write-Host $_.Line } }
}

# ---------------------------------------------------------------------------
# PlushFX.FurGen plugin (BepInEx DLL)
#   Compiled with csc.exe against the game's own 2.0 mscorlib, so Unity 5.6 Mono
#   binds it correctly. Output: <root>\KK_PlushFX_FurGen.dll
# ---------------------------------------------------------------------------
$pluginDll = Join-Path $root "KK_PlushFX_FurGen.dll"
if (-not $SkipPlugin) {
    Write-Host "==> Building KK_PlushFX_FurGen.dll"

    $csc = Join-Path $env:WINDIR "Microsoft.NET\Framework64\v4.0.30319\csc.exe"
    if (-not (Test-Path $csc)) {
        $csc = Join-Path $env:WINDIR "Microsoft.NET\Framework\v4.0.30319\csc.exe"
    }
    if (-not (Test-Path $csc)) { throw "csc.exe not found (.NET Framework 4.x required)." }

    $managed = Join-Path $GameRoot "Koikatu_Data\Managed"
    $core = Join-Path $GameRoot "BepInEx\core"
    $refs = @(
        (Join-Path $managed "mscorlib.dll"),
        (Join-Path $managed "System.dll"),
        (Join-Path $managed "System.Core.dll"),
        (Join-Path $managed "UnityEngine.dll"),
        (Join-Path $core "BepInEx.dll")
    )
    foreach ($r in $refs) {
        if (-not (Test-Path $r)) { throw "Missing reference assembly: $r (pass -GameRoot)" }
    }

    # -noconfig / -nostdlib: no implicit .NET 4 refs, only the game's 2.0 assemblies
    $cargs = @(
        "-nologo", "-noconfig", "-nostdlib+", "-target:library", "-optimize+",
        "-langversion:5", "-nowarn:1591", "-out:$pluginDll"
    )
    foreach ($r in $refs) { $cargs += "-r:$r" }
    $cargs += (Join-Path $root "Plugin\FurGenPlugin.cs")

    & $csc $cargs
    if ($LASTEXITCODE -ne 0) { throw "csc failed, exit code $LASTEXITCODE" }
    Write-Host ("    + KK_PlushFX_FurGen.dll (" + (Get-Item -LiteralPath $pluginDll).Length + " bytes)")
}

$bundle = Join-Path $root "abdata\chara\plushfx.unity3d"
if (-not (Test-Path $bundle)) {
    throw "Missing $bundle. Build it first (menu PlushFX -> Build Shader Bundle) or run without -SkipBundle."
}

Write-Host "==> Packing $OutName"
$zipPath = Join-Path $root $OutName
if (Test-Path $zipPath) { Remove-Item -LiteralPath $zipPath -Force }

Add-Type -AssemblyName System.IO.Compression.FileSystem
$zip = [System.IO.Compression.ZipFile]::Open($zipPath, 'Create')
try {
    # zipmod only needs manifest.xml + abdata/** (Unity project and Build folder stay out)
    $manifest = Join-Path $root "manifest.xml"
    [System.IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zip, $manifest, "manifest.xml") | Out-Null

    $abdata = Join-Path $root "abdata"
    Get-ChildItem -LiteralPath $abdata -Recurse -File | ForEach-Object {
        $rel = $_.FullName.Substring($root.Length + 1).Replace('\', '/')
        [System.IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zip, $_.FullName, $rel) | Out-Null
        Write-Host ("    + " + $rel)
    }
} finally {
    $zip.Dispose()
}

Write-Host ("Done: " + $zipPath)

if ($Deploy) {
    if (-not (Test-Path $GameRoot)) { throw "GameRoot not found: $GameRoot" }
    $modsDir = Join-Path $GameRoot "mods"
    $pluginsDir = Join-Path $GameRoot "BepInEx\plugins"
    if (-not (Test-Path $modsDir)) { New-Item -ItemType Directory -Path $modsDir | Out-Null }
    if (-not (Test-Path $pluginsDir)) { New-Item -ItemType Directory -Path $pluginsDir | Out-Null }

    Copy-Item -LiteralPath $zipPath -Destination (Join-Path $modsDir $OutName) -Force
    Write-Host ("    -> " + (Join-Path $modsDir $OutName))
    if (Test-Path $pluginDll) {
        Copy-Item -LiteralPath $pluginDll -Destination (Join-Path $pluginsDir "KK_PlushFX_FurGen.dll") -Force
        Write-Host ("    -> " + (Join-Path $pluginsDir "KK_PlushFX_FurGen.dll"))
    }
}
