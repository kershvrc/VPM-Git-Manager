# VPM & Git Manager (`Bump-Menu.ps1`)

An interactive PowerShell CLI tool for managing multi-repository **VRChat Creator Companion (VCC) / ALCOM** packages, Unity Assembly Definitions (`.asmdef`), UdonSharp assemblies, and automated GitHub Releases.

## Features

- **Zero-Edit First-Run Setup:** Auto-detects your GitHub username via `gh` CLI and saves your local paths and preferences to a gitignored `vpm-manager.config.json`.
- **Single & Batch Releases (`[1-N]`, `[A]`, `[M]`):** Auto-increments SemVer patch or `-testing.X` versions, updates `package.json` (version and release asset URL), pushes releases, watches GitHub Actions, and rebuilds your VPM listing site.
- **Diff Viewer & Notepad Patch Applier (`[D]`, `[G]`):** Inspect uncommitted `git diff` output or paste unified diffs via Notepad with blank-line-tolerant fuzzy matching.
- **Branch Management & Promotion (`[B]`, `[P]`):** Switch or create branches, or promote `testing` -> `main` with automatic prerelease suffix stripping.
- **One-Click Package Scaffolder (`[N]`):** Scaffolds a new package folder with `package.json`, Runtime & Editor `.asmdef` files, `UdonSharpAssemblyDefinition` (`.asset`), GitHub Actions release workflow, public GitHub repository, and `source.json` registration.

## Prerequisites

1. Install **[Git](https://git-scm.com)** and **[GitHub CLI (`gh`)](https://github.com)**.
2. Authenticate GitHub CLI with `repo` and `workflow` permissions:
   ```powershell
   gh auth login
   gh auth refresh -s workflow,repo
   ```

## Quick Start

1. Clone or download this repository anywhere on your PC.
2. Run the script in PowerShell:
   ```powershell
   .\Bump-Menu.ps1
   ```
3. Complete the one-time setup prompts to generate your local `vpm-manager.config.json`.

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
| V | Launch `Setup-VpmListing.ps1` to create & configure a new VPM listing repository |
| R | Manually trigger a rebuild of your VPM listing site |
| `Q` | Quit |

## License

Licensed under the [MIT License](LICENSE).
