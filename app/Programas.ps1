# Navegadores e programas: limpeza seletiva (cache x dados de sites) e ajustes de RAM.
# Carregado junto com o Motor.ps1.

function Resolve-Caminhos([string[]]$Lista) {
    foreach ($p in $Lista) {
        if (-not $p) { continue }
        if ($p -match '[\*\?]') { Get-Item -Path $p -Force -ErrorAction SilentlyContinue | Where-Object PSIsContainer | ForEach-Object FullName }
        elseif (Test-Path -LiteralPath $p) { $p }
    }
}
function New-ItemProg($Programa, $Processos, $Nome, $Limpar, $Apagar, [bool]$Marcado, $Aviso, [bool]$Site = $false, $Desc = $null) {
    $l = @(Resolve-Caminhos $Limpar); $a = @(Resolve-Caminhos $Apagar)
    if (-not $l -and -not $a) { return }
    [pscustomobject]@{ Id = "$Programa|$Nome|$($a -join ';')"; Programa = $Programa; Processos = @($Processos); Nome = $Nome; Limpar = $l; Apagar = $a; Marcado = $Marcado; Aviso = $Aviso; Site = $Site; Desc = $Desc }
}

function Get-PerfisFirefox {
    $ini = "$env:APPDATA\Mozilla\Firefox\profiles.ini"
    if (-not (Test-Path $ini)) { return }
    Get-Content $ini | Where-Object { $_ -match '^Path=(.+)$' } | ForEach-Object {
        $rel = $matches[1].Trim()
        $p = if ($rel -match '^[A-Za-z]:') { $rel } else { Join-Path "$env:APPDATA\Mozilla\Firefox" ($rel -replace '/', '\') }
        if (Test-Path (Join-Path $p 'prefs.js')) { $p }
    } | Select-Object -Unique
}
function Get-NomeSiteFirefox($pasta) {
    $n = $pasta -replace '\^.*$', ''
    $n = $n -replace '^(https?|file)\+\+\+', '' -replace '\+(\d+)$', ':$1'
    if ($pasta -match '\^userContextId') { $n += ' (container)' }
    $n
}
$script:AvisoSite = [ordered]@{
    'whatsapp'             = 'O WhatsApp Web desconecta: vai precisar escanear o QR Code de novo e as conversas baixam outra vez do celular.'
    'mail\.google'         = 'O Gmail apaga a cópia offline dos emails. Você continua logado.'
    'discord'              = 'Pode precisar entrar no Discord pelo navegador de novo.'
    'teams|slack|telegram' = 'Pode precisar entrar de novo nesse site.'
}
function Get-AvisoSite($nome) { foreach ($k in $script:AvisoSite.Keys) { if ($nome -match $k) { return $script:AvisoSite[$k] } }; $null }

$script:Navegadores = @(
    @{ Curto = 'Chrome'; UD = "$env:LOCALAPPDATA\Google\Chrome\User Data"; Proc = 'chrome' }
    @{ Curto = 'Edge'; UD = "$env:LOCALAPPDATA\Microsoft\Edge\User Data"; Proc = 'msedge' }
    @{ Curto = 'Brave'; UD = "$env:LOCALAPPDATA\BraveSoftware\Brave-Browser\User Data"; Proc = 'brave' }
    @{ Curto = 'Vivaldi'; UD = "$env:LOCALAPPDATA\Vivaldi\User Data"; Proc = 'vivaldi' }
)

# Pastas de versao (ex.: app-1.0.9270, 9.7.1.4203): devolve todas menos a mais nova
function Get-VersoesAntigas($Pasta, $Filtro) {
    $dirs = @(Get-ChildItem -LiteralPath $Pasta -Directory -ErrorAction SilentlyContinue | Where-Object { $_.Name -match $Filtro })
    if ($dirs.Count -lt 2) { return }
    $ord = @($dirs | Sort-Object { $v = [version]'0.0'; [void][version]::TryParse((($_.Name -replace '^[^\d]*', '') -replace '[^\d\.].*$', ''), [ref]$v); $v })
    $ord | Select-Object -First ($ord.Count - 1) | ForEach-Object FullName
}

function Get-LimpezaProgramas {
    $la = $env:LOCALAPPDATA; $ra = $env:APPDATA
    $seguro = 'Não desloga de nada: o programa só baixa de novo o que precisar.'

    # ---------- Firefox
    $perfis = @(Get-PerfisFirefox)
    foreach ($r in $perfis) {
        $l = $r.Replace($ra, $la)
        $prog = if ($perfis.Count -gt 1) { "Firefox (perfil $((Split-Path $r -Leaf) -replace '^[^\.]+\.', ''))" } else { 'Firefox' }
        New-ItemProg $prog 'firefox' 'Cache de páginas (imagens, vídeos e scripts)' @("$l\cache2") $null $true $null -Desc $seguro
        New-ItemProg $prog 'firefox' 'Caches de inicialização, miniaturas e shaders' @("$l\startupCache", "$l\thumbnails", "$l\jumpListCache", "$l\shader-cache", "$r\startupCache") $null $true $null -Desc $seguro
        New-ItemProg $prog 'firefox' 'Armazenamento temporário de sites' @("$r\storage\temporary") $null $true $null -Desc $seguro
        New-ItemProg $prog 'firefox' 'Relatórios de travamento e telemetria' @("$r\crashes", "$r\minidumps", "$r\datareporting\archived", "$r\saved-telemetry-pings", "$ra\Mozilla\Firefox\Crash Reports") $null $true $null -Desc $seguro
        foreach ($s in Get-ChildItem -LiteralPath "$r\storage\default" -Directory -ErrorAction SilentlyContinue) {
            if ($s.Name -notmatch '^https?\+\+\+') { continue }   # dados de extensoes ficam de fora
            $nome = Get-NomeSiteFirefox $s.Name
            New-ItemProg $prog 'firefox' $nome $null @($s.FullName) $false (Get-AvisoSite $nome) $true
        }
    }

    # ---------- Chrome, Edge, Brave, Vivaldi
    foreach ($nv in $script:Navegadores) {
        if (-not (Test-Path $nv.UD)) { continue }
        $nomes = @{}
        try { $ls = Get-Content -Raw -LiteralPath "$($nv.UD)\Local State" | ConvertFrom-Json; foreach ($p in $ls.profile.info_cache.PSObject.Properties) { $nomes[$p.Name] = $p.Value.name } } catch {}
        $geral = "$($nv.Curto) (geral)"
        New-ItemProg $geral $nv.Proc 'Caches gerais do navegador' @("$($nv.UD)\ShaderCache", "$($nv.UD)\GrShaderCache", "$($nv.UD)\GraphiteDawnCache", "$($nv.UD)\GPUPersistentCache", "$($nv.UD)\component_crx_cache") $null $true $null -Desc $seguro
        New-ItemProg $geral $nv.Proc 'Relatórios de travamento' @("$($nv.UD)\Crashpad\reports") $null $true $null -Desc $seguro
        New-ItemProg $geral $nv.Proc 'Cópias de perfil antigas (Snapshots)' @("$($nv.UD)\Snapshots") $null $true $null -Desc 'Cópias de segurança que o navegador guarda depois de cada atualização.'
        New-ItemProg $geral $nv.Proc 'Modelo de IA que roda no PC (Gemini Nano)' @("$($nv.UD)\OptGuideOnDeviceModel") $null $false 'O navegador baixa de novo se os recursos de IA estiverem ligados. Para impedir, ligue o ajuste "não baixar o modelo de IA" no fim desta página.' -Desc 'Usado só por recursos como "Me ajude a escrever".'
        $perfisCh = Get-ChildItem -LiteralPath $nv.UD -Directory | Where-Object { ($_.Name -eq 'Default' -or $_.Name -like 'Profile *') -and (Test-Path -LiteralPath (Join-Path $_.FullName 'Preferences')) }
        foreach ($p in $perfisCh) {
            $pn = if ($nomes[$p.Name]) { $nomes[$p.Name] } else { $p.Name }
            $prog = "$($nv.Curto) · perfil $pn"; $d = $p.FullName
            New-ItemProg $prog $nv.Proc 'Cache de páginas e de código' @("$d\Cache", "$d\Code Cache", "$d\GPUCache", "$d\DawnWebGPUCache", "$d\DawnGraphiteCache", "$d\DawnCache") $null $true $null -Desc $seguro
            New-ItemProg $prog $nv.Proc 'Cache de apps de sites (Service Workers)' @("$d\Service Worker\CacheStorage", "$d\Service Worker\ScriptCache") $null $true $null -Desc 'Sites como YouTube e Instagram baixam de novo os arquivos deles. Você continua logado.'
            New-ItemProg $prog $nv.Proc 'Armazenamento de sites (WebStorage)' @("$d\WebStorage") $null $false 'Pode desconectar alguns sites e apagar dados que eles guardam offline.'
            foreach ($s in Get-ChildItem -LiteralPath "$d\IndexedDB" -Directory -ErrorAction SilentlyContinue) {
                if ($s.Name -notmatch '^https?_(.+)_\d+\.indexeddb\.leveldb$') { continue }
                $nome = $matches[1]
                $blob = $s.FullName -replace '\.leveldb$', '.blob'
                New-ItemProg $prog $nv.Proc $nome $null @($s.FullName, $blob) $false (Get-AvisoSite $nome) $true
            }
        }
    }

    # ---------- Outros programas
    New-ItemProg 'Discord' 'Discord' 'Cache do Discord' @("$ra\discord\Cache", "$ra\discord\Code Cache", "$ra\discord\GPUCache") $null $true $null -Desc $seguro
    New-ItemProg 'Discord' 'Discord' 'Versões antigas do Discord' $null @(Get-VersoesAntigas "$la\Discord" '^app-\d') $true $null -Desc 'Sobram depois de cada atualização. A versão atual fica.'
    New-ItemProg 'CapCut' 'CapCut' 'Versões antigas do CapCut' $null @(Get-VersoesAntigas "$la\CapCut\Apps" '^\d+\.\d+') $true $null -Desc 'Sobram depois de cada atualização. A versão mais nova fica.'
    New-ItemProg 'CapCut' 'CapCut' 'Cache do CapCut' @("$la\CapCut\User Data\Cache") $null $true $null -Desc 'Prévias e arquivos temporários. Seus projetos não são afetados.'
    $steam = (Get-ItemProperty 'HKCU:\Software\Valve\Steam' -ErrorAction SilentlyContinue).SteamPath
    if ($steam) {
        $steam = $steam -replace '/', '\'
        New-ItemProg 'Steam' @('steam', 'steamwebhelper') 'Cache da loja, logs e relatórios de erro' @("$steam\appcache\httpcache", "$steam\logs", "$steam\dumps") $null $true $null -Desc $seguro
        New-ItemProg 'Steam' @('steam', 'steamwebhelper') 'Cache de shaders dos jogos' @("$steam\steamapps\shadercache") $null $false 'Os jogos podem travar um pouco na primeira partida enquanto recriam os shaders.'
    }
    New-ItemProg 'Epic Games' @('EpicGamesLauncher', 'EpicWebHelper') 'Cache da loja e logs' @("$la\EpicGamesLauncher\Saved\webcache*", "$la\EpicGamesLauncher\Saved\Logs") $null $true $null -Desc $seguro
    New-ItemProg 'Riot Client' $null 'Logs do Riot Client' @("$la\Riot Games\Riot Client\Logs") $null $true $null -Desc $seguro
    New-ItemProg 'Roblox' 'RobloxPlayerBeta' 'Logs do Roblox' @("$la\Roblox\logs") $null $true $null -Desc $seguro
    New-ItemProg 'Spotify' 'Spotify' 'Cache do Spotify' @("$la\Spotify\Data") $null $false 'Músicas baixadas para ouvir offline podem ser apagadas.'
    New-ItemProg 'VS Code' 'Code' 'Caches e logs do VS Code' @("$ra\Code\Cache", "$ra\Code\CachedData", "$ra\Code\Code Cache", "$ra\Code\GPUCache", "$ra\Code\logs", "$ra\Code\CachedExtensionVSIXs") $null $true $null -Desc $seguro
    $dev = 'São baixados de novo na próxima vez que você instalar pacotes num projeto.'
    New-ItemProg 'Ferramentas de programação' $null 'Cache do npm' @("$la\npm-cache") $null $false $dev
    New-ItemProg 'Ferramentas de programação' $null 'Cache do pip e do uv (Python)' @("$la\pip\Cache", "$la\uv\cache") $null $false $dev
    New-ItemProg 'Ferramentas de programação' $null 'Cache do Yarn e do Composer' @("$la\Yarn\Cache", "$la\Composer") $null $false $dev
}
function Measure-ItemProg($it) {
    $t = 0L; foreach ($p in @($it.Limpar) + @($it.Apagar)) { if ($p) { $t += [Disco]::TamanhoPasta($p) } }; $t
}
function Invoke-ItemProg($it) {
    $t = 0L
    foreach ($p in $it.Limpar) { if ($p) { $t += [Disco]::LimparConteudo($p) } }
    foreach ($p in $it.Apagar) {
        if (-not $p -or -not (Test-Path -LiteralPath $p)) { continue }
        $t += [Disco]::LimparConteudo($p)
        try { [IO.Directory]::Delete($p, $false) } catch {}   # nunca recursivo
    }
    $t
}
function Test-ProgramaAberto($Processos) { [bool](@($Processos) | Where-Object { $_ } | ForEach-Object { Get-Process -Name $_ -ErrorAction SilentlyContinue }) }
function Close-Programa($Processos) {
    $ps = @(@($Processos) | Where-Object { $_ } | ForEach-Object { Get-Process -Name $_ -ErrorAction SilentlyContinue })
    foreach ($p in $ps) { if ($p.MainWindowHandle -ne 0) { [void]$p.CloseMainWindow() } }   # fecha "educadamente": as abas voltam ao reabrir
    $limite = (Get-Date).AddSeconds($script:EsperaFechar)
    while ((Get-Date) -lt $limite -and (Test-ProgramaAberto $Processos)) { Start-Sleep -Milliseconds 400 }
    # Devolve o que continuou aberto. Quem ainda tem janela (ex.: perguntando "salvar?") não é fechado à força.
    $comJanela = @(@($Processos) | Where-Object { $_ } | Where-Object { @(Get-Process -Name $_ -ErrorAction SilentlyContinue | Where-Object { $_.MainWindowHandle -ne 0 }) })
    # Processos do mesmo programa vao juntos: com a janela da Steam aberta, o auxiliar dela tambem nao e encerrado
    foreach ($f in $script:Familias) { if (@($f | Where-Object { $comJanela -contains $_ })) { $comJanela += $f } }
    foreach ($n in @($Processos) | Where-Object { $_ } | Select-Object -Unique) {
        $vivos = @(Get-Process -Name $n -ErrorAction SilentlyContinue)
        if (-not $vivos) { continue }
        if ($comJanela -contains $n) { $n; continue }
        $vivos | Stop-Process -Force -ErrorAction SilentlyContinue   # só sobrou processo de fundo
        Start-Sleep -Milliseconds 300
        if (Get-Process -Name $n -ErrorAction SilentlyContinue) { $n }
    }
}
$script:EsperaFechar = 10
$script:Familias = @(@('steam', 'steamwebhelper'), @('EpicGamesLauncher', 'EpicWebHelper'))

# ---------- Preferencias do Firefox (user.js), com backup
function Format-PrefFirefox($v) { if ($v -is [bool]) { if ($v) { 'true' } else { 'false' } } elseif ($v -is [string]) { "`"$v`"" } else { "$v" } }
function Test-LinhaPref($linha, $nomes) { foreach ($n in $nomes) { if ($linha -like "user_pref(`"$n`",*") { return $true } }; $false }
function Remove-PrefsFirefox($Perfil, $Nomes) {
    $pj = Join-Path $Perfil 'prefs.js'
    if (-not (Test-Path -LiteralPath $pj)) { return }
    $linhas = @([IO.File]::ReadAllLines($pj) | Where-Object { -not (Test-LinhaPref $_ $Nomes) })
    [IO.File]::WriteAllLines($pj, [string[]]$linhas)
}
function Get-LinhasPref($Arquivo, $Nomes) {
    if (-not (Test-Path -LiteralPath $Arquivo)) { return }
    [IO.File]::ReadAllLines($Arquivo) | Where-Object { Test-LinhaPref $_ $Nomes }
}
function Add-PrefsFirefox($Perfil, $Linhas) {
    if (-not @($Linhas).Count) { return }
    $pj = Join-Path $Perfil 'prefs.js'
    $todas = @(if (Test-Path -LiteralPath $pj) { [IO.File]::ReadAllLines($pj) }) + @($Linhas)
    [IO.File]::WriteAllLines($pj, [string[]]$todas)
}
# O registro mais novo feito quando o app ainda nao tinha mexido nestas preferencias (o valor da pessoa)
function Find-OriginalFirefox($Perfil, $Nomes) {
    foreach ($d in Get-ChildItem -LiteralPath (Get-PastaBackups) -Directory -ErrorAction SilentlyContinue | Sort-Object Name -Descending) {
        foreach ($f in Get-ChildItem -LiteralPath $d.FullName -Filter 'mudancas*.json' -ErrorAction SilentlyContinue) {
            $j = Get-Content -Raw -LiteralPath $f.FullName | ConvertFrom-Json
            foreach ($m in @($j.Itens | ForEach-Object { $_ })) {
                if ($m.Tipo -ne 'FirefoxPref' -or $m.Perfil -ne $Perfil -or (@($m.Nomes) -join ',') -ne (@($Nomes) -join ',')) { continue }
                $uj = if ($m.UserJsExistia) { [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($m.UserJs)) -split "`r?`n" } else { @() }
                $nossas = @($uj | Where-Object { (Test-LinhaPref $_ $Nomes) -and $_ -match 'PC Otimizador' })
                if (-not $nossas) { return @{ UserJs = @($uj | Where-Object { Test-LinhaPref $_ $Nomes }); Prefs = @($m.PrefsAntes | Where-Object { $_ }) } }
            }
        }
    }
}
function Test-PrefsFirefox($Prefs) {
    $perfis = @(Get-PerfisFirefox); if (-not $perfis) { return $false }
    foreach ($p in $perfis) {
        $uj = Join-Path $p 'user.js'; if (-not (Test-Path -LiteralPath $uj)) { return $false }
        $c = [IO.File]::ReadAllText($uj)
        foreach ($k in $Prefs.Keys) { if (-not $c.Contains("user_pref(`"$k`", $(Format-PrefFirefox $Prefs[$k]));")) { return $false } }
    }
    $true
}
function Set-PrefsFirefox($Prefs, [bool]$Ligar) {
    if (-not $Ligar -and (Get-Process firefox -ErrorAction SilentlyContinue)) { throw 'Feche o Firefox antes de desfazer este ajuste.' }
    $nomes = @($Prefs.Keys)
    foreach ($p in Get-PerfisFirefox) {
        $uj = Join-Path $p 'user.js'; $existia = Test-Path -LiteralPath $uj
        $original = if (-not $Ligar) { Find-OriginalFirefox $p $nomes }   # antes de anotar esta mudanca
        Add-Jornal @{ Tipo = 'FirefoxPref'; Perfil = $p; Nomes = $nomes; PrefsAntes = [string[]]@(Get-LinhasPref (Join-Path $p 'prefs.js') $nomes); UserJsExistia = $existia; UserJs = $(if ($existia) { [Convert]::ToBase64String([IO.File]::ReadAllBytes($uj)) } else { $null }) }
        $linhas = @(if ($existia) { [IO.File]::ReadAllLines($uj) | Where-Object { -not (Test-LinhaPref $_ $nomes) } })
        if ($Ligar) { foreach ($k in $nomes) { $linhas += "user_pref(`"$k`", $(Format-PrefFirefox $Prefs[$k])); // PC Otimizador" } }
        else {
            Remove-PrefsFirefox $p $nomes
            if ($original) { Add-PrefsFirefox $p $original.Prefs; $linhas += @($original.UserJs) }
        }
        if ($linhas.Count) { [IO.File]::WriteAllLines($uj, [string[]]$linhas) } elseif ($existia) { Remove-Item -LiteralPath $uj -Force }
    }
}

# ---------- Ajustes de RAM/disco dos navegadores
$ffExe = @("$env:ProgramFiles\Mozilla Firefox\firefox.exe", "${env:ProgramFiles(x86)}\Mozilla Firefox\firefox.exe")
$chExe = @("$env:ProgramFiles\Google\Chrome\Application\chrome.exe", "${env:ProgramFiles(x86)}\Google\Chrome\Application\chrome.exe", "$env:LOCALAPPDATA\Google\Chrome\Application\chrome.exe")
$edExe = @("${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe", "$env:ProgramFiles\Microsoft\Edge\Application\msedge.exe")
$brExe = @("$env:ProgramFiles\BraveSoftware\Brave-Browser\Application\brave.exe", "$env:LOCALAPPDATA\BraveSoftware\Brave-Browser\Application\brave.exe")
$PolCh = 'HKLM:\SOFTWARE\Policies\Google\Chrome'; $PolEd = 'HKLM:\SOFTWARE\Policies\Microsoft\Edge'; $PolBr = 'HKLM:\SOFTWARE\Policies\BraveSoftware\Brave'
$AvisoPol = 'O navegador passa a mostrar "Gerenciado pela sua organização". Isso só quer dizer que o ajuste foi feito por política; ninguém está controlando nada.'
$PrefFfProc = [ordered]@{ 'dom.ipc.processCount' = 4 }
$PrefFfCache = [ordered]@{ 'browser.cache.disk.smart_size.enabled' = $false; 'browser.cache.disk.capacity' = 524288 }

$script:Catalogo += @(
    @{ Id = 'ff_proc'; Grupo = 'Navegadores'; Requer = $ffExe; Nome = 'Firefox: usar menos processos (pode gastar menos RAM)'
       Desc = 'Reduz de 8 para 4 os processos que o Firefox usa para as abas. Com muitas abas abertas, pode gastar menos RAM. Vale ao reabrir o Firefox.'
       Get = { Test-PrefsFirefox $PrefFfProc }; On = { Set-PrefsFirefox $PrefFfProc $true }; Off = { Set-PrefsFirefox $PrefFfProc $false } }
    @{ Id = 'ff_cache'; Grupo = 'Navegadores'; Requer = $ffExe; Nome = 'Firefox: limitar o cache em disco a 512 MB'
       Desc = 'Hoje o Firefox decide sozinho e chega a passar de 1 GB. Com o limite, o cache nunca passa de 512 MB. Vale ao reabrir o Firefox.'
       Get = { Test-PrefsFirefox $PrefFfCache }; On = { Set-PrefsFirefox $PrefFfCache $true }; Off = { Set-PrefsFirefox $PrefFfCache $false } }
    @{ Id = 'ch_mem'; Grupo = 'Navegadores'; Requer = $chExe; Nome = 'Chrome: Economia de memória ligada'; Desc = 'Abas que você não usa há um tempo liberam a RAM e recarregam quando você volta nelas.'; Aviso = $AvisoPol
       Reg = @((RegV $PolCh 'HighEfficiencyModeEnabled' 1 $null)) }
    @{ Id = 'ch_bg'; Grupo = 'Navegadores'; Requer = $chExe; Nome = 'Chrome: não continuar rodando depois de fechado'; Desc = 'Por padrão o Chrome pode ficar aberto escondido (ícone perto do relógio) gastando RAM.'; Aviso = $AvisoPol
       Reg = @((RegV $PolCh 'BackgroundModeEnabled' 0 $null)) }
    @{ Id = 'ch_ia'; Grupo = 'Navegadores'; Requer = $chExe; Nome = 'Chrome: não baixar o modelo de IA local (cerca de 4 GB)'; Desc = 'Desliga os recursos de IA que rodam no PC (ex.: "Me ajude a escrever"). Depois disso dá para apagar o modelo na lista acima sem ele voltar.'; Aviso = $AvisoPol
       Reg = @((RegV $PolCh 'GenAILocalFoundationalModelSettings' 1 $null)) }
    @{ Id = 'ch_cache'; Grupo = 'Navegadores'; Requer = $chExe; Nome = 'Chrome: limitar o cache em disco a 512 MB'; Desc = 'O cache de cada perfil nunca passa de 512 MB.'; Aviso = $AvisoPol
       Reg = @((RegV $PolCh 'DiskCacheSize' 536870912 $null)) }
    @{ Id = 'ed_bg'; Grupo = 'Navegadores'; Requer = $edExe; Nome = 'Edge: não ficar carregado escondido'; Desc = 'Desliga o "Aumento de inicialização" e o modo em segundo plano (o Edge abre com o Windows mesmo sem você usar) e liga as abas dormentes.'; Aviso = $AvisoPol
       Reg = @((RegV $PolEd 'StartupBoostEnabled' 0 $null), (RegV $PolEd 'BackgroundModeEnabled' 0 $null), (RegV $PolEd 'SleepingTabsEnabled' 1 $null)) }
    @{ Id = 'br_mem'; Grupo = 'Navegadores'; Requer = $brExe; Nome = 'Brave: Economia de memória e não rodar depois de fechado'; Desc = 'Abas paradas liberam RAM e o Brave não fica aberto escondido.'; Aviso = $AvisoPol
       Reg = @((RegV $PolBr 'HighEfficiencyModeEnabled' 1 $null), (RegV $PolBr 'BackgroundModeEnabled' 0 $null)) }
)
