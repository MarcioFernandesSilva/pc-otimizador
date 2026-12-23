# Mudanças

## 1.0.1

**A versão 1.0.0 tinha uma falha séria.** No analisador de espaço, ela deixava excluir uma pasta que continha
arquivos importantes, como o disco do Docker ou do Linux (WSL), junto com todos os dados dentro dele. Ela também
vinha com a Lixeira já marcada na limpeza e com "Sim" já selecionado nas perguntas. Se você usa a 1.0.0, atualize.

- Antes de excluir, o app verifica tudo o que há dentro da pasta. Ele recusa discos virtuais, projetos com Git,
  jogos de launchers, perfis de navegador com senhas, pastas pessoais inteiras (Documentos, Imagens, OneDrive etc.),
  pastas de outras contas do PC e caminhos de rede.
- Nas perguntas, o botão já selecionado é "Não" (ou "Cancelar").
- A Lixeira vem desmarcada, e a confirmação diz quantos itens ela tem.
- "Pode apagar" só aparece em pastas de programas e do Windows.
- Desfazer só diz que deu certo depois de conferir cada item. Se algo falhar, o backup continua na lista.
- Programas com janela aberta (por exemplo, perguntando se quer salvar) não são mais fechados à força.
- "Reiniciar o Explorer" agora pede confirmação.
- Enquanto verifica uma pasta grande, o app mostra "Verificando..." e a janela continua respondendo.
- Antes de limpar dados de sites, o app avisa o que pode ser perdido.

- A limpeza do %TEMP% só roda se a variável apontar para uma pasta temporária de verdade; senão o app explica e não limpa.
- Desfazer os ajustes do Firefox devolve o valor que você já tinha.
- Criar o ponto de restauração não deixa mais uma mudança no registro.
- O instalador e o desinstalador pedem para você fechar o app, em vez de encerrá-lo.
- Alguns textos deixaram de prometer ganhos que não foram medidos.

**Antes de atualizar:** feche o PC Otimizador.

**Bom saber:**

- Os ajustes, a limpeza e o desfazer foram testados só em simulação, sem mudar um Windows de verdade. Antes de aplicar
  ajustes, crie um ponto de restauração (botão na tela inicial).
- Criar o ponto de restauração liga a Proteção do Sistema no disco C:, e ela continua ligada depois.

Apagar arquivos continua sem volta. Confira a lista antes de confirmar.
