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
if ([string]::IsNullOrWhiteSpace($u)) { $u = $detUser }
$u = $u.Trim()

$defaultRepo = if ($cfg -and $cfg.listingRepo) { $cfg.listingRepo } else { "$u-vpm-listing" }
$listingRepo = Read-Host "New VPM Listing GitHub Repo Name [Enter for '$defaultRepo']"
if ([string]::IsNullOrWhiteSpace($listingRepo)) { $listingRepo = $defaultRepo }
$listingRepo = $listingRepo.Trim()

$defaultVpmDir = if ($cfg -and $cfg.localVpmDir) { $cfg.localVpmDir } else { Join-Path (Split-Path $scriptDir -Parent) "VPM" }
$vpmDir = Read-Host "Local Folder Path for VPM Listing Repo [Enter for '$defaultVpmDir']"
if ([string]::IsNullOrWhiteSpace($vpmDir)) { $vpmDir = $defaultVpmDir }
$vpmDir = $vpmDir.Trim()

$defaultPkgDir = if ($cfg -and $cfg.packagesDir) { $cfg.packagesDir } else { Split-Path $scriptDir -Parent }
$pkgDir = Read-Host "Local VPM Packages Folder to Scan for Repos [Enter for '$defaultPkgDir']"
if ([string]::IsNullOrWhiteSpace($pkgDir)) { $pkgDir = $defaultPkgDir }
$pkgDir = $pkgDir.Trim()

$defaultTitle = ($listingRepo -replace '-', ' ')
$title = Read-Host "VPM Listing Display Name [Enter for '$defaultTitle']"
if ([string]::IsNullOrWhiteSpace($title)) { $title = $defaultTitle }

$desc = Read-Host "VPM Listing Description [Enter for 'Official VPM package listing for $u.']"
if ([string]::IsNullOrWhiteSpace($desc)) { $desc = "Official VPM package listing for $u." }

$updatedCfg = [ordered]@{
    githubUser      = $u
    listingRepo     = $listingRepo
    packagesDir = if ($cfg -and $cfg.packagesDir) { $cfg.packagesDir } else { $pkgDir }
    localVpmDir     = $vpmDir
    assemblyPrefix  = if ($cfg -and $cfg.assemblyPrefix) { $cfg.assemblyPrefix } else { ($u.Substring(0,1).ToUpper() + $u.Substring(1)) }
    listingWorkflow = "build-listing.yml"
}
[IO.File]::WriteAllText($ConfigPath, ($updatedCfg | ConvertTo-Json -Depth 4), $utf8NoBom)

New-Item -ItemType Directory -Path $vpmDir -Force | Out-Null

$reposList = @()
if (Test-Path $pkgDir) {
    Get-ChildItem -LiteralPath $pkgDir -Directory | Sort-Object Name | ForEach-Object {
        if (Test-Path (Join-Path $_.FullName "package.json")) {
            $rName = $_.Name -replace ' ', '-'
            $reposList += "$u/$rName"
        }
    }
}

$pagesUrl = "https://" + $u.ToLower() + ".github.io/" + $listingRepo + "/index.json"
$sourceObj = [ordered]@{
    name        = $title
    id          = "com.$($u.ToLower()).vpm-listing"
    url         = $pagesUrl
    author      = [ordered]@{
        name = $u
        url  = "https://" + $ghHost + "/" + $u
    }
    description = $desc
    infoLink    = [ordered]@{
        url  = "https://" + $ghHost + "/" + $u + "/" + $listingRepo
        text = "View on GitHub"
    }
    githubRepos = $reposList
    packages    = @()
}
$sourceJson = ($sourceObj | ConvertTo-Json -Depth 6) -replace '"packages":\s*null', '"packages": []'
[IO.File]::WriteAllText((Join-Path $vpmDir "source.json"), $sourceJson + "`n", $utf8NoBom)

$wfDir = Join-Path $vpmDir ".github\workflows"
New-Item -ItemType Directory -Path $wfDir -Force | Out-Null

$buildLines = @(
    'name: Build Repo Listing',
    '',
    'on:',
    '  workflow_dispatch:',
    '  push:',
    '    branches: main',
    '    paths: source.json',
    '',
    'permissions:',
    '  contents: read',
    '  pages: write',
    '  id-token: write',
    '',
    'concurrency:',
    '  group: "pages"',
    '  cancel-in-progress: true',
    '',
    'env:',
    '  listPublishDirectory: Website',
    '  pathToCi: ci',
    '',
    'jobs:',
    '  build-listing:',
    '    name: build-listing',
    '    environment:',
    '      name: github-pages',
    '      url: ${{ steps.deployment.outputs.page_url }}',
    '    runs-on: ubuntu-latest',
    '    steps:',
    '      - uses: actions/checkout@v4',
    '      - uses: actions/checkout@v4',
    '        with:',
    '          repository: vrchat-community/package-list-action',
    '          path: ${{env.pathToCi}}',
    '          clean: false',
    '',
    '      - name: Setup .NET 6',
    '        uses: actions/setup-dotnet@v4',
    '        with:',
    '          dotnet-version: 6.0.x',
    '',
    '      - name: Restore Cache',
    '        uses: actions/cache@v4',
    '        with:',
    '          path: |',
    '            ${{env.pathToCi}}/.nuke/temp',
    '            ~/.nuget/packages',
    '          key: ${{ runner.os }}-${{ hashFiles(''**/global.json'', ''**/*.csproj'') }}',
    '',
    '      - name: Check if Pages index.json exists',
    '        id: check_pages',
    '        shell: bash',
    '        run: |',
    '          URL=$(node -p "require(''./source.json'').url")',
    '          CODE=$(curl -s -o /dev/null -w "%{http_code}" "$URL" || echo "404")',
    '          echo "code=$CODE" >> "$GITHUB_OUTPUT"',
    '          HAS_REPOS=$(node -p "(require(''./source.json'').githubRepos||[]).length > 0")',
    '          echo "has_repos=$HAS_REPOS" >> "$GITHUB_OUTPUT"',
    '          if [ "$CODE" != "200" ] || [ "$HAS_REPOS" != "true" ]; then',
    '            mkdir -p "$GITHUB_WORKSPACE/${{env.listPublishDirectory}}"',
    '            printf ''{"name":"VPM Listing","id":"com.vpm.listing","url":"%s","author":{"name":"VPM Creator"},"packages":{}}\n'' "$URL" > "$GITHUB_WORKSPACE/${{env.listPublishDirectory}}/index.json"',
    '            printf ''<!doctype html><html><body style="font-family:sans-serif;max-width:640px;margin:4rem auto;padding:1rem"><h1>VPM Package Listing</h1><p>Repository initialized. Add a package via Bump-Menu.ps1 to populate this catalog.</p></body></html>\n'' > "$GITHUB_WORKSPACE/${{env.listPublishDirectory}}/index.html"',
    '          fi',
    '',
    '      - name: Build Package Version Listing',
    '        if: steps.check_pages.outputs.code == ''200'' && steps.check_pages.outputs.has_repos == ''true''',
    '        run: cp source.json ${{env.pathToCi}}/source.json && ${{env.pathToCi}}/build.cmd BuildMultiPackageListing --root ${{env.pathToCi}} --list-publish-directory $GITHUB_WORKSPACE/${{env.listPublishDirectory}}',
    '        env:',
    '          GITHUB_TOKEN: ${{ secrets.GITHUB_TOKEN }}',
    '',
    '      - name: Setup Pages',
    '        uses: actions/configure-pages@v5',
    '        with:',
    '          enablement: true',
    '',
    '      - name: Ensure Website folder exists
        shell: bash
        run: mkdir -p "$GITHUB_WORKSPACE/${{env.listPublishDirectory}}"

      - name: Upload artifact',
    '        uses: actions/upload-pages-artifact@v4',
    '        with:',
    '          path: ${{env.listPublishDirectory}}',
    '',
    '      - name: Deploy to GitHub Pages',
    '        id: deployment',
    '        uses: actions/deploy-pages@v4'
)
[IO.File]::WriteAllText((Join-Path $wfDir "build-listing.yml"), ($buildLines -join "`n") + "`n", $utf8NoBom)

Push-Location $vpmDir
try {
    if (-not (Test-Path ".git")) { git init -b main }
    git add -A
    git commit -m "Initial VPM listing setup"

    git remote remove origin 2>$null
    if (-not (gh repo view "$u/$listingRepo" 2>$null)) {
        Write-Host "Creating GitHub repository $u/$listingRepo..." -ForegroundColor Cyan
        gh repo create "$u/$listingRepo" --public --description $desc --source=. --remote=origin --push
    } else {
        $rUrl = "https://" + $ghHost + "/" + $u + "/" + $listingRepo + ".git"; git remote add origin $rUrl; git push -f -u origin main
    }

        
    Write-Host "Enabling GitHub Pages..." -ForegroundColor Cyan
    gh api -X POST "repos/$u/$listingRepo/pages" -f build_type="workflow" 2>$null | Out-Null
    Start-Sleep -Seconds 5

    Write-Host "Triggering initial VPM listing build..." -ForegroundColor Cyan
    Start-Sleep -Seconds 3
    gh workflow run "build-listing.yml" --repo "$u/$listingRepo" 2>$null
    Write-Host "Waiting for build workflow..." -ForegroundColor Cyan
    Start-Sleep -Seconds 10
    $runId = gh run list --repo "$u/$listingRepo" --workflow="build-listing.yml" --limit 1 --json databaseId --jq '.[0].databaseId'
    if ($runId) {
        gh run watch $runId --repo "$u/$listingRepo"
        if ($LASTEXITCODE -ne 0) { Write-Host "
Listing build failed! Check logs with: gh run view $runId --repo $u/$listingRepo --log-failed" -ForegroundColor Red; Read-Host "Press Enter"; return }
    }
}
finally {
    Pop-Location
}

$updatedCfg = [ordered]@{
    githubUser      = $u
    listingRepo     = $listingRepo
    packagesDir = if ($cfg -and $cfg.packagesDir) { $cfg.packagesDir } else { $pkgDir }
    localVpmDir     = $vpmDir
    assemblyPrefix  = if ($cfg -and $cfg.assemblyPrefix) { $cfg.assemblyPrefix } else { ($u.Substring(0,1).ToUpper() + $u.Substring(1)) }
    listingWorkflow = "build-listing.yml"
}
[IO.File]::WriteAllText($ConfigPath, ($updatedCfg | ConvertTo-Json -Depth 4), $utf8NoBom)

Write-Host "`nVPM Listing is live!" -ForegroundColor Green
Write-Host "VCC / ALCOM Feed URL: $pagesUrl" -ForegroundColor Yellow
Read-Host "`nPress Enter to continue"
