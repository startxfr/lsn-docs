{{/*
Expand the name of the chart.
*/}}
{{- define "impress.name" -}}
{{- default .Chart.Name .Values.nameOverride | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/*
Create a default fully qualified app name.
We truncate at 63 chars because some Kubernetes name fields are limited to this (by the DNS naming spec).
If release name contains chart name it will be used as a full name.
*/}}
{{- define "impress.fullname" -}}
{{- if .Values.fullnameOverride }}
{{- .Values.fullnameOverride | trunc 63 | trimSuffix "-" }}
{{- else }}
{{- $name := default .Chart.Name .Values.nameOverride }}
{{- if contains $name .Release.Name }}
{{- .Release.Name | trunc 63 | trimSuffix "-" }}
{{- else }}
{{- printf "%s-%s" .Release.Name $name | trunc 63 | trimSuffix "-" }}
{{- end }}
{{- end }}
{{- end }}

{{/*
Create chart name and version as used by the chart label.
*/}}
{{- define "impress.chart" -}}
{{- printf "%s-%s" .Chart.Name .Chart.Version | replace "+" "_" | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/*
impress.labels
*/}}
{{- define "impress.labels" -}}
helm.sh/chart: {{ include "impress.chart" . }}
{{ include "impress.selectorLabels" . }}
{{- if .Chart.AppVersion }}
app.kubernetes.io/version: {{ .Chart.AppVersion | quote }}
{{- end }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
{{- end }}

{{/*
Selector labels
*/}}
{{- define "impress.selectorLabels" -}}
app.kubernetes.io/name: {{ include "impress.name" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end }}

{{/*
transform dictionary of environment variables
Usage : {{ include "impress.env.transformDict" .Values.envVars }}

Example:
envVars:
  # Using simple strings as env vars
  ENV_VAR_NAME: "envVar value"
  # Using a value from a configMap
  ENV_VAR_FROM_CM:
    configMapKeyRef:
      name: cm-name
      key: "key_in_cm"
  # Using a value from a secret
  ENV_VAR_FROM_SECRET:
    secretKeyRef:
      name: secret-name
      key: "key_in_secret"
*/}}
{{- define "impress.env.transformDict" -}}
{{- range $key, $value := . }}
- name: {{ $key | quote }}
{{- if $value | kindIs "map" }}
  valueFrom: {{ $value | toYaml | nindent 4 }}
{{- else }}
  value: {{ $value | quote }}
{{- end }}
{{- end }}
{{- end }}


{{/*
impress env vars
*/}}
{{- define "impress.common.env" -}}
{{- $topLevelScope := index . 0 -}}
{{- $workerScope := index . 1 -}}
{{- include "impress.env.transformDict" $workerScope.envVars -}}
{{- end }}

{{/*
impress backend django env vars - combines common backend.envVars with backend.django.envVars
*/}}
{{- define "impress.backend.django.env" -}}
{{- $topLevelScope := index . 0 -}}
{{- $workerScope := index . 1 -}}
{{- include "impress.env.transformDict" $workerScope.envVars -}}
{{- include "impress.env.transformDict" (($workerScope.django | default dict).envVars | default dict) -}}
{{- end }}

{{/*
impress celery env vars - combines common backend.envVars with backend.celery.envVars
*/}}
{{- define "impress.backend.celery.env" -}}
{{- $topLevelScope := index . 0 -}}
{{- $workerScope := index . 1 -}}
{{- include "impress.env.transformDict" $workerScope.envVars -}}
{{- include "impress.env.transformDict" ($workerScope.celery.envVars | default dict) -}}
{{- end }}

{{/*
Common labels

Requires array with top level scope and component name
*/}}
{{- define "impress.common.labels" -}}
{{- $topLevelScope := index . 0 -}}
{{- $component := index . 1 -}}
{{- include "impress.labels" $topLevelScope }}
app.kubernetes.io/component: {{ $component }}
{{- end }}

{{/*
Common selector labels

Requires array with top level scope and component name
*/}}
{{- define "impress.common.selectorLabels" -}}
{{- $topLevelScope := index . 0 -}}
{{- $component := index . 1 -}}
{{- include "impress.selectorLabels" $topLevelScope }}
app.kubernetes.io/component: {{ $component }}
{{- end }}

{{- define "impress.probes.abstract" -}}
{{- if .exec -}}
exec:
{{- toYaml .exec | nindent 2 }}
{{- else if .tcpSocket -}}
tcpSocket:
{{- toYaml .tcpSocket | nindent 2 }}
{{- else -}}
httpGet:
  path: {{ .path }}
  port: {{ .targetPort }}
{{- end }}
initialDelaySeconds: {{ .initialDelaySeconds | eq nil | ternary 0 .initialDelaySeconds }}
timeoutSeconds: {{ .timeoutSeconds | eq nil | ternary 1 .timeoutSeconds }}
{{- if not (eq .periodSeconds nil) }}
periodSeconds: {{ .periodSeconds }}
{{- end }}
{{- if not (eq .failureThreshold nil) }}
failureThreshold: {{ .failureThreshold }}
{{- end }}
{{- end }}

{{/*
Full name for the backend

Requires top level scope
*/}}
{{- define "impress.backend.fullname" -}}
{{ include "impress.fullname" . }}-backend
{{- end }}

{{/*
Full name for the frontend

Requires top level scope
*/}}
{{- define "impress.frontend.fullname" -}}
{{ include "impress.fullname" . }}-frontend
{{- end }}

{{/*
Full name for the Posthog

Requires top level scope
*/}}
{{- define "impress.posthog.fullname" -}}
{{ include "impress.fullname" . }}-posthog
{{- end }}

{{/*
Full name for the yProvider

Requires top level scope
*/}}
{{- define "impress.yProvider.fullname" -}}
{{ include "impress.fullname" . }}-y-provider
{{- end }}

{{/*
Full name for the docSpec

Requires top level scope
*/}}
{{- define "impress.docSpec.fullname" -}}
{{ include "impress.fullname" . }}-docspec
{{- end }}

{{/*
Full name for the yhub collaboration server

Requires top level scope
*/}}
{{- define "impress.yhub.fullname" -}}
{{ include "impress.fullname" . }}-yhub
{{- end }}

{{/*
Full name for the yhub worker, when it is deployed apart from the server

Requires top level scope
*/}}
{{- define "impress.yhub.worker.fullname" -}}
{{ include "impress.yhub.fullname" . }}-worker
{{- end }}

{{/*
yhub worker env vars - combines common yhub.envVars with yhub.worker.envVars

Merged rather than appended: a variable the worker sets differently from the
server (YHUB_TASK_CONCURRENCY, typically) is meant to replace it, and emitting
both would leave the value to kubernetes' last-one-wins rule and show the
variable twice in the pod. deepCopy because merge writes into its first
argument, which is a live values map.
*/}}
{{- define "impress.yhub.worker.env" -}}
{{- $topLevelScope := index . 0 -}}
{{- $workerScope := index . 1 -}}
{{- $workerEnvVars := ($workerScope.worker | default dict).envVars | default dict -}}
{{- include "impress.env.transformDict" (merge (deepCopy $workerEnvVars) $workerScope.envVars) -}}
{{- end }}

{{/*
The role a yhub pod runs, as an environment variable. Only when the worker is
deployed apart: a single deployment runs both halves, which is what yhub does
when the variable is absent. Skipped when the deployment names the role itself,
in either env map — an explicit value wins, as everywhere else here.

Usage: {{ include "impress.yhub.roleEnv" (dict "root" $ "role" "server") }}
*/}}
{{- define "impress.yhub.roleEnv" -}}
{{- $root := .root -}}
{{- $named := merge (dict) (($root.Values.yhub.worker | default dict).envVars | default dict) ($root.Values.yhub.envVars | default dict) -}}
{{- if and $root.Values.yhub.worker.enabled (not (hasKey $named "YHUB_ROLE")) }}
- name: "YHUB_ROLE"
  value: {{ .role | quote }}
{{- end }}
{{- end }}

{{/*
JWT signing keys — the RSA keys the services sign the calls they make to each
other with. The jwt-keys job generates them once into a secret every service
mounts read-only, so no key is ever templated into a manifest, written in a
values file, or kept anywhere the services themselves can write.

Requires top level scope
*/}}
{{- define "impress.jwtKeys.secretName" -}}
{{- .Values.jwtKeys.existingSecret | default (printf "%s-jwt-keys" (include "impress.fullname" .)) -}}
{{- end }}

{{- define "impress.jwtKeys.serviceAccountName" -}}
{{- .Values.jwtKeys.job.serviceAccountName | default (printf "%s-jwt-keys" (include "impress.fullname" .)) -}}
{{- end }}

{{- define "impress.jwtKeys.backendPath" -}}
{{ .Values.jwtKeys.mountPath }}/{{ .Values.jwtKeys.backendKeyFilename }}
{{- end }}

{{- define "impress.jwtKeys.yhubPath" -}}
{{ .Values.jwtKeys.mountPath }}/{{ .Values.jwtKeys.yhubKeyFilename }}
{{- end }}

{{/*
The volume holding the keys. A pod referencing a secret that does not exist yet
stays in ContainerCreating and mounts it as soon as the job creates it, so
nothing else is needed to order the two.

Requires top level scope
*/}}
{{- define "impress.jwtKeys.volume" -}}
- name: jwt-keys
  secret:
    secretName: {{ include "impress.jwtKeys.secretName" . }}
    # read-only for everyone, as the files the job generates are
    defaultMode: 0444
{{- end }}

{{- define "impress.jwtKeys.volumeMount" -}}
- name: jwt-keys
  mountPath: {{ .Values.jwtKeys.mountPath }}
  readOnly: true
{{- end }}

{{/*
`*_FILE` environment variables pointing at the keys, added only when the
deployment did not set them by hand — configuring a key of your own stays
possible, and wins.

Requires top level scope
*/}}
{{- define "impress.jwtKeys.backendEnv" -}}
{{- if not (hasKey (.Values.backend.envVars | default dict) "JWT_PRIVATE_KEY_FILE") }}
- name: "JWT_PRIVATE_KEY_FILE"
  value: {{ include "impress.jwtKeys.backendPath" . | quote }}
{{- end }}
{{- end }}

{{- define "impress.jwtKeys.yhubEnv" -}}
{{- if not (hasKey (.Values.yhub.envVars | default dict) "YHUB_JWT_PRIVATE_KEY_FILE") }}
- name: "YHUB_JWT_PRIVATE_KEY_FILE"
  value: {{ include "impress.jwtKeys.yhubPath" . | quote }}
{{- end }}
{{- end }}


{{/*
Full name for the Celery Worker

Requires top level scope
*/}}


{{- define "impress.celery.worker.fullname" -}}
{{ include "impress.fullname" . }}-celery-worker
{{- end }}

{{/*
Usage : {{ include "impress.secret.dockerconfigjson.name" (dict "fullname" (include "impress.fullname" .) "imageCredentials" .Values.path.to.the.image1) }}
*/}}
{{- define "impress.secret.dockerconfigjson.name" }}
{{- if (default (dict) .imageCredentials).name }}{{ .imageCredentials.name }}{{ else }}{{ .fullname | trunc 63 | trimSuffix "-" }}-dockerconfig{{ end -}}
{{- end }}

{{/*
Usage : {{ include "impress.secret.dockerconfigjson" (dict "fullname" (include "impress.fullname" .) "imageCredentials" .Values.path.to.the.image1) }}
*/}}
{{- define "impress.secret.dockerconfigjson" }}
{{- if .imageCredentials -}}
apiVersion: v1
kind: Secret
metadata:
  name: {{ template "impress.secret.dockerconfigjson.name" (dict "fullname" .fullname "imageCredentials" .imageCredentials) }}
  annotations:
    "helm.sh/hook": pre-install,pre-upgrade
    "helm.sh/hook-weight": "-5"
    "helm.sh/hook-delete-policy": before-hook-creation
type: kubernetes.io/dockerconfigjson
data:
  .dockerconfigjson: {{ template "impress.secret.dockerconfigjson.data" .imageCredentials }}
{{- end -}}
{{- end }}

{{/*
Environment serving the prometheus metrics of a yhub pod on a port of its own.
The bearer token (PROMETHEUS_API_KEY) is not set here: it is a secret, given
through `yhub.envVars`, which the worker inherits.

Requires a dict with "root" (top level scope) and "path" (where to serve them)
*/}}
{{- define "impress.yhub.metrics.env" -}}
{{- if .root.Values.yhub.metrics.enabled }}
- name: PROMETHEUS_METRICS_ENABLED
  value: "true"
- name: PROMETHEUS_METRICS_PORT
  value: {{ .root.Values.yhub.metrics.port | quote }}
- name: PROMETHEUS_METRICS_PATH
  value: {{ .path | quote }}
{{- end }}
{{- end }}

{{/*
One exact path of the metrics ingress.

Requires a dict with "root", "path", "service" and "port"
*/}}
{{- define "impress.ingressMetrics.path" -}}
- path: {{ .path | quote }}
  {{- if semverCompare ">=1.18-0" .root.Capabilities.KubeVersion.GitVersion }}
  pathType: Exact
  {{- end }}
  backend:
    {{- if semverCompare ">=1.19-0" .root.Capabilities.KubeVersion.GitVersion }}
    service:
      name: {{ .service }}
      port:
        number: {{ .port }}
    {{- else }}
    serviceName: {{ .service }}
    servicePort: {{ .port }}
    {{- end }}
{{- end }}

{{/*
Every path of the metrics ingress: the backend, and the two halves of yhub when
their metrics are enabled. Distinct exact paths on one host, so that one ingress
and one address filter cover them all without rewriting anything — each service
is told to serve its metrics on the path it is published at.
*/}}
{{- define "impress.ingressMetrics.paths" -}}
{{ include "impress.ingressMetrics.path" (dict "root" . "path" .Values.ingressMetrics.path "service" (include "impress.backend.fullname" .) "port" .Values.backend.service.port) }}
{{- if and .Values.yhub.enabled .Values.yhub.metrics.enabled }}
{{ include "impress.ingressMetrics.path" (dict "root" . "path" .Values.yhub.metrics.path "service" (include "impress.yhub.fullname" .) "port" .Values.yhub.metrics.port) }}
{{- if .Values.yhub.worker.enabled }}
{{ include "impress.ingressMetrics.path" (dict "root" . "path" .Values.yhub.metrics.workerPath "service" (printf "%s-metrics" (include "impress.yhub.worker.fullname" .)) "port" .Values.yhub.metrics.port) }}
{{- end }}
{{- end }}
{{- end }}

{{/*
Environment enabling the prometheus metrics of the backend on the django
container, and on it only: the celery worker serves no request, so its metrics
would never be read. A pod is only ever scraped over plain http — TLS ends at
the ingress, and a Prometheus of the cluster calls the pods themselves — so the
path is also taken out of the redirect to https. Each variable is skipped when
the deployment sets it by hand, in either env map — an explicit value wins, as
everywhere else here. The bearer token (PROMETHEUS_API_KEY) is not set here: it
is a secret, given through `backend.envVars`.

Requires top level scope
*/}}
{{- define "impress.backend.metrics.env" -}}
{{- if .Values.backend.metrics.enabled -}}
{{- $named := merge (dict) ((.Values.backend.django | default dict).envVars | default dict) (.Values.backend.envVars | default dict) -}}
{{- range $variable := list "PROMETHEUS_METRICS_ENABLED" "PROMETHEUS_METRICS_SSL_REDIRECT_EXEMPT" -}}
{{- if not (hasKey $named $variable) }}
- name: {{ $variable | quote }}
  value: "True"
{{- end }}
{{- end }}
{{- end }}
{{- end }}

{{/*
The Secret a monitor reads the bearer token of a scrape from: the one named in
`<component>.metrics.apiKeySecret`, or else the one PROMETHEUS_API_KEY is taken
from in the env of the scraped process. A token that comes from nowhere the
Prometheus Operator can read is refused at render time, rather than left to
fail at scrape time with a 401.

Requires a dict with "name" (of the monitor, for the message), "metrics" (the
`<component>.metrics` values) and "envVars" (the env map of the scraped process)
*/}}
{{- define "impress.metrics.apiKeySecret" -}}
{{- $ref := .metrics.apiKeySecret | default dict -}}
{{- if not $ref.name -}}
{{- $fromEnv := index (.envVars | default dict) "PROMETHEUS_API_KEY" -}}
{{- $ref = (kindIs "map" $fromEnv) | ternary $fromEnv dict -}}
{{- $ref = $ref.secretKeyRef | default dict -}}
{{- end -}}
{{- if not (and $ref.name $ref.key) -}}
{{- fail (printf "%s: a monitor scrapes with the bearer token of PROMETHEUS_API_KEY, which has to come from a Secret. Give it as a secretKeyRef in the envVars of the component, or name the Secret in its metrics.apiKeySecret" .name) -}}
{{- end -}}
name: {{ $ref.name | quote }}
key: {{ $ref.key | quote }}
{{- end }}

{{/*
The components whose metrics are enabled, as the monitors see them: one entry
per pod kind to scrape, with the labels selecting it (its Service and its pods
carry the same ones), the name of the port — the same on the Service and on the
container — and the path the process serves on.

Requires top level scope
*/}}
{{- define "impress.metrics.targets" -}}
{{- $targets := list -}}
{{- if .Values.backend.metrics.enabled -}}
{{- $envVars := merge (dict) ((.Values.backend.django | default dict).envVars | default dict) (.Values.backend.envVars | default dict) -}}
{{- $targets = append $targets (dict "name" (include "impress.backend.fullname" .) "component" "backend" "port" "http" "path" "/metrics" "metrics" .Values.backend.metrics "envVars" $envVars) -}}
{{- end -}}
{{- if and .Values.yhub.enabled .Values.yhub.metrics.enabled -}}
{{- $targets = append $targets (dict "name" (include "impress.yhub.fullname" .) "component" "yhub" "port" "metrics" "path" .Values.yhub.metrics.path "metrics" .Values.yhub.metrics "envVars" (.Values.yhub.envVars | default dict)) -}}
{{- if .Values.yhub.worker.enabled -}}
{{- $envVars := merge (dict) ((.Values.yhub.worker | default dict).envVars | default dict) (.Values.yhub.envVars | default dict) -}}
{{- $targets = append $targets (dict "name" (include "impress.yhub.worker.fullname" .) "component" "yhub-worker" "port" "metrics" "path" .Values.yhub.metrics.workerPath "metrics" .Values.yhub.metrics "envVars" $envVars) -}}
{{- end -}}
{{- end -}}
{{- toJson $targets -}}
{{- end }}

{{/*
One endpoint of a ServiceMonitor or a PodMonitor: the port and path of a target,
the scrape settings of the monitor and the bearer token of the component.

Requires a dict with "target" (an entry of impress.metrics.targets) and
"monitor" (the serviceMonitor or podMonitor values)
*/}}
{{- define "impress.metrics.endpoint" -}}
- port: {{ .target.port }}
  path: {{ .target.path | quote }}
  scheme: http
  {{- with .monitor.interval }}
  interval: {{ . }}
  {{- end }}
  {{- with .monitor.scrapeTimeout }}
  scrapeTimeout: {{ . }}
  {{- end }}
  honorLabels: {{ .monitor.honorLabels }}
  authorization:
    type: Bearer
    credentials:
      {{- include "impress.metrics.apiKeySecret" (dict "name" .target.name "metrics" .target.metrics "envVars" .target.envVars) | nindent 6 }}
  {{- with .monitor.relabelings }}
  relabelings:
    {{- toYaml . | nindent 4 }}
  {{- end }}
  {{- with .monitor.metricRelabelings }}
  metricRelabelings:
    {{- toYaml . | nindent 4 }}
  {{- end }}
{{- end }}

{{/*
"true" when the chart runs for OpenShift, empty otherwise: `openshift: true`, or `auto` on a cluster
serving the Route API.
Usage: {{ if include "impress.openshift" . }}
Requires top level scope
*/}}
{{- define "impress.openshift" -}}
{{- $mode := toString (.Values.openshift | default "false") -}}
{{- if eq $mode "true" -}}
true
{{- else if and (eq $mode "auto") (.Capabilities.APIVersions.Has "route.openshift.io/v1") -}}
true
{{- end -}}
{{- end }}

{{/*
A security context as YAML. On OpenShift the user and group IDs are left to the SCC (restricted-v2 assigns them
and rejects fixed ones), so they are not rendered.
Usage: {{- include "impress.securityContext" (list $ .Values.yhub.securityContext) | nindent 12 }}
*/}}
{{- define "impress.securityContext" -}}
{{- $root := index . 0 -}}
{{- $context := index . 1 -}}
{{- if include "impress.openshift" $root -}}
{{- toYaml (omit $context "runAsUser" "runAsGroup" "fsGroup" "supplementalGroups") -}}
{{- else -}}
{{- toYaml $context -}}
{{- end -}}
{{- end }}

{{/*
One OpenShift Route to a Service port named `http` (the name every Service of this chart gives it).
Requires a dict with "root", "name" (suffix of the Route name), "host" (may be empty), "path", "service" and
optionally "annotations".
*/}}
{{- define "impress.route" -}}
---
apiVersion: route.openshift.io/v1
kind: Route
metadata:
  name: {{ printf "%s-%s" (include "impress.fullname" .root) .name | trunc 63 | trimSuffix "-" }}
  namespace: {{ .root.Release.Namespace | quote }}
  labels:
    {{- include "impress.labels" .root | nindent 4 }}
  {{- $annotations := merge (dict) (.annotations | default dict) (.root.Values.route.annotations | default dict) }}
  {{- if .root.Values.route.timeout }}
  {{- $_ := set $annotations "haproxy.router.openshift.io/timeout" .root.Values.route.timeout }}
  {{- end }}
  {{- with $annotations }}
  annotations:
    {{- toYaml . | nindent 4 }}
  {{- end }}
spec:
  {{- if .host }}
  host: {{ .host | quote }}
  {{- end }}
  path: {{ .path | quote }}
  to:
    kind: Service
    name: {{ .service }}
    weight: 100
  port:
    targetPort: http
  {{- with .root.Values.route.tls }}
  tls:
    termination: {{ .termination }}
    {{- if ne .termination "passthrough" }}
    insecureEdgeTerminationPolicy: {{ .insecureEdgeTerminationPolicy }}
    {{- end }}
  {{- end }}
  wildcardPolicy: None
{{- end }}

{{/*
"true" when `/media/` is served by the media proxy of the chart: the media ingress is on, and `mediaProxy.enabled` is
true, or unset while running for OpenShift.
Requires top level scope
*/}}
{{- define "impress.mediaProxy" -}}
{{- if .Values.ingressMedia.enabled -}}
{{- $enabled := .Values.mediaProxy.enabled -}}
{{- if kindIs "invalid" $enabled -}}
{{- include "impress.openshift" . -}}
{{- else if $enabled -}}
true
{{- end -}}
{{- end -}}
{{- end }}

{{/*
Name of the media proxy resources
*/}}
{{- define "impress.mediaProxy.fullname" -}}
{{- printf "%s-media-proxy" (include "impress.fullname" .) | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/*
OIDC settings of the backend from `oidc.preset` (keycloak, proconnect, none): the endpoints derived from `oidc.issuer`, the
scopes, the user fields and the client credentials. They are defaults: a variable the backend envVars already set is not
rendered, as for the jwtKeys variables. `oidc.issuer` is the URL of the realm (keycloak) or of the provider (proconnect), as
the browser reaches it. `oidc.internalIssuer` replaces it for the calls the backend makes itself (token, userinfo, JWKS) when
the public address is not reachable or trusted from the pods. Nothing assumes who made the realm: the client id is a value
(`oidc.clientId`) or a key of `oidc.existingSecret`, the client secret is a key of that Secret.
Requires top level scope
*/}}
{{- define "impress.oidc.env" -}}
{{- $oidc := .Values.oidc | default dict -}}
{{- $preset := $oidc.preset | default "none" -}}
{{- if ne $preset "none" -}}
{{- $issuer := required "oidc.issuer is required when oidc.preset is set" ($oidc.issuer | default "" | trimSuffix "/") -}}
{{- $internal := ($oidc.internalIssuer | default $issuer) | trimSuffix "/" -}}
{{- $keys := $oidc.secretKeys | default dict -}}
{{- $defaults := dict "OIDC_RP_SIGN_ALGO" "RS256" -}}
{{- if eq $preset "keycloak" -}}
{{- $_ := set $defaults "OIDC_OP_AUTHORIZATION_ENDPOINT" (printf "%s/protocol/openid-connect/auth" $issuer) -}}
{{- $_ := set $defaults "OIDC_OP_LOGOUT_ENDPOINT" (printf "%s/protocol/openid-connect/logout" $issuer) -}}
{{- $_ := set $defaults "OIDC_OP_TOKEN_ENDPOINT" (printf "%s/protocol/openid-connect/token" $internal) -}}
{{- $_ := set $defaults "OIDC_OP_USER_ENDPOINT" (printf "%s/protocol/openid-connect/userinfo" $internal) -}}
{{- $_ := set $defaults "OIDC_OP_JWKS_ENDPOINT" (printf "%s/protocol/openid-connect/certs" $internal) -}}
{{- $_ := set $defaults "OIDC_RP_SCOPES" "openid email profile" -}}
{{- $_ := set $defaults "OIDC_USERINFO_FULLNAME_FIELDS" "given_name,family_name" -}}
{{- $_ := set $defaults "OIDC_USERINFO_SHORTNAME_FIELD" "given_name" -}}
{{- /* Single sign-on and global logout inside a Suite (ADR-0022): silent login, and database sessions for the back-channel logout. */ -}}
{{- $silent := true -}}
{{- if hasKey $oidc "silentLogin" -}}{{- $silent = $oidc.silentLogin -}}{{- end -}}
{{- if $silent -}}
{{- $_ := set $defaults "FRONTEND_SILENT_LOGIN_ENABLED" "True" -}}
{{- end -}}
{{- $_ := set $defaults "SESSION_ENGINE" ($oidc.sessionEngine | default "django.contrib.sessions.backends.cached_db") -}}
{{- /* OIDC_OP_URL is the issuer that the back-channel logout token must carry in `iss`: django-lasuite compares the two strings exactly, so it is the public URL of the realm without a trailing slash, never internalIssuer */ -}}
{{- $_ := set $defaults "OIDC_OP_URL" $issuer -}}
{{- else if eq $preset "proconnect" -}}
{{- $_ := set $defaults "OIDC_OP_AUTHORIZATION_ENDPOINT" (printf "%s/api/v2/authorize" $issuer) -}}
{{- $_ := set $defaults "OIDC_OP_LOGOUT_ENDPOINT" (printf "%s/api/v2/session/end" $issuer) -}}
{{- $_ := set $defaults "OIDC_OP_TOKEN_ENDPOINT" (printf "%s/api/v2/token" $internal) -}}
{{- $_ := set $defaults "OIDC_OP_USER_ENDPOINT" (printf "%s/api/v2/userinfo" $internal) -}}
{{- $_ := set $defaults "OIDC_OP_JWKS_ENDPOINT" (printf "%s/api/v2/jwks" $internal) -}}
{{- $_ := set $defaults "OIDC_RP_SCOPES" "openid email given_name usual_name siret" -}}
{{- $_ := set $defaults "OIDC_AUTH_REQUEST_EXTRA_PARAMS" "{\"acr_values\": \"eidas1\"}" -}}
{{- $_ := set $defaults "OIDC_USERINFO_FULLNAME_FIELDS" "given_name,usual_name" -}}
{{- $_ := set $defaults "OIDC_USERINFO_SHORTNAME_FIELD" "given_name" -}}
{{- else -}}
{{- fail (printf "oidc.preset must be keycloak, proconnect or none, not %q" $preset) -}}
{{- end -}}
{{- if $oidc.clientId -}}
{{- $_ := set $defaults "OIDC_RP_CLIENT_ID" $oidc.clientId -}}
{{- else if $oidc.existingSecret -}}
{{- $_ := set $defaults "OIDC_RP_CLIENT_ID" (dict "secretKeyRef" (dict "name" $oidc.existingSecret "key" ($keys.clientId | default "clientId"))) -}}
{{- end -}}
{{- if $oidc.existingSecret -}}
{{- $_ := set $defaults "OIDC_RP_CLIENT_SECRET" (dict "secretKeyRef" (dict "name" $oidc.existingSecret "key" ($keys.clientSecret | default "clientSecret"))) -}}
{{- end -}}
{{- $set := .Values.backend.envVars | default dict -}}
{{- $django := (.Values.backend.django | default dict).envVars | default dict -}}
{{- $missing := dict -}}
{{- range $name, $value := $defaults -}}
{{- if not (or (hasKey $set $name) (hasKey $django $name)) -}}
{{- $_ := set $missing $name $value -}}
{{- end -}}
{{- end -}}
{{- include "impress.env.transformDict" $missing -}}
{{- end -}}
{{- end }}

{{/*
Effective SESSION_ENGINE of the backend: a `backend.envVars` (or `backend.django.envVars`) entry wins, then the `keycloak` preset
(`oidc.sessionEngine`), else empty (the application default). Requires top level scope
*/}}
{{- define "impress.sessions.engine" -}}
{{- $oidc := .Values.oidc | default dict -}}
{{- $set := .Values.backend.envVars | default dict -}}
{{- $django := (.Values.backend.django | default dict).envVars | default dict -}}
{{- if hasKey $set "SESSION_ENGINE" -}}
{{- index $set "SESSION_ENGINE" -}}
{{- else if hasKey $django "SESSION_ENGINE" -}}
{{- index $django "SESSION_ENGINE" -}}
{{- else if eq ($oidc.preset | default "none") "keycloak" -}}
{{- $oidc.sessionEngine | default "django.contrib.sessions.backends.cached_db" -}}
{{- end -}}
{{- end }}

{{/*
The `clearsessions` CronJob, as a YAML list of one entry for the CronJob template, when the sessions are kept in the database
(`db` or `cached_db`): without it the session table only grows. Turn it off with `backend.clearSessions.enabled: false`.
Requires top level scope
*/}}
{{- define "impress.sessions.cronjobs" -}}
{{- $engine := include "impress.sessions.engine" . -}}
{{- $c := .Values.backend.clearSessions | default dict -}}
{{- $enabled := true -}}
{{- if hasKey $c "enabled" -}}{{- $enabled = $c.enabled -}}{{- end -}}
{{- if and $enabled (or (eq $engine "django.contrib.sessions.backends.db") (eq $engine "django.contrib.sessions.backends.cached_db")) -}}
- name: clearsessions
  schedule: {{ $c.schedule | default "17 3 * * *" | quote }}
  command: ["python", "manage.py", "clearsessions"]
{{- end -}}
{{- end }}

{{/*
Environment of the malware detection through a file-scanner (suitenumerique/file-scanner), only when `malwareDetection.fileScanner.enabled`. Without it the Django default stays (the Dummy backend, every file is safe).
`MALWARE_DETECTION_PARAMETERS` is ONE JSON variable that holds the private key of the app, so the key is never a chart value: earlier variables read the settings from a Secret
(`malwareDetection.fileScanner.existingSecret`) and the JSON refers to them as `$(MALWARE_DETECTION_FILESCANNER_...)`, which Kubernetes expands because those variables come first (the dict is rendered in key order, F before P).
The private key is always read from the Secret. The scanner URL, the issuer and the webhook origin come from the Secret too, unless `baseUrl`, `jwtIssuer` or `webhookBaseUrl` gives a plain value.
A variable already given in `backend.envVars` or `backend.django.envVars` wins.
Requires top level scope
*/}}
{{- define "impress.malware.env" -}}
{{- $fs := ((.Values.malwareDetection | default dict).fileScanner | default dict) -}}
{{- if $fs.enabled -}}
{{- $secret := required "malwareDetection.fileScanner.existingSecret is required when the file-scanner is enabled" $fs.existingSecret -}}
{{- $keys := $fs.secretKeys | default dict -}}
{{- $ref := dict -}}
{{- /* a setting is a plain value when the chart is given one, else a reference to its key of the Secret */ -}}
{{- $defaults := dict -}}
{{- range $setting := list (list "URL" $fs.baseUrl ($keys.url | default "fileScannerURL")) (list "ISSUER" $fs.jwtIssuer ($keys.issuer | default "fileScannerIssuer")) (list "WEBHOOK_URL" $fs.webhookBaseUrl ($keys.webhookUrl | default "fileScannerWebhookURL")) (list "PRIVATE_KEY" "" ($keys.privateKey | default "fileScannerPrivateKey")) -}}
{{- $_ := set $defaults (printf "MALWARE_DETECTION_FILESCANNER_%s" (index $setting 0)) (ternary (index $setting 1) (dict "secretKeyRef" (dict "name" $secret "key" (index $setting 2))) (ne (index $setting 1) "")) -}}
{{- end -}}
{{- $params := dict "callback_path" "core.malware_detection.malware_detection_callback" "base_url" "$(MALWARE_DETECTION_FILESCANNER_URL)" "jwt_private_key" "$(MALWARE_DETECTION_FILESCANNER_PRIVATE_KEY)" "jwt_issuer" "$(MALWARE_DETECTION_FILESCANNER_ISSUER)" "jwt_audience" ($fs.jwtAudience | default "file-scanner") "webhook_issuer" ($fs.webhookIssuer | default "file-scanner") "webhook_base_url" "$(MALWARE_DETECTION_FILESCANNER_WEBHOOK_URL)/api/v1.0/webhooks/malware" -}}
{{- $params = merge $params ($fs.parameters | default dict) -}}
{{- $_ := set $defaults "MALWARE_DETECTION_BACKEND" "lasuite.malware_detection.backends.filescanner.FileScannerBackend" -}}
{{- /* the scanner calls the webhook inside the cluster over plain http, signed, without X-Forwarded-Proto: the app would redirect it to https and the verdict would be lost */ -}}
{{- $_ := set $defaults "SECURE_REDIRECT_EXEMPT" "^api/v1\\.0/webhooks/malware/" -}}
{{- $_ := set $defaults "MALWARE_DETECTION_PARAMETERS" ($params | toJson) -}}
{{- $_ := set $defaults "MALWARE_DETECTION_RESCHEDULE_PROCESSING_ANALYSIS_DAYS" ($fs.rescheduleProcessingAnalysisDays | default 0.25 | toString) -}}
{{- $set := .Values.backend.envVars | default dict -}}
{{- $django := (.Values.backend.django | default dict).envVars | default dict -}}
{{- $missing := dict -}}
{{- range $name, $value := $defaults -}}
{{- if not (or (hasKey $set $name) (hasKey $django $name)) -}}
{{- $_ := set $missing $name $value -}}
{{- end -}}
{{- end -}}
{{- include "impress.env.transformDict" $missing -}}
{{- end -}}
{{- end }}

{{/*
Environment that the backend image gets beyond `backend.envVars`: the OIDC settings of the preset and the malware detection of the file-scanner.
Requires top level scope
*/}}
{{- define "impress.backend.addedEnv" -}}
{{- include "impress.oidc.env" . -}}
{{- include "impress.malware.env" . -}}
{{- end }}

{{/*
The two management commands that a file-scanner needs on a schedule: resubmit the analyses that wait for a free slot, and those stuck in processing (a lost callback is only recovered that way).
Only when `malwareDetection.fileScanner.enabled`. Same shape as `impress.sessions.cronjobs`.
Requires top level scope
*/}}
{{- define "impress.malware.cronjobs" -}}
{{- $fs := ((.Values.malwareDetection | default dict).fileScanner | default dict) -}}
{{- if $fs.enabled -}}
- name: check-pending-malware-analysis-tasks
  schedule: "*/5 * * * *"
  command: ["python", "manage.py", "check_analysis_pending"]
- name: reschedule-processing-malware-analysis
  schedule: "0 4 * * *"
  command: ["python", "manage.py", "reschedule_processing_analysis"]
{{- end -}}
{{- end }}

{{/*
Name of the theme customization ConfigMap, scoped to the release: two releases in one namespace no longer collide. For a
release called `docs` (the usual one) it is still `docs-theme-customization`.
*/}}
{{- define "impress.themeCustomization.fullname" -}}
{{- printf "%s-theme-customization" (include "impress.fullname" .) | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/*
"true" when the proxy Deployment also serves the internal door to the backend (`mediaProxy.internal.enabled`, or unset while
running for OpenShift). Independent of /media/: the door works with `ingressMedia` off.
Requires top level scope
*/}}
{{- define "impress.mediaProxy.internal" -}}
{{- $enabled := .Values.mediaProxy.internal.enabled -}}
{{- if kindIs "invalid" $enabled -}}
{{- include "impress.openshift" . -}}
{{- else if $enabled -}}
true
{{- end -}}
{{- end }}

{{/*
"true" when the proxy Deployment, its ConfigMap and its Service exist: /media/ or the internal door needs them.
Requires top level scope
*/}}
{{- define "impress.mediaProxy.deployed" -}}
{{- if or (include "impress.mediaProxy" .) (include "impress.mediaProxy.internal" .) -}}
true
{{- end -}}
{{- end }}

{{/*
Host the internal door sends to the backend: the public host, so that ALLOWED_HOSTS and the CSRF origins see what the router
would send. `mediaProxy.internal.host`, else the first host of the main ingress.
*/}}
{{- define "impress.mediaProxy.internal.host" -}}
{{- required "mediaProxy.internal.host (or ingress.host) is required when the internal door of the proxy is on" (.Values.mediaProxy.internal.host | default .Values.ingress.host | default (first (.Values.ingress.hosts | default (list "")))) -}}
{{- end }}

{{/*
COLLABORATION_BACKEND_BASE_URL of yhub and y-provider, from the internal door, unless the component's envVars set it.
Usage: {{ include "impress.mediaProxy.internal.env" (list . .Values.yhub.envVars .Values.yhub.worker.envVars) }}
(top level scope, then every envVars map to look in)
*/}}
{{- define "impress.mediaProxy.internal.env" -}}
{{- $root := index . 0 -}}
{{- if include "impress.mediaProxy.internal" $root -}}
{{- $set := false -}}
{{- range $vars := slice . 1 -}}
{{- if hasKey ($vars | default dict) "COLLABORATION_BACKEND_BASE_URL" -}}{{- $set = true -}}{{- end -}}
{{- end -}}
{{- if not $set }}
- name: "COLLABORATION_BACKEND_BASE_URL"
  value: {{ printf "http://%s:%v" (include "impress.mediaProxy.fullname" $root) $root.Values.mediaProxy.internal.port | quote }}
{{- end -}}
{{- end -}}
{{- end }}

{{/*
Name of a CronJob: `<fullName>-<job>`, at most 52 characters (the limit of a CronJob name: the controller adds 11 for the names of its Jobs).
A name that fits is kept as it is. A longer one is cut to 43 characters and gets the first 8 characters of the sha256 of the full name, so that two jobs
whose names only differ after the cut do not collide.
Usage: include "impress.cronjob.name" (dict "fullName" $fullName "job" .name)
*/}}
{{- define "impress.cronjob.name" -}}
{{- $full := printf "%s-%s" .fullName .job -}}
{{- if le (len $full) 52 -}}
{{- $full -}}
{{- else -}}
{{- printf "%s-%s" ($full | trunc 43 | trimSuffix "-") (sha256sum $full | trunc 8) -}}
{{- end -}}
{{- end }}
