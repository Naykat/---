# Task A — Load Balancer и Autoscaling

## Описание

Terraform создаёт инфраструктуру в Google Cloud:

* 3 постоянные виртуальные машины
* группа автоскейлинга (MIG) из временных (preemptible) VM
* autoscaler по CPU (60%)
* HTTP load balancer

При росте нагрузки создаются дополнительные VM.

---

## Запуск

```bash
terraform init
terraform validate
terraform plan
terraform apply
```

Ввести `project_id` при запросе.

---

## Проверка

Получить адрес:

```bash
terraform output url
```

Открыть в браузере или:

```bash
curl $(terraform output -raw url)
```

---

## Тест автоскейлинга

Подключиться к VM:

```bash
gcloud compute ssh INSTANCE_NAME --zone=us-central1-a
```

Создать нагрузку:

```bash
stress-ng --cpu 2 --timeout 300s
```

Проверить количество VM:

```bash
gcloud compute instance-groups managed list-instances autoscale-mig --zone=us-central1-a
```

---

## Ожидаемый результат

* при низкой нагрузке — минимум VM
* при высокой — создаются новые
* после снижения нагрузки — уменьшаются

---

## Удаление

```bash
terraform destroy
```

---

## Кратко

3 VM работают постоянно, дополнительные создаются автоматически при росте CPU.
