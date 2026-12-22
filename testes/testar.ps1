# Testes do PC Otimizador. So criam e apagam coisas numa pasta temporaria propria.
# Registro, servicos, powercfg, cmd e processos sao trocados por funcoes falsas. O app nao e aberto.
# Uso: powershell -ExecutionPolicy Bypass -File testes\testar.ps1
$ErrorActionPreference = 'Stop'
$repo = Split-Path $PSScriptRoot -Parent
$script:Ok = 0; $script:Falhou = 0; $script:Pulado = 0
function Assert($cond, $nome) {
    if ($cond) { $script:Ok++; Write-Host "  ok     $nome" } else { $script:Falhou++; Write-Host "  FALHOU $nome" -ForegroundColor Red }
}

Write-Host '== Sintaxe'
foreach ($f in Get-ChildItem $repo -Recurse -Filter *.ps1) {
    $tk = $null; $er = $null
    [void][Management.Automation.Language.Parser]::ParseFile($f.FullName, [ref]$tk, [ref]$er)
    Assert (-not $er) "sintaxe $($f.Name)"
}
Add-Type -Path (Join-Path $repo 'app\Helpers.cs')
foreach ($n in 'Motor.ps1', 'Programas.ps1', 'Classificar.ps1') { . (Join-Path $repo "app\$n") }

$T = Join-Path ([IO.Path]::GetTempPath()) ('pcotim-teste-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
$antes = @{}; foreach ($v in 'USERPROFILE', 'LOCALAPPDATA', 'APPDATA', 'ProgramData', 'TEMP') { $antes[$v] = [Environment]::GetEnvironmentVariable($v) }
function Novo($rel) { $p = Join-Path $T $rel; New-Item -ItemType Directory -Force (Split-Path $p) | Out-Null; Set-Content -LiteralPath $p 'x'; $p }
function Pasta($rel) { $p = Join-Path $T $rel; New-Item -ItemType Directory -Force $p | Out-Null; $p }
function Juncao($rel, $destino) { $p = Join-Path $T $rel; New-Item -ItemType Directory -Force (Split-Path $p) | Out-Null; New-Item -ItemType Junction -Path $p -Value $destino | Out-Null; $p }
try {
    New-Item -ItemType Directory $T | Out-Null
    $env:USERPROFILE = "$T\user"; $env:LOCALAPPDATA = "$T\user\AppData\Local"; $env:APPDATA = "$T\user\AppData\Roaming"
    $env:ProgramData = "$T\pd"; $env:TEMP = "$T\user\AppData\Local\Temp"
    $script:BaseWsl = "$T\outro\distro\base"
    function Get-BasesWsl { $script:BaseWsl }   # nao le o registro
    $script:Conhecidas = @()
    function Get-PastasConhecidas { $script:Conhecidas }   # nunca as pastas reais
    $script:BasePerfis = "$T\perfis"; $script:Registrados = @()
    function Get-BaseDePerfis { $script:BasePerfis }   # nunca os perfis reais
    function Get-PerfisRegistrados { $script:Registrados }

    Write-Host '== Exclusao: o que esta dentro barra a pasta inteira'
    $casos = [ordered]@{
        'disco do WSL no 4o nivel'     = 'c1\a\b\c\ext4.vhdx'
        'disco em MAIUSCULAS'          = 'c2\a\DOCKER_DATA.VHDX'
        'disco de maquina virtual'     = 'c3\a\disco.vmdk'
        'historico git'                = 'c4\proj\.git\HEAD'
        'jogo de launcher'             = 'c5\steamapps\common\Jogo\a.bin'
        'perfil com senhas'            = 'c6\Chrome\Default\Login Data'
        'disco dentro de node_modules' = 'c7\node_modules\x\a.vhd'
    }
    foreach ($k in $casos.Keys) {
        $arq = Novo $casos[$k]; $topo = Join-Path $T ($casos[$k] -split '\\')[0]
        $r = Invoke-ExcluirItem $topo $true
        Assert (-not $r.Ok -and $r.Erro -like 'Bloqueado*' -and (Test-Path -LiteralPath $arq)) "bloqueia: $k"
    }
    $arq = Novo 'outro\distro\base\rootfs\etc\passwd'
    Assert (-not (Invoke-ExcluirItem "$T\outro" $true).Ok -and (Test-Path $arq)) 'bloqueia: contem a pasta-base de uma distro WSL'
    $arq = Novo 'user\Downloads\f.txt'
    Assert (-not (Invoke-ExcluirItem "$T\user" $true).Ok -and (Test-Path $arq)) 'bloqueia: pasta do usuario'
    foreach ($rel in 'Docker', 'Packages', 'wsl', 'Google', 'Mozilla') {
        $p = Pasta "user\AppData\Local\$rel"
        Assert (-not (Invoke-ExcluirItem $p $true).Ok -and (Test-Path $p)) "bloqueia a raiz AppData\Local\$rel"
    }
    Assert (-not (Invoke-ExcluirItem "$T\USER\APPDATA\LOCAL\DOCKER" $true).Ok) 'bloqueia a raiz escrita em maiusculas'
    Assert (-not (Invoke-ExcluirItem "$T\c1" $false).Ok -and (Test-Path "$T\c1")) 'bloqueia tambem o caminho da Lixeira'

    Write-Host '== Exclusao: juncoes e caminhos curtos'
    $j = Juncao 'j1\atalho' "$T\user\AppData\Local"
    Assert (-not (Invoke-ExcluirItem "$j\Docker" $true).Ok -and (Test-Path "$T\user\AppData\Local\Docker")) 'bloqueia raiz protegida alcancada por juncao'
    $arq = Novo 'alvo\guardar.txt'
    $p = Pasta 'j2\pasta'; [void](Novo 'j2\pasta\lixo.bin'); [void](Juncao 'j2\pasta\link' "$T\alvo")
    Assert ((Invoke-ExcluirItem $p $true).Ok -and -not (Test-Path $p) -and (Test-Path $arq)) 'pasta com juncao dentro: apaga so o atalho, destino intacto'
    $l = Juncao 'j3\link' "$T\alvo"
    Assert ((Invoke-ExcluirItem $l $true).Ok -and -not (Test-Path $l) -and (Test-Path $arq)) 'excluir a propria juncao: destino intacto'
    $l = Juncao 'j4\link' "$T\alvo"
    Assert ([Disco]::LimparConteudo($l) -eq 0 -and (Test-Path $arq)) 'limpeza nao atravessa juncao no topo'
    $longa = Pasta 'curto\uma pasta com nome bem comprido'; $d = Novo 'curto\uma pasta com nome bem comprido\x.vhdx'
    $curto = (New-Object -ComObject Scripting.FileSystemObject).GetFolder($longa).ShortPath
    if ($curto -match '~') {
        Assert (-not (Invoke-ExcluirItem $curto $true).Ok -and (Test-Path $d)) 'bloqueia usando caminho curto (8.3)'
        $env:LOCALAPPDATA = $longa
        Assert (Test-CaminhoProtegido ([Protecao]::CaminhoReal($curto))) 'caminho curto vira o longo e bate com a raiz protegida'
        $env:LOCALAPPDATA = "$T\user\AppData\Local"
    } else { $script:Pulado++; Write-Host '  pulado caminhos 8.3 desligados neste disco' }

    Write-Host '== Achados do QA'
    foreach ($suf in '.', ' ') {
        $viz = Novo "ponto$([int][char]$suf)\foo\guardar.txt"; $base = Split-Path (Split-Path $viz)
        cmd.exe /c "mkdir `"\\?\$base\foo$suf`""
        foreach ($perm in $true, $false) {
            $r = Invoke-ExcluirItem "$base\foo$suf" $perm
            Assert (-not $r.Ok -and $r.Erro -like '*ponto ou espa*' -and (Test-Path $viz) -and [Protecao]::Existe("$base\foo$suf")) "nome terminado em '$suf' (permanente=$perm): barrado e a vizinha fica"
        }
        $r = Invoke-ExcluirItem $base $true
        Assert (-not $r.Ok -and (Test-Path $viz)) "pasta que contem nome terminado em '$suf': barrada inteira"
        [void][Disco]::LimparConteudo("$base")
        Assert ([Protecao]::Existe("$base\foo$suf")) "a limpeza pula o nome terminado em '$suf'"
    }
    $a = Novo 'conf\fica.txt'
    $real = (Get-Command Invoke-ExcluirItem).ScriptBlock.ToString()
    $falso = [scriptblock]::Create($real.Replace('[IO.File]::Delete($Caminho)', '$null = 0'))   # exclusao que nao apaga
    $r = & $falso $a $true
    Assert (-not $r.Ok -and $r.Erro -like '*continua*' -and (Test-Path $a)) 'se o alvo nao sumiu, nao diz que excluiu'
    $a = Novo 'rede\a.txt'; $unc = '\\localhost\' + $a.Substring(0, 1) + '$' + $a.Substring(2)
    foreach ($c in $unc, ($unc -replace '\\', '/'), ('\\?\UNC\' + $unc.Substring(2))) {
        $r = Invoke-ExcluirItem $c $true
        Assert (-not $r.Ok -and $r.Erro -like '*Caminho de rede*' -and (Test-Path $a)) "caminho de rede barrado: $($c.Substring(0, 8))..."
    }
    foreach ($e in 'qcow2', 'qcow', 'qed', 'hdd') {
        $d = Novo "vm_$e\a\disco.$($e.ToUpper())"
        Assert (-not (Invoke-ExcluirItem "$T\vm_$e" $true).Ok -and -not (Invoke-ExcluirItem $d $true).Ok -and [Disco]::LimparConteudo("$T\vm_$e") -eq 0 -and (Test-Path $d)) "disco virtual .$e protegido"
    }

    Write-Host '== Pastas pessoais (simuladas)'
    $nomes = 'Imagens', 'Videos', 'Musicas', 'Documentos', 'Area de Trabalho', 'Downloads', 'OneDrive - Empresa'
    $script:Conhecidas = @($nomes | ForEach-Object { "$T\outrodisco\$_\raiz" })   # redirecionadas
    foreach ($n in $nomes) {
        $arq = Novo "outrodisco\$n\raiz\sub\a.txt"; $raiz = "$T\outrodisco\$n\raiz"
        $r1 = Invoke-ExcluirItem $raiz $true; $r2 = Invoke-ExcluirItem "$T\outrodisco\$n" $true; $r3 = Invoke-ExcluirItem $raiz.ToUpper() $false
        Assert (-not $r1.Ok -and $r1.Erro -like '*pasta pessoal inteira*' -and -not $r2.Ok -and $r2.Erro -like '*Dentro desta pasta*' -and -not $r3.Ok -and (Test-Path $arq)) "$n redirecionada: barra a raiz e quem a contem"
        $solto = Novo "outrodisco\$n\raiz\solto.txt"
        Assert ((Invoke-ExcluirItem $solto $true).Ok -and (Invoke-ExcluirItem "$raiz\sub" $true).Ok -and (Test-Path $raiz)) "$n : arquivo e subpasta continuam podendo ser excluidos"
    }
    Assert (-not (Invoke-ExcluirItem "$T\outrodisco" $true).Ok -and (Test-Path "$T\outrodisco")) 'barra a pasta dois niveis acima'
    foreach ($n in 'Pictures', 'Videos', 'Music', 'Documents', 'Desktop', 'Downloads', 'OneDrive') {
        $p = Pasta "user\$n"
        Assert (-not (Invoke-ExcluirItem $p $true).Ok -and (Test-Path $p)) "barra o padrao do perfil: $n"
    }
    $p = Pasta 'destino\fotos'; $j = Juncao 'atalhos\Imagens' $p; $script:Conhecidas = @($j)
    Assert (-not (Invoke-ExcluirItem $p $true).Ok -and -not (Invoke-ExcluirItem "$T\destino" $true).Ok -and -not (Invoke-ExcluirItem $j $true).Ok -and (Test-Path $p)) 'pasta conhecida que e atalho: barra o atalho, o destino e quem contem o destino'
    $script:Conhecidas = @()
    Assert ([Protecao]::PastasPessoaisDoWindows() -contains [Environment]::GetFolderPath('MyDocuments')) 'o Windows informa onde ficam as pastas pessoais (so le o caminho)'

    Write-Host '== Perfis de usuarios (simulados)'
    $arqs = foreach ($n in 'Default', 'Public', 'OutraConta') { Novo "perfis\$n\Documents\x\a.txt" }
    [void](Pasta 'perfis\OutraConta\OneDrive - Empresa'); $script:Registrados = @("$T\outrodisco2\Conta3"); [void](Pasta 'outrodisco2\Conta3\Pictures')
    foreach ($p in 'perfis', 'perfis\Default', 'perfis\Public', 'perfis\Public\Documents', 'perfis\OutraConta', 'perfis\OutraConta\Documents', 'perfis\OutraConta\OneDrive - Empresa', 'outrodisco2\Conta3', 'outrodisco2\Conta3\Pictures', 'outrodisco2') {
        Assert (-not (Invoke-ExcluirItem "$T\$p" $true).Ok -and -not (Invoke-ExcluirItem "$T\$p" $false).Ok -and (Test-Path -LiteralPath "$T\$p")) "barra $p"
    }
    Assert (@($arqs | Where-Object { -not (Test-Path $_) }).Count -eq 0) 'nada dos perfis foi apagado'
    Assert ((Invoke-ExcluirItem "$T\perfis\Public\Documents\x" $true).Ok) 'subpasta dentro de pasta pessoal de outro perfil continua liberada'
    $script:Registrados = @()
    Assert ([Protecao]::PastaDePerfis() -eq (Split-Path ([Environment]::GetFolderPath('CommonDocuments')) | Split-Path)) 'o Windows informa a pasta de perfis (so le o caminho)'

    Write-Host '== Exclusao: conferencia no momento de apagar'
    $p = Pasta 'corrida\sub'
    Assert ($null -eq (Get-MotivoBloqueio "$T\corrida")) 'pasta vazia: liberada na primeira conferencia'
    $d = Novo 'corrida\sub\novo.vhdx'
    Assert (-not (Invoke-ExcluirItem "$T\corrida" $true).Ok -and (Test-Path $d)) 'disco criado depois da conferencia ainda barra'
    Assert ([Disco]::LimparConteudo("$T\corrida") -eq 0 -and (Test-Path $d)) 'a limpeza de conteudo nunca apaga disco virtual'

    Write-Host '== Exclusao: casos que devem funcionar'
    $a = Novo 'normal\a\b\c.txt'; (Get-Item $a).IsReadOnly = $true
    (Get-Item "$T\normal\a").Attributes = 'Directory, ReadOnly'
    Assert ((Invoke-ExcluirItem "$T\normal" $true).Ok -and -not (Test-Path "$T\normal")) 'apaga pasta comum, com arquivo e subpasta somente leitura'
    $a = Novo 'solto\arquivo.txt'
    Assert ((Invoke-ExcluirItem $a $true).Ok -and -not (Test-Path $a)) 'apaga arquivo comum'
    [void](Novo 'user\AppData\Local\Temp\x\.git\HEAD')
    Assert ((Invoke-ExcluirItem "$T\user\AppData\Local\Temp\x" $true).Ok) '.git dentro do %TEMP% nao barra'
    Assert (-not (Invoke-ExcluirItem "$T\nao-existe" $true).Ok) 'item que nao existe nao conta como excluido'

    Write-Host '== Classificacao: arquivo pessoal nunca e "Pode apagar"'
    $env:USERPROFILE = 'C:\Users\Teste'; $env:LOCALAPPDATA = 'C:\Users\Teste\AppData\Local'; $env:ProgramData = $antes.ProgramData; $env:TEMP = 'C:\Users\Teste\AppData\Local\Temp'
    $u = 'C:\Users\Teste'
    foreach ($c in @(@("$u\Documents\trabalho\temp", $true), @("$u\Desktop\jogo\Cache", $true), @("$u\Documents\contrato.old", $false), @("$u\Downloads\nota.log", $false),
                     @("$u\OneDrive - Empresa\tmp\a.txt", $false), @("$u\Pictures\Cache", $true), @("$u\projetos\x.tmp", $false), @('D:\fotos\temp', $true),
                     @('D:\backup\AppData\planilha.old', $false), @("$u\Documents\app\node_modules", $true), @("$u\Documents\AppData\Local\Temp\a", $false))) {
        $n = (Get-Classificacao $c[0] $c[1]).Nivel
        $esperado = 'Cuidado'
        Assert ($n -eq $esperado) "$($c[0]) = $esperado (deu $n)"
    }
    foreach ($c in "$u\AppData\Local\Temp\a", "$u\AppData\Local\Google\Chrome\User Data\Default\Cache", "$env:SystemRoot\Temp\a", 'C:\dev\app\node_modules') {
        Assert ((Get-Classificacao $c $true).Nivel -eq 'Sim') "continua Sim: $c"
    }

    Write-Host '== Lixeira e botao padrao'
    Assert (-not (Get-ItensLimpeza | Where-Object { $_.Id -eq 'lixeira' }).Marcado) 'Lixeira vem desmarcada'
    Add-Type 'public static class CaixaFalsa { public static string Show(object a, string b, string c, object d, object e, object f) { return (string)f; } }'
    $ast = [Management.Automation.Language.Parser]::ParseFile((Join-Path $repo 'app\Otimizador.ps1'), [ref]$null, [ref]$null)
    $fn = $ast.Find({ param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq 'Perguntar' }, $true).Extent.Text
    . ([scriptblock]::Create($fn.Replace('[Windows.MessageBox]', '[CaixaFalsa]')))
    $Win = $null
    Assert ((Perguntar 'apagar?' 'YesNo' 'Warning') -eq 'No' -and (Perguntar 'apagar?') -eq 'No') 'Sim/Nao tem "Nao" como padrao'
    Assert ((Perguntar 'ponto?' 'YesNoCancel') -eq 'Cancel') 'Enter no ponto de restauracao cancela (nao aplica nada)'
    $soltas = $ast.FindAll({ param($n) $n -is [Management.Automation.Language.InvokeMemberExpressionAst] -and "$($n.Expression)" -eq '[Windows.MessageBox]' }, $true)
    Assert (@($soltas).Count -eq 1) 'a interface nao tem MessageBox fora de Perguntar'

    Write-Host '== Desfazer (tudo falso: nada toca o Windows)'
    function Sessao($itens) {
        $dir = Pasta ('sess\' + [guid]::NewGuid().ToString('N'))
        @{ Rotulo = 't'; Data = 'x'; Itens = @($itens) } | ConvertTo-Json -Depth 6 | Set-Content -Encoding UTF8 "$dir\mudancas.json"
        $dir
    }
    function Confere($item, [bool]$deveDesfazer, $nome, [hashtable]$mocks) {
        $dir = Sessao $item
        & {
            foreach ($m in $mocks.GetEnumerator()) { Set-Item "function:$($m.Key)" $m.Value }
            [void](Undo-Sessao $dir)
        }
        $mantido = [IO.File]::Exists("$dir\mudancas.json")
        Assert ($mantido -ne $deveDesfazer) $nome
    }
    $cmd = @{ Tipo = 'Comando'; Desfazer = 'nada'; Descricao = 'd' }
    Confere $cmd $false 'comando com erro: backup mantido' @{ 'cmd.exe' = { $global:LASTEXITCODE = 1 } }
    Confere $cmd $true 'comando ok: sessao desfeita' @{ 'cmd.exe' = { $global:LASTEXITCODE = 0 } }
    $svc = @{ Tipo = 'Servico'; Nome = 'PcotimServicoFalso'; Antigo = 2; Atraso = $null }
    Confere $svc $false 'sc.exe falhou: backup mantido' @{ 'sc.exe' = { $global:LASTEXITCODE = 5 }; 'Read-RegBruto' = { @{ Existe = $true; Valor = 2 } }; 'Start-Service' = {} }
    Confere $svc $false 'sc.exe disse ok mas o servico nao voltou' @{ 'sc.exe' = { $global:LASTEXITCODE = 0 }; 'Read-RegBruto' = { @{ Existe = $true; Valor = 4 } }; 'Start-Service' = {} }
    Confere $svc $true 'servico conferido' @{ 'sc.exe' = { $global:LASTEXITCODE = 0 }; 'Read-RegBruto' = { @{ Existe = $true; Valor = 2 } }; 'Start-Service' = {} }
    $novo = @{ Tipo = 'Registro'; Caminho = 'HKCU:\Software\PcotimFalso'; Nome = 'v'; Existia = $false }
    Confere $novo $false 'valor continua no registro: backup mantido' @{ 'Read-RegBruto' = { @{ Existe = $true; Valor = 1 } }; 'Remove-ItemProperty' = {} }
    Confere $novo $true 'valor ja nao existe' @{ 'Read-RegBruto' = { @{ Existe = $false } } }
    $velho = @{ Tipo = 'Registro'; Caminho = 'HKCU:\Software\PcotimFalso'; Nome = 'v'; Existia = $true; Antigo = -1; TipoAntigo = 'DWord' }
    Confere $velho $false 'gravacao sem efeito: backup mantido' @{ 'Test-Path' = { $true }; 'New-ItemProperty' = {}; 'Read-RegBruto' = { @{ Existe = $true; Valor = 10 } } }
    Confere $velho $true 'valor antigo conferido' @{ 'Test-Path' = { $true }; 'New-ItemProperty' = {}; 'Read-RegBruto' = { @{ Existe = $true; Valor = -1 } } }
    $guid = '381b4222-f694-41f0-9685-ff5bb260df2e'
    Confere @{ Tipo = 'Energia'; Antigo = $guid } $false 'powercfg com erro: backup mantido' @{ 'powercfg' = { $global:LASTEXITCODE = 1 }; 'Get-PlanoAtivo' = { '381b4222-f694-41f0-9685-ff5bb260df2e' } }
    Confere @{ Tipo = 'Energia'; Antigo = $guid } $true 'plano conferido' @{ 'powercfg' = { $global:LASTEXITCODE = 0 }; 'Get-PlanoAtivo' = { '381b4222-f694-41f0-9685-ff5bb260df2e' } }
    Confere @{ Tipo = 'App'; Nome = 'n'; Pacote = 'p' } $false 'app removido que nao voltou nao conta como desfeito' @{ 'Get-AppxPackage' = {} }
    Confere @{ Tipo = 'Inventado' } $false 'tipo desconhecido: backup mantido' @{}

    Write-Host '== Fechar programas (processos falsos)'
    $script:EsperaFechar = 0
    $script:Mortos = 0
    & {
        function Get-Process { param($Name, $ErrorAction) if ($Name -eq 'editor') { $p = [pscustomobject]@{ MainWindowHandle = 1 }; $p | Add-Member -PassThru ScriptMethod CloseMainWindow { $true } } }
        function Stop-Process { $script:Mortos++ }
        $script:Abertos = @(Close-Programa 'editor')
    }
    Assert ($script:Abertos -contains 'editor' -and $script:Mortos -eq 0) 'programa com janela aberta nao e fechado a forca'
    $script:Mortos = 0
    & {
        function Get-Process { param($Name, $ErrorAction)
            $w = if ($Name -eq 'steam') { 1 } else { 0 }
            $p = [pscustomobject]@{ MainWindowHandle = $w }; $p | Add-Member -PassThru ScriptMethod CloseMainWindow { $true } }
        function Stop-Process { $script:Mortos++ }
        $script:Abertos = @(Close-Programa @('steam', 'steamwebhelper'))
    }
    Assert ($script:Abertos -contains 'steamwebhelper' -and $script:Mortos -eq 0) 'janela aberta: o auxiliar do mesmo programa tambem nao e encerrado'
} finally {
    foreach ($v in $antes.Keys) { [Environment]::SetEnvironmentVariable($v, $antes[$v]) }
    # remove juncoes antes, para a faxina nunca atravessar nenhuma
    if (Test-Path -LiteralPath $T) {
        foreach ($n in 'ponto46', 'ponto32') { if (Test-Path -LiteralPath "$T\$n") { cmd.exe /c "rmdir /s /q `"\\?\$T\$n`"" } }
        Get-ChildItem -LiteralPath $T -Recurse -Force -Directory | Where-Object { $_.Attributes -band [IO.FileAttributes]::ReparsePoint } | ForEach-Object { [IO.Directory]::Delete($_.FullName, $false) }
        Remove-Item -LiteralPath $T -Recurse -Force
    }
}
Write-Host "`n$($script:Ok) ok, $($script:Falhou) falharam, $($script:Pulado) pulados"
if ($script:Falhou) { exit 1 }
