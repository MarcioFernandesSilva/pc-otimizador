# Motor do PC Otimizador: catalogo de ajustes, diario de mudancas (backup) e reversao.
# Carregado pela interface e tambem dentro das tarefas em segundo plano.

$script:Jornal = $null

function Set-Raiz($r) {
    $script:Raiz = $r
    foreach ($d in 'backups', 'relatorios', 'logs') { New-Item -ItemType Directory -Force (Join-Path $r $d) | Out-Null }
}
function Get-PastaBackups { Join-Path $script:Raiz 'backups' }

# ============================================================ Registro: leitura e comparacao
function Get-Reg($Caminho, $Nome) {
    try {
        $k = Get-Item -LiteralPath $Caminho -ErrorAction Stop
        if ($k.GetValueNames() -contains $Nome) { return , $k.GetValue($Nome, $null, 'DoNotExpandEnvironmentNames') }
    } catch {}
    return $null
}
function Test-Igual($a, $b) {
    if ($a -is [array] -or $b -is [array]) { return (@($a) -join ',') -eq (@($b) -join ',') }
    if ($null -eq $a -or $null -eq $b) { return ($null -eq $a) -and ($null -eq $b) }
    return "$a" -eq "$b"
}

# ============================================================ Diario de mudancas
function Start-Jornal($Rotulo) {
    $dir = Join-Path (Get-PastaBackups) (Get-Date -Format 'yyyy-MM-dd_HH-mm-ss-fff')
    New-Item -ItemType Directory -Force $dir | Out-Null
    $script:Jornal = @{ Dir = $dir; Rotulo = $Rotulo; Itens = New-Object System.Collections.ArrayList }
}
function Add-Jornal($obj) {
    if (-not $script:Jornal) { Start-Jornal 'Mudança avulsa' }
    [void]$script:Jornal.Itens.Add([pscustomobject]$obj)
    $meta = [pscustomobject]@{ Rotulo = $script:Jornal.Rotulo; Data = (Get-Date).ToString('dd/MM/yyyy HH:mm'); Itens = @($script:Jornal.Itens) }
    $meta | ConvertTo-Json -Depth 6 | Set-Content -Encoding UTF8 (Join-Path $script:Jornal.Dir 'mudancas.json')
}
function Stop-Jornal {
    if ($script:Jornal -and $script:Jornal.Itens.Count -eq 0) { Remove-Item $script:Jornal.Dir -Recurse -Force -ErrorAction SilentlyContinue }
    $script:Jornal = $null
}

function Set-Reg($Caminho, $Nome, $Valor, $Tipo = 'DWord') {
    $existia = $false; $antigo = $null; $tipoAntigo = $null
    if (Test-Path -LiteralPath $Caminho) {
        $k = Get-Item -LiteralPath $Caminho
        if ($k.GetValueNames() -contains $Nome) {
            $existia = $true; $antigo = $k.GetValue($Nome, $null, 'DoNotExpandEnvironmentNames'); $tipoAntigo = $k.GetValueKind($Nome).ToString()
        }
    } else { New-Item -Path $Caminho -Force | Out-Null }
    if ($antigo -is [byte[]]) { $antigo = [Convert]::ToBase64String($antigo); $tipoAntigo = 'Binary64' }
    Add-Jornal @{ Tipo = 'Registro'; Caminho = $Caminho; Nome = $Nome; Existia = $existia; Antigo = $antigo; TipoAntigo = $tipoAntigo }
    New-ItemProperty -LiteralPath $Caminho -Name $Nome -Value $Valor -PropertyType $Tipo -Force | Out-Null
}
function Remove-Reg($Caminho, $Nome) {
    $v = Get-Reg $Caminho $Nome
    if ($null -eq $v) { return }
    $k = Get-Item -LiteralPath $Caminho; $tipo = $k.GetValueKind($Nome).ToString()
    if ($v -is [byte[]]) { $v = [Convert]::ToBase64String($v); $tipo = 'Binary64' }
    Add-Jornal @{ Tipo = 'Registro'; Caminho = $Caminho; Nome = $Nome; Existia = $true; Antigo = $v; TipoAntigo = $tipo }
    Remove-ItemProperty -LiteralPath $Caminho -Name $Nome
}

$script:ModoServico = @{ 2 = 'Automatic'; 3 = 'Manual'; 4 = 'Disabled' }
function Get-ServicoInicio($Nome) { Get-Reg "HKLM:\SYSTEM\CurrentControlSet\Services\$Nome" 'Start' }
function Set-Servico($Nome, $Modo) {
    $start = Get-ServicoInicio $Nome
    if ($null -eq $start) { return }
    $delay = Get-Reg "HKLM:\SYSTEM\CurrentControlSet\Services\$Nome" 'DelayedAutostart'
    Add-Jornal @{ Tipo = 'Servico'; Nome = $Nome; Antigo = $start; Atraso = $delay }
    if ($Modo -eq 'Disabled') { Stop-Service -Name $Nome -Force -ErrorAction SilentlyContinue }
    $r = & sc.exe config $Nome start= $(switch ($Modo) { 'Automatic' { 'auto' } 'Manual' { 'demand' } 'Disabled' { 'disabled' } })
    if ($LASTEXITCODE -ne 0) { throw "sc config $Nome falhou: $r" }
}

function Set-PlanoEnergia($Guid) {
    $atual = Get-PlanoAtivo
    Add-Jornal @{ Tipo = 'Energia'; Antigo = $atual }
    powercfg /setactive $Guid | Out-Null
}
function Get-PlanoAtivo { ((powercfg /getactivescheme) -replace '.*?([0-9a-fA-F]{8}-[0-9a-fA-F-]{27}).*', '$1').Trim() }
function Get-PlanosEnergia {
    powercfg /list | ForEach-Object {
        if ($_ -match '([0-9a-fA-F]{8}-[0-9a-fA-F-]{27})\s+\((.+?)\)(\s*\*)?') { [pscustomobject]@{ Guid = $matches[1]; Nome = $matches[2]; Ativo = [bool]$matches[3] } }
    }
}
function New-PlanoDesempenhoMaximo {
    $out = powercfg -duplicatescheme e9a42b02-d5df-448d-aa00-03f14749eb61
    if ("$out" -match '([0-9a-fA-F]{8}-[0-9a-fA-F-]{27})') { return $matches[1] }
    throw "Não foi possível criar o plano: $out"
}

function Set-Nvidia($Id, $Valor) {
    $pad = $false; $antigo = [NvDrs]::Get([uint32]$Id, [ref]$pad)
    Add-Jornal @{ Tipo = 'NVIDIA'; Id = [uint32]$Id; Antigo = $antigo; Padrao = $pad }
    if ($null -eq $Valor) { [NvDrs]::Reset([uint32]$Id) } else { [NvDrs]::Set([uint32]$Id, [uint32]$Valor) }
}

function Invoke-ComandoComDesfazer($Comando, $Desfazer, $Descricao) {
    Add-Jornal @{ Tipo = 'Comando'; Desfazer = $Desfazer; Descricao = $Descricao }
    $o = cmd.exe /c $Comando 2>&1
    if ($LASTEXITCODE -ne 0) { throw "$Comando falhou: $o" }
}

# ============================================================ Reversao
function Get-SessoesBackup {
    Get-ChildItem (Get-PastaBackups) -Directory -ErrorAction SilentlyContinue | Sort-Object Name -Descending | ForEach-Object {
        $f = Join-Path $_.FullName 'mudancas.json'; $rev = @(Get-ChildItem $_.FullName -Filter 'mudancas.revertido*.json').Count -gt 0
        if (Test-Path $f) {
            try { $j = Get-Content -Raw $f | ConvertFrom-Json; [pscustomobject]@{ Dir = $_.FullName; Rotulo = $j.Rotulo; Data = $j.Data; Qtd = @($j.Itens | ForEach-Object { $_ }).Count; Revertido = $false } } catch {}
        } elseif ($rev) {
            [pscustomobject]@{ Dir = $_.FullName; Rotulo = '(já desfeita)'; Data = $_.Name; Qtd = 0; Revertido = $true }
        }
    }
}

# Le o valor direto do registro; erro de leitura vira excecao (nunca "nao existe")
function Read-RegBruto($Caminho, $Nome) {
    if (-not (Test-Path -LiteralPath $Caminho)) { return @{ Existe = $false } }
    $k = Get-Item -LiteralPath $Caminho -ErrorAction Stop
    if ($k.GetValueNames() -notcontains $Nome) { return @{ Existe = $false } }
    @{ Existe = $true; Valor = $k.GetValue($Nome, $null, 'DoNotExpandEnvironmentNames') }
}

# Desfaz um item e confere o resultado. Lanca erro se nao der para confirmar que voltou.
function Restore-Item($m) {
    switch ($m.Tipo) {
        'Registro' {
            if (-not $m.Existia) {
                if ((Read-RegBruto $m.Caminho $m.Nome).Existe) { Remove-ItemProperty -LiteralPath $m.Caminho -Name $m.Nome -ErrorAction Stop }
                if ((Read-RegBruto $m.Caminho $m.Nome).Existe) { throw 'o valor continua no registro' }
            } else {
                if (-not (Test-Path -LiteralPath $m.Caminho)) { New-Item -Path $m.Caminho -Force -ErrorAction Stop | Out-Null }
                if ($m.TipoAntigo -eq 'Binary64') { $v = [Convert]::FromBase64String($m.Antigo); $tipo = 'Binary' }
                elseif ($m.TipoAntigo -eq 'MultiString') { $v = [string[]]@($m.Antigo); $tipo = 'MultiString' }
                else { $v = $m.Antigo; $tipo = $m.TipoAntigo }
                New-ItemProperty -LiteralPath $m.Caminho -Name $m.Nome -Value $v -PropertyType $tipo -Force -ErrorAction Stop | Out-Null
                $agora = Read-RegBruto $m.Caminho $m.Nome
                if (-not $agora.Existe -or -not (Test-Igual $agora.Valor $v)) { throw 'o registro não ficou com o valor antigo' }
            }
            "Registro restaurado: $($m.Caminho)\$($m.Nome)"
        }
        'Servico' {
            $modo = @{ 2 = 'auto'; 3 = 'demand'; 4 = 'disabled' }[[int]$m.Antigo]
            if (-not $modo) { throw "tipo de início antigo ($($m.Antigo)) não suportado" }
            $chave = "HKLM:\SYSTEM\CurrentControlSet\Services\$($m.Nome)"
            $r = & sc.exe config $m.Nome start= $modo
            if ($LASTEXITCODE -ne 0) { throw "sc config falhou: $r" }
            if ($null -ne $m.Atraso) { New-ItemProperty -LiteralPath $chave -Name DelayedAutostart -Value $m.Atraso -PropertyType DWord -Force -ErrorAction Stop | Out-Null }
            $agora = Read-RegBruto $chave 'Start'
            if (-not $agora.Existe -or [int]$agora.Valor -ne [int]$m.Antigo) { throw 'o serviço não voltou ao tipo de início antigo' }
            if ($modo -eq 'auto') { Start-Service $m.Nome -ErrorAction SilentlyContinue }
            "Serviço $($m.Nome) voltou para '$modo'"
        }
        'Energia' {
            powercfg /setactive $m.Antigo | Out-Null
            if ($LASTEXITCODE -ne 0 -or (Get-PlanoAtivo) -ne $m.Antigo) { throw 'o plano de energia antigo não foi ativado' }
            'Plano de energia restaurado'
        }
        'NVIDIA' {
            if ($m.Padrao) { [NvDrs]::Reset([uint32]$m.Id) } else { [NvDrs]::Set([uint32]$m.Id, [uint32]$m.Antigo) }
            $pad = $false; $v = [NvDrs]::Get([uint32]$m.Id, [ref]$pad)
            if (($m.Padrao -and -not $pad) -or (-not $m.Padrao -and $v -ne [uint32]$m.Antigo)) { throw 'o driver não voltou ao valor antigo' }
            "NVIDIA: ajuste 0x{0:X8} restaurado" -f [uint32]$m.Id
        }
        'Comando' {
            $o = cmd.exe /c $m.Desfazer 2>&1
            if ($LASTEXITCODE -ne 0) { throw "o comando para desfazer falhou: $o" }
            "Desfeito: $($m.Descricao)"
        }
        'App' {
            if (-not (Get-AppxPackage -Name $m.Pacote -ErrorAction Stop)) { throw "o app removido '$($m.Nome)' não volta sozinho: reinstale pela Microsoft Store (se ainda existir lá) e clique em desfazer de novo" }
            "App '$($m.Nome)' está instalado novamente"
        }
        'FirefoxPref' {
            if (Get-Process firefox -ErrorAction SilentlyContinue) { throw 'feche o Firefox e tente desfazer de novo' }
            $uj = Join-Path $m.Perfil 'user.js'
            if ($m.UserJsExistia) {
                [IO.File]::WriteAllBytes($uj, [Convert]::FromBase64String($m.UserJs))
            } elseif (Test-Path -LiteralPath $uj) { Remove-Item -LiteralPath $uj -Force -ErrorAction Stop }
            Remove-PrefsFirefox $m.Perfil @($m.Nomes)
            Add-PrefsFirefox $m.Perfil @($m.PrefsAntes | Where-Object { $_ })   # o que a pessoa ja tinha no prefs.js
            if ($m.UserJsExistia) { if ([Convert]::ToBase64String([IO.File]::ReadAllBytes($uj)) -ne $m.UserJs) { throw 'o user.js não voltou ao que era' } }
            elseif (Test-Path -LiteralPath $uj) { throw 'o user.js não foi removido' }
            "Firefox: preferências restauradas em $(Split-Path $m.Perfil -Leaf)"
        }
        default { throw "tipo de mudança desconhecido: $($m.Tipo)" }
    }
}

function Undo-Sessao($Dir) {
    $log = New-Object System.Collections.Generic.List[string]
    $j = Get-Content -Raw (Join-Path $Dir 'mudancas.json') | ConvertFrom-Json
    $itens = @($j.Itens | ForEach-Object { $_ }); [array]::Reverse($itens)
    $falhas = 0
    foreach ($m in $itens) {
        try { $log.Add([string](Restore-Item $m)) }
        catch { $falhas++; $log.Add("FALHOU: $($m.Tipo) $($m.Nome) - $_") }
    }
    if ($falhas -eq 0) { Rename-Item (Join-Path $Dir 'mudancas.json') ("mudancas.revertido_{0}.json" -f (Get-Date -Format 'yyyyMMdd-HHmmss')) -ErrorAction Stop }
    else { $log.Add("$falhas item(ns) não voltaram; o backup foi mantido para tentar de novo.") }
    $log
}

# ============================================================ Ponto de restauracao
function New-PontoRestauracao {
    Enable-ComputerRestore -Drive "$env:SystemDrive\" -ErrorAction SilentlyContinue
    $desc = "PC Otimizador $(Get-Date -Format 'dd/MM HH:mm')"
    # O Windows so deixa um ponto por dia: o limite e tirado so para este ponto e volta logo depois
    $chave = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\SystemRestore'; $nome = 'SystemRestorePointCreationFrequency'
    $antes = Read-RegBruto $chave $nome
    try {
        New-ItemProperty -LiteralPath $chave -Name $nome -Value 0 -PropertyType DWord -Force | Out-Null
        Checkpoint-Computer -Description $desc -RestorePointType MODIFY_SETTINGS
    } finally {
        if ($antes.Existe) { New-ItemProperty -LiteralPath $chave -Name $nome -Value $antes.Valor -PropertyType DWord -Force | Out-Null }
        else { Remove-ItemProperty -LiteralPath $chave -Name $nome -ErrorAction SilentlyContinue }
    }
    $ult = Get-ComputerRestorePoint | Select-Object -Last 1
    if ($ult.Description -ne $desc) { throw 'O Windows não criou o ponto (Proteção do Sistema desligada no disco C:?)' }
    "Ponto de restauracao criado: $desc"
}
function Get-UltimoPonto {
    try { $p = Get-ComputerRestorePoint -ErrorAction Stop | Select-Object -Last 1; if ($p) { return "$($p.Description) - $($p.ConvertToDateTime($p.CreationTime).ToString('dd/MM/yyyy HH:mm'))" } } catch {}
    return $null
}

# ============================================================ Catalogo de ajustes
function RegV($P, $N, $On, $Off, $T = 'DWord') { @{ P = $P; N = $N; On = $On; Off = $Off; T = $T } }
$MM = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile'
$CDM = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager'
$Aprov = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run'
$Desat = [byte[]](3, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0)
$Ativ = [byte[]](2, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0)

$script:Catalogo = @(
    # ---------------- Jogos
    @{ Id = 'modojogo'; Grupo = 'Jogos'; Nome = 'Modo de Jogo ligado'; Desc = 'O Windows da prioridade ao jogo aberto e segura atualizacoes em segundo plano enquanto você joga.'
       Reg = @((RegV 'HKCU:\Software\Microsoft\GameBar' 'AutoGameModeEnabled' 1 0), (RegV 'HKCU:\Software\Microsoft\GameBar' 'AllowAutoGameMode' 1 0)) }
    @{ Id = 'xboxbar'; Grupo = 'Jogos'; Nome = 'Desligar Xbox Game Bar e gravação em segundo plano'; Desc = 'Desliga a sobreposição Win+G e a gravação automatica (Game DVR), que gastam CPU/GPU durante o jogo.'
       Aviso = 'Voce perde o atalho Win+G e a gravação do Xbox. O Medal/ShadowPlay continuam funcionando.'
       Reg = @((RegV 'HKCU:\System\GameConfigStore' 'GameDVR_Enabled' 0 1), (RegV 'HKCU:\Software\Microsoft\Windows\CurrentVersion\GameDVR' 'AppCaptureEnabled' 0 1),
               (RegV 'HKCU:\Software\Microsoft\GameBar' 'UseNexusForGameBarEnabled' 0 1), (RegV 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\GameDVR' 'AllowGameDVR' 0 $null)) }
    @{ Id = 'hags'; Grupo = 'Jogos'; Nome = 'Agendamento de GPU acelerado por hardware (HAGS)'; Desc = 'A placa de vídeo organiza a própria memória; reduz latência e e exigido pelo DLSS Frame Generation.'; Reinicia = $true
       Reg = @((RegV 'HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers' 'HwSchMode' 2 1)) }
    @{ Id = 'mmcss'; Grupo = 'Jogos'; Nome = 'Prioridade de CPU e rede para jogos'; Desc = 'O Windows reserva menos CPU para tarefas de fundo (20% para 10%), tira a limitação de rede do agendador multimídia e da prioridade alta a jogos.'
       Reg = @((RegV $MM 'SystemResponsiveness' 10 20), (RegV $MM 'NetworkThrottlingIndex' 0xffffffff 10),
               (RegV "$MM\Tasks\Games" 'Priority' 6 2), (RegV "$MM\Tasks\Games" 'Scheduling Category' 'High' 'Medium' 'String'), (RegV "$MM\Tasks\Games" 'SFIO Priority' 'High' 'Normal' 'String'), (RegV "$MM\Tasks\Games" 'GPU Priority' 8 8)) }
    @{ Id = 'mouse'; Grupo = 'Jogos'; Nome = 'Desligar aceleração do mouse'; Desc = 'Desmarca "Aumentar precisão do ponteiro": a mira passa a responder igual, não importa a velocidade do movimento.'; Reinicia = $true
       Reg = @((RegV 'HKCU:\Control Panel\Mouse' 'MouseSpeed' '0' '1' 'String'), (RegV 'HKCU:\Control Panel\Mouse' 'MouseThreshold1' '0' '6' 'String'), (RegV 'HKCU:\Control Panel\Mouse' 'MouseThreshold2' '0' '10' 'String')) }
    @{ Id = 'throttle'; Grupo = 'Jogos'; Nome = 'Desligar "Power Throttling"'; Desc = 'Impede o Windows de reduzir a velocidade de programas em segundo plano para economizar energia (pensado para notebook).'; Reinicia = $true
       Reg = @((RegV 'HKLM:\SYSTEM\CurrentControlSet\Control\Power\PowerThrottling' 'PowerThrottlingOff' 1 $null)) }

    # ---------------- Servicos (marcado = desativado)
    @{ Id = 'svc_loc'; Grupo = 'Servicos'; Nome = 'Localização'; Desc = 'Serviço de localização do Windows (lfsvc). Desktop raramente precisa.'; Svc = @('lfsvc'); Padrao = 'Manual'
       Extra = @((RegV 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\ConsentStore\location' 'Value' 'Deny' 'Allow' 'String')) }
    @{ Id = 'svc_maps'; Grupo = 'Servicos'; Nome = 'Mapas offline'; Desc = 'Gerenciador de mapas baixados (MapsBroker).'; Svc = @('MapsBroker'); Padrao = 'Automatic' }
    @{ Id = 'svc_mail'; Grupo = 'Servicos'; Nome = 'Sincronização de Email, Calendário e Contatos'; Desc = 'Serviços que sincronizam o app Email/Calendário do Windows (OneSyncSvc, contatos e mensagens).'; Aviso = 'Se você usa o app Email do Windows, ele para de atualizar. Outlook/Gmail no navegador não são afetados.'
       Svc = @('OneSyncSvc', 'PimIndexMaintenanceSvc', 'UnistoreSvc', 'UserDataSvc', 'MessagingService'); Padrao = 'Manual'; Reinicia = $true }
    @{ Id = 'svc_telem'; Grupo = 'Servicos'; Nome = 'Telemetria (envio de dados de uso para a Microsoft)'; Desc = 'DiagTrack e dmwappushservice. Usa disco e rede em segundo plano.'; Svc = @('DiagTrack', 'dmwappushservice'); Padrao = 'Automatic' }
    @{ Id = 'svc_wer'; Grupo = 'Servicos'; Nome = 'Relatório de erros do Windows'; Desc = 'Envia relatórios quando um programa trava (WerSvc).'; Svc = @('WerSvc'); Padrao = 'Manual' }
    @{ Id = 'svc_xbox'; Grupo = 'Servicos'; Nome = 'Serviços do Xbox'; Desc = 'Login, salvamentos na nuvem e rede do Xbox (XblAuthManager, XblGameSave, XboxNetApiSvc, XboxGipSvc).'
       Aviso = 'Quebra jogos do Game Pass/Microsoft Store, salvamentos do Xbox e o controle Xbox sem fio. Steam, Epic e Riot não são afetados.'
       Svc = @('XblAuthManager', 'XblGameSave', 'XboxNetApiSvc', 'XboxGipSvc'); Padrao = 'Manual' }
    @{ Id = 'svc_fax'; Grupo = 'Servicos'; Nome = 'Fax'; Desc = 'Serviço de fax (Fax).'; Svc = @('Fax'); Padrao = 'Manual' }
    @{ Id = 'svc_print'; Grupo = 'Servicos'; Nome = 'Impressão (Spooler)'; Desc = 'Fila de impressão.'; Aviso = 'Só desative se você NÃO tem impressora. Sem ele, nada imprime (nem PDF virtual).'; Svc = @('Spooler'); Padrao = 'Automatic' }
    @{ Id = 'svc_phone'; Grupo = 'Servicos'; Nome = 'Telefonia'; Desc = 'Serviço de telefone (PhoneSvc), usado pelo app Seu Telefone.'; Svc = @('PhoneSvc'); Padrao = 'Manual' }
    @{ Id = 'svc_retail'; Grupo = 'Servicos'; Nome = 'Modo demonstração de loja'; Desc = 'RetailDemo, só serve para PCs expostos em loja.'; Svc = @('RetailDemo'); Padrao = 'Manual' }
    @{ Id = 'svc_insider'; Grupo = 'Servicos'; Nome = 'Programa Windows Insider'; Desc = 'wisvc, só usado por quem testa versões beta do Windows.'; Svc = @('wisvc'); Padrao = 'Manual' }
    @{ Id = 'svc_remreg'; Grupo = 'Servicos'; Nome = 'Registro remoto'; Desc = 'Permite editar o registro pela rede (RemoteRegistry). Melhor desligado por seguranca.'; Svc = @('RemoteRegistry'); Padrao = 'Manual' }
    @{ Id = 'svc_search'; Grupo = 'Servicos'; Nome = 'Indexação da pesquisa (Windows Search)'; Desc = 'Indexa seus arquivos em segundo plano (WSearch).'; Aviso = 'A pesquisa no menu Iniciar e no Explorer fica bem mais lenta.'; Svc = @('WSearch'); Padrao = 'Automatic' }
    @{ Id = 'svc_sysmain'; Grupo = 'Servicos'; Nome = 'SysMain (antigo Superfetch)'; Desc = 'Pré-carrega programas na RAM. Em SSD o ganho dele e pequeno e ele usa disco/RAM.'; Aviso = 'Programas podem abrir um pouco mais devagar na primeira vez.'; Svc = @('SysMain'); Padrao = 'Automatic' }
    @{ Id = 'svc_bt'; Grupo = 'Servicos'; Nome = 'Bluetooth'; Desc = 'Suporte a Bluetooth (bthserv).'; Aviso = 'Fones, controles e mouses Bluetooth param de funcionar.'; Svc = @('bthserv'); Padrao = 'Manual' }
    @{ Id = 'svc_bio'; Grupo = 'Servicos'; Nome = 'Biometria'; Desc = 'Leitor de digital/rosto (WbioSrvc).'; Aviso = 'O Windows Hello por digital ou rosto para de funcionar.'; Svc = @('WbioSrvc'); Padrao = 'Manual' }

    # ---------------- Aparencia
    @{ Id = 'visual'; Grupo = 'Aparencia'; Nome = 'Efeitos visuais no modo desempenho'; Desc = 'Desliga animações de janelas, sombras e fade (igual "Ajustar para melhor desempenho"), mas mantem fontes suaves e miniaturas de imagem.'; Reinicia = $true
       Reg = @((RegV 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\VisualEffects' 'VisualFXSetting' 3 0),
               (RegV 'HKCU:\Control Panel\Desktop' 'UserPreferencesMask' ([byte[]](0x90, 0x12, 0x03, 0x80, 0x10, 0, 0, 0)) ([byte[]](0x9E, 0x1E, 0x07, 0x80, 0x12, 0, 0, 0)) 'Binary'),
               (RegV 'HKCU:\Control Panel\Desktop\WindowMetrics' 'MinAnimate' '0' '1' 'String'),
               (RegV 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' 'TaskbarAnimations' 0 1),
               (RegV 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' 'ListviewAlphaSelect' 0 1),
               (RegV 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' 'ListviewShadow' 0 1),
               (RegV 'HKCU:\Software\Microsoft\Windows\DWM' 'EnableAeroPeek' 0 1)) }
    @{ Id = 'transp'; Grupo = 'Aparencia'; Nome = 'Desligar transparência'; Desc = 'Barra de tarefas e menu Iniciar sem efeito de vidro.'
       Reg = @((RegV 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize' 'EnableTransparency' 0 1)) }
    @{ Id = 'escuro'; Grupo = 'Aparencia'; Nome = 'Modo escuro'; Desc = 'Windows e apps no tema escuro.'
       Reg = @((RegV 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize' 'AppsUseLightTheme' 0 1), (RegV 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize' 'SystemUsesLightTheme' 0 1)) }
    @{ Id = 'feeds'; Grupo = 'Aparencia'; Nome = 'Tirar "Notícias e interesses" da barra de tarefas'; Desc = 'Remove o widget de clima/notícias, que fica carregando páginas em segundo plano.'; Reinicia = $true
       Reg = @((RegV 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Windows Feeds' 'EnableFeeds' 0 $null)) }
    @{ Id = 'sugest'; Grupo = 'Aparencia'; Nome = 'Sem sugestões e propagandas do Windows'; Desc = 'Desliga apps sugeridos no Iniciar, dicas e propaganda na tela de bloqueio.'
       Reg = @((RegV $CDM 'SystemPaneSuggestionsEnabled' 0 1), (RegV $CDM 'SoftLandingEnabled' 0 1), (RegV $CDM 'SubscribedContent-338388Enabled' 0 1), (RegV $CDM 'SubscribedContent-338389Enabled' 0 1),
               (RegV $CDM 'SubscribedContent-310093Enabled' 0 1), (RegV $CDM 'RotatingLockScreenOverlayEnabled' 0 1), (RegV $CDM 'SilentInstalledAppsEnabled' 0 1)) }
    @{ Id = 'bing'; Grupo = 'Aparencia'; Nome = 'Pesquisa do Iniciar sem Bing'; Desc = 'A pesquisa do menu Iniciar procura só no seu PC, sem resultados da web.'
       Reg = @((RegV 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Search' 'BingSearchEnabled' 0 $null), (RegV 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Search' 'CortanaConsent' 0 $null)) }

    # ---------------- Segundo plano e privacidade
    @{ Id = 'bgapps'; Grupo = 'Privacidade'; Nome = 'Desligar apps rodando em segundo plano'; Desc = 'Apps da Microsoft Store (Clima, Fotos, Xbox, etc.) param de rodar escondidos.'
       Reg = @((RegV 'HKCU:\Software\Microsoft\Windows\CurrentVersion\BackgroundAccessApplications' 'GlobalUserDisabled' 1 0), (RegV 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Search' 'BackgroundAppGlobalToggle' 0 1)) }
    @{ Id = 'onedrive'; Grupo = 'Privacidade'; Nome = 'Desativar o OneDrive'; Desc = 'O OneDrive para de abrir com o Windows e de sincronizar.'; Aviso = 'Seus arquivos continuam no PC, mas deixam de ir para a nuvem. Desmarque aqui para voltar.'
       Get = { (Get-Reg 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\OneDrive' 'DisableFileSyncNGSC') -eq 1 }
       On = { Set-Reg 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\OneDrive' 'DisableFileSyncNGSC' 1; if ($null -ne (Get-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run' 'OneDrive')) { Set-Reg $Aprov 'OneDrive' $Desat 'Binary' }; Get-Process OneDrive -ErrorAction SilentlyContinue | Stop-Process -Force }
       Off = { Remove-Reg 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\OneDrive' 'DisableFileSyncNGSC'; if ($null -ne (Get-Reg $Aprov 'OneDrive')) { Set-Reg $Aprov 'OneDrive' $Ativ 'Binary' }
               $od = "$env:LOCALAPPDATA\Microsoft\OneDrive\OneDrive.exe"; if (Test-Path $od) { Start-Process $od '/background' } } }
    @{ Id = 'telem'; Grupo = 'Privacidade'; Nome = 'Telemetria no mínimo'; Desc = 'Política que reduz os dados de diagnóstico enviados a Microsoft ao nível mais baixo permitido.'
       Reg = @((RegV 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection' 'AllowTelemetry' 0 $null)) }
    @{ Id = 'adid'; Grupo = 'Privacidade'; Nome = 'Desligar ID de publicidade'; Desc = 'Apps param de usar um identificador seu para propaganda.'
       Reg = @((RegV 'HKCU:\Software\Microsoft\Windows\CurrentVersion\AdvertisingInfo' 'Enabled' 0 1)) }
    @{ Id = 'activity'; Grupo = 'Privacidade'; Nome = 'Desligar histórico de atividades'; Desc = 'O Windows para de registrar os programas e arquivos que você abre (Linha do tempo).'
       Reg = @((RegV 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\System' 'PublishUserActivities' 0 $null), (RegV 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\System' 'EnableActivityFeed' 0 $null)) }
    @{ Id = 'cortana'; Grupo = 'Privacidade'; Nome = 'Desligar Cortana'; Desc = 'Desativa a assistente Cortana.'
       Reg = @((RegV 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Windows Search' 'AllowCortana' 0 $null)) }
)

# ---------------- Apps pre-instalados que podem ser removidos
$script:AppsRemoviveis = [ordered]@{
    'microsoft.windowscommunicationsapps' = 'Email e Calendário'
    'Microsoft.BingNews' = 'Notícias'; 'Microsoft.BingWeather' = 'Clima'; 'Microsoft.GetHelp' = 'Obter Ajuda'; 'Microsoft.Getstarted' = 'Dicas'
    'Microsoft.Microsoft3DViewer' = 'Visualizador 3D'; 'Microsoft.MicrosoftOfficeHub' = 'Office (propaganda)'; 'Microsoft.MicrosoftSolitaireCollection' = 'Paciência'
    'Microsoft.MixedReality.Portal' = 'Portal de Realidade Misturada'; 'Microsoft.People' = 'Pessoas'; 'Microsoft.SkypeApp' = 'Skype'
    'Microsoft.WindowsFeedbackHub' = 'Hub de Comentários'; 'Microsoft.WindowsMaps' = 'Mapas'; 'Microsoft.ZuneMusic' = 'Groove Música'; 'Microsoft.ZuneVideo' = 'Filmes e TV'
    'Microsoft.YourPhone' = 'Seu Telefone'; 'Microsoft.Wallet' = 'Carteira'; 'Microsoft.Office.OneNote' = 'OneNote (app da Loja)'; 'Microsoft.MSPaint' = 'Paint 3D'
    'Microsoft.Print3D' = 'Impressão 3D'; 'Clipchamp.Clipchamp' = 'Clipchamp'; 'Microsoft.Todos' = 'To Do'; 'Microsoft.PowerAutomateDesktop' = 'Power Automate'
}
function Get-AppsInstalados {
    $inst = @{}; Get-AppxPackage | ForEach-Object { $inst[$_.Name] = $true }
    foreach ($k in $script:AppsRemoviveis.Keys) { if ($inst[$k]) { [pscustomobject]@{ Pacote = $k; Nome = $script:AppsRemoviveis[$k] } } }
}
function Remove-App($Pacote, $Nome) {
    Add-Jornal @{ Tipo = 'App'; Nome = $Nome; Pacote = $Pacote }
    Get-AppxPackage -Name $Pacote | Remove-AppxPackage -ErrorAction Stop
}

# ---------------- Motor dos ajustes
function Test-TweakDisponivel($t) {
    if ($t.Requer -and -not (@($t.Requer) | Where-Object { Test-Path -LiteralPath $_ })) { return $false }
    if ($t.Svc) { return @($t.Svc | Where-Object { $null -ne (Get-ServicoInicio $_) }).Count -gt 0 }
    return $true
}
function Get-EstadoTweak($t) {
    if ($t.Get) { return [bool](& $t.Get) }
    if ($t.Svc) {
        $exist = @($t.Svc | Where-Object { $null -ne (Get-ServicoInicio $_) })
        foreach ($s in $exist) { if ((Get-ServicoInicio $s) -ne 4) { return $false } }
        return $exist.Count -gt 0
    }
    foreach ($r in $t.Reg) { if (-not (Test-Igual (Get-Reg $r.P $r.N) $r.On)) { return $false } }
    return $true
}
function Set-EstadoTweak($t, [bool]$Ligar) {
    if ($t.Get) { if ($Ligar) { & $t.On } else { & $t.Off }; return }
    if ($t.Svc) {
        foreach ($s in $t.Svc) { if ($null -ne (Get-ServicoInicio $s)) { Set-Servico $s $(if ($Ligar) { 'Disabled' } else { $t.Padrao }) } }
        foreach ($r in @($t.Extra)) { if ($r) { if ($Ligar) { Set-Reg $r.P $r.N $r.On $r.T } elseif ($null -eq $r.Off) { Remove-Reg $r.P $r.N } else { Set-Reg $r.P $r.N $r.Off $r.T } } }
        return
    }
    foreach ($r in $t.Reg) {
        if ($Ligar) { Set-Reg $r.P $r.N $r.On $r.T }
        elseif ($null -eq $r.Off) { Remove-Reg $r.P $r.N }
        else { Set-Reg $r.P $r.N $r.Off $r.T }
    }
}

# ============================================================ Inicializacao
function Get-ItensInicio {
    $fontes = @(
        @{ Run = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'; Apr = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run'; Fonte = 'Usuário' },
        @{ Run = 'HKLM:\Software\Microsoft\Windows\CurrentVersion\Run'; Apr = 'HKLM:\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run'; Fonte = 'Todos os usuários' },
        @{ Run = 'HKLM:\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Run'; Apr = 'HKLM:\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run32'; Fonte = 'Todos os usuários (32 bits)' }
    )
    foreach ($f in $fontes) {
        if (-not (Test-Path $f.Run)) { continue }
        $k = Get-Item $f.Run
        foreach ($n in $k.GetValueNames()) {
            if (-not $n) { continue }
            $b = Get-Reg $f.Apr $n
            [pscustomobject]@{ Nome = $n; Comando = $k.GetValue($n); Ativo = -not ($b -is [byte[]] -and ($b[0] % 2) -eq 1); Apr = $f.Apr; Fonte = $f.Fonte }
        }
    }
    $pastas = @(@{ P = [Environment]::GetFolderPath('Startup'); Apr = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\StartupFolder'; Fonte = 'Pasta Inicializar' },
                @{ P = [Environment]::GetFolderPath('CommonStartup'); Apr = 'HKLM:\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\StartupFolder'; Fonte = 'Pasta Inicializar (todos)' })
    foreach ($p in $pastas) {
        Get-ChildItem $p.P -File -ErrorAction SilentlyContinue | Where-Object { $_.Name -ne 'desktop.ini' } | ForEach-Object {
            $b = Get-Reg $p.Apr $_.Name
            [pscustomobject]@{ Nome = $_.Name; Comando = $_.FullName; Ativo = -not ($b -is [byte[]] -and ($b[0] % 2) -eq 1); Apr = $p.Apr; Fonte = $p.Fonte }
        }
    }
}
function Set-ItemInicio($Item, [bool]$Ativo) {
    Set-Reg $Item.Apr $Item.Nome $(if ($Ativo) { $Ativ } else { $Desat }) 'Binary'
}

function Get-ServicosTerceiros {
    Get-CimInstance Win32_Service | Where-Object { $_.PathName -and $_.StartMode -in 'Auto', 'Manual' -and $_.PathName -notmatch '\\Windows\\(System32|SysWOW64)\\' } | ForEach-Object {
        $pn = $_.PathName.Trim()
        $exe = if ($pn -match '^"([^"]+)"') { $matches[1] } elseif ($pn -match '^(.+?\.exe)') { $matches[1] } else { $pn }
        $emp = ''
        if (Test-Path -LiteralPath $exe) { $s = Get-AuthenticodeSignature -LiteralPath $exe; if ($s.SignerCertificate) { $emp = $s.SignerCertificate.Subject -replace '^CN="?([^,"]+).*', '$1' } else { $emp = 'SEM ASSINATURA' } }
        if ($emp -notmatch 'Microsoft') { [pscustomobject]@{ Nome = $_.Name; Exibicao = $_.DisplayName; Empresa = $emp; Auto = ($_.StartMode -eq 'Auto'); Estado = $_.State } }
    } | Sort-Object Exibicao
}

# ============================================================ Limpeza
# Pasta local de dados do usuario segundo o Windows (nao segundo a variavel, que pode estar errada)
function Get-PastaLocalAppData { [Environment]::GetFolderPath('LocalApplicationData') }
# O destino verdadeiro e uma pasta temporaria reconhecida? As bases sao comparadas como texto, sem seguir
# atalhos: se o AppData\Local\Temp virou juncao para uma pasta comum, o destino dela nao passa a valer.
function Test-DestinoTemp([string]$Real, [string[]]$Bases) {
    foreach ($b in $Bases) { if ($b -and "$Real\".StartsWith("$($b.TrimEnd('\'))\", [StringComparison]::OrdinalIgnoreCase)) { return $true } }
    # Temp levado para outro lugar: X:\Temp, X:\Tmp ou o Temp de um perfil em outro disco
    $Real -match '^[A-Za-z]:\\(Temp|Tmp)(\\|$)' -or $Real -match '^[A-Za-z]:\\Users\\[^\\]+\\AppData\\Local\\Temp(\\\d+)?$'
}
# So limpa o %TEMP% se ele for uma pasta temporaria reconhecida. Devolve a pasta verdadeira ou o motivo da recusa.
function Get-TempSeguro([string]$Caminho) {
    function Recusa($m) { [pscustomobject]@{ Pasta = $null; Motivo = $m } }
    try {
        if (-not "$Caminho".Trim()) { return Recusa 'a variável TEMP está vazia' }
        if ($Caminho -notmatch '^[A-Za-z]:[\\/]') { return Recusa 'não é um caminho completo num disco deste PC' }
        if (@($Caminho -split '[\\/]' | Where-Object { $_ -match '[. ]$' })) { return Recusa 'tem nome terminado em ponto ou espaço' }
        $full = [IO.Path]::GetFullPath($Caminho).TrimEnd('\')
        if ($full -match '^[A-Za-z]:$') { return Recusa 'é a raiz de um disco' }
        if (-not (Test-Path -LiteralPath $full -PathType Container)) { return Recusa 'a pasta não existe' }
        $real = [Protecao]::CaminhoReal($full)
        if (-not $real -or $real.StartsWith('\\')) { return Recusa 'não consegui conferir a pasta neste PC' }
        $real = $real.TrimEnd('\')
        foreach ($q in Get-PastasPessoais) {
            if ("$real\".StartsWith("$q\", [StringComparison]::OrdinalIgnoreCase) -or "$q\".StartsWith("$real\", [StringComparison]::OrdinalIgnoreCase)) { return Recusa "é, contém ou fica dentro da pasta pessoal $q" }
        }
        $la = Get-PastaLocalAppData
        $bases = @($(if ($la) { "$la\Temp" }), $(if ($env:SystemRoot) { "$env:SystemRoot\Temp" }))
        if (-not (Test-DestinoTemp $real $bases)) {
            if ($real -ne $full) { return Recusa "ela leva para '$real', que não é uma pasta temporária reconhecida" }
            return Recusa 'não é uma pasta temporária reconhecida'
        }
        [pscustomobject]@{ Pasta = $real; Motivo = $null }
    } catch { Recusa "não consegui conferir: $($_.Exception.Message)" }
}

function Get-ItensLimpeza {
    $la = $env:LOCALAPPDATA
    $tmp = Get-TempSeguro $env:TEMP
    @(
        @{ Id = 'tempu'; Nome = 'Temporários do usuário (%TEMP%)'; Pastas = @($tmp.Pasta | Where-Object { $_ }); Marcado = [bool]$tmp.Pasta; Bloqueado = $tmp.Motivo
           Aviso = $(if ($tmp.Motivo) { "esta pasta não será limpa. A variável TEMP do Windows aponta para '$env:TEMP': $($tmp.Motivo). Corrija a variável TEMP para voltar a limpar." }) }
        @{ Id = 'tempw'; Nome = 'Temporários do Windows (C:\Windows\Temp)'; Pastas = @("$env:SystemRoot\Temp"); Marcado = $true }
        @{ Id = 'lixeira'; Nome = 'Lixeira'; Lixeira = $true; Marcado = $false; Aviso = 'Esvazia a Lixeira de todos os discos, inclusive o que você moveu pelo analisador.' }
        @{ Id = 'wu'; Nome = 'Downloads antigos do Windows Update'; Pastas = @("$env:SystemRoot\SoftwareDistribution\Download"); Servicos = @('wuauserv', 'bits'); Marcado = $true }
        @{ Id = 'do'; Nome = 'Cache de Otimização de Entrega'; Pastas = @("$env:SystemRoot\ServiceProfiles\NetworkService\AppData\Local\Microsoft\Windows\DeliveryOptimization\Cache"); Marcado = $true }
        @{ Id = 'wer'; Nome = 'Relatórios de erro e despejos de memória'; Pastas = @("$env:ProgramData\Microsoft\Windows\WER", "$env:SystemRoot\Minidump", "$la\CrashDumps"); Arquivos = @("$env:SystemRoot\MEMORY.DMP"); Marcado = $true }
        @{ Id = 'd3d'; Nome = 'Cache de shaders do DirectX'; Pastas = @("$la\D3DSCache"); Aviso = 'Jogos podem travar um pouco na primeira partida enquanto recriam o cache.' }
        @{ Id = 'nv'; Nome = 'Cache de shaders da NVIDIA'; Pastas = @("$la\NVIDIA\DXCache", "$la\NVIDIA\GLCache", "$env:ProgramData\NVIDIA Corporation\NV_Cache"); Aviso = 'Jogos podem travar um pouco na primeira partida enquanto recriam o cache.' }
        @{ Id = 'thumb'; Nome = 'Logs antigos do Windows (CBS/DISM)'; Pastas = @("$env:SystemRoot\Logs\CBS", "$env:SystemRoot\Logs\DISM") }
    )
}
function Measure-ItemLimpeza($it) {
    if ($it.Lixeira) { return [Lixeira]::Tamanho() }
    $t = 0L
    foreach ($p in $it.Pastas) { $t += [Disco]::TamanhoPasta($p) }
    foreach ($a in @($it.Arquivos)) { if ($a -and (Test-Path -LiteralPath $a)) { $t += (Get-Item -LiteralPath $a -Force).Length } }
    $t
}
function Invoke-ItemLimpeza($it) {
    if ($it.Lixeira) { $t = [Lixeira]::Tamanho(); [Lixeira]::Esvaziar(); return $t }
    foreach ($s in @($it.Servicos)) { if ($s) { Stop-Service $s -Force -ErrorAction SilentlyContinue } }
    $t = 0L
    foreach ($p in $it.Pastas) { $t += [Disco]::LimparConteudo($p) }
    foreach ($a in @($it.Arquivos)) { if ($a -and (Test-Path -LiteralPath $a)) { try { $l = (Get-Item -LiteralPath $a -Force).Length; Remove-Item -LiteralPath $a -Force; $t += $l } catch {} } }
    foreach ($s in @($it.Servicos)) { if ($s) { Start-Service $s -ErrorAction SilentlyContinue } }
    $t
}

# ============================================================ Exclusao pelo explorador de espaco
# Pastas-base das distribuicoes do WSL (inclui as WSL1, que nao usam disco virtual)
function Get-BasesWsl {
    Get-ChildItem 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Lxss' -ErrorAction SilentlyContinue | ForEach-Object {
        "$((Get-ItemProperty $_.PSPath).BasePath)" -replace '^\\\\\?\\', ''
    }
}
# Pastas pessoais segundo o Windows e o OneDrive
function Get-PastasConhecidas {
    [Protecao]::PastasPessoaisDoWindows()
    $env:OneDrive; $env:OneDriveConsumer; $env:OneDriveCommercial
    Get-ChildItem 'HKCU:\Software\Microsoft\OneDrive\Accounts' -ErrorAction SilentlyContinue | ForEach-Object { (Get-ItemProperty $_.PSPath).UserFolder }
}
# O caminho e, se for diferente, o caminho verdadeiro dele
function Get-ComCaminhoReal($Lista) {
    foreach ($p in $Lista) {
        if (-not $p) { continue }
        $p.TrimEnd('\')
        $real = [Protecao]::CaminhoReal($p); if ($real -and $real.TrimEnd('\') -ne $p.TrimEnd('\')) { $real.TrimEnd('\') }
    }
}
# Imagens, Videos, Musicas, Documentos, Area de Trabalho, Downloads e OneDrive: os atuais e os padroes do perfil
function Get-PastasPessoais {
    $lista = @(Get-PastasConhecidas)
    if ($env:USERPROFILE) { $lista += 'Pictures', 'Videos', 'Music', 'Documents', 'Desktop', 'Downloads', 'OneDrive' | ForEach-Object { "$env:USERPROFILE\$_" } }
    Get-ComCaminhoReal $lista | Select-Object -Unique
}
function Get-BaseDePerfis { [Protecao]::PastaDePerfis() }
function Get-PerfisRegistrados {   # inclui perfis guardados fora da pasta de perfis
    Get-ChildItem 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\ProfileList' -ErrorAction SilentlyContinue | ForEach-Object { (Get-ItemProperty $_.PSPath).ProfileImagePath }
}
# A pasta de perfis, cada pasta logo abaixo dela (outras contas, Public, Default) e as pastas pessoais dentro
function Get-PastasDePerfis {
    $base = Get-BaseDePerfis
    $perfis = @(Get-PerfisRegistrados)
    if ($base) { $perfis += @(Get-ChildItem -LiteralPath $base -Directory -Force -ErrorAction SilentlyContinue | ForEach-Object FullName) }
    $lista = @($base)
    foreach ($p in ($perfis | Where-Object { $_ } | Select-Object -Unique)) {
        $lista += $p
        $lista += 'Desktop', 'Documents', 'Downloads', 'Pictures', 'Videos', 'Music', 'OneDrive', 'AppData', 'AppData\Local', 'AppData\Roaming' | ForEach-Object { "$($p.TrimEnd('\'))\$_" }
        $lista += @(Get-ChildItem -LiteralPath $p -Directory -Filter 'OneDrive*' -Force -ErrorAction SilentlyContinue | ForEach-Object FullName)
    }
    Get-ComCaminhoReal $lista | Select-Object -Unique
}
# Pastas que nunca podem ser apagadas, nem levadas junto dentro de outra
function Get-RaizesProtegidas {
    $r = @($env:SystemRoot, "$env:SystemDrive\Program Files", "$env:SystemDrive\Program Files (x86)", $env:ProgramData, "$env:SystemDrive\Users",
           $env:USERPROFILE, "$env:SystemDrive\Recovery", "$env:SystemDrive\Boot", $env:APPDATA, $env:LOCALAPPDATA, "$env:USERPROFILE\AppData",
           "$env:LOCALAPPDATA\Docker", "$env:LOCALAPPDATA\Packages", "$env:LOCALAPPDATA\wsl", "$env:LOCALAPPDATA\Google", "$env:LOCALAPPDATA\Mozilla",
           "$env:LOCALAPPDATA\Microsoft", "$env:APPDATA\Mozilla", "$env:APPDATA\Microsoft") + @(Get-BasesWsl)
    Get-ComCaminhoReal $r
    Get-PastasPessoais
    Get-PastasDePerfis
}
function Test-CaminhoProtegido($p) {
    $p = $p.TrimEnd('\')
    if ($p -match '^[A-Za-z]:$') { return $true }
    if (@(Get-RaizesProtegidas) -contains $p) { return $true }
    if ($p -like "$env:SystemRoot\*") { return $true }
    if ($p -match '\\(System Volume Information|\$Recycle\.Bin|pagefile\.sys|hiberfil\.sys|swapfile\.sys|DumpStack\.log)') { return $true }
    return $false
}

# Devolve o motivo para NAO apagar o item, ou $null se pode. Olha o caminho verdadeiro e tudo que ha dentro.
function Get-MotivoBloqueio([string]$Caminho) {
    try {
        # conferido no texto original, antes do GetFullPath, que cortaria o ponto e o espaco
        if (@($Caminho -split '[\\/]' | Where-Object { $_ -match '[. ]$' -and $_ -notin '.', '..' })) { return 'Nome terminado em ponto ou espaço: o Windows confundiria com outro item. Apague pelo Explorador' }
        $rede = 'Caminho de rede: o app só apaga em discos deste PC'
        if (($Caminho -replace '^\\\\\?\\(?=[A-Za-z]:)', '') -match '^[\\/]{2}') { return $rede }
        $full = [IO.Path]::GetFullPath($Caminho).TrimEnd('\')
        if ($full -match '^[A-Za-z]:$') { return 'Disco inteiro' }
        $attr = [IO.File]::GetAttributes($full)
        $ehPasta = [bool]($attr -band [IO.FileAttributes]::Directory)
        $atalho = [bool]($attr -band [IO.FileAttributes]::ReparsePoint)
        $pai = [Protecao]::CaminhoReal([IO.Path]::GetDirectoryName($full))
        if (-not $pai) { return 'Não consegui conferir onde este item fica de verdade' }
        if ($pai.StartsWith('\\')) { return $rede }   # unidade mapeada ou atalho que leva para a rede
        $locais = @($full, ($pai.TrimEnd('\') + '\' + [IO.Path]::GetFileName($full)))
        $real = $null
        if (-not $atalho) {
            $real = [Protecao]::CaminhoReal($full)
            if (-not $real) { return 'Não consegui conferir onde este item fica de verdade' }
            if ($real.StartsWith('\\')) { return $rede }
            $real = $real.TrimEnd('\'); $locais += $real
        }
        $pessoais = @(Get-PastasPessoais)
        $deUsuarios = @(Get-PastasDePerfis)
        foreach ($l in ($locais | Select-Object -Unique)) {
            if ($pessoais -contains $l) { return "Esta é a sua pasta pessoal inteira ($l). Apagar levaria tudo o que há nela; entre na pasta e escolha o que apagar" }
            if ($ehPasta -and -not $atalho) {
                $p = $pessoais | Where-Object { $_.StartsWith("$l\", [StringComparison]::OrdinalIgnoreCase) } | Select-Object -First 1
                if ($p) { return "Dentro desta pasta está a sua pasta pessoal $p. Apagar levaria tudo junto; escolha itens específicos" }
            }
            if ($deUsuarios -contains $l) { return "Esta pasta é de um usuário deste PC, ou compartilhada entre eles ($l). O app não apaga ela inteira" }
            if (Test-CaminhoProtegido $l) { return 'Pasta ou arquivo do sistema, de programas ou de dados importantes' }
            $cl = Get-Classificacao $l $ehPasta
            if ($cl.Nivel -eq 'Não') { return $cl.Oque }
        }
        if ($atalho -or -not $ehPasta) { return $null }   # atalho: so o atalho e removido

        $dentro = Get-RaizesProtegidas | Where-Object { $_.StartsWith("$real\", [StringComparison]::OrdinalIgnoreCase) } | Select-Object -First 1
        if ($dentro) { return "Contém uma pasta protegida: $dentro" }
        $tmp = (Get-TempSeguro $env:TEMP).Pasta
        $temporario = [bool]($tmp -and "$real\".StartsWith("$tmp\", [StringComparison]::OrdinalIgnoreCase))
        $achado = [Protecao]::Procurar($real, $temporario)
        if ($achado) {
            $oque = @{ disco = 'um disco virtual (Docker, WSL ou máquina virtual)'; git = 'o histórico Git de um projeto'; jogo = 'um jogo instalado por launcher'
                       senha = 'um perfil de navegador com senhas'; acesso = 'uma pasta que não consegui verificar'; nome = 'um nome terminado em ponto ou espaço (apague pelo Explorador)' }[$achado[0]]
            return "Contém $($oque): $($achado[1])"
        }
        return $null
    } catch { return "Não consegui verificar: $($_.Exception.Message)" }
}

# Unico ponto que apaga itens escolhidos pelo usuario. A protecao e conferida de novo aqui, na hora de apagar.
function Invoke-ExcluirItem([string]$Caminho, [bool]$Permanente) {
    $motivo = Get-MotivoBloqueio $Caminho
    if ($motivo) { return [pscustomobject]@{ Ok = $false; Erro = "Bloqueado: $motivo" } }
    try {
        $attr = [IO.File]::GetAttributes($Caminho)
        $ehPasta = [bool]($attr -band [IO.FileAttributes]::Directory)
        if (-not $Permanente) {
            # AllDialogs: o Windows avisa antes se for apagar de vez (item grande demais ou disco sem Lixeira)
            if ($ehPasta) { [Microsoft.VisualBasic.FileIO.FileSystem]::DeleteDirectory($Caminho, 'AllDialogs', 'SendToRecycleBin') }
            else { [Microsoft.VisualBasic.FileIO.FileSystem]::DeleteFile($Caminho, 'AllDialogs', 'SendToRecycleBin') }
        } elseif ($ehPasta) {
            if (-not ($attr -band [IO.FileAttributes]::ReparsePoint)) { [void][Disco]::LimparConteudo($Caminho) }
            [IO.File]::SetAttributes($Caminho, ([IO.File]::GetAttributes($Caminho) -band (-bnot [IO.FileAttributes]::ReadOnly)))
            [IO.Directory]::Delete($Caminho, $false)   # nunca recursivo: se sobrou algo, a pasta fica
        } else {
            [IO.File]::SetAttributes($Caminho, [IO.FileAttributes]::Normal)
            [IO.File]::Delete($Caminho)
        }
        if ([Protecao]::Existe([IO.Path]::GetFullPath($Caminho))) { return [pscustomobject]@{ Ok = $false; Erro = 'O item continua no lugar' } }
        [pscustomobject]@{ Ok = $true; Erro = '' }
    } catch { [pscustomobject]@{ Ok = $false; Erro = "$_" } }
}

# ============================================================ Seguranca
function Invoke-VarreduraSeguranca {
    $rel = New-Object System.Collections.Generic.List[string]
    $cpus = [Environment]::ProcessorCount
    $a = @{}; Get-Process | ForEach-Object { try { $a[$_.Id] = $_.TotalProcessorTime.TotalMilliseconds } catch {} }
    Start-Sleep 8
    $rel.Add('--- Processos que mais usaram CPU nos últimos 8 segundos ---')
    Get-Process | ForEach-Object { try { if ($a.ContainsKey($_.Id)) { [pscustomobject]@{ N = $_.ProcessName; Cpu = ($_.TotalProcessorTime.TotalMilliseconds - $a[$_.Id]) / 80 / $cpus; P = $_.Path } } } catch {} } |
        Sort-Object Cpu -Descending | Select-Object -First 10 | ForEach-Object { $rel.Add(('{0,-28} {1,5:N1}%  {2}' -f $_.N, $_.Cpu, $_.P)) }

    $smi = "$env:SystemRoot\System32\nvidia-smi.exe"
    if (Test-Path $smi) {
        $rel.Add(''); $rel.Add('--- Placa de vídeo ---')
        & $smi --query-gpu=utilization.gpu,memory.used,temperature.gpu --format=csv,noheader | ForEach-Object { $rel.Add("Uso, VRAM, temperatura: $_") }
    }
    $rel.Add(''); $rel.Add('--- Nomes conhecidos de mineradores ---')
    $min = Get-Process | Where-Object { $_.ProcessName -match 'xmrig|xmr-stak|miner|nicehash|ethminer|nbminer|phoenixminer|t-rex|lolminer|gminer|teamredminer|cpuminer|ccminer|srbminer|nanominer' }
    if ($min) { $min | ForEach-Object { $rel.Add("!! SUSPEITO: $($_.ProcessName) ($($_.Id)) $($_.Path)") } } else { $rel.Add('Nenhum encontrado.') }

    $rel.Add(''); $rel.Add('--- Conexões com portas tipicas de pools de mineração ---')
    $portas = 3333, 3334, 4444, 5555, 6666, 7777, 9999, 10128, 10343, 14433, 14444, 20580, 45560, 45700
    $con = Get-NetTCPConnection -State Established -ErrorAction SilentlyContinue | Where-Object { $_.RemotePort -in $portas }
    if ($con) { $con | ForEach-Object { $rel.Add(("!! {0}:{1} <- {2}" -f $_.RemoteAddress, $_.RemotePort, (Get-Process -Id $_.OwningProcess -ErrorAction SilentlyContinue).Path)) } } else { $rel.Add('Nenhuma.') }

    $rel.Add(''); $rel.Add('--- Programas rodando SEM assinatura digital ---')
    Get-CimInstance Win32_Process | Where-Object ExecutablePath | Group-Object ExecutablePath | ForEach-Object {
        $s = Get-AuthenticodeSignature -LiteralPath $_.Name -ErrorAction SilentlyContinue
        if ($s.Status -ne 'Valid') { $rel.Add("  $($_.Name)  [$($s.Status)]") } }

    $rel.Add(''); $rel.Add('--- Tarefas agendadas fora da Microsoft ---')
    Get-ScheduledTask | Where-Object { $_.TaskPath -notlike '\Microsoft\*' -and $_.State -ne 'Disabled' } | ForEach-Object {
        $rel.Add(('  {0}{1} => {2}' -f $_.TaskPath, $_.TaskName, (($_.Actions | ForEach-Object { "$($_.Execute) $($_.Arguments)" }) -join ' ; '))) }
    $rel.Add(''); $rel.Add('--- Tarefas que rodam scripts escondidos (sinal clássico de vírus) ---')
    $susp = Get-ScheduledTask | Where-Object { $_.State -ne 'Disabled' } | ForEach-Object { $t = $_; foreach ($ac in $t.Actions) { if ("$($ac.Execute) $($ac.Arguments)" -match 'powershell.*-e(nc|ncodedcommand)?\s|-w(indowstyle)?\s+hidden|mshta|wscript|cscript|regsvr32.*http|bitsadmin|\\AppData\\Roaming\\[^\\]+\.exe') { "  $($t.TaskPath)$($t.TaskName) => $($ac.Execute) $($ac.Arguments)" } } }
    if ($susp) { $susp | ForEach-Object { $rel.Add("!! $_") } } else { $rel.Add('Nenhuma.') }

    $rel.Add(''); $rel.Add('--- Windows Defender ---')
    $mp = Get-MpComputerStatus
    $rel.Add("Proteção em tempo real: $($mp.RealTimeProtectionEnabled) | Assinaturas de: $($mp.AntivirusSignatureLastUpdated)")
    try { $p = Get-MpPreference
        $rel.Add("Pastas excluídas da verificação: $(if ($p.ExclusionPath) { $p.ExclusionPath -join ' | ' } else { 'nenhuma' })")
        $rel.Add("Processos excluidos: $(if ($p.ExclusionProcess) { $p.ExclusionProcess -join ' | ' } else { 'nenhum' })")
        $rel.Add('  (mineradores costumam se colocar nessas exclusoes: confira se você reconhece tudo)') } catch {}
    Get-MpThreat -ErrorAction SilentlyContinue | ForEach-Object { $rel.Add("Ameaça registrada: $($_.ThreatName) (ativa agora: $($_.IsActive))") }

    $arq = Join-Path $script:Raiz ("relatorios\varredura_{0}.txt" -f (Get-Date -Format 'yyyy-MM-dd_HH-mm'))
    $rel | Set-Content -Encoding UTF8 $arq
    $rel.Add(''); $rel.Add("Relatório salvo em: $arq")
    $rel
}
