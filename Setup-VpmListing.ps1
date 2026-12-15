param(
    [string]$ConfigPath = ""
)

$ErrorActionPreference = "Continue"
$ghHost = "github.com"
$utf8NoBom = New-Object System.Text.UTF8Encoding $false
$scriptDir = if ($PSScriptRoot) { $PSScriptRoot } else { (Get-Location).Path }
if (-not $ConfigPath) { $ConfigPath = Join-Path $scriptDir "vpm-manager.config.json" }

Write-Host "`n================ VPM Listing Repository Setup ================" -ForegroundColor Cyan

$cfg = if (Test-Path $ConfigPath) { Get-Content $ConfigPath -Raw | ConvertFrom-Json } else { $null }
$detUser = if ($cfg -and $cfg.githubUser) { $cfg.githubUser } else { (gh api user --jq '.login' 2>$null).Trim() }

$u = Read-Host "GitHub Username [Enter for '$detUser']"
if ([string]::IsNullOrWhiteSpace($u)) { $u = $detUser }; $u = $u.Trim()

$defaultRepo = if ($cfg -and $cfg.listingRepo) { $cfg.listingRepo } else { "$u-vpm-listing" }
$listingRepo = Read-Host "New VPM Listing GitHub Repo Name [Enter for '$defaultRepo']"
if ([string]::IsNullOrWhiteSpace($listingRepo)) { $listingRepo = $defaultRepo }; $listingRepo = $listingRepo.Trim()

$defaultVpmDir = if ($cfg -and $cfg.localVpmDir) { $cfg.localVpmDir } else { Join-Path (Split-Path $scriptDir -Parent) "VPM" }
$vpmDir = Read-Host "Local Folder Path for VPM Listing Repo [Enter for '$defaultVpmDir']"
if ([string]::IsNullOrWhiteSpace($vpmDir)) { $vpmDir = $defaultVpmDir }; $vpmDir = $vpmDir.Trim()

$defaultPkgDir = if ($cfg -and $cfg.packagesDir) { $cfg.packagesDir } else { Split-Path $scriptDir -Parent }
$pkgDir = Read-Host "Local VPM Packages Folder to Scan for Repos [Enter for '$defaultPkgDir']"
if ([string]::IsNullOrWhiteSpace($pkgDir)) { $pkgDir = $defaultPkgDir }; $pkgDir = $pkgDir.Trim()

$defaultTitle = ($listingRepo -replace '-', ' ')
$title = Read-Host "VPM Listing Display Name [Enter for '$defaultTitle']"
if ([string]::IsNullOrWhiteSpace($title)) { $title = $defaultTitle }

$desc = Read-Host "VPM Listing Description [Enter for 'Official VPM package listing for $u.']"
if ([string]::IsNullOrWhiteSpace($desc)) { $desc = "Official VPM package listing for $u." }

# 1. Create repo directly from VRChat's official template (or clone if it already exists)
if (-not (Test-Path $vpmDir)) {
    if (-not $(cmd /c "gh repo view $u/$listingRepo >nul 2>&1"; $LASTEXITCODE -eq 0)) {
        Write-Host "Creating $u/$listingRepo from VRChat's official template..." -ForegroundColor Cyan
        gh repo create "$u/$listingRepo" --template "vrchat-community/template-package-listing" --public --description $desc --clone
        if (Test-Path $listingRepo) { Move-Item -Path $listingRepo -Destination $vpmDir -Force }
    } else {
        git clone (@("https:/", $ghHost, $u, "$listingRepo.git") -join "/") $vpmDir
    }
}

# 2. Scan local packages folder for existing VPM packages
$reposList = @()
if (Test-Path $pkgDir) {
    Get-ChildItem -LiteralPath $pkgDir -Directory | Sort-Object Name | ForEach-Object {
        if (Test-Path (Join-Path $_.FullName "package.json")) {
            $reposList += "$u/$($_.Name -replace ' ', '-')"
        }
    }
}

# 3. Update source.json cleanly using VRChat's template structure
$pagesUrl = "https://" + $u.ToLower() + ".github.io/" + $listingRepo + "/index.json"
$srcPath = Join-Path $vpmDir "source.json"
$srcObj = [ordered]@{
    name        = $title
    id          = "com.$($u.ToLower()).vpm-listing"
    url         = $pagesUrl
    author      = [ordered]@{
        name = $u
        url  = (@("https:/", $ghHost, $u) -join "/")
    }
    description = $desc
    infoLink    = [ordered]@{
        url  = (@("https:/", $ghHost, $u) -join "/")
        text = "View on GitHub"
    }
    githubRepos = $reposList
}
[IO.File]::WriteAllText($srcPath, ($srcObj | ConvertTo-Json -Depth 6) + "`n", $utf8NoBom)

# 4. Patch .NET 6.0 into VRChat's template workflow if not already present
$wfPath = Join-Path $vpmDir ".github\workflows\build-listing.yml"
if (Test-Path $wfPath) {
    $wfText = [IO.File]::ReadAllText($wfPath)
    if ($wfText -notmatch 'setup-dotnet') {
        $dotnetStep = "      - name: Setup .NET 6`n        uses: actions/setup-dotnet@v4`n        with:`n          dotnet-version: 6.0.x`n`n      - name: Restore Cache"
        $wfText = $wfText.Replace("      - name: Restore Cache", $dotnetStep)
        [IO.File]::WriteAllText($wfPath, $wfText, $utf8NoBom)
    }
}

# 5. Commit, push, and enable GitHub Pages
Push-Location $vpmDir
try {
    if (-not (Test-Path ".git")) { git init -b main }
    $remoteUri = (@("https:/", $ghHost, $u, "$listingRepo.git") -join "/")
    git remote remove origin 2>$null
    git remote add origin $remoteUri
    git add -A
    git commit -m "Configure VPM listing for $u"
    git push -f -u origin main
    gh api -X POST "repos/$u/$listingRepo/pages" -f build_type="workflow" 2>$null | Out-Null
}
finally { Pop-Location }

# 6. Save config
$updatedCfg = [ordered]@{
    githubUser      = $u
    listingRepo     = $listingRepo
    packagesDir     = if ($cfg -and $cfg.packagesDir) { $cfg.packagesDir } else { $pkgDir }
    localVpmDir     = $vpmDir
    assemblyPrefix  = if ($cfg -and $cfg.assemblyPrefix) { $cfg.assemblyPrefix } else { ($u.Substring(0,1).ToUpper() + $u.Substring(1)) }
    listingWorkflow = "build-listing.yml"
}
[IO.File]::WriteAllText($ConfigPath, ($updatedCfg | ConvertTo-Json -Depth 4), $utf8NoBom)

Write-Host "`nVPM Listing configured!" -ForegroundColor Green
Write-Host "VCC / ALCOM Feed URL: $pagesUrl" -ForegroundColor Yellow
Read-Host "`nPress Enter to continue"
