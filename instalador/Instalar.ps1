# Instalador do PC Otimizador (roda de dentro do Setup.exe).
# Instala so para o usuario atual: nao precisa de administrador para instalar.
param(
    [string]$Destino = "$env:LOCALAPPDATA\Programs\PC-Otimizador",
    [switch]$SemAtalhos,
    [switch]$NaoAbrir,
    [switch]$Silencioso
)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName PresentationFramework
$Origem = $PSScriptRoot
$Versao = (Get-Content -Raw (Join-Path $Origem 'versao.txt')).Trim()

function Show-Msg($t, $icone = 'Information') { if (-not $Silencioso) { [void][Windows.MessageBox]::Show($t, 'PC Otimizador', 'OK', $icone) } }

# Nunca fecha o app a forca: pede para a pessoa fechar. Acha pela janela, mesmo aberto como administrador.
function Get-AppAberto { Get-Process -Name powershell -ErrorAction SilentlyContinue | Where-Object { $_.Id -ne $PID -and $_.MainWindowTitle -eq 'PC Otimizador' } }
function Request-Fechar { [Windows.MessageBox]::Show('O PC Otimizador está aberto. Feche a janela dele e clique em OK para atualizar. Cancelar desiste.', 'PC Otimizador', 'OKCancel', 'Warning', 'Cancel') }
function Wait-AppFechado([bool]$Silencioso) {
    while (Get-AppAberto) { if ($Silencioso -or (Request-Fechar) -ne 'OK') { return $false } }
    $true
}

try {
    if (-not (Wait-AppFechado $Silencioso)) { exit 1 }

    # Copia os arquivos (backups, relatorios e logs de uma instalacao anterior sao mantidos)
    $app = Join-Path $Destino 'app'
    New-Item -ItemType Directory -Force $app | Out-Null
    foreach ($f in Get-ChildItem $Origem -File) {
        switch -Regex ($f.Name) {
            '\.(ps1|cs|xaml)$' { if ($f.Name -notin 'Instalar.ps1', 'Desinstalar.ps1') { Copy-Item $f.FullName $app -Force } }
            '^Desinstalar\.ps1$' { Copy-Item $f.FullName $Destino -Force }
            '^(README\.md|versao\.txt)$' { Copy-Item $f.FullName $Destino -Force }
            '^Abrir_PC_Otimizador\.bat$' { Copy-Item $f.FullName (Join-Path $Destino 'Abrir PC Otimizador.bat') -Force }
        }
    }
    Get-ChildItem $Destino -Recurse -File | Unblock-File -ErrorAction SilentlyContinue

    # Atalhos (Area de Trabalho e menu Iniciar)
    $ps = "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe"
    $argsApp = "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$app\Otimizador.ps1`""
    if (-not $SemAtalhos) {
        $sh = New-Object -ComObject WScript.Shell
        $menu = Join-Path ([Environment]::GetFolderPath('Programs')) 'PC Otimizador'
        New-Item -ItemType Directory -Force $menu | Out-Null
        foreach ($lnk in @((Join-Path ([Environment]::GetFolderPath('Desktop')) 'PC Otimizador.lnk'), (Join-Path $menu 'PC Otimizador.lnk'))) {
            $s = $sh.CreateShortcut($lnk); $s.TargetPath = $ps; $s.Arguments = $argsApp; $s.WorkingDirectory = $Destino
            $s.IconLocation = "$env:SystemRoot\System32\imageres.dll,109"; $s.Description = 'Otimizar, limpar e proteger o PC'; $s.Save()
        }
        $s = $sh.CreateShortcut((Join-Path $menu 'Desinstalar PC Otimizador.lnk')); $s.TargetPath = $ps
        $s.Arguments = "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$Destino\Desinstalar.ps1`""; $s.Save()

        # Aparece em Configuracoes > Aplicativos
        $k = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\PCOtimizador'
        New-Item $k -Force | Out-Null
        $tam = [int]((Get-ChildItem $Destino -Recurse -File | Measure-Object Length -Sum).Sum / 1KB)
        @{ DisplayName = 'PC Otimizador'; DisplayVersion = $Versao; Publisher = 'PC Otimizador'; InstallLocation = $Destino
           DisplayIcon = "$env:SystemRoot\System32\imageres.dll,109"
           UninstallString = "`"$ps`" -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$Destino\Desinstalar.ps1`"" }.GetEnumerator() |
            ForEach-Object { New-ItemProperty $k -Name $_.Key -Value $_.Value -PropertyType String -Force | Out-Null }
        New-ItemProperty $k -Name EstimatedSize -Value $tam -PropertyType DWord -Force | Out-Null
        New-ItemProperty $k -Name NoModify -Value 1 -PropertyType DWord -Force | Out-Null
        New-ItemProperty $k -Name NoRepair -Value 1 -PropertyType DWord -Force | Out-Null
    }

    Show-Msg "PC Otimizador $Versao instalado!`n`nO atalho está na sua Área de Trabalho e no menu Iniciar. Ele vai abrir agora e pedir permissão de administrador (é necessário para mudar configurações do Windows)."
    if (-not $NaoAbrir) { Start-Process $ps -ArgumentList $argsApp -WorkingDirectory $Destino }
    exit 0
} catch {
    Show-Msg "Não foi possível instalar:`n`n$_" 'Error'
    exit 1
}
