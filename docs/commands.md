gcloud container clusters list

gcloud container clusters create ece9016-cluster \
  --zone us-central1-a \
  --num-noFailed due to GCP quota limit:
`Quota 'SSD_TOTAL_GB' exceeded. Limit: 250.0 in region us-central1.`

gcloud container clusters delete ece9016-cluster --zone us-central1-a

gcloud auth login
`session 过期token 失效 或切换环境后丢登录状态`

gcloud container clusters create ece9016-cluster \
  --zone us-central1-a \
  --num-nodes=3 \
  --disk-size=30
  `During cluster creation, we encountered a GCP quota limitation (SSD_TOTAL_GB).The default disk size exceeded the quota, so I adjusted the node disk size to 30GB to fit within the limits.`

gcloud container clusters get-credentials ece9016-cluster --zone us-central1-a

kubectl get nodes
