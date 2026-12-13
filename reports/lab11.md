# ЛР № 11. Оркестрация контейнеров в Kubernetes

Вариант 10. Сервис «Аптека» и PodDisruptionBudget.

[Исходники и порядок запуска](../lab11) · [Журнал GitHub Actions](https://github.com/Renat-Smak/DevopsPotapov/actions/runs/49144937805)

## Результаты проверки в kind

1. **Deployment.** В одноузловой кластер загрузили образ счётчика из ЛР № 9 и две версии «Аптеки». Запустили две реплики «Аптеки». Обе прошли проверку готовности на /health.
2. **Service.** Через port-forward с порта 18080 на порт 80 сервиса ClusterIP получили HTTP 200 и ответ `ok`.
3. **Масштабирование.** При увеличении числа реплик до четырёх ReplicaSet создал два дополнительных пода, при возврате к двум удалил лишние.
4. **Обновление.** Обе реплики перешли с 1.0.0 на 1.1.0. После rollout undo оба пода снова использовали 1.0.0. При maxSurge=1 и maxUnavailable=0 контроллер сначала дожидается доступности новой реплики, затем убирает старую.
5. **Диагностика.** Тег missing-lab11 вызвал ImagePullBackOff. В Events зарегистрирована ошибка загрузки образа из Docker Hub (pull access denied). После применения исходного манифеста остались две готовые реплики 1.0.0.
6. **Восстановление.** После удаления пода с суффиксом jv5dp контроллер создал под nbm92, восстановив заданные две реплики.
7. **Добровольное выселение.** При minAvailable=1 команда drain выселила одну реплику. Вторая попытка получила отказ из-за PDB. На единственном узле планирование было приостановлено, и замена ожидала в Pending. Пока работала одна реплика, /health вернул HTTP 200. После uncordon обе реплики стали готовы.

## Фрагменты журнала проверки PDB

```text
NAME       MIN AVAILABLE   MAX UNAVAILABLE   ALLOWED DISRUPTIONS   AGE
pharmacy   1               N/A               1                     0s
NAME       MIN AVAILABLE   MAX UNAVAILABLE   ALLOWED DISRUPTIONS   AGE
pharmacy   1               N/A               0                     26s
NAME                        READY   STATUS    RESTARTS   AGE
pharmacy-768dd867f4-nbm92   1/1     Running   0          30s
pharmacy-768dd867f4-xjnfk   0/1     Pending   0          26s
HTTP/1.1 200 OK
node/lab11-2252-control-plane uncordoned
NAME                        READY   STATUS    RESTARTS   AGE
pharmacy-768dd867f4-nbm92   1/1     Running   0          35s
pharmacy-768dd867f4-xjnfk   1/1     Running   0          31s
NAME       MIN AVAILABLE   MAX UNAVAILABLE   ALLOWED DISRUPTIONS   AGE
pharmacy   1               N/A               1                     31s
PASS: 1-7
```

PDB ограничивает выселения через Eviction API. Прямое удаление пода в задании 6 не проходит через этот механизм.
