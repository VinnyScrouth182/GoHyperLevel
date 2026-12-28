# HyperLevel MVP no Brasil

## Arquitetura e critérios de aceite

O fork preserva os créditos, a AGPL-3.0 e o histórico de tradução. O MVP roda um único Node.js com SQLite embutido e os arquivos persistentes em `state/data`, montado em `/data`. O Compose cria o projeto e a rede `hyperlevel-mvp`, escuta em `127.0.0.1:24700` e limita a instância a 1 GiB sem swap adicional, 1 vCPU, 128 processos e 30 MB nominais de logs rotativos. O processo usa UID 1000 e um heap V8 de até 640 MiB. O banco, a aplicação e o agendador compartilham esse orçamento.

OpenShorts, Nango self-hosted e modelos locais ficam fora da instalação. O core ainda pode mostrar a interface dessas integrações. Sem credenciais ou endpoints configurados, o MVP não tem processamento de vídeo nem provedores de IA configurados. Conectores de IA podem ser avaliados futuramente com APIs externas autorizadas.

O deploy requer imagem linux/amd64 do fork identificada por digest, cerca de 2 GiB de memória disponível de forma estável, 10 GiB livres nos sistemas de arquivos relevantes e espaço suficiente para manter a versão anterior. Antes e depois, compare a saúde e os recursos dos serviços vizinhos. O aceite inicial exige o health check do Docker, HTTP 200 em `/healthz`, versão esperada em `/api/version`, tela inicial em `/`, resposta de `/api/auth/status`, persistência em `/data` e limites confirmados no Docker. Se houver impacto nos vizinhos, pare somente `hyperlevel-mvp-app-1` e investigue.

## Desenvolvimento e publicação

Conforme o [README original](../../README.md), o desenvolvimento usa Node 22 e o lockfile do projeto. Em uma estação de desenvolvimento autorizada, use `npm ci`, `npm run dev` e, para verificar alterações, `npm run typecheck` e `npm test`. Para esta missão o build de produção é executado exclusivamente pelos runners Linux hospedados do GitHub.

O workflow [HyperLevel MVP image](../../.github/workflows/mvp-image.yml) roda com a arquitetura `linux/amd64`, reaproveita o Dockerfile original com bases fixadas por digest e usa cache BuildKit no Actions. Um push relevante a `localization/pt-br` dispara a execução. Alterações exclusivamente documentais ficam fora do filtro. O candidato sobe em um container descartável com dados vazios no runner antes da publicação. Actions são fixadas por SHA. A publicação usa `GITHUB_TOKEN` com `contents: read` e `packages: write`, sem eventos de pull request.

O resumo do job registra a referência por versão e SHA, a tag `sha-<commit>` e o digest de deploy. Cada revisão usa tags próprias. Preserve versões anteriores no GHCR e nas imagens locais. O pacote aponta para o código do fork correspondente à imagem. O fluxo original de release continua em seu próprio arquivo.

O GitHub pode exigir habilitar Actions na página do fork. O evento `workflow_dispatch` exige que o arquivo exista na branch padrão. Enquanto a branch padrão for `main` e o arquivo estiver apenas em `localization/pt-br`, use o push filtrado para a primeira execução. Depois use o rerun de uma execução existente para recompilar o mesmo SHA. A documentação oficial descreve as regras de [eventos no Actions](https://docs.github.com/en/actions/reference/workflows-and-actions/events-that-trigger-workflows#workflow_dispatch) e [publicação no GHCR](https://docs.github.com/en/packages/working-with-a-github-packages-registry/working-with-the-container-registry).

## Deploy manual

Em um diretório privado dedicado ao MVP, copie somente `compose.yaml`, `app.env.example` e `ops.sh` de `deploy/mvp-br/`. Execute como administrador da VPS, com Docker, Docker Compose, Bash, curl e util-linux disponíveis. A imagem deve estar acessível no GHCR. Se o pacote ficar privado, use uma credencial autorizada com `read:packages`, fora do repositório, via `docker login ghcr.io --password-stdin` e remova a autenticação quando não for mais necessária.

```bash
bash ops.sh install ghcr.io/vinnyscrouth182/gohyperlevel@sha256:DIGEST
bash ops.sh health
bash ops.sh monitor
docker logs --tail 80 hyperlevel-mvp-app-1
```

Em caso de falha transitória no primeiro pull, `bash ops.sh resume` reutiliza a configuração existente. A instalação verifica espaço, memória e porta, baixa a imagem pronta e inicia com `--no-build --pull never`. O script para o MVP caso a saúde ou os limites não passem. A disponibilidade e a pressão de memória devem ser acompanhadas também fora do script.

Abra um túnel com `ssh -N -o ExitOnForwardFailure=yes -L 24700:127.0.0.1:24700 ALIAS_DA_VPS` e use `http://localhost:24700`. Configure o primeiro administrador pelo túnel. Para HTTPS, escolha um subdomínio dedicado, confirme DNS e autorização para mexer no proxy e só publique depois do setup. Em proxy que roda em container, o loopback do proxy é diferente do loopback do host. Uma opção é conectar somente o proxy existente à rede do MVP e usar `app:4700` nessa rede, após avaliar efeitos e aprovar a alteração. Ajuste `PGHL_BASE_URL`, `PGHL_BEHIND_PROXY`, os proxies confiáveis e valide TLS, cabeçalhos encaminhados, cookies e WebSocket antes de abrir acesso público.

## Backup, restauração e rollback

```bash
bash ops.sh backup
bash ops.sh update ghcr.io/vinnyscrouth182/gohyperlevel@sha256:NOVO_DIGEST
bash ops.sh rollback backups/hyperlevel-ARQUIVO.tar --confirm
```

O backup pausa somente o HyperLevel. O arquivo privado guarda o estado SQLite completo, inclusive WAL quando presente, uploads, anexos, segredos locais, chaves de criptografia, credenciais seladas e os arquivos de ambiente e referência da imagem. O backup manual reinicia a instância se ela estava em execução. O backup diário nativo está desabilitado, assim como o envio externo. Guarde cópias autorizadas em destino privado com permissões restritas. A restauração aceita somente arquivos próprios, porque tar de fonte desconhecida não é confiável.

A atualização baixa a imagem, para a instância e cria um backup antes de aplicar migrações. Em caso de falha, preserve o backup informado pelo script. Use `rollback` ou `restore` com esse arquivo para restaurar juntos o banco, os arquivos e o digest anterior. O rollback preserva o estado substituído em um diretório privado. Confira a saúde e a versão depois de restaurar. Teste a restauração com dados sintéticos em ambiente isolado antes de usar instâncias com dados reais.

## Localização

| Recurso | Estado e trabalho restante |
| --- | --- |
| Idioma | O core possui catálogos em português e inglês, além de outros idiomas. `pt` mapeia para `pt-BR` no formatador. Os commits do fork ajustam terminologia e o fallback no servidor. A UI ainda negocia a preferência do navegador e tem fallback próprio. Revisar o padrão no primeiro acesso e as lacunas por módulo. |
| Moeda | O formatador aceita o código da moeda e vários módulos adotam EUR como padrão. BRL precisa de um padrão para novos registros no contexto correto, com testes de relatórios e pagamentos. Preservar as moedas e os valores históricos. |
| Datas | Os formatadores compartilhados usam o locale da interface. Inventariar campos, listas, calendários, relatórios, mensagens e exportações que formatam fora deles. |
| Fuso | Existe fuso por subconta e por calendário. `PGHL_TIMEZONE` orienta o bootstrap por ambiente, mas o setup web e alguns padrões de módulo usam Europa/Berlim. Na configuração inicial via web, selecione America/Sao_Paulo. |
| Preferências por subconta | Validar a independência entre idioma, moeda, formato de data e fuso. Definir precedência sobre preferências de usuário e padrões da instância antes de implementar novos campos. |
| Templates e documentação | Inventariar templates de CRM, automações, páginas, notificações e mensagens. Preparar versões PT-BR e inglês e ampliar os guias traduzidos a partir dos originais. |

## Homologação futura

- Validar autenticação, recuperação de conta, MFA e isolamento entre duas subcontas sintéticas.
- Conferir CRM, pipelines, agendas, automações, permissões por papel e auditoria com dados sintéticos.
- Exercitar BRL, datas e fusos nos fluxos financeiros e de agendamento.
- Testar backup e restauração de banco, anexos e configurações e registrar o tempo de recuperação.
- Medir carga, memória e disco com um volume representativo antes de conectar serviços externos ou dados reais.
