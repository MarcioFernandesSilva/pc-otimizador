# PC Otimizador

App para Windows 10/11 que deixa o PC mais leve, limpa o disco e procura mineradores, **sem overclock**. Os ajustes de configuração ficam registrados para desfazer; **apagar arquivos não tem volta**.

## ⬇️ [Baixar o PC Otimizador](https://github.com/MarcioFernandesSilva/pc-otimizador/releases/latest/download/PC-Otimizador-Setup.exe)

1. Clique no link acima: o `PC-Otimizador-Setup.exe` vai para a sua pasta Downloads.
2. Abra o arquivo. Ele instala, cria um atalho na Área de Trabalho e no menu Iniciar e já abre o app.
3. O app pede permissão de administrador ao abrir, porque precisa dela para mudar configurações do Windows.

> **O Windows mostrou "O Windows protegeu o computador"?** Isso acontece com todo programa novo que não tem
> certificado pago de assinatura digital. Clique em **Mais informações → Executar assim mesmo**. O código está todo
> aqui no repositório para quem quiser conferir.

Para desinstalar: **Configurações → Aplicativos → PC Otimizador**, ou o atalho "Desinstalar PC Otimizador" no menu Iniciar.

![Jogos e placa de vídeo](docs/jogos.png)

Mudanças de cada versão: [MUDANCAS.md](MUDANCAS.md). Se você tem a 1.0.0, atualize.

## O que tem

| Página | O que faz |
|---|---|
| **Início** | CPU, RAM e placa de vídeo ao vivo, espaço dos discos, programas que mais pesam e o botão de ponto de restauração. |
| **Armazenamento** | Barras dos discos que se atualizam sozinhas (mostram quanto você já liberou). Limpeza rápida de `%TEMP%`, `Windows\Temp`, Lixeira, cache do Windows Update, relatórios de erro e caches de shader. Analisador de espaço: mostra as pastas e os arquivos que mais ocupam, diz **o que é cada um e se pode apagar**, e bloqueia o que é importante (Windows, programas instalados, partes de jogos, discos de Docker/WSL), inclusive quando está dentro da pasta escolhida. Também compacta os discos virtuais do Docker e do WSL sem apagar nada. |
| **Navegadores e programas** | Limpeza por programa: Firefox, Chrome, Edge, Brave (cada perfil separado), Discord, CapCut (versões antigas), Steam, Epic, VS Code, caches de npm/pip etc. O cache já vem marcado porque não desloga de nada. Os dados de sites aparecem **site por site** (ex.: WhatsApp Web, Gmail), desmarcados e com aviso. Senhas, cookies, histórico e favoritos nunca são tocados. Também tem ajustes de RAM e disco para Firefox, Chrome, Edge e Brave. |
| **Jogos e placa de vídeo** | Plano de energia, configurações globais da NVIDIA (energia, baixa latência, VSync, filtragem, limite de FPS), Modo de Jogo, desligar Xbox Game Bar e gravação, HAGS, prioridade para jogos e aceleração do mouse. |
| **Serviços do Windows** | Localização, Email/Calendário, telemetria, Xbox, impressão, Bluetooth, indexação, SysMain etc. Cada um vem com um aviso do que deixa de funcionar. |
| **Inicialização** | Liga e desliga os programas que abrem com o Windows, e os serviços de outros programas (passa de Automático para Manual). |
| **Aparência** | Efeitos visuais leves, sem transparência, modo escuro, sem "Notícias e interesses", sem propaganda e sem Bing no Iniciar. |
| **Segundo plano e apps** | Apps em segundo plano, OneDrive, telemetria, ID de publicidade, histórico de atividades, Cortana, e remoção dos apps que vêm com o Windows. |
| **Segurança** | Procura mineradores (CPU e GPU, portas de pools, nomes conhecidos), programas sem assinatura, tarefas agendadas suspeitas e exclusões do Defender. Também roda o Windows Defender (rápido, completo ou só uma pasta). |
| **Backup e desfazer** | Cria um ponto de restauração do Windows e lista cada sessão de mudanças, com um botão **Desfazer**. |

![Serviços do Windows](docs/servicos.png)

## Como o backup funciona

1. **Ponto de restauração do Windows**: o app oferece criar um antes de cada mudança. Ele volta o sistema inteiro
   (Painel de Controle → Recuperação → Abrir Restauração do Sistema).
2. **Registro de mudanças**: cada vez que você aplica algo, o valor antigo de cada configuração fica salvo.
   Em "Backup e desfazer" você desfaz só aquela sessão.

**Nem tudo dá para desfazer:**

- Limpeza rápida, limpeza de navegadores e programas, "Excluir permanentemente", esvaziar a Lixeira, DISM e a limpeza do Docker apagam de vez.
- Dados de sites apagados (rascunhos, dados offline) não voltam.
- Apps removidos não voltam pelo app: só reinstalando pela Microsoft Store, quando ainda estiverem lá, e os dados deles podem se perder.

## O que ele não faz, de propósito

- Overclock, mexer em BIOS ou VBIOS, ou "desbloqueios" de placa de vídeo.
- Desligar o Windows Defender ou o Windows Update.
- Mexer em anti-cheat (Vanguard, EasyAntiCheat).
- Mandar qualquer dado para a internet: tudo roda só no seu PC.

## Para desenvolvedores

Feito em PowerShell + WPF, sem dependências: roda em qualquer Windows 10/11.

```
app/Otimizador.ps1        interface (WPF)
app/Janela.xaml           layout da janela
app/Motor.ps1             catálogo de ajustes, backup e desfazer
app/Programas.ps1         limpeza de navegadores/programas e ajustes de RAM deles
app/Classificar.ps1       diz o que é cada arquivo e se pode apagar; Docker/WSL
app/Helpers.cs            analisador de disco, lixeira, CPU/RAM
app/NvDrs.cs              configurações globais do driver NVIDIA (nvapi64.dll)
instalador/               instalador e desinstalador
build.ps1                 gera dist/PC-Otimizador-Setup.exe (usa o IExpress do Windows)
```

- Rodar direto do código: dois cliques em `Abrir PC Otimizador.bat`.
- Testes (só mexem em pastas temporárias que eles mesmos criam): `powershell -ExecutionPolicy Bypass -File testes\testar.ps1`
- Testar a interface sem aplicar nada: `powershell -ExecutionPolicy Bypass -File app\Otimizador.ps1 -Teste`
  (passa pelas páginas, salva capturas em `%TEMP%\otimizador-telas` e fecha).
- Gerar o instalador: `powershell -ExecutionPolicy Bypass -File build.ps1 -Versao 1.0.1`
- Publicar uma versão: `gh release create v1.0.1 dist\PC-Otimizador-Setup.exe --title "PC Otimizador 1.0.1"`
