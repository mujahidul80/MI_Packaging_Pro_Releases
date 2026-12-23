<#
.SYNOPSIS
    1-Click Installer & Updater for MI Packaging Pro (Adobe Illustrator Extension & Scripts).
.DESCRIPTION
    Automatically downloads (or uses local files), signs with Adobe ZXPSignCmd 4.1.3 (SHA-256 verified),
    and installs the MI Packaging Pro CEP panel for all Adobe Illustrator versions (2019-2026+)
    under the current Windows user without requiring registry edits or admin rights.
    Also installs standalone .jsx scripts to Documents\Adobe Scripts\MI Packaging Pro (and
    Illustrator's Scripts folder when writable).
.AUTHOR
    Mujahidul Islam (mujahidul80)
    https://github.com/mujahidul80/MI_Packaging_Pro
#>

[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$ErrorActionPreference = 'Stop'

try { Clear-Host } catch {}
Write-Host "==========================================================" -ForegroundColor Cyan
Write-Host "   MI Packaging Pro 5.0 - 1-Click Installer (Windows)     " -ForegroundColor Cyan
Write-Host "==========================================================" -ForegroundColor Cyan
Write-Host ""

$repoOwner = "mujahidul80"
$releaseRepo = "MI_Packaging_Pro_Releases"
$sourceRepo  = "MI_Packaging_Pro"
$branch      = "main"
$releaseZipUrl = "https://raw.githubusercontent.com/$repoOwner/$releaseRepo/$branch/MI-Packaging-Pro-Release.zip"
$fallbackZipUrl = "https://github.com/$repoOwner/$sourceRepo/archive/refs/heads/$branch.zip"
$zxpUrl    = "https://raw.githubusercontent.com/Adobe-CEP/CEP-Resources/master/ZXPSignCMD/4.1.3/x64/ZXPSignCmd.exe"
$zxpSha256 = "FFC2223167225CE61D024EB463FC5AD1A1BE16133F99EF334A646F7311916C98"

$workDir = Join-Path ([System.IO.Path]::GetTempPath()) ("MIP-Setup-" + [guid]::NewGuid().ToString("N").Substring(0, 10))
[void][IO.Directory]::CreateDirectory($workDir)

try {
    # 1. Warn if Illustrator is currently running
    $runningAi = Get-Process -Name "Illustrator" -ErrorAction SilentlyContinue
    if ($runningAi) {
        Write-Host "[!] Adobe Illustrator is currently running." -ForegroundColor Yellow
        Write-Host "    Please restart Illustrator after installation completes." -ForegroundColor Yellow
        Write-Host ""
    }

    # 2. Locate source files (local folder if cloned/extracted, otherwise download from GitHub)
    $sourceRoot = $null
    $localCandidates = @()
    if ($PSScriptRoot) { $localCandidates += $PSScriptRoot }
    $localCandidates += (Get-Location).Path

    foreach ($cand in ($localCandidates | Select-Object -Unique)) {
        if ($cand -and (Test-Path -LiteralPath (Join-Path $cand "panel\CSXS\manifest.xml"))) {
            $sourceRoot = $cand
            break
        }
    }

    if ($sourceRoot) {
        Write-Host "[*] Using local project files: $sourceRoot" -ForegroundColor Cyan
    } else {
        Write-Host "[*] Downloading MI Packaging Pro..." -ForegroundColor Cyan
        $repoZip = Join-Path $workDir "repo.zip"
        try {
            Invoke-WebRequest -UseBasicParsing -Uri $releaseZipUrl -OutFile $repoZip -TimeoutSec 60
        } catch {
            Write-Host "[*] Trying fallback archive..." -ForegroundColor Yellow
            Invoke-WebRequest -UseBasicParsing -Uri $fallbackZipUrl -OutFile $repoZip -TimeoutSec 60
        }
        $extractDir = Join-Path $workDir "repo"
        Add-Type -AssemblyName System.IO.Compression.FileSystem
        [IO.Compression.ZipFile]::ExtractToDirectory($repoZip, $extractDir)
        if (Test-Path -LiteralPath (Join-Path $extractDir "panel\CSXS\manifest.xml")) {
            $sourceRoot = $extractDir
        } else {
            $subDir = Get-ChildItem -LiteralPath $extractDir -Directory | Select-Object -First 1
            if (-not $subDir -or -not (Test-Path -LiteralPath (Join-Path $subDir.FullName "panel\CSXS\manifest.xml"))) {
                throw "Downloaded archive does not contain panel\CSXS\manifest.xml."
            }
            $sourceRoot = $subDir.FullName
        }
        Write-Host "[+] Package downloaded successfully." -ForegroundColor Green
    }

    $panelSrc = Join-Path $sourceRoot "panel"

    # 3. Obtain & verify Adobe ZXPSignCmd.exe (SHA-256)
    $signer = Join-Path $workDir "ZXPSignCmd.exe"
    $localSigner = Join-Path $sourceRoot "ZXPSignCmd.exe"
    if (Test-Path -LiteralPath $localSigner) {
        Copy-Item -LiteralPath $localSigner -Destination $signer -Force
    } else {
        Write-Host "[*] Obtaining Adobe ZXPSignCmd 4.1.3..." -ForegroundColor Cyan
        Invoke-WebRequest -UseBasicParsing -Uri $zxpUrl -OutFile $signer -TimeoutSec 45
    }

    $actualHash = (Get-FileHash -LiteralPath $signer -Algorithm SHA256).Hash.ToUpperInvariant()
    if ($actualHash -ne $zxpSha256) {
        throw "Adobe ZXPSignCmd SHA-256 hash mismatch! Expected $zxpSha256, got $actualHash"
    }
    Write-Host "[+] Verified Adobe ZXPSignCmd SHA-256." -ForegroundColor Green

    # 4. Sign & verify CEP Extension locally
    Write-Host "[*] Signing MI Packaging Pro CEP panel..." -ForegroundColor Cyan
    $p12Path = Join-Path $workDir "local.p12"
    $zxpPath = Join-Path $workDir "MIP.zxp"
    $certPwd = [guid]::NewGuid().ToString("N")

    & $signer -selfSignedCert BD Dhaka "MI Packaging Pro" "MI Packaging Pro Local Panel" $certPwd $p12Path -validityDays 1095 | Out-Null
    if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $p12Path)) {
        throw "Failed to generate local self-signed certificate."
    }

    & $signer -sign $panelSrc $zxpPath $p12Path $certPwd | Out-Null
    if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $zxpPath)) {
        throw "Failed to sign panel package."
    }

    Remove-Item -LiteralPath $p12Path -Force -ErrorAction SilentlyContinue
    $certPwd = $null

    & $signer -verify $zxpPath | Out-Null
    if ($LASTEXITCODE -ne 0) {
        throw "Signed ZXP verification failed."
    }

    # 5. Extract & install CEP panel to %APPDATA%\Adobe\CEP\extensions\com.mipackaging.pro
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $signedStaging = Join-Path $workDir "signed"
    [IO.Compression.ZipFile]::ExtractToDirectory($zxpPath, $signedStaging)
    if (-not (Test-Path -LiteralPath (Join-Path $signedStaging "CSXS\manifest.xml"))) {
        throw "Extracted package is missing CSXS\manifest.xml."
    }

    $cepRoot = Join-Path $env:APPDATA "Adobe\CEP\extensions"
    [void][IO.Directory]::CreateDirectory($cepRoot)
    $destDir = Join-Path $cepRoot "com.mipackaging.pro"
    $readyDir = Join-Path $env:APPDATA ("Adobe\CEP\MIP-staging-" + [guid]::NewGuid().ToString("N"))
    Copy-Item -LiteralPath $signedStaging -Destination $readyDir -Recurse -Force

    # Remove any previous installed versions & old backup folders cleanly before placing the new build
    $oldBackupRoot = Join-Path $env:APPDATA "MI-Packaging-Backups"
    if (Test-Path -LiteralPath $oldBackupRoot) {
        Remove-Item -LiteralPath $oldBackupRoot -Recurse -Force -ErrorAction SilentlyContinue
    }
    Get-ChildItem -LiteralPath $cepRoot -Directory -ErrorAction SilentlyContinue | Where-Object {
        $_.Name -eq "com.mipackaging.pro" -or $_.Name -like "MI_Packaging_Pro*" -or $_.Name -like "com.mipackaging.*"
    } | ForEach-Object {
        if ($_.Attributes -band [IO.FileAttributes]::ReparsePoint) {
            throw "Existing folder '$($_.FullName)' is a symlink/junction. Please remove it manually."
        }
        Write-Host "[*] Removing previous extension: $($_.FullName)" -ForegroundColor Yellow
        try {
            Remove-Item -LiteralPath $_.FullName -Recurse -Force -ErrorAction Stop
        } catch {
            throw "Could not remove old extension ($($_.Exception.Message)). Please close Adobe Illustrator first and re-run."
        }
    }

    [IO.Directory]::Move($readyDir, $destDir)
    Write-Host "[+] Clean CEP Extension installed: $destDir" -ForegroundColor Green

    # 6. Replace standalone JSX scripts in Documents\Adobe Scripts\MI Packaging Pro (keeps .mip_* user data intact)
    $docsScripts = Join-Path ([Environment]::GetFolderPath('MyDocuments')) "Adobe Scripts\MI Packaging Pro"
    if (Test-Path -LiteralPath $docsScripts) {
        Remove-Item -LiteralPath $docsScripts -Recurse -Force -ErrorAction SilentlyContinue
    }
    [void][IO.Directory]::CreateDirectory($docsScripts)
    $jsxFiles = @("MI-Packaging-Pro.jsx")
    foreach ($jf in $jsxFiles) {
        $srcFile = Join-Path $sourceRoot $jf
        if (Test-Path -LiteralPath $srcFile) {
            Copy-Item -LiteralPath $srcFile -Destination (Join-Path $docsScripts $jf) -Force
        }
    }
    Write-Host "[+] Standalone scripts saved: $docsScripts" -ForegroundColor Green

    # 7. Detect Adobe Illustrator installations & install scripts if writable (Admin)
    $searchRoots = @(
        "C:\Program Files\Adobe",
        (Join-Path ${env:ProgramFiles} "Adobe"),
        "C:\Program Files (x86)\Adobe",
        "D:\Program Files\Adobe"
    ) | Select-Object -Unique

    $detectedVersions = @()
    $scriptTargets = @()
    foreach ($root in $searchRoots) {
        if (Test-Path -LiteralPath $root) {
            $aiDirs = Get-ChildItem -LiteralPath $root -Directory -ErrorAction SilentlyContinue | Where-Object { $_.Name -like "*Illustrator*" }
            foreach ($ai in $aiDirs) {
                $detectedVersions += $ai.Name
                $presetsDir = Join-Path $ai.FullName "Presets"
                if (Test-Path -LiteralPath $presetsDir) {
                    $scriptsDirs = Get-ChildItem -LiteralPath $presetsDir -Directory -Recurse -Filter "Scripts" -ErrorAction SilentlyContinue
                    foreach ($sd in $scriptsDirs) { $scriptTargets += $sd.FullName }
                }
            }
        }
    }

    if ($detectedVersions.Count -gt 0) {
        Write-Host "[*] Detected Illustrator: $($detectedVersions -join ', ')" -ForegroundColor Cyan
        $isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
        if ($isAdmin) {
            foreach ($st in ($scriptTargets | Select-Object -Unique)) {
                foreach ($jf in $jsxFiles) {
                    $srcFile = Join-Path $sourceRoot $jf
                    if (Test-Path -LiteralPath $srcFile) {
                        Copy-Item -LiteralPath $srcFile -Destination (Join-Path $st $jf) -Force -ErrorAction SilentlyContinue
                    }
                }
                Write-Host "    [+] Scripts copied to: $st" -ForegroundColor Gray
            }
        }
    }

    Write-Host ""
    Write-Host "==========================================================" -ForegroundColor Green
    Write-Host " [SUCCESS] MI Packaging Pro 5.0 installed successfully!   " -ForegroundColor Green
    Write-Host "==========================================================" -ForegroundColor Green
    Write-Host ""
    Write-Host "Next Steps:" -ForegroundColor Yellow
    Write-Host "  1. Restart Adobe Illustrator (any version 2019-2026+)." -ForegroundColor White
    Write-Host "  2. In Illustrator, open the Extension Panel:" -ForegroundColor White
    Write-Host "     Window > Extensions > MI Packaging Pro" -ForegroundColor Cyan
    Write-Host "  3. Or run standalone script via:" -ForegroundColor White
    Write-Host "     File > Scripts > Other Script... ($docsScripts)" -ForegroundColor Gray
    Write-Host ""
} catch {
    Write-Host ""
    Write-Host "[X] Installation failed: $($_.Exception.Message)" -ForegroundColor Red
    Write-Host ""
} finally {
    if ($workDir -and (Test-Path -LiteralPath $workDir)) {
        Remove-Item -LiteralPath $workDir -Recurse -Force -ErrorAction SilentlyContinue
    }
}
