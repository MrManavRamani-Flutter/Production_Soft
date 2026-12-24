$ErrorActionPreference = "Stop"

$repo = "MrManavRamani-Flutter/Production_Soft"
$releaseUrl = "https://api.github.com/repos/$repo/releases/latest"

Write-Host "Fetching latest Production Pulse release from GitHub..." -ForegroundColor Cyan
$release = Invoke-RestMethod -Uri $releaseUrl -Headers @{ "User-Agent" = "ProductionPulse-Installer" }

$exeAsset = $release.assets | Where-Object { $_.name -like "*Setup*.exe" } | Select-Object -First 1
if ($exeAsset) {
    $outFile = Join-Path $env:TEMP $exeAsset.name
    Write-Host "Downloading $($exeAsset.name)..." -ForegroundColor Yellow
    Invoke-WebRequest -Uri $exeAsset.browser_download_url -OutFile $outFile
    Write-Host "Running installer..." -ForegroundColor Green
    Start-Process -FilePath $outFile -Wait
    Write-Host "Production Pulse installed successfully!" -ForegroundColor Green
    exit 0
}

$zipAsset = $release.assets | Where-Object { $_.name -like "*.zip" } | Select-Object -First 1
if (-not $zipAsset) {
    throw "No Windows release asset found in latest GitHub Release."
}

$installDir = Join-Path $env:LOCALAPPDATA "Programs\ProductionPulse"
$zipPath = Join-Path $env:TEMP $zipAsset.name
Write-Host "Downloading $($zipAsset.name)..." -ForegroundColor Yellow
Invoke-WebRequest -Uri $zipAsset.browser_download_url -OutFile $zipPath

if (Test-Path $installDir) { Remove-Item -Recurse -Force $installDir }
New-Item -ItemType Directory -Force -Path $installDir | Out-Null
Expand-Archive -Path $zipPath -DestinationPath $installDir -Force

$exePath = Join-Path $installDir "production_pulse.exe"
$desktop = [Environment]::GetFolderPath("Desktop")
$shortcutPath = Join-Path $desktop "Production Pulse.lnk"
$wsh = New-Object -ComObject WScript.Shell
$shortcut = $wsh.CreateShortcut($shortcutPath)
$shortcut.TargetPath = $exePath
$shortcut.WorkingDirectory = $installDir
$shortcut.IconLocation = "$exePath,0"
$shortcut.Description = "Production Pulse - Precision Embroidery Management"
$shortcut.Save()

Write-Host "Installed to $installDir with Desktop shortcut!" -ForegroundColor Green

