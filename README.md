# Jogo de adivinhação no Kubernetes

Depois da instalação, abra [http://127.0.0.1:18081](http://127.0.0.1:18081) e mantenha o `port-forward` ativo. O navegador usa a mesma porta para carregar o React, criar a partida e enviar os palpites.

No [projeto com Compose](https://github.com/dmarigliano/guess-game-compose/tree/c9ddf4fa7a61ae3b79cd33c49d2a5c5204df49c2), o NGINX localiza as réplicas do Flask pelo DNS do Docker. Aqui ele encaminha as chamadas para o Service `jogo-backend`. Quando o HPA acrescenta ou remove réplicas, o endereço que o NGINX usa continua o mesmo.

## Instalação no k3d

Abra o terminal da [máquina virtual da disciplina](https://storage.googleapis.com/iec-containers-orquestration/iec-containers.zip) ou use uma máquina local com Docker ativo, k3d 5, kubectl, Helm 3, Git e curl. Na máquina virtual, abra também o navegador dentro dela. O roteiro cria um cluster de um nó e requer internet.

O Chart usa três [imagens públicas no Docker Hub](https://hub.docker.com/r/dmarigliano/dockeridaluno/tags) para Linux AMD64 e ARM64. As tags são `frontend-1.1.0`, `backend-1.1.0` e `postgres-1.1.0`. Não é preciso compilar o projeto.

### 1. Confira as ferramentas e baixe o repositório

```sh
docker info >/dev/null
k3d version
kubectl version --client
helm version --short
git clone https://github.com/dmarigliano/guess-game-kubernetes.git
cd guess-game-kubernetes
```

Se faltar apenas o Helm na OVA x86-64, instale a versão usada neste roteiro e confira a saída de `helm version --short`.

```sh
(
  set -eu
  tmp=$(mktemp -d)
  cd "$tmp"
  url=https://get.helm.sh/helm-v3.22.1-linux-amd64.tar.gz
  curl -fsSLO "$url"
  curl -fsSLO "$url.sha256sum"
  sha256sum -c helm-v3.22.1-linux-amd64.tar.gz.sha256sum
  tar -xzf helm-v3.22.1-linux-amd64.tar.gz linux-amd64/helm
  sudo install -m 755 linux-amd64/helm /usr/local/bin/helm
)
```

### 2. Crie o cluster

Se o cluster `guess-entrega` já estiver em execução, comece pelo comando `kubectl config use-context`.

```sh
k3d cluster create guess-entrega --servers 1 --agents 0 \
  --image rancher/k3s:v1.35.5-k3s1 \
  --api-port 127.0.0.1:16550 \
  --k3s-arg '--disable=traefik@server:0'
kubectl config use-context k3d-guess-entrega
kubectl -n kube-system wait --for=create deployment/metrics-server --timeout=2m
kubectl -n kube-system rollout status deployment/metrics-server --timeout=5m
kubectl wait --for=condition=Available apiservice/v1beta1.metrics.k8s.io --timeout=3m
```

### 3. Instale o Chart e teste a primeira partida

```sh
helm upgrade --install jogo ./k8s/guess-game -n jogo --create-namespace --wait --timeout 8m
helm test jogo -n jogo
kubectl -n jogo logs job/jogo-teste
kubectl -n jogo get deploy,sts,svc,pvc,hpa
```

Procure `Succeeded` no teste e `Bound` no volume. O teste acessa o HTML pelo Service do frontend, cria uma partida e confere duas respostas da API. Ele não executa o JavaScript. Para ler o log, use o nome do Job no comando acima antes que o Kubernetes o remova, cinco minutos depois do término.

O HPA pode exibir `<unknown>` enquanto aguarda a primeira amostra de CPU. Se o valor persistir, confira `kubectl -n jogo top pods` e `kubectl -n jogo describe hpa jogo-backend` antes de iniciar o teste de carga.

### 4. Jogue pelo navegador

```sh
kubectl -n jogo port-forward service/jogo-frontend 18081:80
```

1. Aguarde a mensagem `Forwarding from` e mantenha o terminal aberto. Entre em [http://127.0.0.1:18081](http://127.0.0.1:18081). Clique em **Create a Game**, digite `nuvem` e clique em **Create Game**.
2. Copie o **Game ID** e cole em **Breaker**. Digite `sol` em **Your Guess** e clique em **Submit Guess**. O jogo deve avisar que o palpite é curto.
3. Apague `sol` antes de digitar `nuvem`. Envie e confira **Result: Correct**. Guarde o ID para o teste de persistência.

Em outro terminal, `curl -fsS http://127.0.0.1:18081/api/health` deve devolver `{"status":"ok"}`. Se a porta estiver ocupada, use `18082:80` no encaminhamento, troque a porta nos exemplos e passe `--porta 18082` ao script de carga.

## Componentes instalados

| Componente | Função na partida |
| --- | --- |
| Deployment e Service `jogo-frontend` | Uma réplica do NGINX serve o React na porta 80. Serve também as rotas diretas `/maker` e `/breaker`. Encaminha as chamadas de `/api/` ao Service do backend, removendo esse prefixo. O port-forward aponta apenas para este Service. |
| Deployment e Service `jogo-backend` | Flask com Gunicorn na porta 5000. O Service ClusterIP distribui novas conexões entre os pods prontos. Um init container aguarda o Postgres, e a sonda de prontidão testa a conexão de cada réplica com o banco. |
| HPA `jogo-backend` | Usa `autoscaling/v2`, com mínimo de 2 e máximo de 6 réplicas. O alvo é 60% do pedido de 100 millicores por pod, equivalente a 60 millicores de CPU por réplica. A janela de estabilização da redução é de 90 segundos. Os parâmetros ficam em `k8s/guess-game/values.yaml`. |
| StatefulSet e Service headless `jogo-postgres` | O PostgreSQL 17.11 guarda as partidas. A imagem contém o SQL da tabela. O DNS do Service oferece um endereço estável ao backend na porta 5432. |
| PVC `jogo-postgres-data` e Secret `jogo-postgres` | O volume de 1 GiB sobrevive à substituição do pod. O Helm gera a senha na instalação e recupera o mesmo Secret em upgrades. |
| CoreDNS, Metrics Server e Local Path Provisioner | Componentes fornecidos pelo K3s. Respondem, respectivamente, pelo DNS interno, pelas métricas de CPU para o HPA e pela criação do volume no nó do laboratório. |
| Job de teste do Helm | Entra pelo Service do frontend, verifica o HTML do React, cria uma partida e confirma uma tentativa errada e uma correta. O Kubernetes limpa o Job cinco minutos após o término. |

Os [valores do Chart](k8s/guess-game/values.yaml) concentram as tags, os recursos de CPU e memória do backend e a capacidade do volume. Para atualizar um componente, troque a referência da imagem correspondente e repita a instalação pelo Helm. O banco precisa continuar compatível com o volume.

## Como conferir a instalação

**Persistência.** Com o ID da partida em mãos, anote os identificadores do pod do banco e do volume antes e depois da troca. Os comandos a seguir reiniciam o PostgreSQL do laboratório. Durante a retomada, a API pode ficar indisponível por alguns segundos.

```sh
kubectl -n jogo get pod/jogo-postgres-0 pvc/jogo-postgres-data -o custom-columns='NOME:.metadata.name,UID:.metadata.uid'
kubectl -n jogo rollout restart statefulset/jogo-postgres
kubectl -n jogo rollout status statefulset/jogo-postgres --timeout=3m
kubectl -n jogo wait --for=condition=Ready pod -l app.kubernetes.io/component=backend --timeout=2m
kubectl -n jogo get pod/jogo-postgres-0 pvc/jogo-postgres-data -o custom-columns='NOME:.metadata.name,UID:.metadata.uid'
```

O pod reaparece com o mesmo nome e outro UID. O UID do PVC deve continuar igual. Reabra **Breaker** e acerte a palavra com o ID anterior. Isso confirma que o jogo conseguiu ler o registro após a troca.

**Escala automática.** Mantenha o encaminhamento de porta aberto. Em um segundo terminal, execute `kubectl -n jogo get hpa jogo-backend --watch`. Em um terceiro, a partir da pasta do projeto, rode o teste com Python 3.

```sh
python3 k8s/testes/carga.py
```

Durante três minutos, o script consulta `/api/health` pela porta do frontend. Cada consulta passa pelo NGINX e pelo Flask e testa a sessão do banco. O contador mede respostas de saúde, não partidas. Observe a coluna `REPLICAS` e acompanhe a redução após o fim da carga. A escala depende da CPU observada. Consulte as decisões com `kubectl -n jogo describe hpa jogo-backend`.

**Teste de interface.** Para repetir a verificação pelo navegador, mantenha o encaminhamento ativo. O teste opcional usa o Cypress do repositório e requer Node e npm na máquina que vai rodá-lo. A instalação no cluster continua usando apenas as imagens já publicadas.

```sh
cd frontend
npm ci
npx cypress run --config baseUrl=http://127.0.0.1:18081 --spec cypress/e2e/fulltest.cy.ts
cd ..
```

## Encerrar ou retomar

Interrompa o encaminhamento com Ctrl+C. Para manter as partidas, pare o cluster com `k3d cluster stop guess-entrega`. Para voltar, execute `k3d cluster start guess-entrega`, confira o contexto e repita o encaminhamento.

Para apagar a instalação e o PVC com os dados, use `helm uninstall jogo -n jogo`. O comando `k3d cluster delete guess-entrega` remove todo o cluster do laboratório.

## Imagens pré-compiladas para importação local

A [release 1.1.0](https://github.com/dmarigliano/guess-game-kubernetes/releases/tag/v1.1.0) contém os pacotes de imagens por arquitetura. Use o Chart do clone atual. Se o acesso ao Docker Hub estiver limitado na rede da OVA, com o cluster já criado execute o roteiro alternativo abaixo no lugar da instalação do passo 3. O script verifica o SHA-256 e o arquivo de valores seleciona as referências importadas.

```sh
./k8s/importar-imagens.sh guess-entrega
helm upgrade --install jogo ./k8s/guess-game -n jogo --create-namespace \
  -f k8s/imagens-importadas.yaml --wait --timeout 8m
helm test jogo -n jogo
```

## Resultado da verificação em Linux AMD64

Na [execução de 22/12/2026](https://github.com/dmarigliano/guess-game-kubernetes/actions/runs/51163764724), o Helm 3.22.1 instalou o Chart em um cluster novo criado com k3d 5.9.0 no GitHub Actions. As três imagens vieram do Docker Hub sem recompilação. O teste do Helm e os dois testes do Cypress passaram. O volume manteve o UID depois da substituição do pod do banco e a partida continuou acessível.

Em três minutos, 53.925 consultas a `/api/health` retornaram HTTP 200, sem falhas. O HPA registrou 2, 4 e depois 6 réplicas. Cerca de 110 segundos após o fim da carga, o teste confirmou 2 réplicas prontas no Deployment. A última linha impressa do HPA ainda indicava 6 réplicas. Para comparar as duas leituras no laboratório, use `kubectl -n jogo get hpa,deploy`.

Este ensaio foi feito em Linux AMD64 com k3d. A máquina virtual da disciplina não foi usada nessa execução.

## Diferenças em relação ao jogo da Unidade I

A interface e as regras de adivinhação permanecem as mesmas. Dois trechos do backend mudaram. Em [guess/__init__.py](guess/__init__.py), a inicialização deixou de imprimir a configuração, que inclui a senha do banco. Em [repository/postgres.py](repository/postgres.py), uma partida ausente dispara `KeyError`, que a rota já trata como HTTP 404.

## Referências

- [Aplicação original (fams/guess_game)](https://github.com/fams/guess_game/tree/2c159435e19104f7453e2e6001373ba891487de1)
- [Criação de clusters no k3d](https://k3d.io/stable/usage/commands/k3d_cluster_create/)
- [Funcionamento do HorizontalPodAutoscaler](https://kubernetes.io/docs/concepts/workloads/autoscaling/horizontal-pod-autoscale/)
