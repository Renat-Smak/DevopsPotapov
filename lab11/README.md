# ЛР № 11. Kubernetes, вариант 10

В кластере kind работает «Аптека» из ЛР № 6 с дополнительным маршрутом GET /health. Хранилище находится в памяти каждого процесса. Масштабирование демонстрирует доступность HTTP, общей базы у реплик нет. Отдельно собирается и загружается исходный образ счётчика из ЛР № 9 (каталог lab09).

## Автоматический запуск

В Linux с Docker, kind, kubectl, Bash и curl выполните из каталога lab11:

```bash
bash verify.sh
```

Сценарий использует отдельный KUBECONFIG, создаёт одноузловой кластер и удаляет его при выходе. Нужен свободный локальный порт 18080. Для запуска через GitHub Actions поместите verify-kubernetes.yml в .github/workflows/lab11-kubernetes.yml в корне репозитория и отправьте изменения в ветку lab11-kubernetes. Успешный прогон заканчивается строкой PASS: 1-7.

## Ручное выполнение в отдельном учебном кластере

```bash
export KUBECONFIG="$(mktemp -d)/config"
kind create cluster --name lab11 --wait 120s
docker build -t counter:lab09 lab09
docker build --build-arg VERSION=1.0.0 -t pharmacy:1.0.0 .
docker build --build-arg VERSION=1.1.0 -t pharmacy:1.1.0 .
kind load docker-image --name lab11 counter:lab09 pharmacy:1.0.0 pharmacy:1.1.0
kubectl apply -f deployment.yaml
kubectl rollout status deployment/pharmacy
kubectl get pods
kubectl apply -f service.yaml
kubectl port-forward svc/pharmacy 18080:80 &
pf=$!
sleep 2
curl -i http://127.0.0.1:18080/health
kill "$pf"
for n in 4 2; do
  kubectl scale deployment/pharmacy --replicas="$n"
  kubectl rollout status deployment/pharmacy
  kubectl get pods
done
kubectl set image deployment/pharmacy pharmacy=pharmacy:1.1.0
kubectl rollout status deployment/pharmacy
kubectl get pods -o wide
kubectl rollout undo deployment/pharmacy
kubectl rollout status deployment/pharmacy
kubectl get pods -o custom-columns=NAME:.metadata.name,IMAGE:.spec.containers[0].image
sed 's/pharmacy:1.0.0/pharmacy:missing-lab11/' deployment.yaml | kubectl apply -f -
kubectl get pods -w
```

При ImagePullBackOff прервите наблюдение сочетанием Ctrl+C. В Events найдите отказ при загрузке образа. После восстановления сравните имена подов до и после удаления.

```bash
kubectl describe pod "$(kubectl get pods | awk '$3=="ImagePullBackOff"{print $1; exit}')"
kubectl apply -f deployment.yaml
kubectl rollout status deployment/pharmacy
kubectl get pods
kubectl delete pod "$(kubectl get pods -l app=pharmacy -o jsonpath='{.items[0].metadata.name}')"
kubectl rollout status deployment/pharmacy
kubectl get pods
kubectl apply -f pdb.yaml
kubectl wait pdb/pharmacy --for=jsonpath='{.status.disruptionsAllowed}'=1 --timeout=60s
kubectl get pdb
kubectl drain lab11-control-plane --pod-selector=app=pharmacy --ignore-daemonsets --timeout=25s
kubectl get pods
kubectl get pdb
kubectl uncordon lab11-control-plane
kubectl rollout status deployment/pharmacy
kubectl get pods
kind delete cluster --name lab11
```

Тайм-аут drain ожидается. На единственном узле планирование приостановлено, замена остаётся Pending. PDB разрешает первое выселение, а второе блокирует до восстановления доступности. В verify.sh дополнительно проверяется ответ /health в этот момент. Прямое удаление пода из задания 6 не проходит через Eviction API.
