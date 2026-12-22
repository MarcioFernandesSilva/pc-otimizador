# Gera dist\PC-Otimizador-Setup.exe usando o IExpress (ja vem no Windows).
# Uso:  powershell -ExecutionPolicy Bypass -File build.ps1 -Versao 1.0.1
param([string]$Versao = '1.0.1')
$ErrorActionPreference = 'Stop'
$raiz = $PSScriptRoot
$stage = Join-Path $env:TEMP 'pcotim-build'
$dist = Join-Path $raiz 'dist'
Remove-Item $stage -Recurse -Force -ErrorAction SilentlyContinue
New-Item -ItemType Directory -Force $stage, $dist | Out-Null

# Arquivos que vao dentro do Setup (o IExpress nao aceita subpastas: o Instalar.ps1 reorganiza)
$arquivos = @(Get-ChildItem "$raiz\app" -File) + @(Get-ChildItem "$raiz\instalador" -File) + @(Get-Item "$raiz\README.md", "$raiz\Abrir PC Otimizador.bat")
foreach ($f in $arquivos) { Copy-Item $f.FullName (Join-Path $stage ($f.Name -replace ' ', '_')) }   # IExpress nao aceita espaco no nome
Set-Content (Join-Path $stage 'versao.txt') $Versao -Encoding ASCII

$final = Join-Path $dist 'PC-Otimizador-Setup.exe'
$alvo = Join-Path $stage 'PC-Otimizador-Setup.exe'   # o IExpress falha ao gravar direto em algumas pastas (ex.: Area de Trabalho)
$nomes = @(Get-ChildItem $stage -File | Where-Object Extension -ne '.exe' | ForEach-Object Name)
$sed = @"
[Version]
Class=IEXPRESS
SEDVersion=3
[Options]
PackagePurpose=InstallApp
ShowInstallProgramWindow=1
HideExtractAnimation=1
UseLongFileName=1
InsideCompressed=0
CAB_FixedSize=0
CAB_ResvCodeSigning=0
RebootMode=N
InstallPrompt=%InstallPrompt%
DisplayLicense=%DisplayLicense%
FinishMessage=%FinishMessage%
TargetName=%TargetName%
FriendlyName=%FriendlyName%
AppLaunched=%AppLaunched%
PostInstallCmd=%PostInstallCmd%
AdminQuietInstCmd=%AdminQuietInstCmd%
UserQuietInstCmd=%UserQuietInstCmd%
SourceFiles=SourceFiles
[Strings]
InstallPrompt=
DisplayLicense=
FinishMessage=
TargetName=$alvo
FriendlyName=PC Otimizador $Versao
AppLaunched=cmd /c instalar.cmd
PostInstallCmd=<None>
AdminQuietInstCmd=
UserQuietInstCmd=
$(($nomes | ForEach-Object -Begin { $i = 0 } -Process { "FILE$i=`"$_`""; $i++ }) -join "`r`n")
[SourceFiles]
SourceFiles0=$stage\
[SourceFiles0]
$(($nomes | ForEach-Object -Begin { $i = 0 } -Process { "%FILE$i%="; $i++ }) -join "`r`n")
"@
$sedPath = Join-Path $stage 'setup.sed'
[IO.File]::WriteAllText($sedPath, ($sed -replace "`r?`n", "`r`n"), [Text.Encoding]::ASCII)   # IExpress exige quebra de linha do Windows
Remove-Item $alvo -Force -ErrorAction SilentlyContinue
$p = Start-Process "$env:SystemRoot\System32\iexpress.exe" -ArgumentList '/N', '/Q', $sedPath -Wait -PassThru   # sem aspas: o IExpress nao entende caminho entre aspas
if (-not (Test-Path $alvo)) { throw "IExpress falhou (codigo $($p.ExitCode))" }
Move-Item $alvo $final -Force
Remove-Item $stage -Recurse -Force -ErrorAction SilentlyContinue
"Gerado: $final ($([math]::Round((Get-Item $final).Length / 1KB)) KB)"
