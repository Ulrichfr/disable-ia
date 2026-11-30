$ErrorActionPreference = "Stop"

$Root = Join-Path $env:LOCALAPPDATA "RAIW"
$Engine = Join-Path $Root "engine"
$Venv = Join-Path $Root "venv"
$Python = Join-Path $Venv "Scripts\python.exe"
$Url = "https://github.com/wiltodelta/remove-ai-watermarks.git"

function Find-Git {
    $command = Get-Command git -ErrorAction SilentlyContinue
    if ($command) { return $command.Source }
    $candidate = "C:\Program Files\Git\cmd\git.exe"
    if (Test-Path $candidate) { return $candidate }
    return $null
}

function Find-Uv {
    $command = Get-Command uv -ErrorAction SilentlyContinue
    if ($command) { return $command.Source }
    $candidate = Join-Path $env:USERPROFILE ".local\bin\uv.exe"
    if (Test-Path $candidate) { return $candidate }
    return $null
}

New-Item -ItemType Directory -Force -Path $Root | Out-Null

$uv = Find-Uv
if (-not $uv) {
    Write-Host "Installation de uv..."
    irm https://astral.sh/uv/install.ps1 | iex
    $uv = Find-Uv
}
if (-not $uv) {
    throw "uv est introuvable apres l'installation. Fermez cette fenetre, rouvrez-la, puis relancez installer.bat."
}

Write-Host "Python 3.12..."
& $uv python install 3.12

$git = Find-Git
if (-not $git) {
    $winget = Get-Command winget -ErrorAction SilentlyContinue
    if ($winget) {
        Write-Host "Installation de Git..."
        & winget install --id Git.Git -e --accept-package-agreements --accept-source-agreements
        $git = Find-Git
    }
}
if (-not $git) {
    throw "Git est introuvable. Installez Git pour Windows, fermez cette fenetre, puis relancez installer.bat."
}

if (-not (Test-Path (Join-Path $Engine ".git"))) {
    Write-Host "Telechargement du moteur..."
    if (Test-Path $Engine) { Remove-Item -Recurse -Force $Engine }
    & $git clone --filter=blob:none --depth 1 --sparse $Url $Engine
    & $git -C $Engine sparse-checkout set --skip-checks src pyproject.toml README.md LICENSE
}

if (-not (Test-Path $Python)) {
    Write-Host "Environnement Python..."
    if (Test-Path $Venv) { Remove-Item -Recurse -Force $Venv }
    & $uv venv $Venv --python 3.12
}

Write-Host "Bibliotheques..."
Push-Location $Engine
try {
    & $uv pip install --python $Python -e ".[visible,heif,lama,migan]"
    if ($LASTEXITCODE -ne 0) { throw "L'installation des bibliotheques a echoue." }
} finally {
    Pop-Location
}

$cli = Join-Path $Venv "Scripts\remove-ai-watermarks.exe"
& $cli --version
if ($LASTEXITCODE -ne 0) { throw "Le moteur ne demarre pas." }
Write-Host "Moteur pret. Lancez RAIW.bat."
