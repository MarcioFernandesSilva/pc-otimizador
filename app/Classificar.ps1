# Diz o que e um arquivo/pasta e se pode apagar.
# Nivel: 'Sim' (pode apagar), 'Cuidado' (pode, mas pense antes), 'Não' (bloqueado pelo app).

$script:CacheJogo = @{}
$script:MarcasJogo = 'steam_api64.dll', 'steam_api.dll', 'UnityPlayer.dll', 'GameAssembly.dll', 'EOSSDK-Win64-Shipping.dll', 'bink2w64.dll', 'galaxy64.dll'

function Test-PastaDeJogo($dir) {
    if ($script:CacheJogo.ContainsKey($dir)) { return $script:CacheJogo[$dir] }
    $r = $false
    try {
        foreach ($m in $script:MarcasJogo) { if ([IO.File]::Exists("$dir\$m")) { $r = $true; break } }
        if (-not $r -and [IO.Directory]::Exists("$dir\Engine") -and @([IO.Directory]::GetFiles($dir, '*.exe')).Count -gt 0) { $r = $true }
    } catch {}
    $script:CacheJogo[$dir] = $r
    $r
}
# Procura, subindo a partir do caminho, a pasta mais alta que parece ser a raiz de um jogo
function Find-RaizJogo($caminho, [bool]$EhPasta) {
    $raiz = $null
    $d = if ($EhPasta) { $caminho } else { [IO.Path]::GetDirectoryName($caminho) }
    $n = 0
    while ($d -and $d.Length -gt 3 -and $n -lt 8) {
        if (Test-PastaDeJogo $d) { $raiz = $d }
        $d = [IO.Path]::GetDirectoryName($d); $n++
    }
    $raiz
}

function New-Class($Nivel, $Oque, $Dica) { [pscustomobject]@{ Nivel = $Nivel; Oque = $Oque; Dica = $Dica } }

# "Pode apagar" (Sim) só vale onde ficam dados de programas e do Windows. Fora daí pode ser arquivo seu,
# mesmo que se chame temp, cache, .log ou .old.
function Get-ZonaTemp {
    $chave = "$env:TEMP|$env:LOCALAPPDATA"
    if ($script:ZonaTempChave -ne $chave) { $script:ZonaTemp = (Get-TempSeguro $env:TEMP).Pasta; $script:ZonaTempChave = $chave }
    $script:ZonaTemp
}
function Test-ZonaDeProgramas([string]$c) {
    $pessoais = '(?i)\\(Desktop|Área de Trabalho|Downloads|Documents|Documentos|Pictures|Imagens|Videos|Vídeos|Music|Músicas|OneDrive[^\\]*)(\\|$)'
    foreach ($z in $env:SystemRoot, $env:ProgramData, (Get-ZonaTemp), "$env:SystemDrive\Program Files", "$env:SystemDrive\Program Files (x86)") {
        if ($z -and ($c + '\').StartsWith($z.TrimEnd('\') + '\', [StringComparison]::OrdinalIgnoreCase)) { return $true }
    }
    if ($c -match '(?i)^[A-Za-z]:\\Users\\[^\\]+\\AppData\\') { return $true }
    if ($c -match $pessoais) { return $false }
    return $c -match '(?i)\\(node_modules|steamapps\\(shadercache|downloading|temp))(\\|$)'
}
function Get-Classificacao([string]$Caminho, [bool]$EhPasta) {
    $r = Get-ClassificacaoBase $Caminho $EhPasta
    if ($r.Nivel -eq 'Sim' -and -not (Test-ZonaDeProgramas $Caminho.TrimEnd('\'))) {
        return New-Class 'Cuidado' "Pode ser arquivo seu (parece: $($r.Oque))" 'O nome lembra temporário ou cache, mas está fora das pastas de programas. Confira antes e prefira "Mover para a Lixeira".'
    }
    $r
}

function Get-ClassificacaoBase([string]$Caminho, [bool]$EhPasta) {
    $c = $Caminho.TrimEnd('\')
    $nome = [IO.Path]::GetFileName($c)
    $ext = if ($EhPasta) { '' } else { [IO.Path]::GetExtension($c).ToLower() }
    $win = $env:SystemRoot.TrimEnd('\')
    $up = $env:USERPROFILE

    # ---------- Sistema
    if ($c -match '^[A-Za-z]:$') { return New-Class 'Não' 'Disco inteiro' 'Entre nas pastas para escolher o que apagar.' }
    switch -Regex ($nome) {
        '^pagefile\.sys$' { return New-Class 'Não' 'Memória virtual do Windows (arquivo de paginação)' 'O Windows usa isso quando a RAM enche. Não apague.' }
        '^hiberfil\.sys$' { return New-Class 'Não' 'Arquivo de hibernação' 'Para liberar, use o botão "Desligar hibernação" na Limpeza rápida.' }
        '^swapfile\.sys$' { return New-Class 'Não' 'Arquivo de troca dos apps da Loja' 'Faz parte da memória virtual do Windows.' }
        '^DumpStack\.log' { return New-Class 'Não' 'Registro de travamento do Windows' 'Arquivo do sistema, fica em uso.' }
        '^\$Recycle\.Bin$' { return New-Class 'Não' 'Lixeira' 'Para liberar, esvazie a Lixeira pela Limpeza rápida.' }
        '^System Volume Information$' { return New-Class 'Não' 'Pontos de restauração do Windows' 'Para reduzir, abra "Criar ponto de restauração" > Configurar e diminua o espaço máximo.' }
        '^Recovery$|^\$WinREAgent$|^Boot$|^\$SysReset$' { if ($c -match '^[A-Za-z]:\\[^\\]+$') { return New-Class 'Não' 'Recuperação do Windows' 'Usado para consertar o Windows quando ele não inicia.' } }
    }
    if ($c -ieq $win -or $c -like "$win\*") {
        if ($c -like "$win\Temp*") { return New-Class 'Sim' 'Arquivo temporário do Windows' 'Pode apagar. Também dá pela Limpeza rápida.' }
        if ($c -like "$win\Installer*") { return New-Class 'Não' 'Instaladores guardados pelo Windows' 'O Windows usa para reparar e desinstalar programas. Apagar quebra desinstalações.' }
        if ($c -like "$win\WinSxS*") { return New-Class 'Não' 'Componentes do Windows (WinSxS)' 'Para reduzir, use "Limpeza profunda do Windows (DISM)".' }
        if ($c -like "$win\SoftwareDistribution*") { return New-Class 'Não' 'Atualizações do Windows' 'Para liberar, use a Limpeza rápida ("Downloads antigos do Windows Update").' }
        return New-Class 'Não' 'Arquivo do Windows' 'Faz parte do sistema. Não apague.'
    }

    # ---------- Discos virtuais
    if ($ext -in '.vmdk', '.vdi', '.qcow2', '.qcow', '.qed', '.hdd') {
        if ($c -match '(?i)memu|microvirt') { return New-Class 'Não' 'Disco do emulador Android MEmu (apps e jogos instalados nele)' 'Para liberar, apague a instância que você não usa pelo "MEmu Multi-Instância" ou desinstale o MEmu.' }
        return New-Class 'Não' 'Disco de máquina virtual' 'Apagar perde tudo que está dentro dela. Remova pelo próprio programa de máquina virtual.'
    }
    if ($ext -in '.vhdx', '.vhd', '.avhdx', '.avhd') {
        if ($c -match '(?i)docker') { return New-Class 'Não' 'Disco virtual do Docker (todas as imagens, containers e volumes, incluindo bancos de dados)' 'Apagar isso perde tudo do Docker. Para liberar espaço sem perder nada, use "Compactar discos virtuais" no card Docker e Linux, mais acima.' }
        if ($nome -ieq 'ext4.vhdx') { return New-Class 'Não' 'Disco do Linux (WSL), com todos os arquivos da distribuição' 'Para liberar espaço sem perder nada, use "Compactar discos virtuais" no card Docker e Linux, mais acima.' }
        return New-Class 'Não' 'Disco virtual (máquina virtual)' 'Apagar perde tudo que está dentro dele.'
    }

    # ---------- Jogos de launcher
    $launchers = @(
        @{ Re = '(?i)\\steamapps\\common\\([^\\]+)'; L = 'Steam' }
        @{ Re = '(?i)\\Riot Games\\([^\\]+)'; L = 'Riot Client' }
        @{ Re = '(?i)\\Epic Games\\([^\\]+)'; L = 'Epic Games' }
        @{ Re = '(?i)\\EA Games\\([^\\]+)'; L = 'EA app' }
        @{ Re = '(?i)\\XboxGames\\([^\\]+)'; L = 'app Xbox' }
    )
    foreach ($l in $launchers) {
        if ($c -match $l.Re) {
            $jogo = $matches[1]
            if ($c -match "$($l.Re)$") { return New-Class 'Não' "Jogo instalado pela $($l.L): $jogo" "Para remover, desinstale pela $($l.L). Apagando a pasta, o launcher continua achando que o jogo está instalado." }
            return New-Class 'Não' "Parte do jogo $jogo ($($l.L))" "Apagar só este item quebra o jogo. Para tirar o jogo, desinstale pela $($l.L)."
        }
    }
    if ($c -match '(?i)\\steamapps\\(shadercache|downloading|temp)(\\|$)') { return New-Class 'Sim' 'Cache ou download temporário da Steam' 'Pode apagar com a Steam fechada.' }
    if ($c -match '(?i)\\steamapps\\workshop') { return New-Class 'Cuidado' 'Mods da Oficina da Steam' 'A Steam baixa de novo os mods em que você está inscrito.' }

    # ---------- Outros jogos (pastas fora de launcher, ex.: D:\Jogos)
    $raiz = Find-RaizJogo $c $EhPasta
    if (-not $raiz -and $EhPasta) {
        try { foreach ($sub in [IO.Directory]::GetDirectories($c)) { if (Test-PastaDeJogo $sub) { return New-Class 'Cuidado' "Pasta com o jogo $([IO.Path]::GetFileName($sub))" 'Se você não joga mais, pode apagar a pasta inteira. Salvamentos costumam ficar em Documentos ou AppData, não aqui.' } } } catch {}
    }
    if ($raiz) {
        $jogo = [IO.Path]::GetFileName($raiz)
        if ($c -ieq $raiz) { return New-Class 'Cuidado' "Jogo inteiro: $jogo" 'Se você não joga mais, pode apagar a pasta inteira. Salvamentos costumam ficar em Documentos ou AppData, não aqui.' }
        return New-Class 'Não' "Parte do jogo $jogo" 'Apagar só este item quebra o jogo. Para tirar o jogo, apague a pasta inteira dele (ou desinstale).'
    }

    # ---------- Programas instalados
    if ($c -match '(?i)^[A-Za-z]:\\Program Files( \(x86\))?\\WindowsApps') { return New-Class 'Não' 'Apps da Microsoft Store' 'Desinstale pelo menu Iniciar ou em Configurações > Aplicativos.' }
    if ($c -match '(?i)^[A-Za-z]:\\Program Files( \(x86\))?$') { return New-Class 'Não' 'Pasta de programas instalados' 'Desinstale os programas em Configurações > Aplicativos.' }
    if ($c -match '(?i)^[A-Za-z]:\\Program Files( \(x86\))?\\([^\\]+)') {
        $prog = $matches[2]
        if ($c -match '(?i)\\(GoogleUpdater\\crx_cache|Package Cache)(\\|$)') { return New-Class 'Sim' "Cache de instalação de $prog" 'Pode apagar. É baixado de novo se precisar.' }
        return New-Class 'Não' "Programa instalado: $prog" 'Para remover, desinstale em Configurações > Aplicativos. Apagar arquivos soltos quebra o programa.'
    }
    if ($c -ieq $env:ProgramData.TrimEnd('\')) { return New-Class 'Não' 'Dados de programas (ProgramData)' 'Entre na pasta para ver o que é cada coisa.' }
    if ($c -like "$env:ProgramData\Package Cache*") { return New-Class 'Cuidado' 'Instaladores guardados por programas (Package Cache)' 'Alguns programas precisam disso para atualizar ou desinstalar.' }

    # ---------- Caches e temporarios conhecidos
    if ($c -match '(?i)\\(Temp|tmp)(\\|$)') { return New-Class 'Sim' 'Arquivo temporário' 'Pode apagar. Também dá pela Limpeza rápida.' }
    if ($c -match '(?i)\\(Cache|Caches|Code Cache|GPUCache|cache2|CachedData|crx_cache|npm-cache|ShaderCache|GrShaderCache|D3DSCache|DXCache|GLCache|webcache[^\\]*|httpcache)(\\|$)') { return New-Class 'Sim' 'Cache de programa' 'Pode apagar com o programa fechado: ele baixa de novo o que precisar. Para navegadores, prefira a página "Navegadores e programas".' }
    if ($c -match '(?i)\\OptGuideOnDeviceModel(\\|$)') { return New-Class 'Sim' 'Modelo de IA local do Chrome (Gemini Nano)' 'Pode apagar. Use a página "Navegadores e programas" e o ajuste que impede baixar de novo.' }
    if ($c -match '(?i)\\node_modules(\\|$)') { return New-Class 'Sim' 'Dependências de um projeto (node_modules)' 'Pode apagar: voltam com "npm install" dentro do projeto.' }
    if ($c -match '(?i)\\\.git(\\|$)') { return New-Class 'Não' 'Histórico do Git de um projeto' 'Apagar perde todo o histórico de versões do projeto.' }
    if ($c -match '(?i)\\Cursor\\snapshots(\\|$)') { return New-Class 'Cuidado' 'Cópias de segurança do editor Cursor' 'Servem para voltar o código a versões antigas. Se não precisa disso, pode apagar com o Cursor fechado.' }
    if ($c -match '(?i)\\CapCut\\Apps\\\d') { return New-Class 'Cuidado' 'Versão do CapCut' 'Versões antigas podem ser apagadas pela página "Navegadores e programas" (ela mantém a mais nova).' }
    if ($c -match '(?i)\\Medal(\\|$)') { return New-Class 'Cuidado' 'Clipes gravados pelo Medal' 'São seus vídeos. Apague só os que não quer mais.' }
    if ($c -match '(?i)\\(Crash ?Reports|CrashDumps|Crashpad|minidumps?)(\\|$)' -or $ext -in '.dmp', '.mdmp') { return New-Class 'Sim' 'Relatório de travamento' 'Pode apagar.' }
    if ($ext -in '.log', '.tmp', '.old', '.etl') { return New-Class 'Sim' 'Log ou arquivo temporário' 'Pode apagar (se estiver em uso, é pulado).' }

    # ---------- Pastas do usuario
    if ($c -ieq $up) { return New-Class 'Não' 'Sua pasta de usuário' 'Entre nela para escolher o que apagar.' }
    if ($c -match '(?i)\\AppData\\(Local\\(Docker|Packages|wsl|Google|Mozilla|Microsoft)|Roaming\\(Mozilla|Microsoft))$') { return New-Class 'Não' 'Pasta com dados importantes (Docker, WSL, apps ou navegadores)' 'Entre na pasta e escolha itens específicos.' }
    if ($c -match '(?i)\\AppData$') { return New-Class 'Não' 'Dados de todos os seus programas (AppData)' 'Entre na pasta para ver o que é cada coisa.' }
    if ($c -match '(?i)\\AppData\\(Local|Roaming|LocalLow)$') { return New-Class 'Não' "Dados dos programas ($($matches[1]))" 'Entre na pasta para ver o que é cada coisa.' }
    if ($c -match '(?i)\\AppData\\Local\\Packages\\([^\\]+)') { return New-Class 'Cuidado' "Dados do app da Loja: $($matches[1] -replace '_[a-z0-9]{13}$', '')" 'Apagar zera o app (login e configurações). Prefira desinstalar o app.' }
    if ($c -match '(?i)\\AppData\\(Local|Roaming|LocalLow)\\([^\\]+)') { return New-Class 'Cuidado' "Dados e configurações do programa $($matches[2])" 'Apagar pode tirar seu login e suas configurações desse programa. Se for programa já desinstalado, pode apagar.' }
    if ($c -match '(?i)\\(Downloads)(\\|$)') {
        if ($ext -in '.exe', '.msi', '.iso', '.zip', '.rar', '.7z') { return New-Class 'Cuidado' 'Instalador ou arquivo compactado baixado' 'Se você já instalou ou extraiu, normalmente pode apagar.' }
        return New-Class 'Cuidado' 'Arquivo que você baixou' 'Veja se ainda precisa dele.'
    }
    if ($c -match '(?i)\\(Desktop|Documents|Documentos|Pictures|Imagens|Videos|Vídeos|Music|Músicas|OneDrive)(\\|$)') { return New-Class 'Cuidado' 'Arquivo pessoal seu' 'Só apague se tiver certeza. Prefira "Mover para a Lixeira".' }

    if ($ext -in '.iso', '.zip', '.rar', '.7z') { return New-Class 'Cuidado' 'Arquivo compactado ou imagem de disco' 'Se você já usou o conteúdo, normalmente pode apagar.' }
    if ($ext -in '.mp4', '.mkv', '.mov', '.avi') { return New-Class 'Cuidado' 'Vídeo' 'Só apague se não precisar mais.' }
    New-Class 'Cuidado' 'Não identificado' 'O app não sabe o que é. Só apague se você reconhecer.'
}

# ============================================================ Discos virtuais (Docker / WSL)
function Get-DiscosVirtuais {
    $lista = New-Object System.Collections.Generic.List[object]
    Get-ChildItem 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Lxss' -ErrorAction SilentlyContinue | ForEach-Object {
        $p = Get-ItemProperty $_.PSPath
        $base = "$($p.BasePath)" -replace '^\\\\\?\\', ''
        $vhd = Join-Path $base $(if ($p.VhdFileName) { $p.VhdFileName } else { 'ext4.vhdx' })
        if (Test-Path -LiteralPath $vhd) { $lista.Add([pscustomobject]@{ Nome = "Linux (WSL): $($p.DistributionName)"; Caminho = $vhd }) }
    }
    $dirs = @("$env:LOCALAPPDATA\Docker\wsl\disk", "$env:LOCALAPPDATA\Docker\wsl\data")
    try { $s = Get-Content -Raw "$env:APPDATA\Docker\settings-store.json" | ConvertFrom-Json; if ($s.CustomWslDistroDir) { $dirs += Join-Path $s.CustomWslDistroDir 'disk' } } catch {}
    foreach ($d in $dirs) {
        foreach ($f in Get-ChildItem -LiteralPath $d -Filter *.vhdx -ErrorAction SilentlyContinue) {
            if (-not ($lista | Where-Object { $_.Caminho -ieq $f.FullName })) { $lista.Add([pscustomobject]@{ Nome = 'Docker: imagens, containers e volumes'; Caminho = $f.FullName }) }
        }
    }
    foreach ($v in $lista) { $v | Add-Member Tamanho (Get-Item -LiteralPath $v.Caminho -Force).Length }
    $lista | Where-Object { $_.Tamanho -gt 200MB }
}
function Invoke-CompactarDiscos($Caminhos) {
    $saida = New-Object System.Collections.Generic.List[string]
    # 1) Fecha o Docker Desktop do jeito certo (fechar a forca deixava o disco preso no Windows)
    if (Get-Process 'Docker Desktop', 'com.docker.backend' -ErrorAction SilentlyContinue) {
        if (Get-Command docker -ErrorAction SilentlyContinue) { & docker desktop stop 2>&1 | Out-Null }
        Get-Process 'Docker Desktop' -ErrorAction SilentlyContinue | ForEach-Object { [void]$_.CloseMainWindow() }
        $limite = (Get-Date).AddSeconds(60)
        while ((Get-Date) -lt $limite -and (Get-Process 'com.docker.backend' -ErrorAction SilentlyContinue)) { Start-Sleep 2 }
        if (Get-Process 'com.docker.backend' -ErrorAction SilentlyContinue) { $saida.Add('O Docker Desktop não fechou sozinho. Feche-o pelo ícone perto do relógio (Quit Docker Desktop) e tente de novo.'); return $saida }
    }
    # 2) Desliga o WSL e solta discos que tenham ficado presos
    & wsl.exe --shutdown 2>&1 | Out-Null
    & wsl.exe --unmount 2>&1 | Out-Null
    Start-Sleep 3
    foreach ($c in $Caminhos) {
        try { if ((Get-DiskImage -ImagePath $c -ErrorAction Stop).Attached) { Dismount-DiskImage -ImagePath $c -ErrorAction Stop | Out-Null; $saida.Add("Soltei $([IO.Path]::GetFileName($c)), que estava preso no Windows.") } } catch {}
    }
    foreach ($c in $Caminhos) {
        $antes = (Get-Item -LiteralPath $c -Force).Length
        $script = Join-Path $env:TEMP 'pcotim-compactar.txt'
        @("select vdisk file=`"$c`"", 'attach vdisk readonly', 'compact vdisk', 'detach vdisk') | Set-Content -LiteralPath $script -Encoding ASCII
        $o = & diskpart.exe /s $script 2>&1
        Remove-Item -LiteralPath $script -Force -ErrorAction SilentlyContinue
        # garante que nunca fica anexado depois (mesmo se a compactacao der erro no meio)
        try { if ((Get-DiskImage -ImagePath $c -ErrorAction Stop).Attached) { Dismount-DiskImage -ImagePath $c -ErrorAction SilentlyContinue | Out-Null } } catch {}
        $depois = (Get-Item -LiteralPath $c -Force).Length
        if ($LASTEXITCODE -ne 0) { $saida.Add("FALHOU em $c : $((@($o) | Select-Object -Last 3) -join ' ')") }
        $curto = [IO.Path]::GetFileName([IO.Path]::GetDirectoryName($c)) + '\' + [IO.Path]::GetFileName($c)
        $saida.Add(("{0}: {1} -> {2} (liberou {3})" -f $curto, [Disco]::Fmt($antes), [Disco]::Fmt($depois), [Disco]::Fmt([math]::Max([long]0, [long]($antes - $depois)))))
    }
    $saida
}
