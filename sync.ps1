param(
    [string]$Message = "",
    [switch]$NoPush,
    [switch]$SkipPull
)

$ErrorActionPreference = "Stop"
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8

$RepoRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
Set-Location $RepoRoot

Write-Host "==> 1/3 Exporting and mirroring research workspace & paper chats..." -ForegroundColor Cyan
python "$RepoRoot\scripts\export_and_sync.py"
if ($LASTEXITCODE -ne 0) {
    throw "export_and_sync.py failed (exit code: $LASTEXITCODE)"
}

if (-not $SkipPull -and -not $NoPush) {
    Write-Host "==> 2/3 Checking remote updates..." -ForegroundColor Cyan
    git fetch origin main
    $aheadBehind = git rev-list --left-right --count HEAD...origin/main 2>$null
    if ($LASTEXITCODE -eq 0 -and $aheadBehind) {
        $parts = $aheadBehind.Trim() -split "\s+"
        if ([int]$parts[1] -gt 0) {
            Write-Host "Remote updates detected; running git pull --rebase --autostash origin main..." -ForegroundColor Yellow
            git pull --rebase --autostash origin main
            if ($LASTEXITCODE -ne 0) {
                throw "git pull --rebase failed. Please resolve conflicts manually and retry."
            }
        }
    }
}

Write-Host "==> 3/3 Checking changes and pushing to GitHub..." -ForegroundColor Cyan
$status = git status --porcelain
if ([string]::IsNullOrWhiteSpace($status)) {
    $ahead = git rev-list --count origin/main..HEAD 2>$null
    if (-not $NoPush -and $ahead -and [int]$ahead -gt 0) {
        git push -u origin main
        Write-Host "Pushed pending local commits to origin/main." -ForegroundColor Green
    } else {
        Write-Host "Already up to date. Nothing to sync." -ForegroundColor Green
    }
    exit 0
}

if ([string]::IsNullOrWhiteSpace($Message)) {
    $ts = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
    $Message = "sync: update paper research and chats ($ts)"
}

git add -A
git commit -m $Message
if ($LASTEXITCODE -ne 0) {
    throw "git commit failed."
}

if (-not $NoPush) {
    git push -u origin main
    if ($LASTEXITCODE -ne 0) {
        throw "git push failed. Please check your network or SSH key."
    }
    Write-Host "Sync complete! Pushed to GitHub (origin/main)." -ForegroundColor Green
} else {
    Write-Host "Committed locally (push skipped due to -NoPush)." -ForegroundColor Yellow
}
