# Instala WhisperX en Windows. Ejecutar en PowerShell:
#   powershell -ExecutionPolicy Bypass -File instalar.ps1
$ErrorActionPreference = "Stop"
Write-Host "== 1/4 Python 3.12 y FFmpeg ==" -ForegroundColor Cyan
winget install -e --id Python.Python.3.12 --accept-source-agreements --accept-package-agreements
winget install -e --id Gyan.FFmpeg.Shared --accept-source-agreements --accept-package-agreements
$env:Path = [Environment]::GetEnvironmentVariable("Path","Machine") + ";" + [Environment]::GetEnvironmentVariable("Path","User")

Write-Host "== 2/4 Entorno virtual ==" -ForegroundColor Cyan
$venv = "$HOME\whisperx-env"
if (-not (Test-Path $venv)) { py -3.12 -m venv $venv }
& "$venv\Scripts\python.exe" -m pip install --upgrade pip

Write-Host "== 3/4 WhisperX ==" -ForegroundColor Cyan
& "$venv\Scripts\pip.exe" install whisperx==3.8.6

# Si hay GPU NVIDIA, cambiar torch por la version con CUDA
if (Get-Command nvidia-smi -ErrorAction SilentlyContinue) {
  Write-Host "GPU NVIDIA detectada: instalando PyTorch con CUDA" -ForegroundColor Green
  & "$venv\Scripts\pip.exe" install --force-reinstall --no-deps torch==2.8.0 torchaudio==2.8.0 torchvision==0.23.0 --index-url https://download.pytorch.org/whl/cu128
} else { Write-Host "Sin GPU NVIDIA: se usara la CPU (mas lento)" -ForegroundColor Yellow }

Write-Host "== 4/4 Descargando modelos (unos 5 GB) ==" -ForegroundColor Cyan
& "$venv\Scripts\python.exe" -c "import torch, whisperx; d='cuda' if torch.cuda.is_available() else 'cpu'; print('Dispositivo:', d); whisperx.load_model('large-v3', d, compute_type='float16' if d=='cuda' else 'int8', language='es'); whisperx.load_align_model(language_code='es', device=d, model_name='jonatasgrosman/wav2vec2-large-xlsr-53-spanish'); print('LISTO')"
Write-Host "Instalacion terminada. Usa transcribir.ps1 <audio>" -ForegroundColor Green
