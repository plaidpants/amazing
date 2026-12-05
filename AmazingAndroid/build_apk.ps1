# Builds Amazing2D.apk without Gradle, using the Android SDK + JDK that ship with a Unity editor's
# Android module (or a standalone Android SDK / JDK). Nothing is hardcoded to one machine: the tools are
# found automatically, or can be given explicitly:
#   .\build_apk.ps1
#   .\build_apk.ps1 -AndroidPlayerDir "D:\Unity\2022.3.62f3\Editor\Data\PlaybackEngines\AndroidPlayer"
#   .\build_apk.ps1 -SdkDir "$env:LOCALAPPDATA\Android\Sdk" -JdkDir "C:\Program Files\Android\Android Studio\jbr"
# Search order: parameters, then $env:AMAZING_ANDROID_PLAYER / $env:ANDROID_HOME / $env:ANDROID_SDK_ROOT /
# $env:JAVA_HOME, then every Unity editor installed through Unity Hub (default and custom install folders,
# newest first), then the Android Studio SDK and JDK.
param(
    [string]$AndroidPlayerDir = "",
    [string]$SdkDir = "",
    [string]$JdkDir = ""
)

$ErrorActionPreference = "Stop"

$projRoot   = $PSScriptRoot
$appMain    = "$projRoot\app\src\main"
$buildDir   = "$projRoot\build"

# ---------------------------------------------------------------- locate the Android SDK and JDK
function Get-UnityAndroidPlayerDirs {
    $editorRoots = @()
    foreach ($pf in @($env:ProgramFiles, ${env:ProgramFiles(x86)}, $env:ProgramW6432)) {
        if ($pf) { $editorRoots += (Join-Path $pf "Unity\Hub\Editor") }
    }
    # Custom Unity Hub install location (Hub > Preferences > Installs)
    $hubCfg = Join-Path $env:APPDATA "UnityHub\secondaryInstallPath.json"
    if (Test-Path $hubCfg) {
        try {
            $custom = (Get-Content $hubCfg -Raw | ConvertFrom-Json)
            if ($custom) { $editorRoots += [string]$custom }
        } catch { }
    }
    # Drive roots and common folders, for editors installed outside Unity Hub's defaults
    foreach ($drive in (Get-PSDrive -PSProvider FileSystem -ErrorAction SilentlyContinue)) {
        $root = $drive.Root
        $editorRoots += $root
        $editorRoots += (Join-Path $root "Unity")
        $editorRoots += (Join-Path $root "Unity\Hub\Editor")
        $editorRoots += (Join-Path $root "Program Files\Unity\Hub\Editor")
    }
    $found = @()
    foreach ($er in ($editorRoots | Where-Object { $_ } | Select-Object -Unique)) {
        if (-not (Test-Path $er)) { continue }
        foreach ($ed in (Get-ChildItem $er -Directory -ErrorAction SilentlyContinue)) {
            $ap = Join-Path $ed.FullName "Editor\Data\PlaybackEngines\AndroidPlayer"
            if (Test-Path (Join-Path $ap "SDK")) { $found += $ap }
        }
    }
    # Newest editor version first (folder names like 2022.3.62f3)
    return $found | Select-Object -Unique | Sort-Object -Descending -Property {
        $v = Split-Path (Split-Path (Split-Path (Split-Path (Split-Path $_)))) -Leaf
        (($v -split '[^0-9]+') | Where-Object { $_ -ne '' } | ForEach-Object { '{0:D6}' -f [int]$_ }) -join ''
    }
}

function Get-NewestBuildTools([string]$sdk) {
    $bt = Join-Path $sdk "build-tools"
    if (-not (Test-Path $bt)) { return $null }
    $dirs = Get-ChildItem $bt -Directory | Where-Object {
        (Test-Path (Join-Path $_.FullName "aapt2.exe")) -and (Test-Path (Join-Path $_.FullName "d8.bat")) -and
        (Test-Path (Join-Path $_.FullName "zipalign.exe")) -and (Test-Path (Join-Path $_.FullName "apksigner.bat"))
    } | Sort-Object -Descending -Property { try { [version]($_.Name -replace '[^0-9.]', '') } catch { [version]"0.0" } }
    if ($dirs) { return $dirs[0].FullName }
    return $null
}

function Get-Platform([string]$sdk) {
    $pl = Join-Path $sdk "platforms"
    if (-not (Test-Path $pl)) { return $null }
    $preferred = Join-Path $pl "android-34\android.jar"
    if (Test-Path $preferred) { return $preferred }
    $jars = Get-ChildItem $pl -Directory | Where-Object { Test-Path (Join-Path $_.FullName "android.jar") } |
        Sort-Object -Descending -Property { [int](($_.Name -replace '[^0-9]', '') + '0') }
    if ($jars) { return (Join-Path $jars[0].FullName "android.jar") }
    return $null
}

$searched = @()
if (-not $AndroidPlayerDir -and $env:AMAZING_ANDROID_PLAYER) { $AndroidPlayerDir = $env:AMAZING_ANDROID_PLAYER }
$playerDirs = @()
if ($AndroidPlayerDir) { $playerDirs += $AndroidPlayerDir } else { $playerDirs += @(Get-UnityAndroidPlayerDirs) }

# SDK candidates: explicit, environment, every Unity editor's bundled SDK, Android Studio's SDK
$sdkCandidates = @()
if ($SdkDir) { $sdkCandidates += $SdkDir }
if (-not $SdkDir -and -not $AndroidPlayerDir) {
    if ($env:ANDROID_HOME) { $sdkCandidates += $env:ANDROID_HOME }
    if ($env:ANDROID_SDK_ROOT) { $sdkCandidates += $env:ANDROID_SDK_ROOT }
}
foreach ($pd in $playerDirs) { $sdkCandidates += (Join-Path $pd "SDK") }
if (-not $SdkDir -and -not $AndroidPlayerDir -and $env:LOCALAPPDATA) { $sdkCandidates += (Join-Path $env:LOCALAPPDATA "Android\Sdk") }

$sdkRoot = $null; $buildTools = $null; $platform = $null
foreach ($cand in ($sdkCandidates | Where-Object { $_ } | Select-Object -Unique)) {
    $searched += $cand
    if (-not (Test-Path $cand)) { continue }
    $bt = Get-NewestBuildTools $cand
    $pl = Get-Platform $cand
    if ($bt -and $pl) { $sdkRoot = $cand; $buildTools = $bt; $platform = $pl; break }
}
if (-not $sdkRoot) {
    throw ("No Android SDK with build-tools (aapt2, d8, zipalign, apksigner) and a platforms\android-NN\android.jar was found.`n" +
           "Searched:`n  " + ($searched -join "`n  ") + "`n" +
           "Install the Android Build Support module for a Unity editor in Unity Hub, or pass -AndroidPlayerDir / -SdkDir.")
}

# JDK candidates: explicit, the Unity editor that owns the SDK, other Unity editors, JAVA_HOME, Android Studio's JBR
$jdkCandidates = @()
if ($JdkDir) { $jdkCandidates += $JdkDir }
$sdkParent = Split-Path $sdkRoot -Parent
$jdkCandidates += (Join-Path $sdkParent "OpenJDK")
foreach ($pd in $playerDirs) { $jdkCandidates += (Join-Path $pd "OpenJDK") }
if ($env:JAVA_HOME) { $jdkCandidates += $env:JAVA_HOME }
foreach ($pf in @($env:ProgramFiles, $env:ProgramW6432)) {
    if ($pf) { $jdkCandidates += (Join-Path $pf "Android\Android Studio\jbr"); $jdkCandidates += (Join-Path $pf "Android\Android Studio\jre") }
}
$jdkHome = $null
foreach ($cand in ($jdkCandidates | Where-Object { $_ } | Select-Object -Unique)) {
    if ((Test-Path (Join-Path $cand "bin\javac.exe")) -and (Test-Path (Join-Path $cand "bin\jar.exe")) -and (Test-Path (Join-Path $cand "bin\keytool.exe"))) {
        $jdkHome = $cand; break
    }
}
if (-not $jdkHome) {
    throw ("No JDK (javac, jar, keytool) was found. Searched:`n  " + (($jdkCandidates | Select-Object -Unique) -join "`n  ") + "`n" +
           "Install a Unity editor's Android Build Support (includes OpenJDK) or pass -JdkDir.")
}
$jdkBin = Join-Path $jdkHome "bin"

Write-Output "0. Android SDK:   $sdkRoot"
Write-Output "   Build-tools:   $buildTools"
Write-Output "   Platform:      $platform"
Write-Output "   JDK:           $jdkHome"

New-Item -ItemType Directory -Force "$appMain\res\mipmap-xxxhdpi" | Out-Null
New-Item -ItemType Directory -Force "$buildDir\gen" | Out-Null
New-Item -ItemType Directory -Force "$buildDir\obj" | Out-Null
New-Item -ItemType Directory -Force "$buildDir\dex" | Out-Null
New-Item -ItemType Directory -Force "$buildDir\res" | Out-Null

# 1. Generate 192x192 ic_launcher.png from Steve Capps' 1984 32x32 ICN# resource icon
Add-Type -AssemblyName System.Drawing
$iconRows = @(
    0x00063000, 0x001F4800, 0x003F8000, 0x00000000, 0x017FFE00, 0x02082100, 0x03EF7D00, 0x04010080,
    0x05FFF780, 0x08000040, 0x0E7F3E40, 0x10410220, 0x1389F1E0, 0x20080010, 0x3FFFFF90, 0x40000008,
    0x78FFF8F8, 0x80000404, 0xFFF8FFFC, 0x80088004, 0x80088004, 0x800880C4, 0x80088324, 0xFFF8CC2C,
    0x00001320, 0x000014E0, 0x00001020, 0x00001120, 0x00000C20, 0x00000340, 0x00000080, 0x00000000
)
$bmp = New-Object System.Drawing.Bitmap(192, 192)
$black = [System.Drawing.Color]::FromArgb(255, 0, 0, 0)
$white = [System.Drawing.Color]::FromArgb(255, 255, 255, 255)
for ($py = 0; $py -lt 192; $py++) {
    for ($px = 0; $px -lt 192; $px++) {
        $border = ($px -lt 6 -or $px -ge 186 -or $py -lt 6 -or $py -ge 186)
        $bmp.SetPixel($px, $py, $(if ($border) { $black } else { $white }))
    }
}
$scale = 5
$offset = 16
for ($y = 0; $y -lt 32; $y++) {
    $rowBits = [int]$iconRows[$y]
    for ($x = 0; $x -lt 32; $x++) {
        $bit = ($rowBits -shr (31 - $x)) -band 1
        if ($bit -ne 0) {
            for ($dy = 0; $dy -lt $scale; $dy++) {
                for ($dx = 0; $dx -lt $scale; $dx++) {
                    $bmp.SetPixel($offset + $x * $scale + $dx, $offset + $y * $scale + $dy, $black)
                }
            }
        }
    }
}
$iconPath = "$appMain\res\mipmap-xxxhdpi\ic_launcher.png"
$bmp.Save($iconPath, [System.Drawing.Imaging.ImageFormat]::Png)
$bmp.Dispose()
Write-Output "1. Generated launcher icon: $iconPath"

# 2. Compile resources with aapt2
& "$buildTools\aapt2.exe" compile --dir "$appMain\res" -o "$buildDir\res\resources.zip"
if ($LASTEXITCODE -ne 0) { throw "aapt2 compile failed" }

# 3. Link resources into base APK + generate R.java (assets added below with normalized '/' paths)
$unalignedApk = "$buildDir\unaligned.apk"
if (Test-Path $unalignedApk) { Remove-Item $unalignedApk -Force }
& "$buildTools\aapt2.exe" link `
    -I $platform `
    --manifest "$appMain\AndroidManifest.xml" `
    -R "$buildDir\res\resources.zip" `
    --java "$buildDir\gen" `
    -o $unalignedApk
if ($LASTEXITCODE -ne 0) { throw "aapt2 link failed" }
Write-Output "2. Linked resources with aapt2"

# 4. Compile Java sources with javac
$javaFiles = @(
    "$appMain\java\com\swivelchairgames\amazing2d\MainActivity.java",
    "$buildDir\gen\com\swivelchairgames\amazing2d\R.java"
)
& "$jdkBin\javac.exe" -source 1.8 -target 1.8 -bootclasspath $platform -classpath $platform -d "$buildDir\obj" $javaFiles
if ($LASTEXITCODE -ne 0) { throw "javac failed" }
Write-Output "3. Compiled Java classes"

# 5. Convert .class files to classes.dex with d8
$env:JAVA_HOME = $jdkHome
$env:PATH = "$jdkBin;$env:PATH"
$classFiles = Get-ChildItem "$buildDir\obj" -Recurse -Filter "*.class" | Select-Object -ExpandProperty FullName
& "$buildTools\d8.bat" --lib $platform --min-api 24 --output "$buildDir\dex" $classFiles
if ($LASTEXITCODE -ne 0) { throw "d8 failed" }
Write-Output "4. Built classes.dex with d8"

# 6. Add classes.dex and assets/ (with strictly forward-slash ZIP paths) into unaligned.apk
& "$jdkBin\jar.exe" uf $unalignedApk -C "$buildDir\dex" classes.dex -C $appMain assets
if ($LASTEXITCODE -ne 0) { throw "jar uf failed" }

# 7. Zipalign
$alignedApk = "$buildDir\aligned.apk"
if (Test-Path $alignedApk) { Remove-Item $alignedApk -Force }
& "$buildTools\zipalign.exe" -f -p 4 $unalignedApk $alignedApk
if ($LASTEXITCODE -ne 0) { throw "zipalign failed" }
Write-Output "5. Zipaligned APK"

# 8. Generate debug keystore if needed and sign with apksigner
$keystore = "$buildDir\debug.keystore"
if (-not (Test-Path $keystore)) {
    & "$jdkBin\keytool.exe" -genkeypair -v -keystore $keystore -storepass android -alias androiddebugkey -keypass android -keyalg RSA -keysize 2048 -validity 10000 -dname "CN=Android Debug,O=Android,C=US"
}
$finalApk = "$projRoot\Amazing2D.apk"
if (Test-Path $finalApk) { Remove-Item $finalApk -Force }
& "$buildTools\apksigner.bat" sign --ks $keystore --ks-pass pass:android --key-pass pass:android --out $finalApk $alignedApk
if ($LASTEXITCODE -ne 0) { throw "apksigner failed" }
Write-Output "6. Signed final APK: $finalApk ($((Get-Item $finalApk).Length) bytes)"
