# VPM & Git Manager (`Bump-Menu.ps1`)

An interactive PowerShell CLI tool for managing multi-repository **VRChat Creator Companion (VCC) / ALCOM** packages, Unity Assembly Definitions (`.asmdef`), UdonSharp assemblies, and automated GitHub Releases.

## Features
- **First-Run Config Setup:** Automatically detects your GitHub username via `gh` CLI and saves your settings to a gitignored `vpm-manager.config.json` file.
- **Single & Batch Releases (`[1-N]`, `[A]`, `[M]`):** Auto-increments SemVer patch or `-testing.X` versions, updates `package.json`, pushes releases, and rebuilds your VPM listing site.
- **Diff Viewer & Notepad Patch Applier (`[D]`, `[G]`):** Inspect uncommitted `git diff` output or paste unified diffs via Notepad with blank-line-tolerant fuzzy matching.
- **Branch Management & Promotion (`[B]`, `[P]`):** Switch/create branches or promote `testing` -> `main` with automatic prerelease suffix stripping.
- **One-Click Package Scaffolder (`[N]`):** Scaffolds a new package with `package.json`, Runtime & Editor `.asmdef` files, `UdonSharpAssemblyDefinition` (`.asset`), GitHub Actions release workflow, GitHub repo, and `source.json` registration.

## Prerequisites
1. Install **Git** and **GitHub CLI (gh)**
2. Authenticate GitHub CLI with `repo` and `workflow` scopes:
   ```powershell
   gh auth login
   gh auth refresh -s workflow,repo
   ```

## Quick Start
1. Place `Bump-Menu.ps1` in the parent folder containing your VPM package repositories.
2. Run `.\Bump-Menu.ps1` and complete the one-time setup prompts.
