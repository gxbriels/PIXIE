# Obtenção dos Resultados e Análise

Este documento reúne **como os dados foram coletados** e **o que eles mostram** para cada falha injetada na Google Online Boutique, observada pelo Pixie (eBPF).

> Coleta realizada em **07–08/12/2026**, Minikube (kvm2, 4 vCPU, 4 GB) + Pixie + Online Boutique, com o `loadgenerator` simulando 10 usuários (80 no cenário C9).

---

## 1. Como os resultados foram obtidos

### 1.1 Protocolo

Cada cenário seguiu três fases de **5 minutos**, com **uma falha por vez**:

```
baseline (normal)  →  falha injetada  →  recuperação (falha desfeita)
```

Para economizar tempo, a recuperação de um cenário serviu de linha de base para o seguinte. As falhas foram injetadas com `scripts/falhas.sh`, que registra horário e ação em [`experimentos.csv`](./experimentos.csv).

### 1.2 Fontes de dados

| Fonte | O que mede | Arquivos |
|---|---|---|
| Painel PxL `scripts/dashboard_falhas.pxl` (Pixie/eBPF) | Latência p50/p90/p99, requisições, erros por rota (L7); bytes entre serviços e por pod (L4) | `cN_<fase>.json` |
| `kubectl top pods` (metrics-server) | CPU e memória por pod | `cN_<fase>_top.txt` |
| Capturas da interface web do Pixie (Cosmic) | Tabelas do painel no momento da falha | `../imgs/cN_*.png` |

Para gerar um arquivo de fase, use (função `fase` do Passo 10 do `installation.md`):
```bash
px run -f scripts/dashboard_falhas.pxl -o json > resultados/cN_<fase>.json
kubectl top pods -n boutique > resultados/cN_<fase>_top.txt
```

### 1.3 Lacunas na coleta (registradas, não preenchidas)

| Arquivo | Motivo | Evidência usada no lugar |
|---|---|---|
| `c5_recuperacao.json` (vazio) | Pixie indisponível no momento da consulta | `c5_recuperacao_top.txt` (redis-cart de volta, CPU normal) |
| `c7_falha.json` (vazio) | Pixie *unhealthy* após o stress de CPU | `../imgs/c7_limite_cpu_50m_falha_serie_e_ranking.png` |
| `c9_recuperacao.json` (vazio) | Pixie indisponível no momento da consulta | `c9_recuperacao_top.txt` (CPU de volta ao patamar normal) |
| C8 (limite de memória) | Não executado: a VM de 4 GB já estava instável | — |

---

## 2. Linha de base (C0)

| Rota | Req/s | p50 | p99 | Erros |
|---|---|---|---|---|
| `GET /product/*` | 1,26 | 13 ms | 52 ms | 0 |
| `GET /cart` | 0,59 | 13 ms | 36 ms | 0 |
| `GET /` | 0,23 | 19 ms | 32 ms | 0 |
| `POST /cart/checkout` | 0,09 | 24 ms | 257 ms | 0 |
| `POST /cart` | 0,28 | 2 ms | 23 ms | 0 |
| `POST /setCurrency` | 0,16 | 0,6 ms | 2 ms | 0 |

Frontend transmitiu **9,0 MB** em 5 min. Todos os microsserviços consumiam entre 2 e 12 milicores de CPU.

---

## 3. Resultados por cenário

| # | Falha injetada | Onde o Pixie mostrou | Resultado principal | Erros |
|---|---|---|---|---|
| C2 | +300 ms de atraso de rede no `currencyservice` (`tc netem`) | Ranking e Série Temporal (latência por rota) | `GET /` p50: **19 → 3.976 ms**. Rotas que não convertem moeda (`POST /cart`, `/setCurrency`) **intactas** | 0 |
| C3 | 20% de perda de pacotes no `cartservice` | Ranking (p50 × p99) | p50 quase igual (13 → 17 ms), p99 **52 → 852 ms**; `POST /cart` p99 **23 → 1.417 ms** | 0 |
| C4 | `paymentservice` fora do ar | Últimos Erros e Ranking | `POST /cart/checkout` com **100% de erro** (25/25), erro em **~14 ms**; demais rotas normais | só checkout |
| C5 | `redis-cart` fora do ar | Últimos Erros, Ranking, Rede L4 | **100% de erro em 5 rotas**, erro em **~5,6 s** (timeout); tráfego do frontend **−76%** | 5 rotas |
| C6 | Stress de CPU no nó (`stress-ng`, ~3.500 milicores) | `kubectl top` + saúde do próprio Pixie | Loja pouco afetada (p99 `GET /` 32 → 136 ms); o **Pixie teve timeout** e ficou *unhealthy* | 0 |
| C7 | Limite de CPU no `currencyservice` (20m e 50m) | Kubernetes (20m) e Ranking (50m) | 20m: pod novo em **CrashLoop**, antigo seguiu atendendo. 50m: `GET /` p50 **19 → 120 ms**, p99 → **7,2 s** | 0 |
| C9 | Alta demanda (80 usuários) | Ranking (req/s) + `kubectl top` | Demanda **7,5×** (`/product/*` 1,26 → 9,51 req/s); p99 52 → 784 ms; frontend 12m → 120m CPU | 0 |

---

## 4. Análise

### 4.1 Cada tipo de falha deixa uma assinatura diferente no Pixie

| Tipo de falha | Assinatura observada |
|---|---|
| **Latência constante** (C2, C7) | p50 **e** p99 sobem nas rotas que dependem do serviço afetado; zero erros |
| **Perda de pacotes** (C3) | p50 **normal**, p99 explode (retransmissões TCP só atingem parte das requisições) |
| **Indisponibilidade** (C4, C5) | Erros HTTP 500; rotas afetadas seguem o grafo de dependências |
| **Sobrecarga** (C9) | Req/s sobe, cauda (p99) sobe, sem erros |
| **CPU do nó** (C6) | Pouco efeito na aplicação; afeta plano de controle e a própria ferramenta |

### 4.2 Degradação silenciosa

Nos cenários C2, C3, C7 e C9 **não houve nenhum erro**: probes do Kubernetes saudáveis e todos os pods `Running`. Só a latência medida pelo eBPF revelou o problema.

### 4.3 O impacto depende da posição no grafo, não da "importância" do serviço

- Derrubar o **pagamento** (C4) afetou **uma rota** e o erro voltou rápido (*fail fast*, ~14 ms).
- Derrubar o **cache Redis** (C5) afetou **a loja inteira** e cada erro levou ~5,6 s (timeout).

### 4.4 Localizar × diagnosticar

C2 (rede) e C7 (CPU) atingiram o mesmo serviço e produziram o **mesmo padrão de rotas lentas**. O Pixie **localiza** o serviço problemático pelas rotas afetadas, mas a **causa** (rede ou CPU) exigiu cruzar com outras fontes (`kubectl top`, configuração).

### 4.5 Rotas mais expostas a falhas

`POST /cart/checkout` lidera o ranking de risco em operação normal: é a rota que atravessa mais microsserviços (checkout, payment, shipping, email, currency, cart).

---

## 5. Limitações observadas

1. **gRPC interno não decodificado** — só o HTTP/1.1 do frontend aparece em `http_events` (logs do PEM: `kProtocolHTTP2=4` × `kProtocolUnknown≈385`). Contornado medindo o tráfego interno na camada L4 (`conn_stats`).
2. **`process_stats` vazia** — CPU/memória por processo não coletada; substituída por `kubectl top`.
3. **O observador sofre junto** — num nó único, o stress de CPU (C6) causou timeout nas consultas do Pixie, travou o `etcd` e deixou o Vizier *unhealthy*.
4. **Cascata dos mecanismos de proteção** — sob disputa de CPU, os *liveness probes* reiniciaram serviços saudáveis em Python (`emailservice`, `recommendationservice`), ampliando a falha.
5. **Memória da VM (4 GB)** — exigiu reduzir os *requests* dos pods; impediu o cenário C8.
6. **Janela de 5 minutos** — capturas no meio de uma fase misturam dados de antes e depois da troca; os números deste documento vêm dos JSONs salvos ao final de cada fase.
