#Requires -Version 5.1
# PC Otimizador - interface grafica (WPF). Abra pelo "Abrir PC Otimizador.bat".
param([switch]$Teste)

$ErrorActionPreference = 'Stop'
$AppDir = $PSScriptRoot
$Raiz = Split-Path $AppDir -Parent

$ehAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $ehAdmin -and -not $Teste) {
    Start-Process powershell.exe -Verb RunAs -ArgumentList "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$PSCommandPath`""
    exit
}

Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase, System.Windows.Forms, Microsoft.VisualBasic
foreach ($cs in 'Helpers.cs', 'NvDrs.cs') { if (-not ([Management.Automation.PSTypeName]($(if ($cs -eq 'NvDrs.cs') { 'NvDrs' } else { 'Disco' }))).Type) { Add-Type -Path (Join-Path $AppDir $cs) } }
$MotorTexto = (('Motor.ps1', 'Programas.ps1', 'Classificar.ps1') | ForEach-Object { [IO.File]::ReadAllText((Join-Path $AppDir $_)) }) -join "`n"
. ([scriptblock]::Create($MotorTexto))
Set-Raiz $Raiz

# ============================================================ Janela
$xamlTexto = [IO.File]::ReadAllText((Join-Path $AppDir 'Janela.xaml'), [Text.Encoding]::UTF8)
$Win = [Windows.Markup.XamlReader]::Parse($xamlTexto)
$UI = @{}
foreach ($m in [regex]::Matches($xamlTexto, 'x:Name="(\w+)"')) { $UI[$m.Groups[1].Value] = $Win.FindName($m.Groups[1].Value) }

$Conv = New-Object Windows.Media.BrushConverter
function Pincel($hex) { $Conv.ConvertFromString($hex) }
$CorAcento = Pincel '#76B900'; $CorBorda = Pincel '#2A2E37'; $CorTexto2 = Pincel '#9AA3B2'; $CorAviso = Pincel '#F0A23B'; $CorLinha = Pincel '#1F232B'; $CorVermelho = Pincel '#E5533D'

$ArqLog = Join-Path $Raiz 'logs\otimizador.log'
function Log($msg) {
    $linha = '[{0:HH:mm:ss}] {1}' -f (Get-Date), $msg
    $UI.LogBox.AppendText("$linha`r`n"); $UI.LogBox.ScrollToEnd()
    try { Add-Content -LiteralPath $ArqLog -Value $linha -Encoding UTF8 } catch {}
}
function Set-Status($t) { $UI.Status.Text = $t }
function Update-Tela { $Win.Dispatcher.Invoke([Action] {}, [Windows.Threading.DispatcherPriority]::Background) }
# Nas perguntas Sim/Não o botão padrão é sempre "Não": Enter sem ler nunca apaga nada
function Perguntar($texto, $botoes = 'YesNo', $icone = 'Question') {
    $padrao = switch ($botoes) { 'YesNo' { 'No' } 'YesNoCancel' { 'Cancel' } default { 'OK' } }
    [Windows.MessageBox]::Show($Win, $texto, 'PC Otimizador', $botoes, $icone, $padrao)
}
function Fmt($b) { [Disco]::Fmt([long]$b) }

# ============================================================ Tarefas em segundo plano
$script:Tarefas = New-Object System.Collections.ArrayList
function Start-Tarefa($Nome, [scriptblock]$Trabalho, [object[]]$Argumentos = @(), [scriptblock]$Fim) {
    $ps = [powershell]::Create()
    $raizEsc = $Raiz.Replace("'", "''")
    [void]$ps.AddScript($MotorTexto + "`nSet-Raiz '$raizEsc'`n" + $Trabalho.ToString())
    foreach ($a in $Argumentos) { [void]$ps.AddArgument($a) }
    [void]$script:Tarefas.Add(@{ PS = $ps; H = $ps.BeginInvoke(); Fim = $Fim; Nome = $Nome })
    Set-Status "$Nome..."; Log "$Nome..."
}
$TimerTarefas = New-Object Windows.Threading.DispatcherTimer
$TimerTarefas.Interval = [TimeSpan]::FromMilliseconds(200)
$TimerTarefas.Add_Tick({
    foreach ($t in @($script:Tarefas)) {
        # um aviso aberto dentro de Fim deixa o relogio rodar de novo: nao tratar a mesma tarefa duas vezes
        if (-not $script:Tarefas.Contains($t) -or -not $t.H.IsCompleted) { continue }
        $script:Tarefas.Remove($t)
        $out = @(); $erros = @()
        try { $out = @($t.PS.EndInvoke($t.H)); $erros = @($t.PS.Streams.Error) } catch { $erros = @($_) }
        $t.PS.Dispose()
        foreach ($e in $erros) { Log "Aviso em '$($t.Nome)': $e" }
        if ($t.Fim) { try { & $t.Fim $out $erros } catch { Log "ERRO: $_" } }
        if ($script:Tarefas.Count -eq 0) { Set-Status 'Pronto.' }
    }
    if ($script:Analisando) { $UI.AnaliseProgresso.Text = ('{0:N0} arquivos lidos  ·  {1}' -f [Disco]::ArquivosLidos, [Disco]::Atual) }
})

# ============================================================ Linhas com caixa de marcar
function New-Linha($Painel, $Titulo, $Desc, $Aviso, [bool]$Marcado, $Dados) {
    $b = New-Object Windows.Controls.Border -Property @{ Background = $CorLinha; CornerRadius = 8; Padding = '12,10'; Margin = '0,0,0,8'; BorderThickness = 1; BorderBrush = $CorBorda; Cursor = 'Hand' }
    $g = New-Object Windows.Controls.Grid
    [void]$g.ColumnDefinitions.Add((New-Object Windows.Controls.ColumnDefinition -Property @{ Width = 'Auto' }))
    [void]$g.ColumnDefinitions.Add((New-Object Windows.Controls.ColumnDefinition))
    $cb = New-Object Windows.Controls.CheckBox -Property @{ IsChecked = $Marcado; VerticalAlignment = 'Top'; Margin = '0,2,12,0' }
    $sp = New-Object Windows.Controls.StackPanel; [Windows.Controls.Grid]::SetColumn($sp, 1)
    [void]$sp.Children.Add((New-Object Windows.Controls.TextBlock -Property @{ Text = $Titulo; FontWeight = 'SemiBold'; TextWrapping = 'Wrap' }))
    if ($Desc) { [void]$sp.Children.Add((New-Object Windows.Controls.TextBlock -Property @{ Text = $Desc; Foreground = $CorTexto2; FontSize = 12; TextWrapping = 'Wrap'; Margin = '0,2,0,0' })) }
    if ($Aviso) { [void]$sp.Children.Add((New-Object Windows.Controls.TextBlock -Property @{ Text = "Atenção: $Aviso"; Foreground = $CorAviso; FontSize = 12; TextWrapping = 'Wrap'; Margin = '0,3,0,0' })) }
    [void]$g.Children.Add($cb); [void]$g.Children.Add($sp); $b.Child = $g
    $cb.Tag = @{ Inicial = $Marcado; Borda = $b; Dados = $Dados }
    $marcar = { $c = $this; if ($c -isnot [Windows.Controls.CheckBox]) { return }; $c.Tag.Borda.BorderBrush = $(if ([bool]$c.IsChecked -ne $c.Tag.Inicial) { $CorAcento } else { $CorBorda }) }
    $cb.Add_Checked($marcar); $cb.Add_Unchecked($marcar)
    $b.Tag = $cb
    $b.Add_MouseLeftButtonUp({ param($s, $e) if ($e.OriginalSource -isnot [Windows.Controls.CheckBox] -and -not ($e.OriginalSource -is [Windows.Controls.Primitives.ToggleButton]) -and $s.Tag.IsEnabled) { $s.Tag.IsChecked = -not $s.Tag.IsChecked } })
    [void]$Painel.Children.Add($b)
    $cb
}
function Get-Alterados($checks) { @($checks | Where-Object { [bool]$_.IsChecked -ne $_.Tag.Inicial }) }

# ============================================================ Ponto de restauracao
$script:PontoFeito = $false
$script:DepoisDoPonto = $null
function Update-PontoStatus {
    $u = Get-UltimoPonto
    $t = if ($u) { "Último ponto: $u" } else { 'Nenhum ponto de restauração encontrado.' }
    $UI.PontoStatus.Text = "   $t"; $UI.PontoStatus2.Text = $t
}
function New-Ponto {
    $UI.BtnPonto.IsEnabled = $false; $UI.BtnPontoInicio.IsEnabled = $false
    Start-Tarefa 'Criando ponto de restauração (pode levar 1-2 minutos)' { New-PontoRestauracao } -Fim {
        param($o, $err)
        $UI.BtnPonto.IsEnabled = $true; $UI.BtnPontoInicio.IsEnabled = $true
        $depois = $script:DepoisDoPonto; $script:DepoisDoPonto = $null
        if ($o.Count -gt 0) { Log $o[-1]; $script:PontoFeito = $true; Update-PontoStatus; if ($depois) { & $depois } }
        else {
            Log 'Não foi possível criar o ponto de restauração.'
            if ($depois -and (Perguntar "Não consegui criar o ponto de restauração:`n$($err -join "`n")`n`nAs mudanças deste app continuam registradas e podem ser desfeitas. Continuar mesmo assim?" 'YesNo' 'Warning') -eq 'Yes') { & $depois }
        }
    }
}
function Confirm-Ponto([scriptblock]$Depois) {
    if ($script:PontoFeito) { & $Depois; return }
    $r = Perguntar "Quer criar um ponto de restauração do Windows antes? (recomendado, leva 1-2 minutos)`n`nSim = cria e depois aplica`nNão = aplica direto (a mudança continua podendo ser desfeita pelo app)" 'YesNoCancel'
    if ($r -eq 'Cancel') { return }
    if ($r -eq 'No') { $script:PontoFeito = $true; & $Depois; return }
    $script:DepoisDoPonto = $Depois; New-Ponto
}

# ============================================================ Grupos de ajustes (Jogos, Servicos, Aparencia, Privacidade)
$script:Checks = @{}
function Build-Grupo($Nome) {
    $p = $UI["Grupo_$Nome"]; $p.Children.Clear()
    $lista = New-Object System.Collections.ArrayList
    foreach ($t in ($Catalogo | Where-Object { $_.Grupo -eq $Nome })) {
        if (-not (Test-TweakDisponivel $t)) { continue }
        $estado = $false; try { $estado = Get-EstadoTweak $t } catch {}
        $desc = $t.Desc; if ($t.Reinicia) { $desc += '  (vale depois de reiniciar)' }
        [void]$lista.Add((New-Linha $p $t.Nome $desc $t.Aviso $estado $t))
    }
    $script:Checks[$Nome] = $lista
    $bar = New-Object Windows.Controls.StackPanel -Property @{ Orientation = 'Horizontal'; Margin = '0,8,0,0' }
    $ap = New-Object Windows.Controls.Button -Property @{ Content = 'Aplicar mudanças'; Tag = $Nome }
    $ap.Add_Click({ Invoke-AplicarGrupo $this.Tag })
    $rc = New-Object Windows.Controls.Button -Property @{ Content = 'Recarregar'; Tag = $Nome; Style = $Win.FindResource('Sec') }
    $rc.Add_Click({ Build-Grupo $this.Tag })
    [void]$bar.Children.Add($ap); [void]$bar.Children.Add($rc); [void]$p.Children.Add($bar)
}
function Invoke-AplicarGrupo($Nome) {
    $mud = Get-Alterados $script:Checks[$Nome]
    if (-not $mud) { Log 'Nada mudou: marque ou desmarque alguma opção primeiro.'; return }
    $txt = ($mud | ForEach-Object { if ($_.IsChecked) { "  +  $($_.Tag.Dados.Nome)" } else { "  -  desfazer: $($_.Tag.Dados.Nome)" } }) -join "`n"
    if ((Perguntar "Aplicar estas mudanças?`n`n$txt") -ne 'Yes') { return }
    $script:Pendente = @{ Nome = $Nome; Mud = $mud }
    Confirm-Ponto {
        $pd = $script:Pendente; $reiniciar = $false
        Start-Jornal "Ajustes: $($pd.Nome)"
        foreach ($c in $pd.Mud) {
            $t = $c.Tag.Dados
            try { Set-EstadoTweak $t ([bool]$c.IsChecked); Log ("OK: {0} {1}" -f $(if ($c.IsChecked) { 'ativado' } else { 'desfeito' }), $t.Nome); if ($t.Reinicia) { $reiniciar = $true } }
            catch { Log "ERRO em '$($t.Nome)': $_" }
            Update-Tela
        }
        Stop-Jornal
        Build-Grupo $pd.Nome; Update-Sessoes
        if ($reiniciar) { Log 'Algumas mudanças só valem depois de reiniciar o PC.' }
    }
}

# ============================================================ Discos (barras ao vivo)
$script:DiscoCtl = New-Object System.Collections.ArrayList
$script:LivreInicial = @{}
function Build-Discos($Painel, [bool]$Grande) {
    $Painel.Children.Clear()
    foreach ($d in [IO.DriveInfo]::GetDrives() | Where-Object { $_.DriveType -eq 'Fixed' -and $_.IsReady }) {
        if (-not $script:LivreInicial.ContainsKey($d.Name)) { $script:LivreInicial[$d.Name] = $d.AvailableFreeSpace }
        $sp = New-Object Windows.Controls.StackPanel -Property @{ Margin = '0,0,0,14' }
        $topo = New-Object Windows.Controls.DockPanel
        $nome = New-Object Windows.Controls.TextBlock -Property @{ Text = ('{0}  {1}' -f $d.Name.TrimEnd('\'), $d.VolumeLabel); FontWeight = 'SemiBold'; FontSize = $(if ($Grande) { 15 } else { 13 }) }
        $info = New-Object Windows.Controls.TextBlock -Property @{ Foreground = $CorTexto2; HorizontalAlignment = 'Right' }
        [Windows.Controls.DockPanel]::SetDock($info, 'Right'); [void]$topo.Children.Add($info); [void]$topo.Children.Add($nome)
        $bar = New-Object Windows.Controls.ProgressBar -Property @{ Maximum = 100; Height = $(if ($Grande) { 16 } else { 10 }); Margin = '0,6,0,0' }
        $ganho = New-Object Windows.Controls.TextBlock -Property @{ Foreground = $CorAcento; FontSize = 12; Margin = '0,4,0,0' }
        [void]$sp.Children.Add($topo); [void]$sp.Children.Add($bar); [void]$sp.Children.Add($ganho); [void]$Painel.Children.Add($sp)
        [void]$script:DiscoCtl.Add(@{ Nome = $d.Name; Bar = $bar; Info = $info; Ganho = $ganho })
    }
    Update-Discos
}
function Update-Discos {
    $drives = @{}; foreach ($d in [IO.DriveInfo]::GetDrives()) { if ($d.IsReady) { $drives[$d.Name] = $d } }
    foreach ($c in $script:DiscoCtl) {
        $d = $drives[$c.Nome]; if (-not $d) { continue }
        $usado = ($d.TotalSize - $d.AvailableFreeSpace) * 100.0 / $d.TotalSize
        $c.Bar.Value = $usado
        $c.Bar.Foreground = $(if ($usado -gt 90) { $CorVermelho } else { $CorAcento })
        $c.Info.Text = '{0} livres de {1}  ({2:N0}% usado)' -f (Fmt $d.AvailableFreeSpace), (Fmt $d.TotalSize), $usado
        $g = $d.AvailableFreeSpace - $script:LivreInicial[$c.Nome]
        $c.Ganho.Text = $(if ($g -gt 10MB) { "+$(Fmt $g) liberados desde que você abriu o app" } else { '' })
    }
}

# ============================================================ Limpeza rapida
$script:LimpezaCtl = @()
function Build-Limpeza {
    $UI.LimpezaLista.Children.Clear(); $script:LimpezaCtl = @()
    foreach ($it in Get-ItensLimpeza) {
        $cx = New-Linha $UI.LimpezaLista $it.Nome 'calculando...' $it.Aviso ([bool]$it.Marcado) $it
        if ($it.Bloqueado) { $cx.IsEnabled = $false }
        $script:LimpezaCtl += $cx
    }
    Measure-Limpeza
    $hib = "$env:SystemDrive\hiberfil.sys"
    if (Test-Path -LiteralPath $hib) { $UI.BtnHiber.Content = "Desligar hibernação (libera $(Fmt (Get-Item -LiteralPath $hib -Force).Length))"; $UI.BtnHiber.IsEnabled = $true }
    else { $UI.BtnHiber.Content = 'Hibernação já está desligada'; $UI.BtnHiber.IsEnabled = $false }
}
function Get-TextoTamanho($cb) { ($cb.Tag.Borda.Child.Children[1].Children[1]) }
function Measure-Limpeza {
    foreach ($cb in $script:LimpezaCtl) { (Get-TextoTamanho $cb).Text = 'calculando...' }
    Start-Tarefa 'Calculando o tamanho dos temporários' {
        foreach ($it in Get-ItensLimpeza) { [pscustomobject]@{ Id = $it.Id; Tam = (Measure-ItemLimpeza $it) } }
    } -Fim {
        param($o)
        $tot = 0L
        foreach ($r in $o) {
            $cb = $script:LimpezaCtl | Where-Object { $_.Tag.Dados.Id -eq $r.Id }
            if ($cb) { (Get-TextoTamanho $cb).Text = Fmt $r.Tam; if ($cb.IsChecked) { $tot += $r.Tam } }
        }
        $UI.LimpezaInfo.Text = "Selecionado: cerca de $(Fmt $tot). Arquivos em uso por programas abertos são pulados automaticamente."
        Set-Status 'Pronto.'
    }
}
function Invoke-Limpeza {
    $sel = @($script:LimpezaCtl | Where-Object { $_.IsChecked })
    if (-not $sel) { Log 'Nenhum item de limpeza marcado.'; return }
    $nomes = ($sel | ForEach-Object { "  -  $($_.Tag.Dados.Nome)  ($((Get-TextoTamanho $_).Text))" }) -join "`n"
    $lixo = if ($sel | Where-Object { $_.Tag.Dados.Lixeira }) { "`n`nA LIXEIRA DE TODOS OS DISCOS será esvaziada ($([Lixeira]::Itens()) item(ns)). Pode haver arquivos seus lá dentro: confira antes." } else { '' }
    if ((Perguntar "Apagar de vez:`n`n$nomes$lixo`n`nNão dá para desfazer." 'YesNo' 'Warning') -ne 'Yes') { return }
    $UI.BtnLimpar.IsEnabled = $false
    Start-Tarefa 'Limpando' {
        $ids = $args[0]
        foreach ($it in (Get-ItensLimpeza | Where-Object { $ids -contains $_.Id })) { [pscustomobject]@{ Nome = $it.Nome; Liberado = (Invoke-ItemLimpeza $it) } }
    } -Argumentos @(, [string[]]@($sel | ForEach-Object { $_.Tag.Dados.Id })) -Fim {
        param($o)
        $tot = 0L; foreach ($r in $o) { Log "Limpo: $($r.Nome) - $(Fmt $r.Liberado)"; $tot += $r.Liberado }
        Log "Total liberado: $(Fmt $tot)"; $UI.BtnLimpar.IsEnabled = $true; Update-Discos; Measure-Limpeza
    }
}

# ============================================================ Analisador de espaco
$script:Arvore = $null; $script:NoAtual = $null; $script:Analisando = $false; $script:VendoArquivos = $false
function Build-ListaDrives {
    $UI.AnaliseDrive.Items.Clear()
    foreach ($d in [IO.DriveInfo]::GetDrives() | Where-Object { $_.DriveType -eq 'Fixed' -and $_.IsReady }) { [void]$UI.AnaliseDrive.Items.Add($d.Name) }
    $UI.AnaliseDrive.SelectedIndex = 0
}
$CoresNivel = @{ 'Sim' = '#76B900'; 'Cuidado' = '#F0A23B'; 'Não' = '#E5533D' }
$TextoNivel = @{ 'Sim' = 'Pode'; 'Cuidado' = 'Cuidado'; 'Não' = 'Não' }
function New-LinhaEspaco($Nome, [long]$Bytes, [long]$Tot, $Caminho, [bool]$EhPasta, $No, [bool]$SemAcesso) {
    $cl = Get-Classificacao $Caminho $EhPasta
    $oque = $cl.Oque; if ($SemAcesso) { $oque += ' (sem acesso para medir)' }
    [pscustomobject]@{ Nome = $Nome; TamanhoTexto = (Fmt $Bytes); Pct = $Bytes * 100.0 / [math]::Max([long]1, $Tot); Caminho = $Caminho; Bytes = $Bytes; No = $No; EhPasta = $EhPasta
        Nivel = $cl.Nivel; Pode = $TextoNivel[$cl.Nivel]; Cor = $CoresNivel[$cl.Nivel]; Oque = $oque; Dica = $cl.Dica }
}
function Show-No {
    $n = $script:NoAtual; if (-not $n) { return }
    $itens = New-Object System.Collections.ArrayList
    $tot = [math]::Max([long]1, [long]$n.Tamanho)
    foreach ($f in $n.Filhas) { [void]$itens.Add((New-LinhaEspaco $f.Nome $f.Tamanho $tot $f.Caminho $true $f $f.SemAcesso)) }
    $dir = if ($n.Caminho -match '^[A-Za-z]:$') { "$($n.Caminho)\" } else { $n.Caminho }
    try {
        foreach ($a in ([IO.DirectoryInfo]$dir).GetFiles() | Sort-Object Length -Descending | Select-Object -First 300) {
            [void]$itens.Add((New-LinhaEspaco $a.Name $a.Length $tot $a.FullName $false $null $false))
        }
    } catch {}
    $UI.GridPastas.ItemsSource = @($itens | Sort-Object Bytes -Descending)
    $UI.CaminhoAtual.Text = "$dir   ·   $(Fmt $n.Tamanho)"
}
function Show-Maiores {
    $UI.GridArquivos.ItemsSource = @([Disco]::Maiores | Select-Object -First 300 | ForEach-Object { New-LinhaEspaco ([IO.Path]::GetFileName($_.Caminho)) $_.Tamanho 1 $_.Caminho $false $null $false })
}
function Show-Detalhe($item) {
    if (-not $item) { return }
    $UI.DetalheTitulo.Text = "$($TextoNivel[$item.Nivel]) apagar  ·  $($item.Oque)  ·  $($item.TamanhoTexto)"
    $UI.DetalheTitulo.Foreground = Pincel $item.Cor
    $UI.DetalheTexto.Text = $item.Dica
    $UI.DetalheCaminho.Text = $item.Caminho
    $UI.Detalhe.BorderBrush = Pincel $item.Cor
}
function Find-No($caminho) {
    if (-not $script:Arvore) { return $null }
    $raiz = $script:Arvore.Caminho
    if (-not $caminho.StartsWith($raiz, [StringComparison]::OrdinalIgnoreCase)) { return $null }
    $no = $script:Arvore
    foreach ($parte in ($caminho.Substring($raiz.Length).Trim('\') -split '\\')) {
        if (-not $parte) { continue }
        $prox = $no.Filhas | Where-Object { $_.Nome -ieq $parte } | Select-Object -First 1
        if (-not $prox) { return $no }
        $no = $prox
    }
    $no
}
function Remove-DaArvore($caminho, [long]$bytes) {
    $no = Find-No $caminho; if (-not $no) { return }
    if ($no.Caminho -ieq $caminho) { if ($no.Pai) { [void]$no.Pai.Filhas.Remove($no) }; $no = $no.Pai }
    while ($no) { $no.Tamanho -= $bytes; $no = $no.Pai }
    [Disco]::Maiores.RemoveAll([Predicate[ArquivoGrande]] { param($x) $x.Caminho -ieq $caminho -or $x.Caminho.StartsWith("$caminho\", [StringComparison]::OrdinalIgnoreCase) }) | Out-Null
}
function Invoke-Excluir([bool]$Permanente) {
    $grid = if ($script:VendoArquivos) { $UI.GridArquivos } else { $UI.GridPastas }
    $sel = @($grid.SelectedItems | ForEach-Object { [pscustomobject]@{ Caminho = $_.Caminho; Bytes = [long]$_.Bytes; Nivel = $_.Nivel; Oque = $_.Oque; Dica = $_.Dica } })
    if (-not $sel) { Log 'Selecione uma ou mais linhas na lista primeiro.'; return }
    # Pasta grande demora para verificar: roda em segundo plano para a janela nao travar
    $script:Excluir = @{ Sel = $sel; Permanente = $Permanente }
    Set-Ocupado 'Verificando...'
    Start-Tarefa 'Verificando' {
        foreach ($s in $args[0]) { [pscustomobject]@{ Caminho = $s.Caminho; Motivo = (Get-MotivoBloqueio $s.Caminho) } }
    } -Argumentos @(, $sel) -Fim {
        param($o)
        Set-Ocupado $null
        Confirm-Excluir $script:Excluir.Sel $script:Excluir.Permanente @($o)
    }
}
function Set-Ocupado($Texto) {
    $UI.BtnLixeira.IsEnabled = -not $Texto; $UI.BtnExcluir.IsEnabled = -not $Texto
    if ($Texto) { $UI.DetalheTitulo.Text = $Texto }
    else { $UI.DetalheTitulo.Text = 'Clique numa linha para ver o que ela é e se pode apagar.' }
}
function Confirm-Excluir($sel, [bool]$Permanente, $verificados) {
    # sem resposta da verificacao para todos os itens, nada e apagado
    if ($verificados.Count -ne @($sel).Count) { Log 'A verificação falhou: nada foi apagado.'; return }
    for ($k = 0; $k -lt @($sel).Count; $k++) {
        $s = @($sel)[$k]; $motivo = $verificados[$k].Motivo
        if ($motivo -and $s.Nivel -ne 'Não') { $s.Oque = $motivo; $s.Dica = 'Entre na pasta e escolha só o que quer apagar.'; $s.Nivel = 'Não' }
    }
    $bloq = @($sel | Where-Object { $_.Nivel -eq 'Não' })
    if ($bloq) {
        $txtB = ($bloq | Select-Object -First 6 | ForEach-Object { "$($_.Caminho)`n   $($_.Oque)`n   Como liberar: $($_.Dica)" }) -join "`n`n"
        Perguntar "O app não deixa apagar estes itens porque são importantes:`n`n$txtB" 'OK' 'Stop' | Out-Null
        $sel = @($sel | Where-Object { $bloq -notcontains $_ })
    }
    if (-not $sel) { return }
    $tot = ($sel | Measure-Object Bytes -Sum).Sum
    $lista = (($sel | Select-Object -First 12 | ForEach-Object { "  $($_.Caminho)  ($(Fmt $_.Bytes))`n     $($_.Oque)" }) -join "`n") + $(if ($sel.Count -gt 12) { "`n  ... e mais $($sel.Count - 12)" } else { '' })
    $cuid = @($sel | Where-Object Nivel -eq 'Cuidado')
    $prog = if ($cuid) { "`n`nAtenção: $($cuid.Count) item(ns) marcados como 'Cuidado'. Leia a descrição de cada um antes de confirmar." } else { '' }
    if ($Permanente) { $msg = "EXCLUIR PERMANENTEMENTE $($sel.Count) item(ns), $(Fmt $tot)?`n`n$lista$prog`n`nNão vai para a Lixeira e não dá para desfazer." }
    else { $msg = "Mover $($sel.Count) item(ns) ($(Fmt $tot)) para a Lixeira?`n`n$lista$prog`n`nO espaço só volta quando você esvaziar a Lixeira (Limpeza rápida > Lixeira)." }
    if ((Perguntar $msg 'YesNo' 'Warning') -ne 'Yes') { return }

    if (-not $Permanente) {
        foreach ($s in $sel) {
            Set-Status "Verificando e movendo: $($s.Caminho)"; Update-Tela
            $r = Invoke-ExcluirItem $s.Caminho $false
            if ($r.Ok) { Remove-DaArvore $s.Caminho $s.Bytes; Log "Para a Lixeira: $($s.Caminho) ($(Fmt $s.Bytes))" }
            else { Log "Não deu para mover '$($s.Caminho)': $($r.Erro)" }
            Update-Tela
        }
        Show-No; Show-Maiores; Update-Discos; Set-Status 'Pronto.'; return
    }
    Set-Ocupado 'Excluindo...'
    Start-Tarefa "Excluindo $($sel.Count) item(ns)" {
        foreach ($s in $args[0]) {
            $r = Invoke-ExcluirItem $s.Caminho $true
            [pscustomobject]@{ Caminho = $s.Caminho; Bytes = $s.Bytes; Ok = $r.Ok; Erro = $r.Erro }
        }
    } -Argumentos @(, $sel) -Fim {
        param($o)
        Set-Ocupado $null
        foreach ($r in $o) {
            if ($r.Ok) { Remove-DaArvore $r.Caminho $r.Bytes; Log "Excluído: $($r.Caminho) ($(Fmt $r.Bytes))" }
            else { Log "Não excluído (ou só em parte): $($r.Caminho) - $($r.Erro)" }
        }
        Show-No; Show-Maiores; Update-Discos
    }
}

# ============================================================ Jogos: plano de energia e NVIDIA
function Build-Planos {
    $UI.PlanoCombo.Items.Clear()
    foreach ($p in Get-PlanosEnergia) {
        $i = New-Object Windows.Controls.ComboBoxItem -Property @{ Content = $(if ($p.Ativo) { "$($p.Nome)   (em uso)" } else { $p.Nome }); Tag = $p.Guid }
        [void]$UI.PlanoCombo.Items.Add($i); if ($p.Ativo) { $UI.PlanoCombo.SelectedItem = $i }
    }
}
$NvAjustes = @(
    @{ Id = 0x1057EB71; Nome = 'Modo de gerenciamento de energia'; Rec = 'Preferir desempenho máximo'; Op = [ordered]@{ 'Padrão do driver' = $null; 'Normal' = 5; 'Preferir desempenho máximo' = 1; 'Adaptativo' = 0 } }
    @{ Id = 0x007BA09E; Nome = 'Modo de baixa latência'; Rec = 'Ativado'; Op = [ordered]@{ 'Padrão do driver (desativado)' = $null; 'Ativado' = 1 } }
    @{ Id = 0x00A879CF; Nome = 'Sincronização vertical (VSync)'; Rec = $null; Op = [ordered]@{ 'Padrão do driver' = $null; 'Usar a configuração do jogo' = 0x60925292; 'Desativada' = 0x08416747; 'Ativada' = 0x47814940 } }
    @{ Id = 0x00CE2691; Nome = 'Filtragem de textura - qualidade'; Rec = 'Desempenho'; Op = [ordered]@{ 'Padrão do driver (qualidade)' = $null; 'Alta qualidade' = 4294967286; 'Qualidade' = 0; 'Desempenho' = 10; 'Alto desempenho' = 20 } }
    @{ Id = 0x10835002; Nome = 'Limite máximo de FPS'; Rec = $null; Op = [ordered]@{ 'Desligado' = 0; '60' = 60; '120' = 120; '144' = 144; '162 (bom para G-Sync em 165 Hz)' = 162; '200' = 200; '240' = 240 } }
    @{ Id = 0x20C1221E; Nome = 'Otimização com threads (jogos OpenGL)'; Rec = $null; Op = [ordered]@{ 'Padrão do driver (automático)' = $null; 'Ativada' = 1; 'Desativada' = 2 } }
)
$script:NvCombos = @()
function Build-Nvidia {
    $g = $UI.NvGrid; $g.Children.Clear(); $g.RowDefinitions.Clear(); $script:NvCombos = @()
    if (-not [NvDrs]::Disponivel()) { $UI.NvInfo.Text = 'Nenhuma placa NVIDIA com driver encontrada.'; $UI.BtnNvAplicar.IsEnabled = $false; $UI.BtnNvPadrao.IsEnabled = $false; return }
    $nome = (Get-CimInstance Win32_VideoController | Where-Object Name -match 'NVIDIA' | Select-Object -First 1).Name
    $UI.NvInfo.Text = "$nome. Vale para todos os jogos (é o mesmo que Painel de Controle NVIDIA > Gerenciar configurações 3D > Configurações globais). Um jogo com perfil próprio no painel pode sobrescrever."
    $linha = 0
    foreach ($a in $NvAjustes) {
        [void]$g.RowDefinitions.Add((New-Object Windows.Controls.RowDefinition -Property @{ Height = 'Auto' }))
        $lb = New-Object Windows.Controls.TextBlock -Property @{ Text = $a.Nome; VerticalAlignment = 'Center'; Margin = '0,0,0,8' }
        [Windows.Controls.Grid]::SetRow($lb, $linha)
        $cb = New-Object Windows.Controls.ComboBox -Property @{ Margin = '0,0,0,8'; HorizontalAlignment = 'Left'; MinWidth = 300 }
        [Windows.Controls.Grid]::SetRow($cb, $linha); [Windows.Controls.Grid]::SetColumn($cb, 1)
        $pad = $false; $atual = $null
        try { $atual = [NvDrs]::Get([uint32]$a.Id, [ref]$pad) } catch { $pad = $true }
        $sel = $null
        foreach ($k in $a.Op.Keys) {
            $v = $a.Op[$k]
            $it = New-Object Windows.Controls.ComboBoxItem -Property @{ Content = $(if ($k -eq $a.Rec) { "$k   (recomendado)" } else { $k }); Tag = @{ V = $v } }
            [void]$cb.Items.Add($it)
            if (-not $sel -and (($pad -and $null -eq $v) -or ($null -ne $v -and [uint32]$v -eq $atual))) { $sel = $it }
        }
        if (-not $sel -and -not $pad) { $sel = New-Object Windows.Controls.ComboBoxItem -Property @{ Content = "Valor atual: $atual"; Tag = @{ V = 'manter' } }; [void]$cb.Items.Add($sel) }
        if (-not $sel) { $sel = $cb.Items[0] }  # padrao do driver
        $cb.SelectedItem = $sel
        $cb.Tag = @{ Ajuste = $a; Inicial = $sel }
        [void]$g.Children.Add($lb); [void]$g.Children.Add($cb)
        $script:NvCombos += $cb; $linha++
    }
}
function Invoke-AplicarNvidia {
    $mud = @($script:NvCombos | Where-Object { $_.SelectedItem -ne $_.Tag.Inicial -and $_.SelectedItem.Tag.V -ne 'manter' })
    if (-not $mud) { Log 'Nada mudou nas configurações da placa de vídeo.'; return }
    $txt = ($mud | ForEach-Object { "  $($_.Tag.Ajuste.Nome): $($_.SelectedItem.Content)" }) -join "`n"
    if ((Perguntar "Aplicar na placa de vídeo?`n`n$txt") -ne 'Yes') { return }
    $script:Pendente = $mud
    Confirm-Ponto {
        Start-Jornal 'Placa de vídeo NVIDIA'
        foreach ($c in $script:Pendente) {
            try { Set-Nvidia $c.Tag.Ajuste.Id $c.SelectedItem.Tag.V; Log "NVIDIA: $($c.Tag.Ajuste.Nome) = $($c.SelectedItem.Content)" } catch { Log "ERRO NVIDIA '$($c.Tag.Ajuste.Nome)': $_" }
        }
        Stop-Jornal; Build-Nvidia; Update-Sessoes
        Log 'Reabra os jogos que estavam abertos para valer.'
    }
}

# ============================================================ Inicializacao
$script:ChecksInicio = @(); $script:ChecksTerc = @()
function Build-Inicio {
    $UI.InicioApps.Children.Clear(); $script:ChecksInicio = @()
    foreach ($i in Get-ItensInicio) { $script:ChecksInicio += New-Linha $UI.InicioApps $i.Nome "$($i.Fonte)  ·  $($i.Comando)" $null $i.Ativo $i }
}
function Build-Terceiros {
    $UI.ServicosTerceiros.Children.Clear(); $UI.TercCarregando.Visibility = 'Visible'; $script:ChecksTerc = @()
    Start-Tarefa 'Listando serviços de outros programas' { Get-ServicosTerceiros } -Fim {
        param($o)
        $UI.TercCarregando.Visibility = 'Collapsed'
        foreach ($s in $o) {
            $aviso = if ($s.Empresa -match 'SEM ASSINATURA') { 'Programa sem assinatura digital: se você não reconhece, vale investigar.' } elseif ($s.Nome -match 'vgc|vgk|EasyAntiCheat|BEService|Defender|Realtek|NVIDIA|AMD|Intel') { 'Anti-cheat, antivírus ou driver: melhor deixar como está.' } else { $null }
            $script:ChecksTerc += New-Linha $UI.ServicosTerceiros $s.Exibicao "$($s.Empresa)  ·  $($s.Nome)  ·  agora: $($s.Estado)" $aviso $s.Auto $s
        }
    }
}

# ============================================================ Apps
$script:ChecksApps = @()
function Build-Apps {
    $UI.AppsLista.Children.Clear(); $script:ChecksApps = @()
    $apps = @(Get-AppsInstalados)
    if (-not $apps) { [void]$UI.AppsLista.Children.Add((New-Object Windows.Controls.TextBlock -Property @{ Text = 'Nenhum dos apps da lista está instalado.'; Foreground = $CorTexto2 })) }
    foreach ($a in $apps) { $c = New-Linha $UI.AppsLista $a.Nome $a.Pacote $null $false $a; $c.Tag.Inicial = $false; $script:ChecksApps += $c }
}

# ============================================================ Navegadores e programas
$script:ChecksProg = @()
function Update-TotalProg {
    $sel = @($script:ChecksProg | Where-Object { $_.IsChecked })
    $tot = 0L; foreach ($c in $sel) { $tot += $c.Tag.Dados.Tam }
    $UI.ProgInfo.Text = "$($sel.Count) item(ns) marcados  ·  cerca de $(Fmt $tot)"
}
function Build-Programas {
    $UI.ProgLista.Children.Clear(); $script:ChecksProg = @()
    $UI.ProgCarregando.Visibility = 'Visible'; $UI.BtnProgLimpar.IsEnabled = $false
    Start-Tarefa 'Medindo dados de navegadores e programas' {
        foreach ($it in Get-LimpezaProgramas) { $it | Add-Member Tam (Measure-ItemProg $it) -PassThru }
    } -Fim {
        param($o)
        $UI.ProgCarregando.Visibility = 'Collapsed'; $UI.BtnProgLimpar.IsEnabled = $true
        $abertos = @{}
        $ordem = New-Object System.Collections.ArrayList
        foreach ($it in $o) { if (-not $ordem.Contains($it.Programa)) { [void]$ordem.Add($it.Programa) } }
        foreach ($prog in $ordem) {
            $itens = @($o | Where-Object { $_.Programa -eq $prog })
            $tot = ($itens | Measure-Object Tam -Sum).Sum
            if ($tot -lt 1MB) { continue }
            $procs = $itens[0].Processos
            if (-not $abertos.ContainsKey($prog)) { $abertos[$prog] = Test-ProgramaAberto $procs }
            $exp = New-Object Windows.Controls.Expander -Property @{ IsExpanded = ($tot -gt 1GB); Margin = '0,0,0,10'; Foreground = (Pincel '#E7E9EE') }
            $cab = New-Object Windows.Controls.TextBlock
            $cab.Inlines.Add((New-Object Windows.Documents.Run -Property @{ Text = $prog; FontWeight = 'SemiBold'; FontSize = 15 }))
            $cab.Inlines.Add((New-Object Windows.Documents.Run -Property @{ Text = "   $(Fmt $tot) no total"; Foreground = $CorTexto2 }))
            if ($abertos[$prog]) { $cab.Inlines.Add((New-Object Windows.Documents.Run -Property @{ Text = '   ·  aberto agora (será fechado antes de limpar)'; Foreground = $CorAviso; FontSize = 12 })) }
            $exp.Header = $cab
            $sp = New-Object Windows.Controls.StackPanel -Property @{ Margin = '22,8,0,0' }
            $exp.Content = $sp
            foreach ($it in ($itens | Where-Object { -not $_.Site -and $_.Tam -gt 0 })) {
                $script:ChecksProg += New-Linha $sp "$($it.Nome)   ·   $(Fmt $it.Tam)" $it.Desc $it.Aviso ([bool]$it.Marcado) $it
            }
            $sites = @($itens | Where-Object { $_.Site -and $_.Tam -gt 0 } | Sort-Object Tam -Descending)
            if ($sites) {
                [void]$sp.Children.Add((New-Object Windows.Controls.TextBlock -Property @{ Text = 'Dados guardados por site'; FontWeight = 'SemiBold'; Margin = '0,10,0,2' }))
                [void]$sp.Children.Add((New-Object Windows.Controls.TextBlock -Property @{ Text = 'Mensagens e arquivos que os sites guardam para funcionar mais rápido ou offline. Marque só os sites que quiser limpar: alguns podem pedir para você entrar de novo, e rascunhos ou dados que só existem neste PC são perdidos para sempre.'; Foreground = $CorTexto2; FontSize = 12; TextWrapping = 'Wrap'; Margin = '0,0,0,8' }))
                $grandes = @($sites | Select-Object -First 15)
                foreach ($s in $grandes) { $script:ChecksProg += New-Linha $sp "$($s.Nome)   ·   $(Fmt $s.Tam)" $null $s.Aviso $false $s }
                $resto = @($sites | Select-Object -Skip 15)
                if ($resto) {
                    $rt = ($resto | Measure-Object Tam -Sum).Sum
                    $nomesResto = @($resto | ForEach-Object Nome)
                    $junto = [pscustomobject]@{ Nomes = $nomesResto; Id = "$prog|outros"; Programa = $prog; Processos = $procs; Nome = "Outros $($resto.Count) sites menores"; Limpar = @(); Apagar = @($resto | ForEach-Object { $_.Apagar }); Marcado = $false; Aviso = $null; Site = $true; Tam = $rt }
                    $script:ChecksProg += New-Linha $sp "Outros $($resto.Count) sites menores   ·   $(Fmt $rt)" ("Inclui: " + ($nomesResto -join ', ')) 'Rascunhos e dados offline desses sites são perdidos para sempre, e algum pode pedir para você entrar de novo.' $false $junto
                }
            }
            [void]$UI.ProgLista.Children.Add($exp)
        }
        foreach ($c in $script:ChecksProg) { $c.Add_Checked({ Update-TotalProg }); $c.Add_Unchecked({ Update-TotalProg }) }
        Update-TotalProg
    }
}
function Invoke-LimpezaProgramas {
    $sel = @($script:ChecksProg | Where-Object { $_.IsChecked } | ForEach-Object { $_.Tag.Dados })
    if (-not $sel) { Log 'Nenhum item marcado.'; return }
    $tot = ($sel | Measure-Object Tam -Sum).Sum
    $sites = @($sel | Where-Object Site)
    $txt = "Apagar $($sel.Count) item(ns), cerca de $(Fmt $tot)?"
    if ($sites) { $txt += "`n`nAtenção: você marcou dados de sites. Rascunhos e dados offline são perdidos PARA SEMPRE, e pode ser preciso entrar de novo em:`n" + (($sites | ForEach-Object { "  $($_.Programa): $($_.Nome)$(if ($_.Nomes) { " ($($_.Nomes -join ', '))" })" }) -join "`n") }
    $txt += "`n`nSenhas, cookies, histórico e favoritos não são apagados."
    $progAbertos = @($sel | Where-Object { Test-ProgramaAberto $_.Processos } | ForEach-Object Programa | Select-Object -Unique)
    if ($progAbertos) { $txt += "`n`nEstes programas estão abertos e serão fechados antes da limpeza (navegadores reabrem as abas depois). Se algum continuar aberto, por exemplo perguntando se quer salvar, ele é pulado:`n  " + ($progAbertos -join ', ') }
    if ((Perguntar $txt 'YesNo' 'Warning') -ne 'Yes') { return }
    $UI.BtnProgLimpar.IsEnabled = $false
    Start-Tarefa 'Limpando navegadores e programas' {
        $itens = $args[0]
        $procs = @($itens | ForEach-Object { $_.Processos } | Where-Object { $_ } | Select-Object -Unique)
        $abertos = @(); if (Test-ProgramaAberto $procs) { $abertos = @(Close-Programa $procs) }
        foreach ($it in $itens) {
            if (@($it.Processos | Where-Object { $_ -and $abertos -contains $_ })) { [pscustomobject]@{ Nome = "PULADO (programa ainda aberto) $($it.Programa): $($it.Nome)"; Liberado = 0 }; continue }
            [pscustomobject]@{ Nome = "$($it.Programa): $($it.Nome)"; Liberado = (Invoke-ItemProg $it) } }
    } -Argumentos @(, $sel) -Fim {
        param($o)
        $t = 0L; foreach ($r in $o) { Log "Limpo: $($r.Nome) - $(Fmt $r.Liberado)"; $t += $r.Liberado }
        Log "Total liberado em navegadores e programas: $(Fmt $t)"
        $UI.BtnProgLimpar.IsEnabled = $true; Update-Discos; Build-Programas
    }
}

# ============================================================ Backup
function Update-Sessoes {
    $UI.SessoesLista.Items.Clear()
    foreach ($s in Get-SessoesBackup) {
        $i = New-Object Windows.Controls.ListBoxItem -Property @{ Content = $(if ($s.Revertido) { "(desfeita)  $($s.Data)" } else { "$($s.Data)   ·   $($s.Rotulo)   ·   $($s.Qtd) mudança(s)" }); Tag = $s; Padding = '8,6' }
        if ($s.Revertido) { $i.Foreground = $CorTexto2 }
        [void]$UI.SessoesLista.Items.Add($i)
    }
}

# ============================================================ Inicio (painel ao vivo)
$script:CpuAnt = @{}; $script:Tick = 0; $script:GpuPendente = $false
function Update-TopProcessos {
    $agora = Get-Date; $linhas = @()
    $procs = Get-Process | ForEach-Object { $cpu = 0; try { $ms = $_.TotalProcessorTime.TotalMilliseconds; $ant = $script:CpuAnt[$_.Id]; if ($ant) { $cpu = ($ms - $ant.Ms) / ($agora - $ant.T).TotalMilliseconds * 100 / [Environment]::ProcessorCount }; $script:CpuAnt[$_.Id] = @{ Ms = $ms; T = $agora } } catch {}
        [pscustomobject]@{ N = $_.ProcessName; Cpu = $cpu; Ram = $_.WorkingSet64 } }
    $agr = $procs | Group-Object N | ForEach-Object { [pscustomobject]@{ N = $_.Name; Cpu = ($_.Group | Measure-Object Cpu -Sum).Sum; Ram = ($_.Group | Measure-Object Ram -Sum).Sum; Q = $_.Count } }
    $linhas += '{0,-30} {1,7} {2,10}' -f 'PROGRAMA', 'CPU', 'RAM'
    foreach ($p in ($agr | Sort-Object Ram -Descending | Select-Object -First 8)) { $linhas += '{0,-30} {1,6:N1}% {2,10}' -f $(if ($p.Q -gt 1) { "$($p.N) ($($p.Q)x)" } else { $p.N }), $p.Cpu, (Fmt $p.Ram) }
    $UI.TopProcessos.Text = $linhas -join "`n"
}
$TimerVivo = New-Object Windows.Threading.DispatcherTimer
$TimerVivo.Interval = [TimeSpan]::FromSeconds(1)
$TimerVivo.Add_Tick({
    $script:Tick++
    $c = [Sistema]::Cpu(); $UI.CpuTxt.Text = '{0:N0}%' -f $c; $UI.CpuBar.Value = $c
    $r = [Sistema]::Ram(); $UI.RamTxt.Text = '{0:N0}%' -f $r[0]; $UI.RamBar.Value = $r[0]; $UI.RamDet.Text = '{0:N1} GB em uso de {1:N1} GB' -f $r[2], $r[1]
    if ($script:Tick % 2 -eq 0) { Update-Discos }
    if ($script:Tick % 3 -eq 1 -and $UI.Pag0.Visibility -eq 'Visible') { Update-TopProcessos }
    if ($script:Tick % 2 -eq 1 -and -not $script:GpuPendente -and (Test-Path "$env:SystemRoot\System32\nvidia-smi.exe")) {
        $script:GpuPendente = $true
        $ps = [powershell]::Create()
        [void]$ps.AddScript({ & "$env:SystemRoot\System32\nvidia-smi.exe" --query-gpu=utilization.gpu,memory.used,memory.total,temperature.gpu --format=csv,noheader,nounits })
        [void]$script:Tarefas.Add(@{ PS = $ps; H = $ps.BeginInvoke(); Nome = 'gpu'; Fim = {
            param($o)
            $script:GpuPendente = $false
            if ($o.Count -gt 0) { $v = "$($o[0])" -split ',\s*'; $UI.GpuTxt.Text = "$($v[0])%"; $UI.GpuBar.Value = [double]$v[0]; $UI.GpuDet.Text = '{0} °C  ·  VRAM {1:N1} de {2:N0} GB' -f $v[3], ([double]$v[1] / 1024), ([double]$v[2] / 1024) }
        } })
    }
})

function Build-InfoSistema {
    $cpu = (Get-CimInstance Win32_Processor | Select-Object -First 1).Name.Trim()
    $gpu = (Get-CimInstance Win32_VideoController | Where-Object Name -notmatch 'Basic|Radeon\(TM\) Graphics$' | Select-Object -ExpandProperty Name) -join ' + '
    $ram = [math]::Round((Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory / 1GB)
    $os = Get-CimInstance Win32_OperatingSystem
    $UI.CpuNome.Text = $cpu
    $UI.InfoSistema.Text = "$cpu   ·   $gpu   ·   $ram GB de RAM   ·   $($os.Caption) ($($os.BuildNumber))"
    $UI.GpuDet.Text = $gpu
}

# ============================================================ Navegacao
$script:Carregado = @{}
function Show-Pagina([int]$i) {
    for ($k = 0; $k -le 9; $k++) { $UI["Pag$k"].Visibility = $(if ($k -eq $i) { 'Visible' } else { 'Collapsed' }) }
    if ($script:Carregado[$i]) { return }
    $script:Carregado[$i] = $true
    try {
        switch ($i) {
            1 { Build-Discos $UI.DiscosPainel $true; Build-Limpeza; Build-ListaDrives; Build-Vhd }
            2 { Build-Planos; Build-Nvidia; Build-Grupo 'Jogos' }
            3 { Build-Grupo 'Servicos' }
            4 { Build-Inicio; Build-Terceiros }
            5 { Build-Grupo 'Aparencia' }
            6 { Build-Grupo 'Privacidade'; Build-Apps }
            8 { Update-Sessoes }
            9 { Build-Programas; Build-Grupo 'Navegadores' }
        }
    } catch { Log "ERRO ao carregar a página: $_" }
}
# ordem dos itens do menu -> numero da pagina
$OrdemMenu = @(0, 1, 9, 2, 3, 4, 5, 6, 7, 8)
$UI.Nav.Add_SelectionChanged({ Show-Pagina $OrdemMenu[$UI.Nav.SelectedIndex] })

# ============================================================ Botoes
$UI.BtnPontoInicio.Add_Click({ New-Ponto })
$UI.BtnPonto.Add_Click({ New-Ponto })
$UI.BtnRstrui.Add_Click({ Start-Process rstrui.exe })
$UI.BtnAbrirBackups.Add_Click({ Start-Process explorer.exe (Get-PastaBackups) })
$UI.BtnDesfazer.Add_Click({
    $i = $UI.SessoesLista.SelectedItem
    if (-not $i -or $i.Tag.Revertido) { Log 'Selecione uma sessão de mudanças (que ainda não foi desfeita).'; return }
    if ((Perguntar "Desfazer '$($i.Tag.Rotulo)' de $($i.Tag.Data)?`n`nTudo que foi mudado nela volta como era antes.") -ne 'Yes') { return }
    foreach ($l in (Undo-Sessao $i.Tag.Dir)) { Log $l }
    if (Test-Path -LiteralPath (Join-Path $i.Tag.Dir 'mudancas.json')) {
        Log 'ATENÇÃO: nem tudo foi desfeito. O backup continua na lista para tentar de novo.'
        Perguntar 'Nem tudo foi desfeito. Veja no registro, embaixo, o que falhou. O backup continua na lista para tentar de novo.' 'OK' 'Warning' | Out-Null
    } else { Log 'Desfeito e conferido. Reinicie o PC para valer por completo.' }
    Update-Sessoes; $script:Carregado = @{ 0 = $true; 8 = $true }
})

$UI.BtnLimpar.Add_Click({ Invoke-Limpeza })
$UI.GridPastas.Add_SelectionChanged({ Show-Detalhe $UI.GridPastas.SelectedItem })
$UI.GridArquivos.Add_SelectionChanged({ Show-Detalhe $UI.GridArquivos.SelectedItem })

# ---------- Docker / WSL
$script:ChecksVhd = @()
function Build-Vhd {
    $UI.VhdLista.Children.Clear(); $script:ChecksVhd = @()
    $discos = @(Get-DiscosVirtuais)
    if (-not $discos) { $UI.CardVhd.Visibility = 'Collapsed'; return }
    foreach ($d in $discos) { $script:ChecksVhd += New-Linha $UI.VhdLista "$($d.Nome)   ·   $(Fmt $d.Tamanho)" $d.Caminho $null $true $d }
    $temDocker = [bool](Get-Command docker -ErrorAction SilentlyContinue)
    $UI.BtnDockerDf.IsEnabled = $temDocker; $UI.BtnDockerPrune.IsEnabled = $temDocker
}
$UI.BtnCompactar.Add_Click({
    $sel = @($script:ChecksVhd | Where-Object { $_.IsChecked } | ForEach-Object { $_.Tag.Dados.Caminho })
    if (-not $sel) { Log 'Marque pelo menos um disco virtual.'; return }
    $msg = "Compactar $($sel.Count) disco(s) virtual(is)?`n`n" + ($sel -join "`n") + "`n`nO Docker Desktop e o Linux (WSL) serão FECHADOS durante a compactação. Nenhum dado é apagado: só o espaço vazio volta para o Windows. Quanto libera depende de quanto está vazio por dentro. Pode levar vários minutos."
    if ((Perguntar $msg 'YesNo' 'Question') -ne 'Yes') { return }
    $UI.BtnCompactar.IsEnabled = $false
    Start-Tarefa 'Compactando discos virtuais (pode levar vários minutos)' { Invoke-CompactarDiscos $args[0] } -Argumentos @(, [string[]]$sel) -Fim {
        param($o) foreach ($l in $o) { Log "Compactar: $l" }; $UI.BtnCompactar.IsEnabled = $true; Build-Vhd; Update-Discos
    }
})
$UI.BtnDockerDf.Add_Click({
    Start-Tarefa 'Perguntando ao Docker o que ele está usando' { & docker system df 2>&1 | ForEach-Object { "$_" } } -Fim {
        param($o)
        if ("$o" -match 'error|cannot connect|pipe') { Log 'O Docker não respondeu: abra o Docker Desktop e tente de novo.'; return }
        foreach ($l in $o) { Log "Docker: $l" }
        Log 'A coluna RECLAIMABLE mostra quanto "Limpar o que o Docker não usa" consegue liberar.'
    }
})
$UI.BtnDockerPrune.Add_Click({
    $msg = "Limpar o que o Docker não usa?`n`nApaga: containers parados, imagens que nenhum container usa, cache de build e redes sem uso.`nNÃO apaga: volumes (seus bancos de dados e arquivos guardados) nem containers rodando.`n`nImagens apagadas são baixadas de novo quando você precisar delas. Depois, use 'Compactar' para o espaço voltar ao Windows."
    if ((Perguntar $msg 'YesNo' 'Warning') -ne 'Yes') { return }
    Start-Tarefa 'Limpando o Docker (docker system prune -a)' { & docker system prune -a -f 2>&1 | ForEach-Object { "$_" } | Select-Object -Last 4 } -Fim {
        param($o)
        if ("$o" -match 'cannot connect|pipe|error during connect') { Log 'O Docker não respondeu: abra o Docker Desktop e tente de novo.'; return }
        foreach ($l in $o) { Log "Docker: $l" }
        Log 'Pronto. Agora use "Compactar discos marcados" para o espaço voltar ao Windows.'
    }
})

$UI.BtnProgLimpar.Add_Click({ Invoke-LimpezaProgramas })
$UI.BtnProgCalc.Add_Click({ Build-Programas })
$UI.BtnLimpezaCalc.Add_Click({ Measure-Limpeza })
$UI.BtnDism.Add_Click({
    if ((Perguntar "A limpeza profunda remove versões antigas de atualizações do Windows. Pode levar de 5 a 30 minutos e depois disso não dá para desinstalar as atualizações já instaladas. Continuar?") -ne 'Yes') { return }
    $UI.BtnDism.IsEnabled = $false
    Start-Tarefa 'Limpeza profunda do Windows (DISM), pode demorar' { Dism.exe /Online /Cleanup-Image /StartComponentCleanup 2>&1 | Select-Object -Last 3 } -Fim { param($o) foreach ($l in $o) { if ("$l".Trim()) { Log "DISM: $l" } }; $UI.BtnDism.IsEnabled = $true; Update-Discos }
})
$UI.BtnHiber.Add_Click({
    if ((Perguntar "Desligar a hibernação apaga o arquivo hiberfil.sys e também desliga a 'Inicialização rápida'. Em PC de mesa isso não faz falta. Continuar?") -ne 'Yes') { return }
    try { Start-Jornal 'Hibernação'; Invoke-ComandoComDesfazer 'powercfg /h off' 'powercfg /h on' 'Hibernação desligada'; Stop-Jornal; Log 'Hibernação desligada.'; Update-Discos; Build-Limpeza; Update-Sessoes } catch { Stop-Jornal; Log "ERRO: $_" }
})

$UI.BtnEscolherPasta.Add_Click({
    $d = New-Object System.Windows.Forms.FolderBrowserDialog -Property @{ Description = 'Escolha a pasta para analisar' }
    if ($d.ShowDialog() -eq 'OK') { [void]$UI.AnaliseDrive.Items.Add($d.SelectedPath); $UI.AnaliseDrive.SelectedItem = $d.SelectedPath }
})
$UI.BtnAnalisar.Add_Click({
    $alvo = "$($UI.AnaliseDrive.SelectedItem)"; if (-not $alvo) { return }
    $script:Analisando = $true; $UI.BtnAnalisar.IsEnabled = $false; $UI.BtnCancelarAnalise.IsEnabled = $true
    $UI.GridPastas.ItemsSource = $null; $UI.GridArquivos.ItemsSource = $null
    Start-Tarefa "Analisando $alvo" { [Disco]::Analisar($args[0]) } -Argumentos @($alvo) -Fim {
        param($o)
        $script:Analisando = $false; $UI.BtnAnalisar.IsEnabled = $true; $UI.BtnCancelarAnalise.IsEnabled = $false
        if ($o.Count -eq 0) { $UI.AnaliseProgresso.Text = 'A análise falhou.'; return }
        $script:Arvore = $o[0].psobject.BaseObject
        $script:NoAtual = $script:Arvore
        $UI.AnaliseProgresso.Text = $(if ([Disco]::Cancelar) { 'Análise interrompida (resultado parcial).' } else { '{0:N0} arquivos analisados.' -f [Disco]::ArquivosLidos })
        Show-No; Show-Maiores; Log "Análise concluída: $(Fmt $script:Arvore.Tamanho) em $($script:Arvore.Caminho)"
    }
})
$UI.BtnCancelarAnalise.Add_Click({ [Disco]::Cancelar = $true })
$UI.GridPastas.Add_MouseDoubleClick({
    $s = $UI.GridPastas.SelectedItem
    if ($s -and $s.No) { $script:NoAtual = $s.No; Show-No }
    elseif ($s) { Start-Process explorer.exe "/select,`"$($s.Caminho)`"" }
})
$UI.BtnSubir.Add_Click({ if ($script:NoAtual -and $script:NoAtual.Pai) { $script:NoAtual = $script:NoAtual.Pai; Show-No } })
$UI.BtnVerPastas.Add_Click({ $script:VendoArquivos = $false; $UI.GridPastas.Visibility = 'Visible'; $UI.GridArquivos.Visibility = 'Collapsed' })
$UI.BtnVerArquivos.Add_Click({ $script:VendoArquivos = $true; $UI.GridPastas.Visibility = 'Collapsed'; $UI.GridArquivos.Visibility = 'Visible' })
$UI.BtnLixeira.Add_Click({ Invoke-Excluir $false })
$UI.BtnExcluir.Add_Click({ Invoke-Excluir $true })
$UI.BtnAbrirExplorer.Add_Click({
    $g = if ($script:VendoArquivos) { $UI.GridArquivos } else { $UI.GridPastas }
    $s = $g.SelectedItem; if ($s) { Start-Process explorer.exe "/select,`"$($s.Caminho)`"" } elseif ($script:NoAtual) { Start-Process explorer.exe $script:NoAtual.Caminho }
})

$UI.BtnPlanoAplicar.Add_Click({
    $i = $UI.PlanoCombo.SelectedItem; if (-not $i) { return }
    try { Start-Jornal 'Plano de energia'; Set-PlanoEnergia $i.Tag; Stop-Jornal; Log "Plano de energia: $($i.Content)"; Build-Planos; Update-Sessoes } catch { Stop-Jornal; Log "ERRO: $_" }
})
$UI.BtnPlanoCriar.Add_Click({ try { $g = New-PlanoDesempenhoMaximo; Log "Plano 'Desempenho Máximo' criado ($g). Selecione e clique em 'Usar este plano'."; Build-Planos } catch { Log "ERRO: $_" } })
$UI.BtnNvAplicar.Add_Click({ Invoke-AplicarNvidia })
$UI.BtnNvPadrao.Add_Click({ foreach ($c in $script:NvCombos) { $c.SelectedIndex = 0 }; Invoke-AplicarNvidia })

$UI.BtnInicioAplicar.Add_Click({
    $mud = Get-Alterados $script:ChecksInicio
    if (-not $mud) { Log 'Nada mudou na inicialização.'; return }
    Start-Jornal 'Inicialização'
    foreach ($c in $mud) { try { Set-ItemInicio $c.Tag.Dados ([bool]$c.IsChecked); Log ("Inicialização: {0} {1}" -f $c.Tag.Dados.Nome, $(if ($c.IsChecked) { 'vai abrir com o Windows' } else { 'não abre mais com o Windows' })) } catch { Log "ERRO: $_" } }
    Stop-Jornal; Build-Inicio; Update-Sessoes
})
$UI.BtnInicioRecarregar.Add_Click({ Build-Inicio; Build-Terceiros })
$UI.BtnTercAplicar.Add_Click({
    $mud = Get-Alterados $script:ChecksTerc
    if (-not $mud) { Log 'Nada mudou nos serviços.'; return }
    $txt = ($mud | ForEach-Object { "  $($_.Tag.Dados.Exibicao) -> $(if ($_.IsChecked) { 'Automático' } else { 'Manual' })" }) -join "`n"
    if ((Perguntar "Mudar estes serviços?`n`n$txt") -ne 'Yes') { return }
    Start-Jornal 'Serviços de programas'
    foreach ($c in $mud) { try { Set-Servico $c.Tag.Dados.Nome $(if ($c.IsChecked) { 'Automatic' } else { 'Manual' }); Log "Serviço $($c.Tag.Dados.Exibicao): $(if ($c.IsChecked) { 'Automático' } else { 'Manual' })" } catch { Log "ERRO: $_" } }
    Stop-Jornal; Build-Terceiros; Update-Sessoes
})
$UI.BtnReiniciarExplorer.Add_Click({
    if ((Perguntar "Reiniciar o Explorer fecha as janelas de pastas e interrompe cópias de arquivos em andamento. Continuar?" 'YesNo' 'Warning') -ne 'Yes') { return }
    Get-Process explorer -ErrorAction SilentlyContinue | Stop-Process -Force; Log 'Explorer reiniciado.'
})
$UI.BtnAppsRemover.Add_Click({
    $sel = @($script:ChecksApps | Where-Object { $_.IsChecked })
    if (-not $sel) { Log 'Marque os apps que quer remover.'; return }
    if ((Perguntar ("Remover estes apps?`n`n" + (($sel | ForEach-Object { "  $($_.Tag.Dados.Nome)" }) -join "`n") + "`n`nSó dá para reinstalar pela Microsoft Store se o app ainda estiver lá, e os dados dele podem se perder.")) -ne 'Yes') { return }
    Start-Jornal 'Remover apps'
    foreach ($c in $sel) { try { Remove-App $c.Tag.Dados.Pacote $c.Tag.Dados.Nome; Log "App removido: $($c.Tag.Dados.Nome)" } catch { Log "ERRO ao remover $($c.Tag.Dados.Nome): $_" }; Update-Tela }
    Stop-Jornal; Build-Apps; Update-Sessoes
})

function Start-Defender($tipo, $pasta) {
    $UI.SegResultado.Text = "Verificação do Windows Defender em andamento... (você pode continuar usando o app)`r`n"
    Start-Tarefa 'Verificação do Windows Defender' {
        $mp = "$env:ProgramFiles\Windows Defender\MpCmdRun.exe"
        if ($args[1]) { & $mp -Scan -ScanType 3 -File $args[1] 2>&1 } else { & $mp -Scan -ScanType $args[0] 2>&1 }
        ''
        $det = @(Get-MpThreatDetection -ErrorAction SilentlyContinue | Where-Object { $_.InitialDetectionTime -gt (Get-Date).AddHours(-12) })
        if ($det) { '!! Ameaças encontradas:'; $det | ForEach-Object { "  $($_.InitialDetectionTime)  $($_.Resources -join '; ')" } } else { 'Nenhuma ameaça encontrada.' }
    } -Argumentos @($tipo, $pasta) -Fim { param($o) $UI.SegResultado.AppendText(($o -join "`r`n")); Log 'Verificação do Defender terminou.' }
}
$UI.BtnVarrer.Add_Click({
    $UI.SegResultado.Text = "Medindo uso de CPU por 8 segundos e verificando o sistema...`r`n"
    Start-Tarefa 'Procurando mineradores e processos suspeitos' { Invoke-VarreduraSeguranca } -Fim { param($o) $UI.SegResultado.Text = ($o -join "`r`n") }
})
$UI.BtnDefRapida.Add_Click({ Start-Defender 1 $null })
$UI.BtnDefCompleta.Add_Click({ if ((Perguntar 'A verificação completa pode levar horas e deixar o PC mais lento enquanto roda. Começar?') -eq 'Yes') { Start-Defender 2 $null } })
$UI.BtnDefPasta.Add_Click({
    $d = New-Object System.Windows.Forms.FolderBrowserDialog -Property @{ Description = 'Escolha a pasta para o Defender verificar (ex.: pasta dos jogos)' }
    if ($d.ShowDialog() -eq 'OK') { Start-Defender 3 $d.SelectedPath }
})

# ============================================================ Inicio do app
$Win.Dispatcher.Add_UnhandledException({ param($s, $e) Log "ERRO inesperado: $($e.Exception.Message)"; $e.Handled = $true })
$Win.Add_Closing({ [Disco]::Cancelar = $true; $TimerVivo.Stop(); $TimerTarefas.Stop() })
$Win.Add_ContentRendered({
    Log "PC Otimizador aberto$(if (-not $ehAdmin) { ' (SEM administrador: só leitura)' })."
    try { Build-InfoSistema; Build-Discos $UI.InicioDiscos $false; Update-PontoStatus; Update-TopProcessos } catch { Log "ERRO: $_" }
    $TimerVivo.Start()
})
$TimerTarefas.Start()
$UI.Nav.SelectedIndex = 0

if ($Teste) {
    # Modo de teste: passa por todas as paginas, salva uma imagem de cada e fecha. Nao aplica nada.
    $script:ShotDir = Join-Path $env:TEMP 'otimizador-telas'; New-Item -ItemType Directory -Force $script:ShotDir | Out-Null
    $script:ShotI = 0
    $tt = New-Object Windows.Threading.DispatcherTimer; $tt.Interval = [TimeSpan]::FromSeconds(4)
    $tt.Add_Tick({
        if ($script:ShotI -eq 1 -and -not $script:TesteAnalise) {
            $script:TesteAnalise = $true
            $alvoT = $env:LOCALAPPDATA; if (-not $UI.AnaliseDrive.Items.Contains($alvoT)) { [void]$UI.AnaliseDrive.Items.Add($alvoT) }; $UI.AnaliseDrive.SelectedItem = $alvoT
            $UI.BtnAnalisar.RaiseEvent((New-Object Windows.RoutedEventArgs ([Windows.Controls.Button]::ClickEvent)))
            return
        }
        if ($script:ShotI -eq 1) { if ($script:Analisando) { return }; $UI.BtnVerArquivos.RaiseEvent((New-Object Windows.RoutedEventArgs ([Windows.Controls.Button]::ClickEvent))); $UI.GridArquivos.SelectedIndex = 0; $UI.Pag1.ScrollToEnd(); Update-Tela }
        if ($script:ShotI -eq 2) { if ($UI.ProgCarregando.Visibility -eq 'Visible') { return }; $UI.Pag9.ScrollToVerticalOffset(330); Update-Tela }
        $c = $Win.Content; $w = [int]$c.ActualWidth; $h = [int]$c.ActualHeight
        $bmp = New-Object Windows.Media.Imaging.RenderTargetBitmap $w, $h, 96, 96, ([Windows.Media.PixelFormats]::Pbgra32)
        $bg = New-Object Windows.Media.DrawingVisual; $dc = $bg.RenderOpen(); $dc.DrawRectangle($Win.Background, $null, (New-Object Windows.Rect 0, 0, $w, $h)); $dc.Close(); $bmp.Render($bg)
        $bmp.Render($c)
        $enc = New-Object Windows.Media.Imaging.PngBitmapEncoder; $enc.Frames.Add([Windows.Media.Imaging.BitmapFrame]::Create($bmp))
        $fs = [IO.File]::Create((Join-Path $script:ShotDir "pagina$($script:ShotI).png")); $enc.Save($fs); $fs.Close()
        $script:ShotI++
        if ($script:ShotI -gt 9) { $LogFinal = $UI.LogBox.Text; [IO.File]::WriteAllText((Join-Path $script:ShotDir 'log.txt'), $LogFinal); $this.Stop(); $Win.Close() }
        else { $UI.Nav.SelectedIndex = $script:ShotI }
    })
    $tt.Start()
}

[void]$Win.ShowDialog()
