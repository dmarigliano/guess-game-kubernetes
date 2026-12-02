# Jogo de adivinhação em Kubernetes

Entrega de Kubernetes a partir do [jogo da Unidade I em Docker Compose](https://github.com/dmarigliano/guess-game-compose/tree/c9ddf4fa7a61ae3b79cd33c49d2a5c5204df49c2). O jogador cria uma palavra no React e compartilha o ID da partida. Outra pessoa usa o ID para tentar adivinhá-la. O navegador acessa uma única porta do NGINX. O backend escala com a utilização de CPU e todas as réplicas compartilham o PostgreSQL.

## Rodar no k3d da OVA

Use o terminal da [máquina do curso](https://storage.googleapis.com/iec-containers-orquestration/iec-containers.zip) ou um ambiente local com Docker em execução, k3d 5, kubectl, Helm 3, Git e curl. A instalação abaixo cria um cluster de um nó e requer internet. As três imagens do Docker Hub atendem Linux AMD64 (OVA x86-64) e ARM64. Na OVA, execute também o navegador e os comandos de verificação dentro da VM.

**1. Verifique as ferramentas e clone a entrega.**

```sh
docker info >/dev/null
k3d version
kubectl version --client
helm version --short
git clone https://github.com/dmarigliano/guess-game-kubernetes.git
cd guess-game-kubernetes
```

Se faltar apenas o Helm na OVA x86-64, instale a versão usada neste roteiro e retome o passo 1.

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

**2. Crie o cluster e confirme a disponibilidade das métricas.** Os comandos seguintes usam o nome `guess-entrega`. Se o cluster desta entrega já existir, pule a criação e selecione seu contexto.

```sh
k3d cluster create guess-entrega --servers 1 --agents 0 \
  --image rancher/k3s:v1.35.5-k3s1 \
  --api-port 127.0.0.1:16550 \
  --k3s-arg '--disable=traefik@server:0'
kubectl config use-context k3d-guess-entrega
kubectl -n kube-system rollout status deployment/metrics-server --timeout=5m
kubectl wait --for=condition=Available apiservice/v1beta1.metrics.k8s.io --timeout=3m
```

**3. Instale o Chart e teste uma partida.** O k3d baixa as três imagens públicas do [Docker Hub do aluno](https://hub.docker.com/r/dmarigliano/dockeridaluno/tags). As tags são `frontend-1.1.0`, `backend-1.1.0` e `postgres-1.1.0`. Basta clonar o Git e instalar o Chart. O avaliador pode executar o roteiro sem login no Docker Hub e sem etapa de build.

```sh
helm upgrade --install jogo ./k8s/guess-game -n jogo --create-namespace --wait --timeout 8m
helm test jogo -n jogo
kubectl -n jogo logs job/jogo-teste
kubectl -n jogo get deploy,sts,svc,pvc,hpa
```

Espere o teste do Helm terminar com `Succeeded`, o PVC ficar `Bound` e o HPA mostrar o consumo de CPU. A primeira amostra pode levar cerca de um minuto depois que os pods ficam prontos.

**4. Abra o frontend.** Mantenha este terminal aberto.

```sh
kubectl -n jogo port-forward service/jogo-frontend 18081:80
```

Abra **[http://127.0.0.1:18081](http://127.0.0.1:18081)**. Em **Create a Game**, digite `nuvem`, clique em **Create Game** e copie o **Game ID**. Em **Breaker**, informe o ID e tente `sol`. A página deve indicar que a palavra é curta. Tente `nuvem` para obter **Result: Correct**.

Em outro terminal você também pode consultar a saúde da API pela mesma porta.

```sh
curl -fsS http://127.0.0.1:18081/api/health
```

O retorno esperado é `{"status":"ok"}`. Se a porta local estiver ocupada, use por exemplo `18082:80`, abra a nova porta no navegador e passe `--porta 18082` ao teste de carga.

## Componentes instalados

| Componente | Função na partida |
| --- | --- |
| Deployment e Service `jogo-frontend` | Uma réplica do NGINX serve o React na porta 80. Serve também as rotas diretas `/maker` e `/breaker`. Encaminha as chamadas de `/api/` ao Service do backend, removendo esse prefixo. O port-forward aponta apenas para este Service. |
| Deployment e Service `jogo-backend` | Flask com Gunicorn na porta 5000. O Service ClusterIP distribui novas conexões entre os pods prontos. Um init container aguarda o Postgres, e a sonda HTTP verifica a conexão de cada réplica com o banco. |
| HPA `jogo-backend` | Usa `autoscaling/v2`, com mínimo de 2 e máximo de 6 réplicas. O alvo é 60% do pedido de 100 millicores por pod, equivalente a 60 millicores de CPU por réplica. A janela de estabilização da redução é de 90 segundos. Os parâmetros ficam em `k8s/guess-game/values.yaml`. |
| StatefulSet e Service headless `jogo-postgres` | Um PostgreSQL 17.11 armazena as partidas. A imagem contém o SQL da tabela. O DNS do Service oferece um endereço estável ao backend na porta 5432. |
| PVC `jogo-postgres-data` e Secret `jogo-postgres` | O volume de 1 GiB sobrevive à substituição do pod. O Helm gera a senha na instalação e recupera o mesmo Secret em upgrades. |
| CoreDNS, Metrics Server e Local Path Provisioner | Componentes fornecidos pelo K3s. Respondem, respectivamente, pelo DNS interno, pelas métricas de CPU para o HPA e pela criação do volume no nó do laboratório. |
| Job de teste do Helm | Entra pelo Service do frontend, verifica o HTML do React, cria uma partida e confirma uma tentativa errada e uma correta. O Kubernetes limpa o Job cinco minutos após o término. |

## Demonstrar a escala do backend

Com o port-forward ativo, abra um segundo terminal para observar o HPA.

```sh
kubectl -n jogo get hpa jogo-backend --watch
```

Em um terceiro terminal, na raiz do clone, execute o teste com Python 3. Ele consulta a API pela porta do frontend durante três minutos. O número de réplicas depende da CPU medida no ambiente.

```sh
python3 k8s/testes/carga.py
```

Observe a coluna `REPLICAS` subir acima de 2. Depois que a carga termina, mantenha a observação por alguns minutos para acompanhar a volta ao mínimo. Para consultar as decisões do controlador, execute `kubectl -n jogo describe hpa jogo-backend`. As métricas de cada pod aparecem em `kubectl -n jogo top pods`.

## Verificar a persistência e encerrar

Guarde o ID de uma partida e reinicie o pod do banco durante um teste de laboratório.

```sh
kubectl -n jogo rollout restart statefulset/jogo-postgres
kubectl -n jogo rollout status statefulset/jogo-postgres --timeout=3m
kubectl -n jogo wait --for=condition=Ready pod -l app.kubernetes.io/component=backend --timeout=2m
```

Volte ao **Breaker** e tente a palavra correta com o mesmo ID. O PVC é remontado no novo pod. Para pausar preservando o laboratório, interrompa o port-forward com Ctrl+C e execute `k3d cluster stop guess-entrega`. Para continuar, use `k3d cluster start guess-entrega` e repita o port-forward.

Para apagar a entrega e as partidas, execute `helm uninstall jogo -n jogo`. Isso remove também o PVC. Para excluir o cluster de laboratório, use `k3d cluster delete guess-entrega`.

## Imagens pré-compiladas para importação local

A [release 1.1.0](https://github.com/dmarigliano/guess-game-kubernetes/releases/tag/v1.1.0) também contém as mesmas três imagens em um pacote por arquitetura. Se o acesso ao Docker Hub estiver limitado na rede da OVA, com o cluster já criado execute o roteiro alternativo abaixo no lugar da instalação do passo 3. O script verifica o SHA-256 e o arquivo de valores seleciona as referências importadas.

```sh
./k8s/importar-imagens.sh guess-entrega
helm upgrade --install jogo ./k8s/guess-game -n jogo --create-namespace \
  -f k8s/imagens-importadas.yaml --wait --timeout 8m
helm test jogo -n jogo
```

## Resultado da validação

Em k3d 5.9.0 local (Linux ARM64, K3s v1.35.5+k3s1 e Helm 3.22.1), um clone limpo instalou o Chart em um cluster novo. Os eventos do Kubernetes confirmaram o download das três tags do Docker Hub. O teste do Helm passou e uma partida pelo navegador aceitou o palpite correto na porta 18081.

No ensaio de três minutos, 51.211 consultas à API retornaram HTTP 200, com zero falhas. O HPA passou de 2 para 6 réplicas e voltou a 2 após a carga. O ID de uma partida continuou válido depois da substituição do pod PostgreSQL, que remontou o mesmo PVC. As variantes AMD64 das três imagens também foram iniciadas em Docker com emulação x86-64. O teste completo de Kubernetes foi realizado no k3d local.

## Referências

- [Aplicação original (fams/guess_game)](https://github.com/fams/guess_game/tree/2c159435e19104f7453e2e6001373ba891487de1)
- [Criação de clusters no k3d](https://k3d.io/stable/usage/commands/k3d_cluster_create/)
- [Funcionamento do HorizontalPodAutoscaler](https://kubernetes.io/docs/concepts/workloads/autoscaling/horizontal-pod-autoscale/)
