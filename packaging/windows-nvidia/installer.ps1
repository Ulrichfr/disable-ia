$ErrorActionPreference = "Stop"

$Root = Join-Path $env:LOCALAPPDATA "RAIW"
$Engine = Join-Path $Root "engine"
$Venv = Join-Path $Root "venv"
$Python = Join-Path $Venv "Scripts\python.exe"
$Url = "https://github.com/wiltodelta/remove-ai-watermarks.git"
$CudaTag = "cu128"
$Index = "https://download.pytorch.org/whl/$CudaTag"
# Wheel natif Windows ARM publie par NVIDIA. Le wheel cu128 de pytorch.org est x64.
$SparkTorch = "2.14.0+cu134"
$SparkVision = "0.29.0+cu134"
$NvIndex = "https://pypi.nvidia.com/nvtorch_oot"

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

function Find-NvidiaSmi {
    $command = Get-Command nvidia-smi -ErrorAction SilentlyContinue
    if ($command) { return $command.Source }
    $candidate = "C:\Windows\System32\nvidia-smi.exe"
    if (Test-Path $candidate) { return $candidate }
    return $null
}

function Test-WindowsOnArm {
    if ($env:PROCESSOR_ARCHITECTURE -eq "ARM64") { return $true }
    if ($env:PROCESSOR_ARCHITEW6432 -eq "ARM64") { return $true }
    try {
        $os = (Get-CimInstance -ClassName Win32_OperatingSystem -ErrorAction Stop).OSArchitecture
        if ($os -match "ARM") { return $true }
    } catch {}
    return $false
}

function Get-PeMachine {
    param([string]$Path)
    $stream = [System.IO.File]::OpenRead($Path)
    try {
        $buffer = New-Object byte[] 4096
        $read = $stream.Read($buffer, 0, $buffer.Length)
        if ($read -lt 64) { return 0 }
        $pe = [BitConverter]::ToInt32($buffer, 0x3C)
        if ($pe -lt 0 -or ($pe + 6) -gt $read) { return 0 }
        return [BitConverter]::ToUInt16($buffer, $pe + 4)
    } finally {
        $stream.Close()
    }
}

$smi = Find-NvidiaSmi
if (-not $smi) {
    throw "nvidia-smi est introuvable. Installez le pilote NVIDIA de la carte RTX, redemarrez, puis relancez installer.bat."
}
$smiText = (& $smi | Out-String)
if ($LASTEXITCODE -ne 0) {
    throw "nvidia-smi n'a pas pu lire la carte. Mettez le pilote NVIDIA a jour, puis relancez installer.bat."
}
if ($smiText -notmatch "CUDA Version:\s+([0-9]+)\.([0-9]+)") {
    throw "nvidia-smi ne donne pas de version CUDA. Mettez le pilote NVIDIA a jour."
}
$cudaMajor = [int]$Matches[1]
$cudaMinor = [int]$Matches[2]
$arm = Test-WindowsOnArm
if ($arm) {
    $needMajor = 13
    $needMinor = 4
    $needLabel = "13.4"
} else {
    $needMajor = 12
    $needMinor = 8
    $needLabel = "12.8"
}
if ($cudaMajor -lt $needMajor -or ($cudaMajor -eq $needMajor -and $cudaMinor -lt $needMinor)) {
    throw "Le pilote annonce CUDA $cudaMajor.$cudaMinor. Il faut un pilote qui prend en charge CUDA $needLabel ou plus recent."
}
if ($arm) {
    Write-Host "RTX Spark, Windows ARM, CUDA $cudaMajor.$cudaMinor"
} else {
    Write-Host "Pilote NVIDIA, CUDA $cudaMajor.$cudaMinor"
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
if ($arm) {
    # 0x8664 = AMD64. Un uv x64 installerait un Python emule, et le wheel ARM ne se charge pas.
    $uvMachine = Get-PeMachine $uv
    if ($uvMachine -eq 0x8664) {
        throw "uv trouve est la version x64. Sur un RTX Spark, retirez ce uv du PATH, fermez cette fenetre, puis relancez installer.bat pour installer le uv ARM64."
    }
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
if ($arm) {
    $machine = (& $Python -c "import platform; print(platform.machine())").Trim()
    if ($machine -notmatch "ARM|aarch64") {
        throw "Python est en $machine. Sur un RTX Spark il faut Python ARM64 natif. Supprimez $Venv, retirez un uv x64 du PATH, puis relancez installer.bat."
    }
}

if ($arm) {
    Write-Host "PyTorch CUDA 13.4 pour Windows ARM..."
    & $uv pip install --python $Python --reinstall --index-strategy unsafe-best-match --extra-index-url $NvIndex "torch==$SparkTorch" "torchvision==$SparkVision"
} else {
    Write-Host "PyTorch CUDA 12.8..."
    & $uv pip install --python $Python torch torchvision --index-url $Index
}
if ($LASTEXITCODE -ne 0) { throw "L'installation de PyTorch CUDA a echoue." }

$freeze = & $uv pip freeze --python $Python
$constraintPath = Join-Path $Root "torch-constraint.txt"
$constraintLines = @()
foreach ($line in $freeze) {
    if ($line -match "^(torch|torchvision)==") { $constraintLines += $line }
}
if ($constraintLines.Count -lt 2) { throw "PyTorch CUDA n'est pas fige dans l'environnement." }
Set-Content -Path $constraintPath -Value $constraintLines -Encoding ascii

Write-Host "Moteur, modèles visibles et profil SynthID..."
Push-Location $Engine
try {
    & $uv pip install --python $Python -e ".[visible,heif,lama,migan,qwen-zimage]" --constraint $constraintPath
    if ($LASTEXITCODE -ne 0) { throw "L'installation des bibliotheques a echoue." }
} finally {
    Pop-Location
}

Write-Host "Verification de la carte..."
$probe = @"
import json, torch
print(json.dumps({
    "cuda": bool(torch.cuda.is_available()),
    "version": str(torch.__version__),
    "name": torch.cuda.get_device_name(0) if torch.cuda.is_available() else ""
}))
"@
$probeFile = Join-Path $Root "probe-cuda.py"
Set-Content -Path $probeFile -Value $probe -Encoding ascii
$probeOut = (& $Python $probeFile | Out-String)
if ($LASTEXITCODE -ne 0) { throw "PyTorch ne demarre pas." }
Write-Host $probeOut
if ($probeOut -notmatch '"cuda": true') {
    throw "PyTorch est installe mais ne voit pas la carte RTX. Verifiez le pilote, puis relancez installer.bat."
}

if ($arm) {
    $marker = "nvtorch:${SparkTorch}:${SparkVision}"
} else {
    $marker = $CudaTag
}
Set-Content -Path (Join-Path $Root "nvidia.marker") -Value $marker -Encoding ascii
if ($arm -and $probeOut -notmatch [regex]::Escape($SparkTorch)) {
    throw "PyTorch voit la carte, mais pas la version $SparkTorch attendue sur RTX Spark."
}
$cli = Join-Path $Venv "Scripts\remove-ai-watermarks.exe"
& $cli --version
if ($LASTEXITCODE -ne 0) { throw "Le moteur ne demarre pas." }
Write-Host "Carte NVIDIA prete. Lancez RAIW.bat, puis le traitement SynthID."
