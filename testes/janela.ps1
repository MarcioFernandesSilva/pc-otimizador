# Testa a JANELA de verdade, sem administrador e sem efeito no PC.
# Faz uma copia do app numa pasta temporaria, troca o motor por acoes falsas (so anotam o que fariam)
# e usa a automacao de interface do Windows para abrir as abas, clicar e ler os avisos.
# So apaga arquivos que este script acabou de criar. Fora da pasta de teste nada e excluido.
# Uso: powershell -ExecutionPolicy Bypass -File testes\janela.ps1 [-Fotos <pasta>]
param([string]$Fotos = (Join-Path ([IO.Path]::GetTempPath()) 'pcotim-fotos'))
$ErrorActionPreference = 'Stop'
$repo = Split-Path $PSScriptRoot -Parent
Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes, System.Drawing
Add-Type -ReferencedAssemblies System.Drawing @'
using System; using System.Collections.Generic; using System.Drawing; using System.Runtime.InteropServices; using System.Text;
public static class Win {
    delegate bool Cb(IntPtr h, IntPtr l);
    [DllImport("user32.dll")] static extern bool EnumWindows(Cb cb, IntPtr l);
    [DllImport("user32.dll")] static extern bool EnumChildWindows(IntPtr p, Cb cb, IntPtr l);
    [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
    [DllImport("user32.dll", CharSet=CharSet.Unicode)] static extern int GetClassName(IntPtr h, StringBuilder s, int n);
    [DllImport("user32.dll", CharSet=CharSet.Unicode)] static extern int GetWindowText(IntPtr h, StringBuilder s, int n);
    [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr h);
    [DllImport("user32.dll")] static extern int GetDlgCtrlID(IntPtr h);
    [DllImport("user32.dll")] static extern bool GetWindowRect(IntPtr h, out RECT r);
    [DllImport("user32.dll")] static extern bool PrintWindow(IntPtr h, IntPtr dc, uint flags);
    [DllImport("user32.dll")] static extern IntPtr SendMessageTimeout(IntPtr h, uint msg, IntPtr w, IntPtr l, uint flags, uint ms, out IntPtr res);
    struct RECT { public int L, T, R, B; }
    static string Classe(IntPtr h) { var s = new StringBuilder(256); GetClassName(h, s, 256); return s.ToString(); }
    public static IntPtr Achar(int pid, bool dialogo) {
        IntPtr achou = IntPtr.Zero;
        EnumWindows((h, l) => { uint p; GetWindowThreadProcessId(h, out p);
            if (p != pid || !IsWindowVisible(h)) return true;
            var t = new StringBuilder(256); GetWindowText(h, t, 256);
            if (t.ToString() == "PC Otimizador" && (Classe(h) == "#32770") == dialogo) { achou = h; return false; }
            return true; }, IntPtr.Zero);
        return achou;
    }
    // id do botao padrao (1 OK, 2 Cancelar, 6 Sim, 7 Nao), perguntado ao proprio Windows (DM_GETDEFID)
    public static int Padrao(IntPtr dlg) {
        IntPtr r;
        if (SendMessageTimeout(dlg, 0x400, IntPtr.Zero, IntPtr.Zero, 2, 2000, out r) == IntPtr.Zero) return 0;
        long v = r.ToInt64();
        return ((v >> 16) & 0xFFFF) == 0x534B ? (int)(v & 0xFFFF) : 0;   // 0x534B = ha botao padrao
    }
    [DllImport("user32.dll", CharSet=CharSet.Unicode)] static extern IntPtr SendMessage(IntPtr h, uint msg, IntPtr w, StringBuilder l);
    [DllImport("user32.dll")] static extern bool PostMessage(IntPtr h, uint msg, IntPtr w, IntPtr l);
    // o aviso do Windows e uma caixa comum: le os textos e aperta o botao direto pelas mensagens da janela
    public static string Textos(IntPtr dlg) {
        var tudo = new StringBuilder();
        EnumChildWindows(dlg, (h, l) => { if (Classe(h) == "Static") { var s = new StringBuilder(8000); SendMessage(h, 0x0D, (IntPtr)s.Capacity, s); tudo.AppendLine(s.ToString()); } return true; }, IntPtr.Zero);
        return tudo.ToString();
    }
    public static bool Apertar(IntPtr dlg, int id) {
        IntPtr botao = IntPtr.Zero;
        EnumChildWindows(dlg, (h, l) => { if (Classe(h) == "Button" && GetDlgCtrlID(h) == id) botao = h; return true; }, IntPtr.Zero);
        return botao != IntPtr.Zero && PostMessage(dlg, 0x111, (IntPtr)id, botao);
    }
    public static bool Responde(IntPtr h) { IntPtr r; return SendMessageTimeout(h, 0, IntPtr.Zero, IntPtr.Zero, 2, 1000, out r) != IntPtr.Zero; }
    public static void Foto(IntPtr h, string arquivo) {
        RECT r; GetWindowRect(h, out r);
        using (var b = new Bitmap(r.R - r.L, r.B - r.T)) {
            using (var g = Graphics.FromImage(b)) { IntPtr dc = g.GetHdc(); PrintWindow(h, dc, 2); g.ReleaseHdc(dc); }
            b.Save(arquivo);
        }
    }
}
'@

$script:Ok = 0; $script:Falhou = 0
function Assert($cond, $nome) { if ($cond) { $script:Ok++; Write-Host "  ok     $nome" } else { $script:Falhou++; Write-Host "  FALHOU $nome" -ForegroundColor Red } }

# ---------------------------------------------------------------- copia falsa do app
$T = Join-Path ([IO.Path]::GetTempPath()) ('pcotim-janela-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
$app = "$T\copia\app"; $arv = "$T\arvore"; $acoes = "$T\acoes.log"
New-Item -ItemType Directory -Force $app, "$T\tmp", $Fotos | Out-Null
Copy-Item "$repo\app\*" $app
function Trocar($arq, $de, $para) {
    $t = [IO.File]::ReadAllText("$app\$arq")
    if (-not $t.Contains($de)) { throw "trecho nao encontrado em $arq : $de" }
    [IO.File]::WriteAllText("$app\$arq", $t.Replace($de, $para), (New-Object Text.UTF8Encoding $true))
}
Trocar 'Otimizador.ps1' 'if ($Teste) {' 'if ($false) {'
Trocar 'Otimizador.ps1' 'foreach ($d in [IO.DriveInfo]::GetDrives() | Where-Object { $_.DriveType -eq ''Fixed'' -and $_.IsReady }) { [void]$UI.AnaliseDrive.Items.Add($d.Name) }' '[void]$UI.AnaliseDrive.Items.Add($env:PCOT_ARVORE)'
Trocar 'Otimizador.ps1' '$env:ProgramFiles\Windows Defender\MpCmdRun.exe' '$env:PCOT_ARVORE\nao-existe.exe'
Trocar 'Helpers.cs' 'public static void Esvaziar() { SHEmptyRecycleBinW(IntPtr.Zero, null, 0x1 | 0x2 | 0x4); }' 'public static void Esvaziar() { }'
Trocar 'Helpers.cs' 'SHQueryRecycleBinW(null, ref i); return i.i64NumItems;' 'return 7;'
[IO.File]::WriteAllText("$app\NvDrs.cs", 'public static class NvDrs { public static bool Disponivel() { return true; } public static uint Get(uint id, ref bool pad) { pad = true; return 0; } public static void Set(uint id, uint v) { } public static void Reset(uint id) { } }')

$falsas = @'

# ======================= ACOES FALSAS (so na copia de teste) =======================
function Anota($t) { Add-Content -LiteralPath $env:PCOT_ACOES -Value $t }
foreach ($n in 'Set-Reg', 'Remove-Reg', 'Set-Servico', 'Set-PlanoEnergia', 'Set-Nvidia', 'Invoke-ComandoComDesfazer', 'Set-ItemInicio', 'Remove-App', 'Set-PrefsFirefox', 'Invoke-CompactarDiscos',
               'Start-Process', 'Stop-Process', 'Start-Service', 'Stop-Service', 'sc.exe', 'reg.exe', 'powercfg', 'cmd.exe', 'docker', 'Dism.exe', 'wsl.exe', 'diskpart.exe') {
    Set-Item "function:$n" ([scriptblock]::Create("Anota ('$n ' + (`$args -join ' '))"))
}
function Get-Process { param($Name, $ErrorAction) [pscustomobject]@{ Id = 1; ProcessName = 'programa-de-teste'; WorkingSet64 = 100MB; TotalProcessorTime = [TimeSpan]::Zero; MainWindowHandle = 0 } }
function New-PontoRestauracao { Anota 'ponto'; 'Ponto de restauração (falso) criado.' }
function Get-UltimoPonto { 'Ponto de teste - 01/01/2026' }
function New-PlanoDesempenhoMaximo { Anota 'plano novo'; '00000000-0000-0000-0000-000000000000' }
function Get-PlanosEnergia { [pscustomobject]@{ Guid = 'g1'; Nome = 'Equilibrado (teste)'; Ativo = $true } }
function Test-TweakDisponivel($t) { $true }
function Get-EstadoTweak($t) { $false }
function Set-EstadoTweak($t, [bool]$Ligar) { Anota "ajuste $($t.Nome) $Ligar" }
function Get-ItensInicio { [pscustomobject]@{ Nome = 'Programa de teste'; Comando = 'teste.exe'; Ativo = $true; Apr = 'x'; Fonte = 'Teste' } }
function Get-ServicosTerceiros { [pscustomobject]@{ Nome = 'SvcTeste'; Exibicao = 'Serviço de teste'; Empresa = 'Empresa X'; Auto = $true; Estado = 'Running' } }
function Get-AppsInstalados { [pscustomobject]@{ Pacote = 'app.teste'; Nome = 'App de teste' } }
function Get-DiscosVirtuais { [pscustomobject]@{ Nome = 'Docker (teste)'; Caminho = "$env:PCOT_ARVORE\falso.vhdx"; Tamanho = 3GB } }
function Invoke-VarreduraSeguranca { Anota 'varredura'; 'Varredura falsa: nada encontrado.' }
function Get-MpThreatDetection { }
$script:ItensReais = ${function:Get-ItensLimpeza}
function Get-ItensLimpeza { foreach ($i in (& $script:ItensReais)) { if (-not $i.Bloqueado) { $i.Pastas = @($env:TEMP) }; $i.Remove('Arquivos'); $i.Remove('Servicos'); $i } }
function Get-PastaLocalAppData { "$env:PCOT_ARVORE\sem-temp" }   # faz o %TEMP% de teste parecer mal configurado
function Measure-ItemLimpeza($it) { 50MB }
function Invoke-ItemLimpeza($it) { Anota "limpeza $($it.Id)"; 0 }
function Get-LimpezaProgramas {
    New-ItemProg 'Editor de teste' 'editor' 'Cache do editor' @("$env:PCOT_ARVORE\cache-falso") $null $true $null
    New-ItemProg 'Editor de teste' 'editor' 'site-de-teste.com' $null @("$env:PCOT_ARVORE\site-falso") $false 'Aviso do site.' $true
}
function Measure-ItemProg($it) { 700MB }   # acima de 1 GB no total o grupo ja vem aberto
function Invoke-ItemProg($it) { Anota "programa $($it.Nome)"; 0 }
function Test-ProgramaAberto($p) { [bool](@($p) -contains 'editor') }
function Close-Programa($p) { Anota 'fechar'; 'editor' }
function Undo-Sessao($Dir) { Anota 'desfazer'; 'FALHOU: teste - de propósito' }
$script:ExcluirReal = ${function:Invoke-ExcluirItem}
function Invoke-ExcluirItem([string]$Caminho, [bool]$Permanente) {
    Anota "excluir $Permanente $Caminho"
    if (-not $Caminho.StartsWith("$env:PCOT_ARVORE\", [StringComparison]::OrdinalIgnoreCase)) { return [pscustomobject]@{ Ok = $false; Erro = 'fora da pasta de teste' } }
    if (-not $Permanente) { return [pscustomobject]@{ Ok = $true; Erro = '' } }   # nao usa a Lixeira de verdade
    & $script:ExcluirReal $Caminho $Permanente
}
$script:MotivoReal = ${function:Get-MotivoBloqueio}
function Get-MotivoBloqueio([string]$Caminho) {
    if ((Split-Path $Caminho -Leaf) -eq 'grande') { Start-Sleep 5 }   # simula a demora de uma pasta enorme
    & $script:MotivoReal $Caminho
}
'@
[IO.File]::AppendAllText("$app\Classificar.ps1", $falsas)

# arvore de mentira
foreach ($f in 'normal\nota.txt', 'vm\dentro\disco.vhdx', 'projeto\.git\HEAD', 'grande\a.txt', 'lixo\b.txt', 'cache-falso\c.bin', 'site-falso\d.bin') {
    $p = Join-Path $arv $f; New-Item -ItemType Directory -Force (Split-Path $p) | Out-Null; Set-Content -LiteralPath $p ('x' * 100)
}
$ses = "$T\copia\backups\2026-01-01_00-00-00-000"; New-Item -ItemType Directory -Force $ses | Out-Null
'{"Rotulo":"Sessao de teste","Data":"01/01/2026 00:00","Itens":[{"Tipo":"Registro"}]}' | Set-Content -Encoding UTF8 "$ses\mudancas.json"

# ---------------------------------------------------------------- automacao
$AE = [Windows.Automation.AutomationElement]; $TS = [Windows.Automation.TreeScope]; $CT = [Windows.Automation.ControlType]
function Cond($prop, $v) { New-Object Windows.Automation.PropertyCondition $prop, $v }
function Esperar([scriptblock]$c, $seg = 20) { $fim = (Get-Date).AddSeconds($seg); do { $r = & $c; if ($r) { return $r }; Start-Sleep -Milliseconds 150 } while ((Get-Date) -lt $fim); $null }
function El($id) { Esperar { $script:Raiz.FindFirst($TS::Descendants, (Cond $AE::AutomationIdProperty $id)) } }
function Todos($tipo, $de = $script:Raiz) { @($de.FindAll($TS::Descendants, (Cond $AE::ControlTypeProperty $tipo))) }
function Clicar($id) { $e = El $id; if (-not $e) { throw "nao achei $id" }; $e.GetCurrentPattern([Windows.Automation.InvokePattern]::Pattern).Invoke() }
function Selecionar($e) { $e.GetCurrentPattern([Windows.Automation.SelectionItemPattern]::Pattern).Select() }
function Marcar($e) { $e.GetCurrentPattern([Windows.Automation.TogglePattern]::Pattern).Toggle() }
function Marcado($e) { $e.GetCurrentPattern([Windows.Automation.TogglePattern]::Pattern).Current.ToggleState -eq 'On' }
function Texto($id) { (El $id).Current.Name }
function Aba($i, $idPagina) { Selecionar (Todos $CT::ListItem (El 'Nav'))[$i]; $p = El $idPagina; Assert $p "abre a aba $idPagina" }
function Acoes { if (Test-Path $acoes) { @(Get-Content $acoes) } else { @() } }
function Aviso {
    $h = Esperar { $d = [Win]::Achar($script:Proc.Id, $true); if ($d -ne [IntPtr]::Zero) { $d } }
    if (-not $h) { return $null }
    Start-Sleep -Milliseconds 300
    $padrao = Esperar { [Win]::Padrao($h) } 5   # o aviso pode ainda estar se montando
    [pscustomobject]@{ H = $h; Padrao = [int]$padrao; Texto = [Win]::Textos($h) }
}
function Responder($a, $id) {
    if (-not $a) { throw 'nao apareceu o aviso esperado' }
    # no aviso de um botao so, o "OK" pode ter o id 1 ou 2
    if (-not ([Win]::Apertar($a.H, $id) -or ($id -in 1, 2 -and [Win]::Apertar($a.H, 3 - $id)))) { throw "o aviso nao tem o botao $id" }
    if (-not (Esperar { [Win]::Achar($script:Proc.Id, $true) -ne $a.H })) { throw 'o aviso nao fechou' }
    Start-Sleep -Milliseconds 300
}
# clica, confere o aviso (texto e botao padrao) e responde
function Pergunta($botao, $trecho, $padrao, $resposta, $nome, $foto) {
    Clicar $botao
    $a = Aviso
    if (-not $a) { Assert $false "$nome : o aviso apareceu"; return }
    Assert ($a.Texto -like "*$trecho*") "$nome : texto do aviso"
    if ($a.Texto -notlike "*$trecho*") { Write-Host "    veio: $($a.Texto)" }
    if ($padrao -eq 1 -and $a.Padrao -eq 2) { $padrao = 2 }
    Assert ($a.Padrao -eq $padrao) "$nome : botao padrao $(@{1='OK';2='Cancelar';6='Sim';7='Nao'}[$padrao]) (veio $($a.Padrao))"
    if ($foto) { [Win]::Foto($a.H, "$Fotos\$foto.png") }
    Responder $a $resposta
}
function Foto($nome) { Start-Sleep -Milliseconds 500; [Win]::Foto($script:H, "$Fotos\$nome.png") }
function Linha($grade, $nome) {
    Esperar { Todos $CT::DataItem (El $grade) | Where-Object { @(Todos $CT::Text $_ | Where-Object { $_.Current.Name -eq $nome }) } | Select-Object -First 1 }
}

$antes = @{}; foreach ($v in 'TEMP', 'TMP', 'PCOT_ARVORE', 'PCOT_ACOES') { $antes[$v] = [Environment]::GetEnvironmentVariable($v) }
$script:Proc = $null
try {
    # o %TEMP% do app aponta para uma subpasta vazia: assim a arvore de teste nao conta como temporario
    $env:PCOT_ARVORE = $arv; $env:PCOT_ACOES = $acoes; $env:TEMP = "$T\tmp"; $env:TMP = "$T\tmp"
    $script:Proc = Start-Process powershell.exe -PassThru -WindowStyle Hidden -RedirectStandardError "$T\erro.txt" -RedirectStandardOutput "$T\saida.txt" -ArgumentList "-NoProfile -STA -ExecutionPolicy Bypass -File `"$app\Otimizador.ps1`" -Teste"
    $env:TEMP = $antes.TEMP; $env:TMP = $antes.TMP
    $script:H = Esperar { $w = [Win]::Achar($script:Proc.Id, $false); if ($w -ne [IntPtr]::Zero) { $w } } 90
    if (-not $script:H) { throw "a janela nao abriu: $(Get-Content -Raw "$T\erro.txt")" }
    $script:Raiz = $AE::FromHandle($script:H)
    Start-Sleep 3

    Write-Host '== Inicio'
    Assert ((Texto 'LogBox') -ne $null) 'janela aberta'
    Foto 'aba-inicio'

    Write-Host '== Armazenamento'
    Aba 1 'Pag1'
    [void](Esperar { (Texto 'LimpezaInfo') -like 'Selecionado*' })
    $cbs = Todos $CT::CheckBox (El 'Pag1')
    Assert (-not (Marcado $cbs[2])) 'Lixeira vem desmarcada'
    Assert (-not (Marcado $cbs[0]) -and -not $cbs[0].Current.IsEnabled) 'TEMP mal configurado: item desmarcado e travado'
    Assert (@(Todos $CT::Text (El 'Pag1') | Where-Object { $_.Current.Name -like '*esta pasta não será limpa*' }).Count -gt 0) 'a tela explica por que o TEMP nao sera limpo'
    Foto 'aba-armazenamento'
    Pergunta 'BtnLimpar' 'Apagar de vez' 7 7 'limpar (sem Lixeira)'
    Marcar $cbs[2]
    Pergunta 'BtnLimpar' '7 item(ns)' 7 7 'limpar com Lixeira' 'aviso-lixeira'
    Assert (-not @(Acoes | Where-Object { $_ -like 'limpeza*' })) '"Nao" nao limpa nada'
    Pergunta 'BtnDism' 'limpeza profunda' 7 7 'DISM'
    if ((El 'BtnHiber').Current.IsEnabled) { Pergunta 'BtnHiber' 'hiberfil' 7 7 'hibernacao' }
    Pergunta 'BtnCompactar' 'Compactar' 7 7 'compactar disco'
    Pergunta 'BtnDockerPrune' 'Docker' 7 7 'limpar Docker'
    Assert (-not @(Acoes | Where-Object { $_ -match '^(docker|Dism|powercfg|Invoke-Compactar)' })) '"Nao" nao chama Docker, DISM, powercfg nem compactacao'

    Clicar 'BtnAnalisar'
    Assert (Esperar { (Texto 'AnaliseProgresso') -like '*arquivos analisados*' }) 'analisa a pasta de teste'
    Selecionar (Linha 'GridPastas' 'vm')
    Pergunta 'BtnExcluir' 'disco virtual' 1 1 'pasta com disco virtual e recusada' 'aviso-bloqueio'
    Selecionar (Linha 'GridPastas' 'projeto')
    Pergunta 'BtnExcluir' 'Git' 1 1 'pasta com .git e recusada'
    Assert ((Test-Path "$arv\vm\dentro\disco.vhdx") -and (Test-Path "$arv\projeto\.git\HEAD")) 'os recusados continuam no lugar'
    Selecionar (Linha 'GridPastas' 'normal')
    Pergunta 'BtnExcluir' 'PERMANENTEMENTE' 7 7 'excluir pasta comum' 'aviso-excluir'
    Assert ((Test-Path "$arv\normal\nota.txt") -and -not @(Acoes | Where-Object { $_ -like 'excluir*' })) '"Nao" nao exclui'
    Selecionar (Linha 'GridPastas' 'lixo')
    Pergunta 'BtnLixeira' 'para a Lixeira' 7 7 'mover para a Lixeira'
    Assert (-not @(Acoes | Where-Object { $_ -like 'excluir*' })) '"Nao" nao move para a Lixeira'

    Selecionar (Linha 'GridPastas' 'grande')
    Clicar 'BtnExcluir'
    Start-Sleep -Milliseconds 1500
    Assert ((Texto 'DetalheTitulo') -eq 'Verificando...' -and (Texto 'Status') -like 'Verificando*') 'mostra "Verificando..."'
    Assert ([Win]::Responde($script:H)) 'a janela responde durante a verificacao'
    Assert (-not (El 'BtnExcluir').Current.IsEnabled -and -not (El 'BtnLixeira').Current.IsEnabled) 'botoes de excluir travados durante a verificacao'
    (El 'Pag1').GetCurrentPattern([Windows.Automation.ScrollPattern]::Pattern).SetScrollPercent(-1, 100)
    Foto 'verificando'
    $a = Aviso
    Assert ($a -and $a.Padrao -eq 7) 'depois de verificar, pergunta com "Nao" como padrao'
    Responder $a 7
    Selecionar (Linha 'GridPastas' 'normal')
    Clicar 'BtnExcluir'; $a = Aviso; Responder $a 6
    Assert (Esperar { -not (Test-Path "$arv\normal") }) '"Sim" exclui a pasta de teste'

    Write-Host '== Navegadores e programas'
    Aba 2 'Pag9'
    [void](Esperar { (Texto 'ProgInfo') -like '*marcados*' })
    Foto 'aba-navegadores'
    Pergunta 'BtnProgLimpar' 'serão fechados' 7 7 'limpar programas'
    $site = (Todos $CT::CheckBox (El 'Pag9'))[1]; Marcar $site
    Pergunta 'BtnProgLimpar' 'PARA SEMPRE' 7 7 'limpar dados de site' 'aviso-sites'
    Assert (-not @(Acoes | Where-Object { $_ -match '^(programa|fechar)' })) '"Nao" nao fecha nem limpa'

    function TestarGrupo($aba, $pagina, $nome, $botao) {
        Aba $aba $pagina
        [void](Esperar { @(Todos $CT::CheckBox (El $pagina)).Count -gt 0 })
        Start-Sleep -Milliseconds 800
        Marcar (Todos $CT::CheckBox (El $pagina))[0]
        $b = Todos $CT::Button (El $pagina) | Where-Object { $_.Current.Name -eq $botao } | Select-Object -First 1
        $b.GetCurrentPattern([Windows.Automation.InvokePattern]::Pattern).Invoke()
        $a = Aviso
        Assert ($a -and $a.Padrao -eq 7) "$nome : pergunta com `"Nao`" como padrao"
        if ($a) { Responder $a 7 }
    }
    Write-Host '== Jogos, Servicos, Aparencia, Privacidade'
    TestarGrupo 3 'Pag2' 'jogos' 'Aplicar mudanças'; Foto 'aba-jogos'
    # "Sim" leva a pergunta do ponto de restauracao; Cancelar e o padrao e nada e aplicado
    $b = Todos $CT::Button (El 'Pag2') | Where-Object { $_.Current.Name -eq 'Aplicar mudanças' } | Select-Object -First 1
    $b.GetCurrentPattern([Windows.Automation.InvokePattern]::Pattern).Invoke()
    Responder (Aviso) 6
    $a = Aviso
    Assert ($a -and $a.Padrao -eq 2) 'pergunta do ponto de restauracao: "Cancelar" como padrao'
    Responder $a 2
    Assert (-not @(Acoes | Where-Object { $_ -like 'ajuste*' })) 'cancelar nao aplica ajuste'
    TestarGrupo 4 'Pag3' 'servicos do Windows' 'Aplicar mudanças'; Foto 'aba-servicos'

    Write-Host '== Inicializacao'
    Aba 5 'Pag4'
    [void](Esperar { @(Todos $CT::CheckBox (El 'Pag4')).Count -gt 1 })
    Marcar (Todos $CT::CheckBox (El 'Pag4'))[1]
    Pergunta 'BtnTercAplicar' 'Mudar estes serviços' 7 7 'servicos de outros programas'
    Foto 'aba-inicializacao'

    TestarGrupo 6 'Pag5' 'aparencia' 'Aplicar mudanças'
    Pergunta 'BtnReiniciarExplorer' 'Explorer' 7 7 'reiniciar o Explorer'
    Foto 'aba-aparencia'

    Write-Host '== Segundo plano e apps'
    Aba 7 'Pag6'
    Start-Sleep 1
    $cbs = Todos $CT::CheckBox (El 'Pag6'); Marcar $cbs[$cbs.Count - 1]
    Pergunta 'BtnAppsRemover' 'Remover estes apps' 7 7 'remover apps'
    Foto 'aba-apps'

    Write-Host '== Seguranca'
    Aba 8 'BtnVarrer'   # esta aba e uma grade, sem id proprio
    Pergunta 'BtnDefCompleta' 'verificação completa' 7 7 'Defender completo'
    Clicar 'BtnVarrer'; Assert (Esperar { (Acoes) -contains 'varredura' }) 'procurar mineradores chama a acao (falsa)'
    Foto 'aba-seguranca'

    Write-Host '== Backup e desfazer'
    Aba 9 'Pag8'
    Selecionar (Esperar { Todos $CT::ListItem (El 'SessoesLista') | Select-Object -First 1 })
    Pergunta 'BtnDesfazer' 'Desfazer' 7 7 'desfazer'
    Assert (-not ((Acoes) -contains 'desfazer')) '"Nao" nao desfaz'
    Clicar 'BtnDesfazer'; Responder (Aviso) 6
    $a = Aviso
    Assert ($a -and $a.Texto -like '*Nem tudo foi desfeito*') 'falha no desfazer e avisada'
    Responder $a $a.Padrao
    Foto 'aba-backup'
    # por ultimo: criar o ponto faz o app parar de perguntar sobre ele
    Clicar 'BtnPonto'; Assert (Esperar { (Acoes) -contains 'ponto' }) 'botao de ponto de restauracao chama a acao (falsa)'

    Assert (-not @(Acoes | Where-Object { $_ -match '^(Set-|Remove-|Start-Process|Stop-Process|sc\.exe|cmd\.exe|reg\.exe)' })) 'nenhuma acao de sistema foi pedida com resposta "Nao"'
    Assert (-not ((Texto 'LogBox') -match 'ERRO')) 'registro da janela sem ERRO'
    Set-Content "$Fotos\registro.txt" (Texto 'LogBox')
} catch {
    Assert $false "o teste parou: $_ ($($_.InvocationInfo.ScriptLineNumber))"
    try { [Win]::Foto($script:H, "$Fotos\falha.png"); Write-Host (((Texto 'LogBox') -split "`n" | Select-Object -Last 8) -join "`n") } catch {}
} finally {
    if ($script:Proc -and -not $script:Proc.HasExited) { Stop-Process -Id $script:Proc.Id -Force }   # so a copia de teste
    foreach ($v in $antes.Keys) { [Environment]::SetEnvironmentVariable($v, $antes[$v]) }
    if (Test-Path "$T\erro.txt") { Get-Content "$T\erro.txt" | Select-Object -First 10 | ForEach-Object { Write-Host "  stderr: $_" } }
    Start-Sleep 1
    Remove-Item -LiteralPath $T -Recurse -Force -ErrorAction SilentlyContinue
}
Write-Host "`n$($script:Ok) ok, $($script:Falhou) falharam. Fotos em $Fotos"
if ($script:Falhou) { exit 1 }
