# medical-summary Helm chart

Umbrella chart deploying the full Medical Summary stack — backend, frontend,
database (custom pgvector/ParadeDB Postgres), and health-discovery (hd + mariadb
+ solr) — as a single Helm release. This mirrors the docker-compose installer's
single-instance-per-customer model: one release = one customer's full stack, not
a shared multi-tenant deployment.

## Versioned distribution

GitHub releases include `medical-summary-<version>.tgz` and
`medical-summary-helm-<version>.tar.gz`. The distribution contains the chart with
all subcharts, all nine required Linux/amd64 container images in a Docker-save
archive, the Gateway platform, a standalone customer-registry importer,
installation instructions, verified image provenance, and checksums. Deliver
the complete distribution, not only the inner application chart. Image layers
are kept outside the installable chart to respect Helm release-storage limits.
Chart/subchart versions and backend,
frontend, and bootstrap image tags match the product release. Database and HD
images retain their independently versioned pins.

Packaging expands the staged umbrella values with all four subcharts' defaults.
The delivered chart's `helm show values` output includes the full backend,
frontend, database, and Health Discovery settings, and the distribution includes
a matching `values-customer.yaml` to customize. This expansion is generated during
packaging; source subchart defaults remain the authoritative definitions.

Customers load the shipped images and push them into their own registry using
`import-images.py`, then install the packaged charts with the generated image
override files last in each command. They do not need this repository,
`helm dependency update`, image builds, or access to our internal/upstream image
registries. Follow the distribution's README
(source: [customer installation guide](../INSTALL.md)). Customer registry access,
Secrets, storage, cluster load-balancer infrastructure, and the HD license remain
prerequisites; the Gateway controller, CRDs, and GatewayClass are supplied.

The release workflow waits for image publication and checks every image reference
before pulling digest-pinned images and exporting their layers. It also checks
the bootstrap runner/pipeline resources in the exported installer image as
UID/GID 1000, without repulling its tag. A missing image or runner, failed image
export, or unsupported architecture blocks release publication. Source-registry
credentials are needed only by release CI/the packaging host, not the customer.

Maintainers can produce a local preview without publishing anything:

```bash
uv run python tools/package_helm_release.py \
  --version 4.18.1 --output-dir artifacts/helm-preview --charts-only
```

Full image inclusion and registry verification are the default. `--charts-only`
records `imagesIncluded: false` and creates a development preview, never a
customer deliverable. `--verify-images` can additionally resolve registry
manifests in such a preview without exporting image layers.

## Structure

```
helm/medical-summary/
  Chart.yaml, values.yaml
  templates/gateway.yaml                            # HTTP and raw TCP listeners
  templates/httproute.yaml                          # backend/frontend routing
  charts/backend/                                   # FastAPI backend
  charts/frontend/                                   # Next.js frontend
  charts/database/                                   # custom Postgres (pgvector + pg_search)
```

## Secrets

Every subchart defaults to templating its own `Secret` from `secrets.values.*`
in that subchart's `values.yaml`. This is intended for local/dev use only —
**do not commit real secret values to any values file**. For production,
create the Secret out-of-band (e.g. via your GitOps/secrets tooling) and point
`secrets.existingSecret` at it. Expected keys per subchart:

| Subchart | existingSecret keys |
|---|---|
| `backend` | `POSTGRES_PASSWORD`, `HEALTH_DISCOVERY_API_TOKEN`, `MEDICAL_DIALOG_AZURE_KEY`, `AZURE_API_KEY`, `GOOGLE_API_KEY`, `STACKIT_API_KEY`, `OAUTH2_CLIENT_ID`, `OAUTH2_CLIENT_SECRET`, `LOCAL_AUTH_SECRET`, `OAUTH2_SCOPE`, `OAUTH2_AUTHORIZATION_URL`, `OAUTH2_TOKEN_URL`, `OAUTH2_REDIRECT_URI`, `OPENID_CONNECT_CONFIG_URL`, `JWT_AUD_CLAIM`, `JWT_ISS_CLAIM` |
| `frontend` | `NEXT_PUBLIC_PATIENT_ENCRYPTION_KEY` |
| `database` | `POSTGRES_PASSWORD` |
| `health-discovery` (`mariadb.secrets.existingSecret`) | `MYSQL_ROOT_PASSWORD`, `MYSQL_PASSWORD` |

Configure the Azure endpoint under `backend.config.azureEndpoint`; the API key
remains under `backend.secrets.values.azureApiKey`.
Configure the STACKIT endpoint under `backend.config.stackitEndpoint`; its API key
is under `backend.secrets.values.stackitApiKey`. The Google API key is under
`backend.secrets.values.googleApiKey`.

Optional PKCE is configured separately with the non-secret boolean
`backend.config.oauth2PkceEnabled` (default `false`). Set it to `true` in your
customer values file, or pass `--set backend.config.oauth2PkceEnabled=true` on
Helm install/upgrade, to set `OAUTH2_PKCE_ENABLED="true"` in the backend container.
The provider must support PKCE `S256` when enabled. No additional key is needed
in an external backend Secret. Browser-bound, single-use OAuth state remains
mandatory with either setting. See [Authentication](../../readmes/AUTHENTICATION.md#optional-pkce)
for provider requirements.

Configure the remaining backend OAuth and JWT settings under `backend.secrets.values`
using the camel-case names in `charts/backend/values.yaml`. Values are passed
through as environment strings, just as in a Docker installation. Set
`backend.config.corsCustomOrigins` to a JSON array string such as `'["http://localhost:3000"]'`
or `'[]'`, not a YAML list, plain URL, or empty string. Set `localAuthSecret` to
a strong, random secret of at least 32 characters. An external backend Secret
must include all listed keys and use the same value formats. Other unused keys
can have empty values.

Set `backend.secrets.healthDiscoveryTokenSecret` to read `HEALTH_DISCOVERY_API_TOKEN`
from a separate Secret instead of the normal backend Secret. In that case the
normal backend Secret does not need the token key; all other references stay unchanged.

The `database` and `health-discovery.mariadb` Postgres/MySQL passwords must
match what's configured in `backend`'s and `health-discovery.hd`'s connection
secrets respectively — this chart does not cross-wire them automatically.

## Values layering

Instead of the compose installer's base + override + customization 3-layer
merge, use Helm's native `-f` layering:

```bash
helm install my-customer helm/medical-summary \
  -f helm/medical-summary/values.yaml \
  -f values-my-customer.yaml
```

Put per-customer image tags, resource limits, gateway settings, and
`existingSecret` references in `values-<customer>.yaml`.

## Backend configuration

Application configuration is versioned in the database and managed through the
admin UI or configuration API. Current defaults are declared in the backend and
frontend configuration models, not in a `config.json` file.

For upgrades from file-backed releases, the temporary legacy importer needs
writable `config/config.json` and `config/frontend-config.json` inputs,
`SOURCE_SOFTWARE_VERSION`, and matching historical default snapshots. Follow the
[legacy import requirements](../../README.md#temporary-legacy-configuration-import).
Do not supply these files through read-only ConfigMap or Secret mounts: the
importer deletes them after the database transaction commits. The chart rejects
legacy `config.json` overrides rather than silently ignoring them.

### Logging override

Leave `backend.configFiles` empty to use the logging configuration baked into the
backend image. To override it, choose exactly one of these sources:

- `backend.configFiles`: a map of filenames to JSON strings, rendered as a ConfigMap.
- `backend.configFilesSource.existingConfigMap`: an existing ConfigMap in the release namespace.
- `backend.configFilesSource.existingSecret`: an existing Secret in the release namespace.

Only `logging.json` is supported:

| Key | Backend container path |
|---|---|
| `logging.json` | `/code/resources/logging/logging.json` |

The file replaces the image's logging configuration completely; it is not a JSON
patch or merged with the image configuration. Start with the complete logging
configuration from the matching backend release. Neighboring resources and
questionnaires retain their image defaults.

For non-sensitive configuration, load files directly into the generated ConfigMap:

```bash
helm upgrade --install my-customer helm/medical-summary \
  --namespace medical-summary --create-namespace \
  -f values-my-customer.yaml \
  --set-file 'backend.configFiles.logging\.json=./customer-logging.json'
```

Alternatively, put the JSON strings in YAML block scalars under
`backend.configFiles`, using the literal key `logging.json`.
The chart checks supported filenames and string contents, but application-specific
JSON validity and schema compatibility must be checked before deploying. Changes
to inline files change the pod-template checksum and trigger a backend rollout.

For an externally managed ConfigMap:

```yaml
backend:
  configFilesSource:
    existingConfigMap: customer-backend-config
    keys:
      - logging.json
```

Set `existingSecret` instead of `existingConfigMap` when the files contain sensitive
values. Do not put credentials into inline chart values or ConfigMaps. External
objects must contain every listed key. The default key list contains only
`logging.json`. The chart does not create
or modify externally managed objects.

The logging override is a read-only `subPath` mount and does not affect application
configuration writes through the admin UI. Changes to an external ConfigMap/Secret
do not update existing mounts; restart the backend after updating the object:

```bash
kubectl -n medical-summary rollout restart deployment/my-customer-backend
kubectl -n medical-summary rollout status deployment/my-customer-backend
```

## Backend persistent volumes

The backend runs as UID/GID 1000, matching the released backend image. Its
`podSecurityContext` sets `runAsNonRoot`, `runAsUser`, `runAsGroup`, and `fsGroup`
so supported storage drivers make the PVCs writable by that group. The default
`fsGroupChangePolicy: OnRootMismatch` avoids repeatedly walking existing volumes.
These values are configurable for customer images or cluster requirements.

With `backend.volumeInitialization.enabled: true` (default), a non-root init
container uses the same backend image and copies shipped defaults into fresh PVCs:

- The data PVC receives only `/code/data/pdf_templates`, not other image data.
- The evaluation-config PVC receives `/code/evaluation-config`.
- Log and evaluation-result PVCs need no default files; they receive the same pod
  filesystem-group settings.

PVCs are mounted under `/seed` in the init container, leaving the image's `/code`
defaults visible. Seeding is performed only when the corresponding destination
directory is empty (ignoring filesystem `lost+found`). Populated directories are
left unchanged, so upgrades do not overwrite customer templates or configuration.
Completion markers prevent re-adding defaults that an administrator later deletes.
Pending markers and atomic file replacement allow an interrupted first copy to
resume on retry. New files are owner/group writable, not world writable.

If persistence for data or evaluation configuration is disabled, the corresponding
copy is omitted. If both are disabled, there is no init container. To manage all
volume contents externally, set `backend.volumeInitialization.enabled: false`.
Initializer resource requests/limits are configurable under
`backend.volumeInitialization.resources`. It uses the configured backend image,
so this chart change does not require rebuilding the image.

The StorageClass/CSI driver must honor `fsGroup` or its delegated mount-group
mechanism. NFS/root-squashed or other drivers without this support require the
storage administrator to pre-provision suitable group ownership and permissions;
the chart deliberately does not use a privileged/root ownership-fixing container.
For old volumes with incorrect permissions below an already-correct root,
`fsGroupChangePolicy: Always` may be required on drivers that implement it. Existing
populated directories are not backfilled: missing templates or custom evaluation
configuration must be restored or supplied deliberately by the administrator.

## Safe upgrades

Backend and Health Discovery Deployments explicitly use `Recreate`. During a
pod-template update, Kubernetes terminates the old pods before creating their
replacements. This avoids concurrent old/new pods using the same `ReadWriteOnce`
PVC on different nodes. `rollingUpdate: null` explicitly removes stored rolling
update settings when upgrading an existing release. Setting only
`RollingUpdate.maxSurge: 0` is not equivalent: a replacement can be created while
an old pod is still terminating and holding its volume.

Plan a maintenance window: the backend and HD are unavailable during termination,
volume detach/attach, and application startup. Keep `backend.replicaCount: 1`; HD
already has one replica. `ReadWriteOnce` restricts mounting to one node, not one
pod, and is not a substitute for the single-instance deployment model. Frontend
rolling updates and database/MariaDB/Solr StatefulSets are unchanged. Recreate is
also retained when backend or HD persistence is disabled.

Back up databases and persistent data, verify image/schema compatibility, and
update the customer values before upgrading. For a local checkout:

```bash
helm dependency update helm/medical-summary
helm upgrade my-customer helm/medical-summary \
  --namespace medical-summary \
  --reset-then-reuse-values -f values-my-customer.yaml \
  --wait --wait-for-jobs --timeout 30m
```

Keep the release name, namespace, and PVC names stable. Allow a longer timeout if
the CSI driver, HD startup, or bootstrap Job needs it. A Helm rollback does not
undo database migrations or volume writes; use a version-compatible recovery plan
rather than assuming an image rollback restores data.

Recreate protects controller-driven updates, including `rollout restart`, not
manual pod deletion or node failure. The CSI driver still has to detach a volume
before attaching it elsewhere; failed nodes or stale attachments may require
storage-operator intervention. Do not force-delete old pods or detach volumes
from a node that is still using them.

Before customer rollout, test on a staging multi-node cluster with the customer's
StorageClass and disposable data: update a Deployment's pod-template node selector
to move it between two eligible nodes. Verify that the old pod terminates before
the replacement starts, the PVC contents survive, and the replacement becomes
Ready without a persistent multi-attach error. Chart regression tests cover the
rendered strategy with persistence on/off; Kubernetes server dry-run validates
the transition from existing RollingUpdate settings but cannot verify CSI detach
behavior or pod termination ordering.

## Gateway API

The chart uses `gateway.networking.k8s.io/v1` `Gateway` and `HTTPRoute` resources,
not an Ingress. The release distribution includes a separately installed pinned
Envoy Gateway Helm chart, Gateway API/TCPRoute and Envoy CRDs, and GatewayClass.
Follow the distribution README to install the platform once per cluster before
deploying this application, or reuse compatible customer-managed infrastructure.
The controller must provide a `GatewayClass`; the default
`gateway.className: eg` is the conventional Envoy Gateway class name. Override it
with your installed class. The application chart itself does not own cluster-wide
platform resources. See the [Gateway API implementation list](https://gateway-api.sigs.k8s.io/implementations/).

Check the prerequisites:

```bash
kubectl get crd gateways.gateway.networking.k8s.io httproutes.gateway.networking.k8s.io
kubectl get gatewayclass
```

The chart creates a release-owned Gateway with an HTTP listener on port 80.
It does not supply an HTTPS listener or application certificates; the customer
owns HTTPS termination and certificate renewal outside this distribution.
The HTTPRoute preserves the request paths and routes
`/medical-summary-api` to the backend and `/` to the frontend. Service ports are
taken from the corresponding subchart values.

```yaml
global:
  hostname: medical-summary.example.com
gateway:
  enabled: true
  className: eg
```

`global.hostname` is shared by the Gateway, HTTPRoute, and frontend's default
public API URL, which defaults to `http://<global.hostname>/medical-summary-api`.
When the customer serves the site through its own HTTPS proxy, explicitly set
`frontend.config.nextPublicBaseUrl` to the public HTTPS API URL and configure the
backend CORS origins for that public origin. Preserve Host/path/forwarded headers
and WebSocket support at the customer proxy; keep direct HTTP private. Legacy
`gateway.tls` settings are ignored. Set `gateway.enabled: false` for
port-forward-only deployments.

When `health-discovery.enabled` is true, the HTTPRoute also forwards
`/health-discovery` unchanged to the Health Discovery Service on port 8080.
Open `/health-discovery/` on the same Gateway hostname and port as the application.
This exposes the HD UI and API; configure HD authentication and include this path
behind the customer's HTTPS termination. The rule is omitted when Health
Discovery is disabled.

To attach to an existing Gateway instead of creating one:

```yaml
gateway:
  existingGateway:
    name: shared-gateway
    namespace: gateway-system
    sectionName: http
```

With `existingGateway.name` set, the chart creates routes but not the Gateway.
The namespace and HTTP listener section name are optional. The existing listener must accept the
configured hostname and allow routes from the release namespace through its
`allowedRoutes` settings. Its listeners are managed outside this chart; attach to
an HTTP listener for the supplied deployment. Set the frontend public API URL
explicitly when the customer's external URL uses HTTPS.

For upgrades from the old chart, replace `ingress.*` settings with `gateway.*`
and `global.ingressHost` with `global.hostname`. Use
`helm upgrade --reset-then-reuse-values` to load the new chart defaults while
retaining your saved release settings. Explicitly set `gateway.enabled: false`
if the old deployment disabled its ingress. The upgrade removes the old Ingress,
so prepare the Gateway platform and customer HTTPS boundary before switching routing.

After deployment, check acceptance and address provisioning:

```bash
kubectl -n <namespace> get gateway,httproute
kubectl -n <namespace> describe gateway <release>
kubectl -n <namespace> describe httproute <release>
```

For an existing Gateway, inspect that Gateway in its own namespace instead.

## HL7 MLLP (port 2575)

Gateway API routing for MLLP is always included when the Gateway and backend
are enabled. The port and listener name can be customized in customer values:

```yaml
gateway:
  mllp:
    port: 2575
    sectionName: mllp
```

The chart adds a raw TCP listener to its Gateway and creates a
`gateway.networking.k8s.io/v1` TCPRoute to the backend Service's configured
`backend.service.mllpPort` (default 2575). There is no MLLP enable/disable switch;
legacy `gateway.mllp.enabled` values have no effect and should be removed.
HTTP routes are unchanged. The external listener
port can differ from the backend port. Raw TCP has no HTTP hostname matching, so
the listener deliberately has no `hostname`.

The Gateway controller must support TCPRoute, and its experimental-channel CRD
must be installed with the version supported by that controller. The supplied
Envoy Gateway platform supports this route and bundles compatible experimental
CRDs. Check the prerequisite before upgrading:

```bash
kubectl get crd tcproutes.gateway.networking.k8s.io
```

For a shared Gateway, `gateway.mllp.sectionName` identifies its TCP listener;
`gateway.existingGateway.sectionName` continues to identify the HTTP listener.
The shared Gateway's owner must provide a TCP listener on the desired port, allow
TCPRoute, and permit routes from this release's namespace. The chart does not
modify a shared Gateway.

Deploy with saved release values and the new chart defaults:

```bash
helm dependency update helm/medical-summary
helm upgrade ms-test helm/medical-summary --namespace ms-test \
  --reset-then-reuse-values \
  --wait --timeout 30m
```

For customer deployments, use the corresponding release/namespace and include
`-f values-my-customer.yaml` for customer configuration. An upgrade also
applies other pending chart changes; follow the maintenance procedure above.

Check the Gateway's `mllp` listener and the TCPRoute's `Accepted` and `ResolvedRefs`
conditions, then obtain the Gateway address:

```bash
kubectl -n ms-test describe gateway ms-test
kubectl -n ms-test describe tcproute ms-test-mllp
kubectl -n ms-test get gateway ms-test \
  -o jsonpath='{.status.addresses[*].value}{"\n"}'
```

The controller-managed Gateway LoadBalancer must have a routable address, and
firewall rules must permit the configured TCP port. If its external IP is pending,
the TCPRoute alone cannot make it externally reachable: provide a cloud load
balancer, MetalLB, or an equivalent cluster load-balancer implementation. For
local Docker-driver Minikube testing, `minikube tunnel -p ms-helm` supplies
LoadBalancer reachability while running and may require host administrator access.
Customer deployments should use their managed load-balancer infrastructure,
not a backend port-forward or a local tunnel.

Send a plain HL7 message file to the Gateway address, not to the backend pod:

```bash
uv run --no-sync mllp_send --loose --port 2575 \
  --file /path/to/message.hl7 <gateway-address>
```

The sender adds MLLP framing and prints the acknowledgement. Customer HTTPS
termination does not encrypt this TCP listener, and MLLP provides no authentication. Restrict
access to trusted sender networks using private load-balancer placement, firewall
allowlists, or a VPN; do not expose patient messages over an untrusted network.
Keep the backend at one replica until MLLP leader-aware routing is implemented.

## Block-volume startup

For a fresh PostgreSQL filesystem with a `lost+found` directory, set
`database.config.postgresDataDirectory: /var/lib/postgresql/data/pgdata`.
The chart passes this as `PGDATA` without changing the PVC or mount path.
The default is empty, retaining the image's original data directory. Do not
change this setting for an initialized database unless it points to its existing
data: selecting another directory does not migrate the database.

HD, MariaDB, and Solr default to Pod volume groups 1000, 999, and 8983, matching
the delivered images. Their `podSecurityContext` maps are configurable under
`health-discovery.hd`, `health-discovery.mariadb`, and `health-discovery.solr`.
The storage driver must honor `fsGroup`; otherwise an administrator must prepare
group-writable volumes. Override the groups for different image identities;
`podSecurityContext: false` omits the context for administrator-managed volumes.
`fsGroupChangePolicy: Always` can repair mismatched descendant permissions when
the volume root already has the expected group. Do not disable health probes
to work around startup permission errors.

## Health Discovery resources

Enable `health-discovery.enabled` to deploy Health Discovery, MariaDB, and Solr.
The Health Discovery pod requests and limits 16 GiB of RAM, with
`health-discovery.hd.platformMaxMem: "14g"` reserving room for JVM overhead.
MariaDB, Solr, the application, and Kubernetes need additional memory; use at
least 24 GiB for the local Minikube cluster. With the Docker driver, check the
actual node-container memory limit rather than relying on advertised node RAM.

All three workloads use `global.imagePullSecrets`. Supply non-empty
`health-discovery.mariadb.secrets.values.rootPassword` and `password`, or provide
an existing Secret with `MYSQL_ROOT_PASSWORD` and `MYSQL_PASSWORD`. Health
Discovery uses that same database-password Secret. Its startup probe allows up
to ten minutes for initialization before readiness and liveness checks begin.

By default the chart only deploys the containers. Either initialize Health Discovery
manually and set `backend.secrets.values.healthDiscoveryApiToken`, or enable the
bootstrap Job below.

## Health Discovery bootstrap

### License-only deployment

Put your actual Averbis license file at `$HOME/.config/medical-summary/license.lic`,
outside this repository and the Docker build context. Restrict the directory to
your user and the file to mode 600. The filename is a local convention: Kubernetes
stores it under the `license.lic` key of `bootstrap.licenseSecret` and the Job mounts
it read-only at `/bootstrap/license/license.lic`. Do not put a license into chart
values, a ConfigMap, Git, or a container image.

Create or update the license Secret without printing its contents:

```bash
kubectl --context ms-helm -n ms-test create secret generic hd-license \
  --from-file=license.lic="$HOME/.config/medical-summary/license.lic" \
  --dry-run=client -o yaml | kubectl --context ms-helm -n ms-test apply -f -
```

For a packaged release, retain its matching bootstrap image and provision the
`hd-admin` and `hd-token` Secrets described below; no image build is needed.
The following commands build/use an unreleased local development image:

```bash
helm dependency update helm/medical-summary
helm upgrade --install ms-test helm/medical-summary \
  --kube-context ms-helm --namespace ms-test --reset-then-reuse-values \
  --set bootstrap.enabled=true \
  --set bootstrap.initializePipelines=false \
  --set-string bootstrap.image.repository=medical-summary-installer \
  --set-string bootstrap.image.tag=helm-bootstrap \
  --set-string bootstrap.licenseSecret=hd-license \
  --set-string bootstrap.adminSecret=hd-admin \
  --set-string backend.secrets.healthDiscoveryTokenSecret=hd-token \
  --wait --wait-for-jobs --timeout 60m
```

The Job uploads the license through the HD API, reuses or persists the API token,
and refreshes the backend token reference. It does not create or alter projects
or pipelines in this mode. Updating the Secret alone does not upload a license:
run the Helm upgrade again to launch a new bootstrap Job with the new file.
For full initialization later, set `bootstrap.initializePipelines=true`.
The default remains full initialization.

### Full initialization

The opt-in `bootstrap.enabled` Job uploads a license, creates the configured backend
project if missing, installs missing Medical Summary pipelines, ensures they and
`pathology` are started, and refreshes the backend pods to read the generated token.
It uses the `averbis` SDK, not Docker Compose or the Docker socket.

Existing projects, pipeline configurations, and tokens are preserved. Only new
pipelines receive `bootstrap.pipelineInstances` (default 1); `deid_tag` always has
one instance. The Job is not a pipeline migration or credential-rotation tool.
License upload runs on every bootstrap, so an updated mounted license is applied.
An invalid existing API token fails the Job rather than silently rotating it.

The versioned distribution pins a published installer image containing
`scripts/bootstrap_health_discovery.py` and the bundled pipeline resources.
Keep those defaults for customer installations. To test unreleased source changes
locally, build/load an image from the repository root:

```bash
docker build -f installer/Dockerfile -t medical-summary-installer:helm-bootstrap .
minikube -p ms-helm image load medical-summary-installer:helm-bootstrap
```

For a customer registry mirror, mirror the released installer image and override
`bootstrap.image.repository` and `global.imagePullSecrets`, preserving its release
tag. Bootstrap still requires a non-empty tag, set by the release packager.

Provision these input Secrets outside Helm in the release namespace. Use your
secret manager in production. Do not commit licenses or passwords.

| Secret | Required keys |
|---|---|
| `bootstrap.licenseSecret` | `license.lic` |
| `bootstrap.adminSecret` | `HD_ADMIN_USERNAME`, `HD_ADMIN_PASSWORD` |
| `backend.secrets.healthDiscoveryTokenSecret` | `HEALTH_DISCOVERY_API_TOKEN`, initially empty for a new HD instance |

The admin credentials must authenticate against the target Health Discovery instance.

For local setup, using files prepared securely on your machine:

```bash
kubectl --context ms-helm -n ms-test create secret generic hd-license \
  --from-file=license.lic=/secure/license.lic
kubectl --context ms-helm -n ms-test create secret generic hd-admin \
  --from-env-file=/secure/hd-admin.env
kubectl --context ms-helm -n ms-test create secret generic hd-token \
  --from-literal=HEALTH_DISCOVERY_API_TOKEN=
```

Create the empty token Secret only for a fresh instance: never overwrite a populated
token Secret on upgrade. The Job persists a newly generated token before license and
pipeline initialization, allowing retries to reuse it after a later step fails.
The token Secret is not rendered or owned by Helm. Its contents must also be excluded
from any external reconciliation that would reset them to an empty value.

Enable initialization while retaining existing local release settings:

```bash
helm dependency update helm/medical-summary
helm upgrade --install ms-test helm/medical-summary \
  --kube-context ms-helm --namespace ms-test --reset-then-reuse-values \
  --set bootstrap.enabled=true \
  --set-string bootstrap.image.repository=medical-summary-installer \
  --set-string bootstrap.image.tag=helm-bootstrap \
  --set-string bootstrap.licenseSecret=hd-license \
  --set-string bootstrap.adminSecret=hd-admin \
  --set-string backend.secrets.healthDiscoveryTokenSecret=hd-token \
  --wait --wait-for-jobs --timeout 60m
```

The Job uses a release-revision suffix to avoid immutable Job updates. It runs as an
ordinary Job, not a post-install hook, so it can initialize HD while the backend
starts. Its ServiceAccount can only get/patch the named token Secret and patch the
named backend Deployment. It cannot create or enumerate Secrets. Input Secrets are
mounted or injected by Kubernetes; credentials and token values are never printed.
After every successful run, a token Secret resource-version annotation ensures
the backend consumes the current token. Job success also requires every pipeline
to reach the started state. Check the backend rollout after the Job if deploying
without Helm's wait flags.

`bootstrap.timeoutSeconds` bounds each SDK availability/pipeline wait (default 600).
`activeDeadlineSeconds` caps the entire Job (default 3600), `backoffLimit` bounds
retries (default 2), and `ttlSecondsAfterFinished` cleans up finished Jobs after
one day. Inspect progress without printing Secrets:

```bash
kubectl --context ms-helm -n ms-test get jobs -l app.kubernetes.io/name=health-discovery-bootstrap
kubectl --context ms-helm -n ms-test logs job/ms-test-hd-bootstrap-<release-revision>
kubectl --context ms-helm -n ms-test rollout status deployment/ms-test-backend
```

## DB migrations

The backend image's `entrypoint.sh` runs `scripts/run-migrations.sh`
unconditionally before starting the server, same as in docker-compose. This
chart does not add a separate migration Job/initContainer — keep
`backend.replicaCount` at `1` (the default) to avoid concurrent migration
races, matching the compose installer's single-instance assumption.

The backend startup probe checks `/medical-summary-api/health` every 10 seconds
and allows up to 60 failures (approximately 10 minutes) for migrations and worker
initialization. Readiness and liveness probes start only after the startup probe
succeeds. Override `backend.startupProbe` to tune this allowance for your cluster.

## Validation

```bash
helm dependency update helm/medical-summary
helm lint helm/medical-summary
helm template my-customer helm/medical-summary -f values-my-customer.yaml
```
