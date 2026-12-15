# VPM & Git Manager (`Bump-Menu.ps1` & `Setup-VpmListing.ps1`)

An interactive PowerShell CLI suite for managing multi-repository **VRChat Creator Companion (VCC) / ALCOM** packages, Unity Assembly Definitions (`.asmdef`), UdonSharp assemblies, GitHub Pages VPM listings, and automated GitHub Releases.

## Included Tools

1. **`Bump-Menu.ps1`** — Interactive CLI dashboard for daily package version bumping, diff inspection, fuzzy patch application, branch management, and scaffolding new packages.
2. **`Setup-VpmListing.ps1`** — Automated VPM listing repository generator that creates `source.json`, configures GitHub Actions with `.NET 6.0` and a two-stage GitHub Pages bootstrap (`index.json` + landing page), enables GitHub Pages, and links the repo to your local config.

## Features

- **Zero-Edit First-Run Setup:** Auto-detects your GitHub username via `gh` CLI and stores your local paths and preferences in a gitignored `vpm-manager.config.json`.
- **Single & Batch Releases (`[1-N]`, `[A]`, `[M]`):** Auto-increments SemVer patch or `-testing.X` versions, updates `package.json` (`version` and release asset `url`), pushes releases, watches GitHub Actions, and rebuilds your VPM listing site.
- **Diff Viewer & Notepad Patch Applier (`[D]`, `[G]`):** Inspect uncommitted `git diff` output or paste unified diffs via Notepad with blank-line-tolerant fuzzy matching.
- **Branch Management & Promotion (`[B]`, `[P]`):** Switch or create branches, or promote `testing` -> `main` with automatic prerelease suffix stripping.
- **One-Click Package Scaffolder (`[N]`):** Scaffolds a new package folder with `package.json`, Runtime & Editor `.asmdef` files, `UdonSharpAssemblyDefinition` (`.asset`), GitHub Actions release workflow, public GitHub repository, and `source.json` registration.
- **Automated VPM Listing Setup & Updates (`[V]`, `[U]`):** Create a brand-new VPM listing site from scratch (`Setup-VpmListing.ps1`) or push `README.md`, banner photo, and `source.json` updates (`[U]`).

## Prerequisites

1. Install **[Git](https://git-scm.com)** and **[GitHub CLI (`gh`)](https://github.com)**.
2. Authenticate GitHub CLI with `repo` and `workflow` permissions:
   ```powershell
   gh auth login
   gh auth refresh -s workflow,repo
   ```

## Quick Start

1. Clone or download this repository anywhere on your PC.
2. Run the main menu in PowerShell:
   ```powershell
   .\Bump-Menu.ps1
   ```
3. Complete the one-time setup prompts to generate your local `vpm-manager.config.json` (or press `V` inside the menu to create a new VPM listing repository first).

## From Zero to Full VPM Catalog (End-to-End Walkthrough)

When you first create an empty VPM listing repository with `[V]`, GitHub Pages deploys a lightweight bootstrap landing page (`index.html` + `index.json`). As soon as you publish your first package, VRChat's `BuildMultiPackageListing` action automatically upgrades it to the full interactive VPM catalog website (complete with **Add to VCC / ALCOM** buttons, package cards, version dropdowns, and README tabs):

1. **Create Your VPM Listing Site (`[V]`):**
   Run `.\Bump-Menu.ps1` and press **`V`** (`Setup-VpmListing.ps1`). Follow the prompts to create your listing repository—it configures GitHub Actions, bootstraps `index.json` + `index.html`, and saves the listing path to `vpm-manager.config.json`.
2. **Create & Publish Your First Package (`[N]`):**
   In `.\Bump-Menu.ps1`, press **`N`** (`New Package`). Enter your package details to scaffold `package.json`, Runtime & Editor `.asmdef` files, `<Name>.asset` (for UdonSharp), and `.github/workflows/vpm-release.yml`. It automatically creates the GitHub repo, builds the `v0.0.1` `.zip` release, registers the repo in `source.json`, and triggers a listing rebuild.
3. **Automatic Upgrade to the Full VPM Web UI:**
   Because `source.json` now contains a published package repository, `build-listing.yml` runs VRChat's `BuildMultiPackageListing` and replaces the bootstrap placeholder with the full VPM catalog page.
4. **Customize Your Banner & Listing Info (`[U]`):**
   *(Optional)* Add `"bannerUrl": "https://..."` or edit the description/author details inside `source.json` (or update your listing's `README.md` and images), then press **`U`** in `Bump-Menu.ps1` to commit, push, and deploy your updates.

## Menu Commands

| Key | Action |
| :--- | :--- |
| `1-N` | Bump & release specific package(s) (comma-separated, e.g., `1,4,9`) |
| `A` | Batch bump & release **all** packages at once |
| `M` | Batch bump & release **modified** packages only |
| `D` | View uncommitted file status and line-by-line `git diff` for a package |
| `G` | Open Notepad to paste & apply a unified diff, then release a new version |
| `P` | Merge `testing` -> `main` and publish a clean stable release |
| `B` | Switch to or create a Git branch on a package |
| `N` | Scaffold a brand-new VPM/UdonSharp package, GitHub repo, and listing entry |
| `V` | Launch `Setup-VpmListing.ps1` to create & bootstrap a new VPM listing repository |
| `U` | Commit & push local VPM listing repo changes (`README.md`, photos, `source.json`) |
| `R` | Manually trigger a rebuild of your VPM listing site |
| `Q` | Quit |

## License

Licensed under the [MIT License](LICENSE).
