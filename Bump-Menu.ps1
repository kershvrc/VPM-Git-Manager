$ErrorActionPreference = "Stop"
$scriptDir = if ($PSScriptRoot) { $PSScriptRoot } else { (Get-Location).Path }
$configPath = Join-Path $scriptDir "vpm-manager.config.json"

if (-not (Test-Path $configPath)) {
    Write-Host "=== First-Time VPM & Git Manager Setup ===" -ForegroundColor Cyan
    $det = (gh api user --jq '.login' 2>$null).Trim()
    $inU = Read-Host "GitHub Username [Enter for '$det']"; if (-not $inU) { $inU = $det }
    $inL = Read-Host "VPM Listing GitHub Repo Name (e.g. my-vpm-listing)"
    $inD = Read-Host "Local VPM Packages Folder [Enter for '$scriptDir']"; if (-not $inD) { $inD = $scriptDir }
    $inV = Read-Host "Local VPM Listing Repo Folder (optional, e.g. C:\VPM)"
    $defP = if ($inU) { $inU.Substring(0,1).ToUpper() + $inU.Substring(1) } else { "MyVPM" }
    $inP = Read-Host "C# Assembly / Namespace Prefix [Enter for '$defP']"; if (-not $inP) { $inP = $defP }

    $newCfg = [ordered]@{
        githubUser      = $inU.Trim()
        listingRepo     = $inL.Trim()
        packagesDir     = $inD.Trim()
        localVpmDir     = $inV.Trim()
        assemblyPrefix  = $inP.Trim()
        listingWorkflow = "build-listing.yml"
    }
    [IO.File]::WriteAllText($configPath, ($newCfg | ConvertTo-Json -Depth 4), (New-Object System.Text.UTF8Encoding $false))
    Write-Host "Saved settings to $configPath`n" -ForegroundColor Green
}

$cfg = Get-Content $configPath -Raw | ConvertFrom-Json
$u = $cfg.githubUser
$listingRepo = $cfg.listingRepo
$baseDir = $cfg.packagesDir
$vpmDir = $cfg.localVpmDir
$asmPrefix = $cfg.assemblyPrefix
$ghHost = "github.com"
$utf8NoBom = New-Object System.Text.UTF8Encoding $false

function Get-VpmPackages {
    $list = @()
    $idx = 1
    if (-not (Test-Path $baseDir)) { return @() }; Get-ChildItem -LiteralPath $baseDir -Directory | Sort-Object Name | ForEach-Object {
        $pkgPath = Join-Path $_.FullName "package.json"
        if (-not (Test-Path $pkgPath)) { return }
        $pkgObj = Get-Content $pkgPath -Raw | ConvertFrom-Json
        Push-Location $_.FullName
        $branch = (git rev-parse --abbrev-ref HEAD 2>$null).Trim()
        if (-not $branch) { $branch = "main" }
        $dirty = if (git status --porcelain 2>$null) { "MODIFIED" } else { "Clean" }
        Pop-Location
        $list += [PSCustomObject]@{
            Num = $idx; Folder = $_.Name; RepoName = ($_.Name -replace ' ', '-')
            PackageName = $pkgObj.name; Version = $pkgObj.version
            Branch = $branch; Status = $dirty; Path = $_.FullName
        }
        $idx++
    }
    return $list
}

function Get-SuggestedVersion($currentVer, $branch) {
    if ($currentVer -like "*-testing.*") {
        $parts = $currentVer -split '-testing\.'
        $num = 0
        if ([int]::TryParse($parts[1], [ref]$num)) { return "$($parts[0])-testing.$($num + 1)" }
    }
    $clean = ($currentVer -split '-')[0]
    $segs = $clean -split '\.'
    if ($segs.Count -eq 3) {
        $patch = 0
        if ([int]::TryParse($segs[2], [ref]$patch)) {
            $next = "$($segs[0]).$($segs[1]).$($patch + 1)"
            if ($branch -eq "testing") { return "$next-testing.1" }
            return $next
        }
    }
    return $currentVer
}

function Rebuild-VpmListing {
    if ([string]::IsNullOrWhiteSpace($listingRepo)) { return }

    $pushedSource = $false
    if (-not [string]::IsNullOrWhiteSpace($vpmDir) -and (Test-Path (Join-Path $vpmDir "source.json"))) {
        $sourcePath = Join-Path $vpmDir "source.json"
        $srcObj = Get-Content $sourcePath -Raw | ConvertFrom-Json
        $currentRepos = @($srcObj.githubRepos)
        $added = @()

        if (Test-Path $baseDir) {
            Get-ChildItem -LiteralPath $baseDir -Directory | Sort-Object Name | ForEach-Object {
                if (Test-Path (Join-Path $_.FullName "package.json")) {
                    $rName = $_.Name -replace ' ', '-'
                    $entry = "$u/$rName"
                    if ($currentRepos -notcontains $entry) {
                        $currentRepos += $entry
                        $added += $entry
                    }
                }
            }
        }

        if ($added.Count -gt 0) {
            Write-Host "`nSyncing $($added.Count) local package repo(s) into source.json:" -ForegroundColor Cyan
            $added | ForEach-Object { Write-Host "  + $_" -ForegroundColor Green }
            $srcObj.githubRepos = $currentRepos | Sort-Object -Unique
            $jsonOut = ($srcObj | ConvertTo-Json -Depth 6) -replace '"packages":\s*null', '"packages": []'
            [IO.File]::WriteAllText($sourcePath, $jsonOut + "`n", $utf8NoBom)

            Push-Location $vpmDir
            try {
                git add source.json
                git commit -m "chore: sync $($added.Count) package repo(s) to source.json"
                git push origin main
                $pushedSource = $true
            }
            finally { Pop-Location }
        }
    }

    Write-Host "`nRebuilding $listingRepo VPM listing..." -ForegroundColor Cyan
    if (-not $pushedSource) {
        gh workflow run $listingWorkflow --repo "$u/$listingRepo"
    }
    Start-Sleep -Seconds 6
    $id = gh run list --repo "$u/$listingRepo" --workflow=$listingWorkflow --limit 1 --json databaseId --jq '.[0].databaseId'
    if ($id) { gh run watch $id --repo "$u/$listingRepo" }
}

function Publish-Package($sel, $targetBranch, $newVer, $commitMsg) {
    Push-Location $sel.Path
    try {
        if ($targetBranch -ne $sel.Branch) {
            git fetch origin 2>$null
            git checkout $targetBranch
            git pull origin $targetBranch 2>$null
        }
        $pkgJsonPath = Join-Path $sel.Path "package.json"
        $pkgObj = Get-Content $pkgJsonPath -Raw | ConvertFrom-Json
        $pkgObj.version = $newVer
        $pkgObj.url = "https://" + $ghHost + "/" + $u + "/" + $sel.RepoName + "/releases/download/" + $newVer + "/" + $sel.PackageName + "-" + $newVer + ".zip"
        [System.IO.File]::WriteAllText($pkgJsonPath, ($pkgObj | ConvertTo-Json -Depth 10), $utf8NoBom)

        Write-Host "Pushing $($sel.Folder) ($targetBranch) -> v$newVer..." -ForegroundColor Cyan
        git add -A
        git commit -m $commitMsg
        git push -u origin $targetBranch
    }
    finally { Pop-Location }
}

while ($true) {
    $packages = Get-VpmPackages
    Write-Host "`n================ $asmPrefix VPM & Git Manager ================" -ForegroundColor Cyan
    $packages | Format-Table Num, Folder, Version, Branch, Status, PackageName -AutoSize
    Write-Host "Actions:" -ForegroundColor Yellow
    Write-Host "  [1-$($packages.Count)] Bump & release package(s) (comma-separated, e.g. 1,4,9)"
    Write-Host "  [A]   Bump & release ALL packages at once"
    Write-Host "  [M]   Bump & release ALL MODIFIED packages only"
    Write-Host "  [D]   View uncommitted changes (status & diff) for a package"
    Write-Host "  [G]   Apply a clipboard git diff & release a new version"
    Write-Host "  [B]   Switch or create branch on a package"
    Write-Host "  [N]   New Package (scaffold asmdefs, U# asset, repo, and add to VPM)"
    Write-Host "  [V]   Setup / Create a new VPM listing repo (Setup-VpmListing.ps1)"
    Write-Host "  [U]   Update & push VPM listing repo (README, banner photo, source.json)"
    Write-Host "  [R]   Rebuild VPM listing site only"
    Write-Host "  [Q]   Quit`n"

    $choice = (Read-Host "Select action or package number(s)").Trim()
    if ($choice -match '^[Qq]$') { break }
    if ($choice -match '^[Nn]$') {
        $fn = (Read-Host "`nFolder name in '$baseDir' (existing or new, e.g. UdonPortal)").Trim()
        if (-not $fn) { continue }
        $pd = Join-Path $baseDir $fn
        New-Item -ItemType Directory -Path $pd -Force | Out-Null

        $rn = $fn -replace ' ', '-'
        $cid = ($fn -replace '[^a-zA-Z0-9]', '').ToLower()
        $pb = ($fn -replace '[^a-zA-Z0-9]', '')
        $pn = "com.$u.$cid"
        $dn = Read-Host "Display name [$fn]"; if (-not $dn) { $dn = $fn }
        $isUdon = (Read-Host "VRChat UdonSharp tool? [Y/n]") -notmatch '^[Nn]$'
        $hasEd = (Test-Path "$pd\Editor") -or ((Read-Host "Create Editor folder & .asmdef? [y/N]") -match '^[Yy]$')
        if ($hasEd -and -not (Test-Path "$pd\Editor")) { New-Item -ItemType Directory -Path "$pd\Editor" -Force | Out-Null }

        $po = [ordered]@{
            name = $pn; displayName = $dn; version = "0.0.1"; unity = "2022.3"
            description = "$dn tool for VRChat."
            url = "https://" + $ghHost + "/" + $u + "/" + $rn + "/releases/download/0.0.1/" + $pn + "-0.0.1.zip"
            author = [ordered]@{ name = $u; url = "https://" + $ghHost + "/" + $u }
        }
        if ($isUdon) { $po["vpmDependencies"] = [ordered]@{ "com.vrchat.worlds" = ">=3.5.0" } }
        [IO.File]::WriteAllText("$pd\package.json", ($po | ConvertTo-Json -Depth 6), $utf8NoBom)

        $md5 = [System.Security.Cryptography.MD5]::Create()
        $prefix = if ($asmPrefix) { $asmPrefix } else { "MyVPM" }
        $rtName = "$prefix.$pb"
        $rtGuid = ([BitConverter]::ToString($md5.ComputeHash([Text.Encoding]::UTF8.GetBytes("$pn.rt"))) -replace '-','').ToLower()
        $rtRefs = if ($isUdon) { @("VRC.SDK3","VRC.SDKBase","VRC.Udon","UdonSharp.Runtime","Unity.TextMeshPro","VRC.Udon.Serialization.OdinSerializer") } else { @("Unity.TextMeshPro") }
        $rtObj = [ordered]@{
            name = $rtName; rootNamespace = $rtName; references = $rtRefs
            includePlatforms = @(); excludePlatforms = @(); allowUnsafeCode = $false
            overrideReferences = $false; precompiledReferences = @(); autoReferenced = $true
            defineConstraints = @(); versionDefines = @(); noEngineReferences = $false
        }
        [IO.File]::WriteAllText("$pd\$rtName.asmdef", ($rtObj | ConvertTo-Json -Depth 6), $utf8NoBom)
        [IO.File]::WriteAllText("$pd\$rtName.asmdef.meta", "fileFormatVersion: 2`nguid: $rtGuid`nAssemblyDefinitionImporter:`n  externalObjects: {}`n  userData: `n  assetBundleName: `n  assetBundleVariant: `n", $utf8NoBom)

        if ($isUdon) {
            $ag = ([BitConverter]::ToString($md5.ComputeHash([Text.Encoding]::UTF8.GetBytes("$pn.usharp.def"))) -replace '-','').ToLower()
            $ay = "%YAML 1.1`n%TAG !u! tag:unity3d.com,2011:`n--- !u!114 &11400000`nMonoBehaviour:`n  m_ObjectHideFlags: 0`n  m_CorrespondingSourceObject: {fileID: 0}`n  m_PrefabInstance: {fileID: 0}`n  m_PrefabAsset: {fileID: 0}`n  m_GameObject: {fileID: 0}`n  m_Enabled: 1`n  m_EditorHideFlags: 0`n  m_Script: {fileID: 11500000, guid: 5136146375e9a0a498a72a0091b40cc1, type: 3}`n  m_Name: $rtName`n  m_EditorClassIdentifier: `n  sourceAssembly: {fileID: 5897886265953266890, guid: $rtGuid, type: 3}`n"
            [IO.File]::WriteAllText("$pd\$rtName.asset", $ay, $utf8NoBom)
            [IO.File]::WriteAllText("$pd\$rtName.asset.meta", "fileFormatVersion: 2`nguid: $ag`nNativeFormatImporter:`n  externalObjects: {}`n  mainObjectFileID: 11400000`n  userData: `n  assetBundleName: `n  assetBundleVariant: `n", $utf8NoBom)
        }

        if ($hasEd) {
            $edDir = (Get-ChildItem -LiteralPath $pd -Directory -Filter "Editor" -Recurse | Select-Object -First 1).FullName
            $edName = "$prefix.$pb.Editor"
            $eg = ([BitConverter]::ToString($md5.ComputeHash([Text.Encoding]::UTF8.GetBytes("$pn.ed"))) -replace '-','').ToLower()
            $edRefs = if ($isUdon) { @($rtName,"VRC.SDK3","VRC.SDK3.Editor","VRC.SDKBase","VRC.SDKBase.Editor","VRC.Udon","VRC.Udon.Editor","UdonSharp.Runtime","UdonSharp.Editor","Unity.TextMeshPro","VRC.Udon.Serialization.OdinSerializer") } else { @($rtName,"Unity.TextMeshPro") }
            $edObj = [ordered]@{
                name = $edName; rootNamespace = $edName; references = $edRefs
                includePlatforms = @("Editor"); excludePlatforms = @(); allowUnsafeCode = $false
                overrideReferences = $false; precompiledReferences = @(); autoReferenced = $true
                defineConstraints = @(); versionDefines = @(); noEngineReferences = $false
            }
            [IO.File]::WriteAllText("$edDir\$edName.asmdef", ($edObj | ConvertTo-Json -Depth 6), $utf8NoBom)
            [IO.File]::WriteAllText("$edDir\$edName.asmdef.meta", "fileFormatVersion: 2`nguid: $eg`nAssemblyDefinitionImporter:`n  externalObjects: {}`n  userData: `n  assetBundleName: `n  assetBundleVariant: `n", $utf8NoBom)
        }

        New-Item -ItemType Directory -Path "$pd\.github\workflows" -Force | Out-Null
        $wf = "name: Build VPM Package Release`non:`n  push:`n    branches: [main, testing]`npermissions:`n  contents: write`njobs:`n  build:`n    runs-on: ubuntu-latest`n    steps:`n      - uses: actions/checkout@v4`n      - id: p`n        run: |`n          echo `"name=`$(node -p `"require('./package.json').name`")`" >> `$GITHUB_OUTPUT`n          echo `"version=`$(node -p `"require('./package.json').version`")`" >> `$GITHUB_OUTPUT`n      - run: mkdir -p dist && zip -r `"dist/`${{ steps.p.outputs.name }}-`${{ steps.p.outputs.version }}.zip`" . -x `".git/*`" `".github/*`" `"dist/*`"`n      - uses: softprops/action-gh-release@v2`n        with:`n          tag_name: `${{ steps.p.outputs.version }}`n          files: |`n            dist/*.zip`n            package.json`n"
        [IO.File]::WriteAllText("$pd\.github\workflows\vpm-release.yml", $wf, $utf8NoBom)

        Push-Location $pd
        if (-not (Test-Path ".git")) { git init -b main }
        git add -A; git commit -m "Initial commit v0.0.1"
        if (-not $(cmd /c "gh repo view $u/$rn >nul 2>&1"; $LASTEXITCODE -eq 0)) { gh repo create "$u/$rn" --public --source=. --remote=origin --push } else { git push -u origin main }
        Pop-Location

        $vpmPath = $vpmDir
        if (Test-Path "$vpmPath\source.json") {
            Push-Location $vpmPath
            $so = Get-Content "source.json" -Raw | ConvertFrom-Json
            if ($so.githubRepos -notcontains "$u/$rn") {
                $so.githubRepos = @($so.githubRepos) + "$u/$rn" | Sort-Object
                [IO.File]::WriteAllText("$vpmPath\source.json", (($so | ConvertTo-Json -Depth 6) -replace '"packages":\s*null','"packages": []'), $utf8NoBom)
                git add source.json; git commit -m "Add $rn"; git push
            }
            Pop-Location
        }
        Start-Sleep -Seconds 15
        Rebuild-VpmListing
        Write-Host "`nCreated and published $pn v0.0.1!" -ForegroundColor Green
        continue
    }
    if ($choice -match '^[Vv]$') {
        $setupTool = Join-Path $scriptDir "Setup-VpmListing.ps1"
        if (Test-Path $setupTool) {
            & $setupTool -ConfigPath $configPath
            if (Test-Path $configPath) {
                $cfg = Get-Content $configPath -Raw | ConvertFrom-Json
                $u = $cfg.githubUser
                $listingRepo = $cfg.listingRepo
                $baseDir = $cfg.packagesDir
                $vpmDir = $cfg.localVpmDir
                $asmPrefix = $cfg.assemblyPrefix
            }
        } else {
            Write-Host "Setup-VpmListing.ps1 not found in $scriptDir" -ForegroundColor Red
        }
        continue
    }
    if ($choice -match '^[Uu]$') {
        $targetVpm = $vpmDir
        if ([string]::IsNullOrWhiteSpace($targetVpm) -or -not (Test-Path $targetVpm)) {
            $targetVpm = (Read-Host "`nEnter path to your local VPM listing repo (e.g. C:\VPM)").Trim('"').Trim()
            if ([string]::IsNullOrWhiteSpace($targetVpm) -or -not (Test-Path $targetVpm)) {
                Write-Host "Invalid folder path." -ForegroundColor Red
                continue
            }
            $vpmDir = $targetVpm
            $cfg.localVpmDir = $vpmDir
            [IO.File]::WriteAllText($configPath, ($cfg | ConvertTo-Json -Depth 4), $utf8NoBom)
            Write-Host "Saved VPM repo path to $configPath" -ForegroundColor Green
        }

        Push-Location $targetVpm
        try {
            $changes = git status -s
            if (-not $changes) {
                Write-Host "`nNo uncommitted changes in $targetVpm." -ForegroundColor Yellow
            } else {
                Write-Host "`nChanges in ${targetVpm}:" -ForegroundColor Cyan
                $changes | ForEach-Object { Write-Host "  $_" }
                $msg = Read-Host "`nCommit message [Enter for 'docs: update VPM listing assets']"
                if ([string]::IsNullOrWhiteSpace($msg)) { $msg = "docs: update VPM listing assets" }

                git add -A
                git commit -m $msg
                git push origin main
                Write-Host "`nPushed changes to VPM listing repo!" -ForegroundColor Green
            }

            if ((Read-Host "Trigger VPM listing website rebuild now? [y/N]") -match '^[Yy]$') {
                Rebuild-VpmListing
            }
        }
        finally {
            Pop-Location
        }
        continue
    }
    if ($choice -match '^[Rr]$') { Rebuild-VpmListing; continue }

    if ($choice -match '^[Dd]$') {
        $num = [int](Read-Host "Enter package number to inspect")
        $sel = $packages | Where-Object { $_.Num -eq $num }
        if (-not $sel) { Write-Host "Invalid selection." -ForegroundColor Red; continue }
        Push-Location $sel.Path
        Write-Host "`n=== Changes in $($sel.Folder) ($($sel.Branch)) ===" -ForegroundColor Cyan
        $shortStatus = git status -s
        if (-not $shortStatus) { Write-Host "Working tree is clean." -ForegroundColor Green }
        else {
            $shortStatus | ForEach-Object { Write-Host "  $_" }
            if ((Read-Host "`nShow line-by-line code diff? [Y/n]") -notmatch '^[Nn]$') { git --no-pager diff }
        }
        Pop-Location
        Read-Host "`nPress Enter to return to menu"
        continue
    }

    if ($choice -match '^[Gg]$') {
        $num = [int](Read-Host "Enter package number to apply diff to")
        $sel = $packages | Where-Object { $_.Num -eq $num }
        if (-not $sel) { Write-Host "Invalid selection." -ForegroundColor Red; continue }

        Write-Host "`nCopy your unified diff (diff --git ...) to your clipboard, then press Enter." -ForegroundColor Cyan
        $typed = Read-Host "Press Enter to read from clipboard"
        $diffText = Get-Clipboard -Raw
        if ([string]::IsNullOrWhiteSpace($diffText) -and -not [string]::IsNullOrWhiteSpace($typed)) { $diffText = $typed }
        if ([string]::IsNullOrWhiteSpace($diffText)) { Write-Host "Clipboard is empty!" -ForegroundColor Red; continue }

        $diffText = $diffText -replace '(?m)^```[a-zA-Z]*\r?\n?', ''
        $tempPatch = Join-Path $env:TEMP "vpm_patch.diff"
        [System.IO.File]::WriteAllText($tempPatch, (($diffText -replace "`r`n", "`n").Trim() + "`n"), $utf8NoBom)

        Push-Location $sel.Path
        $applied = $false
        try {
            git apply --recount --ignore-whitespace --check $tempPatch 2>$null
            if ($LASTEXITCODE -eq 0) {
                git apply --recount --ignore-whitespace $tempPatch
                $applied = $true
            } else {
                Write-Host "Exact match failed; trying 3-way merge..." -ForegroundColor Yellow
                git apply --recount --ignore-whitespace --reject $tempPatch
                if ($LASTEXITCODE -eq 0) { $applied = $true }
            }
            if (-not $applied) {
                Write-Host "Patch failed! Details:" -ForegroundColor Red
                git apply --recount --ignore-whitespace --check $tempPatch
                continue
            }
            Write-Host "`nPatch applied cleanly:" -ForegroundColor Green
            git status -s
        }
        finally {
            Pop-Location
            if (Test-Path $tempPatch) { Remove-Item $tempPatch -Force }
        }

        $suggested = Get-SuggestedVersion $sel.Version $sel.Branch
        $newVer = Read-Host "`nNew release version [Enter for '$suggested']"
        if ([string]::IsNullOrWhiteSpace($newVer)) { $newVer = $suggested }
        $commitMsg = Read-Host "Commit message [Enter for 'feat: apply patch v$newVer']"
        if ([string]::IsNullOrWhiteSpace($commitMsg)) { $commitMsg = "feat: apply patch v$newVer" }

        Publish-Package $sel $sel.Branch $newVer $commitMsg
        Start-Sleep -Seconds 5
        $pkgRunId = gh run list --repo "$u/$($sel.RepoName)" --branch $sel.Branch --limit 1 --json databaseId --jq '.[0].databaseId'
        if ($pkgRunId) { gh run watch $pkgRunId --repo "$u/$($sel.RepoName)" }
        Rebuild-VpmListing
        Write-Host "`nPatch applied and $($sel.PackageName) v$newVer is live!" -ForegroundColor Green
        continue
    }

    if ($choice -match '^[Bb]$') {
        $num = [int](Read-Host "Enter package number")
        $sel = $packages | Where-Object { $_.Num -eq $num }
        if (-not $sel) { Write-Host "Invalid selection." -ForegroundColor Red; continue }
        $newBranch = (Read-Host "Branch name to switch to or create").Trim()
        if (-not $newBranch) { continue }
        Push-Location $sel.Path
        git fetch origin 2>$null
        $null = git show-ref --verify --quiet "refs/heads/$newBranch"; $localOk = ($LASTEXITCODE -eq 0)
        $existsRemote = git ls-remote --heads origin $newBranch 2>$null
        if ($localOk) { git checkout $newBranch }
        elseif ($existsRemote) { git checkout -b $newBranch "origin/$newBranch" }
        else { git checkout -b $newBranch; git push -u origin $newBranch }
        Pop-Location
        Write-Host "Switched $($sel.Folder) to '$newBranch'." -ForegroundColor Green
        continue
    }

    $isBatchAll = $false
    $targetPackages = @()
    if ($choice -match '^(A|ALL)$') { $isBatchAll = $true; $targetPackages = $packages }
    elseif ($choice -match '^(M|MODIFIED)$') {
        $isBatchAll = $true
        $targetPackages = $packages | Where-Object { $_.Status -eq "MODIFIED" }
        if ($targetPackages.Count -eq 0) { Write-Host "No MODIFIED packages found." -ForegroundColor Yellow; continue }
    } else {
        $nums = $choice -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ -match '^\d+$' } | ForEach-Object { [int]$_ }
        if ($nums.Count -eq 0) { Write-Host "Invalid input." -ForegroundColor Red; continue }
        foreach ($n in $nums) {
            $found = $packages | Where-Object { $_.Num -eq $n }
            if ($found) { $targetPackages += $found }
        }
    }
    if ($targetPackages.Count -eq 0) { continue }

    $batchMode = "auto"
    $sharedCommitMsg = ""
    if ($isBatchAll) {
        Write-Host "`nBatch updating $($targetPackages.Count) package(s):" -ForegroundColor Cyan
        $targetPackages | ForEach-Object { Write-Host "  - $($_.Folder) ($($_.Branch)): $($_.Version) -> $(Get-SuggestedVersion $_.Version $_.Branch)" }
$overrideVer = (Read-Host "`nPress Enter to auto-increment each, OR type a version for all").Trim()
if ($overrideVer -ne "") { $batchMode = $overrideVer }
$sharedCommitMsg = (Read-Host "Commit message for all [Enter for 'chore: release v']").Trim()
}
$pushedRepos = @()
foreach ($sel in $targetPackages) {
if ($isBatchAll) {
$targetBranch = $sel.Branch
$newVer = if ($batchMode -eq "auto") { Get-SuggestedVersion $sel.Version $targetBranch } else { $batchMode }
$commitMsg = if ($sharedCommitMsg -ne "") { $sharedCommitMsg } else { "chore: release v$newVer" }
} else {
Write-Host "`n--- Configuring $($sel.Folder) ($($sel.Version) on $($sel.Branch)) ---" -ForegroundColor Cyan
$targetBranch = Read-Host "Target branch [Enter for '$($sel.Branch)']"
if ([string]::IsNullOrWhiteSpace($targetBranch)) { $targetBranch = $sel.Branch }
$suggested = Get-SuggestedVersion $sel.Version $targetBranch
$newVer = Read-Host "New version [Enter for '$suggested']"
if ([string]::IsNullOrWhiteSpace($newVer)) { $newVer = $suggested }
$commitMsg = Read-Host "Commit message [Enter for 'chore: release v$newVer']"
if ([string]::IsNullOrWhiteSpace($commitMsg)) { $commitMsg = "chore: release v$newVer" }
}
Publish-Package $sel $targetBranch $newVer $commitMsg
$pushedRepos += [PSCustomObject]@{ Repo = $sel.RepoName; Branch = $targetBranch }
}
if ($pushedRepos.Count -gt 0) {
Write-Host "nWaiting for $($pushedRepos.Count) GitHub release workflow(s) to finish..." -ForegroundColor Yellow
Start-Sleep -Seconds 6
foreach ($pr in $pushedRepos) {
  $pkgRunId = gh run list --repo "$u/$($pr.Repo)" --branch $pr.Branch --limit 1 --json databaseId --jq '.[0].databaseId'
  if ($pkgRunId) { gh run watch $pkgRunId --repo "$u/$($pr.Repo)" }
}
Rebuild-VpmListing
Write-Host "nAll selected packages released and VPM listing updated!" -ForegroundColor Green
}
}