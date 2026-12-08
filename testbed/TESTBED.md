# Testbed — configurações para replicação

| Arquivo | Conteúdo |
|---|---|
| `testbed.env` | Parâmetros do ambiente usado nos experimentos (perfil, CPUs, memória, namespace, *requests*) |
| `start-testbed.sh` | Sobe ou religa o testbed completo: rede do host, Minikube kvm2 + Flannel, metrics-server, Boutique e ajuste de recursos |
| `kubernetes-manifests.yaml` | Manifesto da Google Online Boutique **fixado na versão v0.10.7** (a usada nos experimentos) |
| `debug-netadmin-profile.json` | Perfil do container efêmero (`kubectl debug --custom`) que permite aplicar `tc netem` nos pods não-root da Boutique |

## Ambiente de referência

| Camada | Configuração |
|---|---|
| Host | Arch Linux nativo, 8 GB de RAM (testado também o procedimento para Ubuntu) |
| Virtualização | Minikube, driver **kvm2** (QEMU/KVM), 4 vCPUs, 4 GB |
| Kubernetes | v1.35, CNI **Flannel**, metrics-server |
| Observabilidade | Pixie (Vizier: PEM, Kelvin, Query Broker) + Cosmic Cloud |
| Aplicação | Online Boutique v0.10.7 (11 microsserviços + loadgenerator Locust, 10 usuários) |
| Falhas | `tc netem` (nicolaka/netshoot), `stress-ng` (alexeiled/stress-ng), `kubectl` |

## Uso

```bash
chmod +x testbed/start-testbed.sh
./testbed/start-testbed.sh
```

Instalação das dependências do zero: ver [`../installation.md`](../installation.md).
