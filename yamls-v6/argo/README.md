# Argo CD on MicroK8s

This lesson targets your existing MicroK8s cluster, including single-node labs.
It does not use EKS, AWS credentials, worker-scaling scripts, ECR, or cloud load
balancers. The shared, independently installable Helm chart now lives at
[helm/classroom-web](../helm/classroom-web/), not `argo/chart`.

Run commands from the workspace root (the directory containing `argo` and
`helm`). Run Bash commands on the MicroK8s host, WSL, or Git Bash. PowerShell
commands are shown without Bash line continuations.

## 1. Prepare access

On the MicroK8s host, verify the cluster and enable DNS:

```bash
microk8s status --wait-ready
microk8s enable dns
microk8s kubectl get nodes -o wide
```

Run as a user authorized to use MicroK8s. If using the bundled clients, replace
`kubectl` with `microk8s kubectl` and `helm` with `microk8s helm3` in subsequent
commands; enable Helm with `microk8s enable helm3`.

On a workstation, install kubectl and Helm 3+, securely import the kubeconfig
exported by `microk8s config`, and select its context:

```powershell
kubectl config get-contexts
kubectl config use-context microk8s
kubectl get nodes -o wide
```

Use the actual context name if you renamed it. The kubeconfig API-server address
must be reachable from the workstation. Do not commit kubeconfig or credentials.
No ingress or storage addon is required. Ensure there is spare capacity for
Argo CD as well as your lab workloads; one node is supported, not a guarantee of
sufficient resources.

## 2. Install the chart without Argo CD

```powershell
helm lint .\helm\classroom-web --strict
helm upgrade --install classroom .\helm\classroom-web --namespace helm-demo --create-namespace --wait --timeout 5m
kubectl -n helm-demo get deployment,pods,service,configmap
```

Open `http://NODE_IP:30096` using a reachable MicroK8s node IP. See
[the chart README](../helm/classroom-web/README.md) for values, packaging,
rollback, ClusterIP mode, and cleanup. No Argo CD installation is needed.

## 3. Install Argo CD

```bash
bash argo/install-argocd.sh
```

The installer uses `microk8s kubectl` when available. Otherwise it explicitly
uses the `microk8s` kubeconfig context, not whichever cluster happens to be
current. For a renamed workstation context:

```bash
MICROK8S_CONTEXT=my-microk8s bash argo/install-argocd.sh
```

The installer waits for ready nodes, creates `argocd` and `gitops-demo`, and
installs the pinned Argo CD `v3.5.6` non-HA manifest using server-side apply.
It does not switch your current context or enforce a two-node minimum.
Internet access is needed for manifests and images.

Run the following against the same MicroK8s context. In PowerShell, retrieve the
initial password and forward the UI:

```powershell
$encoded = kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}'
[System.Text.Encoding]::UTF8.GetString([System.Convert]::FromBase64String($encoded))
kubectl -n argocd port-forward svc/argocd-server 8080:443
```

In Bash, the password command is:

```bash
kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' | base64 --decode; echo
```

Open **https://localhost:8080**, accept the lab self-signed certificate, and
log in as `admin`. Keep the password private and change it after first login.
The UI remains ClusterIP with localhost-only port-forwarding; it is not exposed
through NodePort. If running remotely, use a local kubectl port-forward or an
SSH tunnel, rather than exposing the UI on all network interfaces.

## 4. Publish the chart to Git

Argo CD cannot read a chart from your workstation. Publish the intended lab
files to a repository you own, keeping `argo` and `helm` at the repository root.
For the simplest lesson, use a public repository containing only safe lab files;
never upload secrets, kubeconfig, archives, or unrelated files.

Edit **both** placeholder repository URLs in [application.yaml](application.yaml)
to your real URL and adjust `targetRevision` if the branch is not `main`.
The source path is `helm/classroom-web`. If this workspace is nested within your
repository, prefix that path with the workspace's repository-relative directory.
Private repositories require Argo CD repository credentials configured separately;
do not place them in the Application manifest.

```powershell
kubectl apply -f .\argo\application.yaml
kubectl -n argocd get application classroom -w
```

Stop the watch after STATUS is `Synced` and HEALTH is `Healthy`. Then:

```powershell
kubectl -n gitops-demo get deployment,pods,service,configmap
kubectl get nodes -o wide
```

Open `http://NODE_IP:30097`. The Application overrides the chart's NodePort so it
can coexist with the standalone Helm release on port 30096. Allow the chosen
TCP ports only from trusted lab clients; this demo serves plain HTTP.

The AppProject permits only the configured repository and ConfigMaps, Services,
and Deployments in `gitops-demo`. The installer creates the namespace first;
the Application deliberately cannot create cluster-scoped resources.

## 5. GitOps and self-healing

Change `message` in [the chart values](../helm/classroom-web/values.yaml),
commit, and push. Argo CD polls Git periodically; request an immediate refresh:

```powershell
kubectl -n argocd annotate application classroom argocd.argoproj.io/refresh=hard --overwrite
kubectl -n argocd get application classroom -w
```

The changed page checksum causes a rollout. Show drift correction:

```powershell
kubectl -n gitops-demo scale deployment gitops-demo --replicas=2
kubectl -n gitops-demo get deployment gitops-demo -w
```

Argo CD restores the replica count from Git. It uses Helm to **render**
manifests, not to create a Helm release; `helm list` does not show the
Argo-managed application. Do not run Helm upgrades against Argo-owned resources.

## Troubleshooting

```powershell
kubectl -n argocd describe application classroom
kubectl -n argocd get pods
kubectl -n argocd logs statefulset/argocd-application-controller --tail=50
kubectl -n gitops-demo get events --sort-by=.lastTimestamp
```

Pending Pods usually need more capacity or compatible node scheduling settings.
Image pulls and repository access need working DNS and outbound access.
If NodePort is unreachable, verify the Service endpoints, node IP, host/network
firewall, and port allocation. A local connectivity check can bypass NodePort:

```powershell
kubectl -n gitops-demo port-forward svc/gitops-demo 8082:80
```

Open `http://localhost:8082` while the terminal stays running.

## Cleanup

The Application has no cascade-deletion finalizer. Delete it first to stop
reconciliation, then remove only its named workloads and project:

```powershell
kubectl -n argocd delete application classroom
kubectl -n gitops-demo delete deployment,service gitops-demo
kubectl -n gitops-demo delete configmap gitops-demo-page
kubectl -n argocd delete appproject classroom
```

To remove the separate Helm release:

```powershell
helm uninstall classroom -n helm-demo --wait
```

Namespaces are left intact to avoid deleting other workloads. To uninstall Argo
CD itself, use its upstream uninstall guidance only after checking for other
Applications and users. Argo CD's CRDs and cluster RBAC are cluster-wide; do not
blindly delete them on a reused MicroK8s cluster.
