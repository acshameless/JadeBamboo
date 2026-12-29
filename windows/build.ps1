param(
    [string]$Version = "0.9.1",
    [string]$Configuration = "Release",
    [string]$Runtime = "win-x64",
    [string]$OutputDir = "dist-win",
    [switch]$SkipTests
)

$ErrorActionPreference = "Stop"
$RepoRoot = Split-Path -Parent $PSScriptRoot
Push-Location $RepoRoot

try {
    if (-not $SkipTests) {
        Write-Host "==> Running JadeBamboo Windows unit & chaos tests..." -ForegroundColor Cyan
        dotnet test windows/Tests/JadeBamboo.Windows.Tests.csproj -c $Configuration --nologo
        if ($LASTEXITCODE -ne 0) {
            throw "Windows unit tests failed with exit code $LASTEXITCODE"
        }
    }

    Write-Host "==> Publishing JadeBamboo v$Version ($Runtime) -> $OutputDir..." -ForegroundColor Cyan
    if (Test-Path $OutputDir) {
        Remove-Item -Recurse -Force $OutputDir
    }
    dotnet publish windows/VoiceInput.Windows.csproj `
        -c $Configuration `
        -r $Runtime `
        --self-contained true `
        -p:PublishSingleFile=true `
        -p:IncludeNativeLibrariesForSelfExtract=true `
        -p:Version=$Version `
        -o $OutputDir
    if ($LASTEXITCODE -ne 0) {
        throw "dotnet publish failed with exit code $LASTEXITCODE"
    }

    $exePath = Join-Path $OutputDir "JadeBamboo.exe"
    if (-not (Test-Path $exePath)) {
        throw "Expected executable not found at $exePath"
    }
    $hash = (Get-FileHash -Algorithm SHA256 $exePath).Hash.ToLowerInvariant()
    Write-Host "✓ Built $exePath (SHA-256: $hash)" -ForegroundColor Green
}
finally {
    Pop-Location
}
