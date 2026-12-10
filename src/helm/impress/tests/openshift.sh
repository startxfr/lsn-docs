#!/usr/bin/env bash
# Checks the `openshift` flag of the chart with `helm template` only (no cluster, no plugin).
# Usage: src/helm/impress/tests/openshift.sh        (needs helm 3)
set -euo pipefail
chart="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
fail=0
ok()  { printf 'ok   %s\n' "$1"; }
ko()  { printf 'FAIL %s\n' "$1"; fail=1; }
# check "<description>" "<count expected, or 0>" "<pattern>" <helm template args...>
count() { local desc=$1 want=$2 pat=$3; shift 3
  local got; got=$(helm template d "$chart" "$@" | grep -cE "$pat" || true)
  if [ "$got" = "$want" ]; then ok "$desc"; else ko "$desc (want $want, got $got)"; fi; }
hosts=(--set ingress.enabled=true --set ingress.host=h.example.com
       --set ingressAdmin.enabled=true --set ingressAdmin.host=h.example.com
       --set ingressCollaborationWS.enabled=true --set ingressCollaborationWS.host=h.example.com
       --set ingressCollaborationApi.enabled=true --set ingressCollaborationApi.host=h.example.com)

# openshift=false: what upstream always rendered
count "false: Ingresses rendered"           4 '^kind: Ingress$' --set openshift=false "${hosts[@]}"
count "false: no Route"                     0 '^kind: Route$'   --set openshift=false "${hosts[@]}"
count "false: fixed UIDs kept"              4 'runAsUser|runAsGroup' --set openshift=false
count "false: superuser job rendered"       1 '^  name: d-docs-backend-createsuperuser$' --set openshift=false
# openshift=true
count "true: no Ingress"                    0 '^kind: Ingress$' --set openshift=true "${hosts[@]}"
count "true: Routes rendered"              11 '^kind: Route$'   --set openshift=true "${hosts[@]}"
count "true: no fixed UID"                  0 'runAsUser|runAsGroup|fsGroup' --set openshift=true
su=(--set backend.envVars.DJANGO_SUPERUSER_EMAIL=a@b.c --set backend.envVars.DJANGO_SUPERUSER_PASSWORD=x)
hardening=$(helm template d "$chart" --set openshift=false --set mediaProxy.internal.enabled=true "${su[@]}" | grep -c 'allowPrivilegeEscalation: false' || true)
count "true: other hardening kept (as with false)" "$hardening" 'allowPrivilegeEscalation: false' --set openshift=true "${su[@]}"
count "true: WebSocket tunnel timeout"      1 'timeout-tunnel: 1d' --set openshift=true "${hosts[@]}"
count "true: no superuser job without credentials" 0 'createsuperuser$' --set openshift=true
count "true: superuser job with credentials" 1 '^  name: d-docs-backend-createsuperuser$' --set openshift=true \
  --set backend.envVars.DJANGO_SUPERUSER_EMAIL=a@b.c --set backend.envVars.DJANGO_SUPERUSER_PASSWORD=x
count "true: no TLS Secret needed"          0 'secretName' --set openshift=true "${hosts[@]}"
count "true: no redirects nor PostHog Ingress" 0 '^kind: Ingress$' --set openshift=true --set ingressRedirects.enabled=true --set posthog.ingress.enabled=true --set posthog.ingressAssets.enabled=true
# media proxy (ADR-0013)
media=(--set ingressMedia.enabled=true --set ingressMedia.host=h.example.com --set mediaProxy.s3.bucket=b)
count "true: media proxy Deployment rendered"      1 '^kind: Deployment$' --set openshift=true "${media[@]}" --show-only templates/media_proxy.yaml
count "true: /media/ Route goes to the proxy"      1 '^    name: d-docs-media-proxy$' --set openshift=true "${media[@]}" --show-only templates/routes.yaml
count "true: the storage's own security headers are hidden"  2 'proxy_hide_header (Content-Security-Policy|X-Content-Type-Options);' --set openshift=true "${media[@]}" --show-only templates/media_proxy.yaml
count "true: no ExternalName media Service"        0 'type: ExternalName' --set openshift=true "${media[@]}"
count "false: no media proxy by default"           0 'media-proxy' --set openshift=false "${media[@]}"
count "false: regex media path kept"               1 'path: "/media/\(\.\*\)"' --set openshift=false "${media[@]}"
count "false + mediaProxy.enabled: prefix path to the proxy" 1 'path: "/media/"$' --set mediaProxy.enabled=true "${media[@]}"
count "proxy follows the bucket and the S3 host"   1 'rewrite \^/media/\(\.\*\)\$ /bkt/\$1 break;' --set openshift=true --set ingressMedia.enabled=true --set ingressMedia.host=h --set mediaProxy.s3.bucket=bkt --show-only templates/media_proxy.yaml
if helm template d "$chart" --set openshift=true --set ingressMedia.enabled=true --set ingressMedia.host=h >/dev/null 2>&1; then
  ko "true + media without bucket must fail"; else ok "true + media without bucket fails"; fi
# internal door to the backend (same nginx as the media proxy, finding D10 of WP-0004)
count "internal, true: proxy Deployment without ingressMedia" 1 '^kind: Deployment$' --set openshift=true --show-only templates/media_proxy.yaml
count "internal, true: internal port on the Service"  1 '^    - name: internal$' --set openshift=true --show-only templates/media_proxy.yaml
count "internal, true: no /media/ block when media is off" 0 'location /media/' --set openshift=true --show-only templates/media_proxy.yaml
count "internal, true: X-Forwarded-Proto and public Host" 2 'proxy_set_header (X-Forwarded-Proto https|Host impress.example.com);' --set openshift=true --show-only templates/media_proxy.yaml
count "internal, true: Host follows mediaProxy.internal.host" 1 'proxy_set_header Host docs.example.org;' --set openshift=true --set mediaProxy.internal.host=docs.example.org --show-only templates/media_proxy.yaml
count "internal, true: yhub and y-provider use the door" 2 'value: "http://d-docs-media-proxy:8081"' --set openshift=true
count "internal, true: an explicit envVar wins in yhub"  1 'value: "http://d-docs-media-proxy:8081"' --set openshift=true --set yhub.envVars.COLLABORATION_BACKEND_BASE_URL=https://public.example.org
count "internal, true: the door is in no Route"       0 'targetPort: internal' --set openshift=true "${hosts[@]}" --show-only templates/routes.yaml
count "internal, false: nothing rendered by default"  0 'media-proxy|COLLABORATION_BACKEND_BASE_URL' --set openshift=false
count "internal, false: explicit opt-in renders it"   2 'value: "http://d-docs-media-proxy:8081"' --set openshift=false --set mediaProxy.internal.enabled=true
count "internal, true: opt-out renders no proxy"      0 'media-proxy' --set openshift=true --set mediaProxy.internal.enabled=false
count "internal + media: both server blocks on one Deployment" 1 '^kind: Deployment$' --set openshift=true "${media[@]}" --show-only templates/media_proxy.yaml
# oidc preset
oidc=(--set oidc.preset=keycloak --set oidc.issuer=https://kc.example.com/realms/docs --show-only templates/backend_deployment.yaml)
count "oidc none: no OIDC variable"               0 'name: "OIDC_' --show-only templates/backend_deployment.yaml
count "oidc keycloak: endpoints and scopes"       9 'name: "OIDC_(OP_[A-Z]+_ENDPOINT|RP_SCOPES|RP_SIGN_ALGO|USERINFO_[A-Z_]+)"' "${oidc[@]}"
count "oidc keycloak: auth endpoint from the issuer" 1 'value: "https://kc.example.com/realms/docs/protocol/openid-connect/auth"' "${oidc[@]}"
count "oidc keycloak: internalIssuer for token, userinfo, JWKS" 3 'value: "http://kc:8080/realms/docs/protocol/openid-connect/' "${oidc[@]}" --set oidc.internalIssuer=http://kc:8080/realms/docs
count "oidc proconnect: acr_values"               1 'eidas1' --set oidc.preset=proconnect --set oidc.issuer=https://pc.example.com --show-only templates/backend_deployment.yaml
count "oidc: a backend envVar wins over the preset" 1 'name: "OIDC_RP_SCOPES"' "${oidc[@]}" --set backend.envVars.OIDC_RP_SCOPES=custom
count "oidc: client credentials from the Secret"  2 'name: app-oidc$' "${oidc[@]}" --set oidc.existingSecret=app-oidc
count "oidc: also in the Celery worker and jobs"   1 'name: "OIDC_RP_CLIENT_ID"' --set oidc.preset=keycloak --set oidc.issuer=https://kc.example.com/realms/docs --set oidc.clientId=docs --show-only templates/celery_worker_deployment.yaml
if helm template d "$chart" --set oidc.preset=keycloak >/dev/null 2>&1; then ko "oidc preset without issuer must fail"; else ok "oidc preset without issuer fails"; fi
if helm template d "$chart" --set oidc.preset=nope --set oidc.issuer=x >/dev/null 2>&1; then ko "unknown oidc preset must fail"; else ok "unknown oidc preset fails"; fi
# single sign-on and global logout (ADR-0022): silent login and database sessions with the keycloak preset
count "sso keycloak: silent login on"                 1 'name: "FRONTEND_SILENT_LOGIN_ENABLED"' "${oidc[@]}"
count "sso keycloak: silent login value is True"      1 'value: "True"' "${oidc[@]}"
count "sso keycloak: database sessions"               1 'value: "django.contrib.sessions.backends.cached_db"' "${oidc[@]}"
count "sso keycloak: silentLogin=false renders nothing" 0 'name: "FRONTEND_SILENT_LOGIN_ENABLED"' "${oidc[@]}" --set oidc.silentLogin=false
count "sso keycloak: silentLogin=false keeps the sessions" 1 'name: "SESSION_ENGINE"' "${oidc[@]}" --set oidc.silentLogin=false
count "sso keycloak: sessionEngine value replaces the default" 1 'value: "django.contrib.sessions.backends.cache"' "${oidc[@]}" --set oidc.sessionEngine=django.contrib.sessions.backends.cache
count "sso keycloak: a backend envVar wins on the engine" 1 'name: "SESSION_ENGINE"' "${oidc[@]}" --set backend.envVars.SESSION_ENGINE=my.Engine
count "sso keycloak: the winning engine is the envVar" 1 'value: "my.Engine"' "${oidc[@]}" --set backend.envVars.SESSION_ENGINE=my.Engine
count "sso keycloak: a backend envVar wins on silent login" 1 'name: "FRONTEND_SILENT_LOGIN_ENABLED"' "${oidc[@]}" --set backend.envVars.FRONTEND_SILENT_LOGIN_ENABLED=False
count "sso keycloak: also in the Celery worker"       1 'name: "SESSION_ENGINE"' --set oidc.preset=keycloak --set oidc.issuer=https://kc.example.com/realms/docs --show-only templates/celery_worker_deployment.yaml
count "sso proconnect: neither setting"               0 'name: "(FRONTEND_SILENT_LOGIN_ENABLED|SESSION_ENGINE)"' --set oidc.preset=proconnect --set oidc.issuer=https://pc.example.com --show-only templates/backend_deployment.yaml
count "sso none: neither setting"                     0 'name: "(FRONTEND_SILENT_LOGIN_ENABLED|SESSION_ENGINE)"' --show-only templates/backend_deployment.yaml
# the back-channel logout compares the iss of the logout token with OIDC_OP_URL, exactly (django-lasuite)
count "logout keycloak: OIDC_OP_URL is set"            1 'name: "OIDC_OP_URL"' "${oidc[@]}"
count "logout keycloak: OIDC_OP_URL is the issuer"     1 'value: "https://kc.example.com/realms/docs"$' "${oidc[@]}"
count "logout keycloak: a trailing slash is dropped"   1 'value: "https://kc.example.com/realms/docs"$' "${oidc[@]}" --set oidc.issuer=https://kc.example.com/realms/docs/
count "logout keycloak: not the internal issuer"       1 'value: "https://kc.example.com/realms/docs"$' "${oidc[@]}" --set oidc.internalIssuer=http://kc:8080/realms/docs
count "logout keycloak: a backend envVar wins"         1 'value: "https://other.example.com/realms/x"' "${oidc[@]}" --set backend.envVars.OIDC_OP_URL=https://other.example.com/realms/x
count "logout keycloak: and the issuer is not rendered" 0 'value: "https://kc.example.com/realms/docs"$' "${oidc[@]}" --set backend.envVars.OIDC_OP_URL=https://other.example.com/realms/x
count "logout proconnect: no OIDC_OP_URL"              0 'name: "OIDC_OP_URL"' --set oidc.preset=proconnect --set oidc.issuer=https://pc.example.com --show-only templates/backend_deployment.yaml
count "logout none: no OIDC_OP_URL"                    0 'name: "OIDC_OP_URL"' --show-only templates/backend_deployment.yaml
# the clearsessions CronJob (WP-0013 C4): only when the sessions are in the database
cs=(--show-only templates/backend_cronjob_list.yaml)
count "clearsessions: a CronJob with the keycloak preset"   1 '^    kind: CronJob$' "${oidc[@]:0:4}" "${cs[@]}"
count "clearsessions: it runs manage.py clearsessions"      1 '^ +- clearsessions$' "${oidc[@]:0:4}" "${cs[@]}"
count "clearsessions: default schedule"                     1 'schedule: "17 3 \* \* \*"' "${oidc[@]:0:4}" "${cs[@]}"
count "clearsessions: schedule value"                       1 'schedule: "5 1 \* \* \*"' "${oidc[@]:0:4}" "${cs[@]}" --set backend.clearSessions.schedule="5 1 * * *"
count "clearsessions: none with cache sessions"             0 '^    kind: CronJob$' "${oidc[@]:0:4}" --set oidc.sessionEngine=django.contrib.sessions.backends.cache
count "clearsessions: none when turned off"                 0 '^    kind: CronJob$' "${oidc[@]:0:4}" --set backend.clearSessions.enabled=false
count "clearsessions: none without the preset"              0 '^    kind: CronJob$'
count "clearsessions: an envVar engine in the database"     1 '^    kind: CronJob$' --set backend.envVars.SESSION_ENGINE=django.contrib.sessions.backends.db "${cs[@]}"
count "clearsessions: an envVar engine in the cache wins over the preset" 0 '^    kind: CronJob$' "${oidc[@]:0:4}" --set backend.envVars.SESSION_ENGINE=django.contrib.sessions.backends.cache
count "clearsessions: beside the cronjobs of the user"      2 '^    kind: CronJob$' "${oidc[@]:0:4}" --set-json 'backend.cronjobs=[{"name":"c","schedule":"* * * * *","command":["true"]}]' "${cs[@]}"
# theme ConfigMap named after the release
theme=(--set backend.themeCustomization.enabled=true --set-json 'backend.themeCustomization.file_content={"a":1}')
count "theme: ConfigMap and both mounts use the release name" 3 'name: d-docs-theme-customization$' "${theme[@]}"
got=$(helm template docs "$chart" "${theme[@]}" 2>/dev/null | grep -c 'name: docs-theme-customization$' || true)
if [ "$got" = 3 ]; then ok "theme: release docs keeps the historical name"; else ko "theme: release docs keeps the historical name (got $got)"; fi
# placement: every pod spec carries the spread constraints and the priority class
full=(--set jwtKeys.enabled=true --set yhub.worker.enabled=true --set docSpec.enabled=true --set ingressMedia.enabled=true --set ingressMedia.host=h --set mediaProxy.enabled=true --set mediaProxy.s3.bucket=b
      --set-json 'backend.cronjobs=[{"name":"c","schedule":"* * * * *","command":["true"]}]'
      --set backend.priorityClassName=high --set frontend.priorityClassName=high --set yProvider.priorityClassName=high --set yhub.priorityClassName=high
      --set docSpec.priorityClassName=high --set jwtKeys.job.priorityClassName=high --set mediaProxy.priorityClassName=high
      --set-json 'backend.topologySpreadConstraints=[{"maxSkew":1,"topologyKey":"zone","whenUnsatisfiable":"ScheduleAnyway"}]')
pods=$(helm template d "$chart" "${full[@]}" 2>/dev/null | grep -cE '^ +containers:$' || true)
prio=$(helm template d "$chart" "${full[@]}" 2>/dev/null | grep -c 'priorityClassName: high' || true)
if [ "$pods" -gt 8 ] && [ "$pods" = "$prio" ]; then ok "placement: priorityClassName on all $pods pod specs"; else ko "placement: $prio priorityClassName for $pods pod specs"; fi
spread=$(helm template d "$chart" "${full[@]}" 2>/dev/null | grep -c 'topologyKey: zone' || true)
if [ "$spread" -gt 4 ]; then ok "placement: topologySpreadConstraints on the backend pod specs ($spread)"; else ko "placement: topologySpreadConstraints ($spread)"; fi
# Job and CronJob pods never match a Service, PodDisruptionBudget or PodMonitor selector (D11 of WP-0004): a running Job pod is
# Ready and would become an endpoint of the backend or yhub Service, whose connections it refuses
job_values=(--set openshift=true --set jwtKeys.enabled=true --set yhub.worker.enabled=true --set docSpec.enabled=true
  --set backend.metrics.enabled=true --set yhub.metrics.enabled=true --set podMonitor.enabled=true --set serviceMonitor.enabled=true
  --set-json 'backend.envVars.PROMETHEUS_API_KEY={"secretKeyRef":{"name":"p","key":"k"}}'
  --set-json 'yhub.envVars.PROMETHEUS_API_KEY={"secretKeyRef":{"name":"p","key":"k"}}'
  --set-json 'backend.job={"name":"j","command":["true"]}'
  --set-json 'backend.cronjobs=[{"name":"c","schedule":"* * * * *","command":["true"]}]')
verdict=$(helm template d "$chart" "${job_values[@]}" 2>/dev/null | python3 -c '
import sys, yaml
docs = [d for d in yaml.safe_load_all(sys.stdin) if d]
items = []
for d in docs:
    items += d["items"] if d.get("kind") == "CronJobList" else [d]
selectors, pods = [], []
for d in items:
    k, name = d["kind"], d["metadata"]["name"]
    if k == "Service" and d["spec"].get("selector"): selectors.append((k, name, d["spec"]["selector"]))
    if k in ("PodDisruptionBudget", "PodMonitor", "ServiceMonitor"):
        sel = d["spec"]["selector"].get("matchLabels")
        if sel: selectors.append((k, name, sel))
    if k == "Job": pods.append((k, name, d["spec"]["template"]["metadata"].get("labels", {})))
    if k == "CronJob": pods.append((k, name, d["spec"]["jobTemplate"]["spec"]["template"]["metadata"].get("labels", {})))
bad = [f"{pk} {pn} matches {sk} {sn}" for pk, pn, pl in pods for sk, sn, sl in selectors if all(pl.get(a) == b for a, b in sl.items())]
print(len(pods), len(selectors), "; ".join(bad) or "none")
' 2>&1)
set -- $verdict
if [ "${3:-}" = "none" ] && [ "${1:-0}" -ge 5 ] && [ "${2:-0}" -ge 6 ]; then ok "jobs: none of $1 Job and CronJob pods matches one of $2 selectors"; else ko "jobs: $verdict"; fi
# a `secret` extra volume reaches every pod spec that mounts the extra volumes: Deployments, Jobs and CronJobs (it fell into the final `emptyDir: {}`)
secret_volume=(--set-json 'backend.extraVolumes=[{"name":"ca","secret":{"secretName":"my-ca"}}]'
               --set-json 'yhub.extraVolumes=[{"name":"ca","secret":{"secretName":"my-ca"}}]'
               --set-json 'backend.job={"name":"j","command":["true"]}'
               --set-json 'backend.cronjobs=[{"name":"c","schedule":"0 0 * * *","command":["true"]}]' "${su[@]}")
verdict=$(helm template d "$chart" "${secret_volume[@]}" | python3 -c '
import sys, yaml
bad, seen = [], 0
def pods(d):
    if d.get("kind") in ("Deployment", "Job"): yield d["metadata"]["name"], d["spec"]["template"]["spec"]
    if d.get("kind") == "CronJob": yield d["metadata"]["name"], d["spec"]["jobTemplate"]["spec"]["template"]["spec"]
    if d.get("kind") == "CronJobList":
        for i in d["items"]: yield from pods(i)
for d in yaml.safe_load_all(sys.stdin):
    for name, spec in pods(d or {}):
        for v in spec.get("volumes") or []:
            if v["name"] == "ca":
                seen += 1
                if v.get("secret", {}).get("secretName") != "my-ca": bad.append(name)
print(seen, "; ".join(bad) or "none")
' 2>&1)
set -- $verdict
if [ "${2:-}" = "none" ] && [ "${1:-0}" -ge 6 ]; then ok "volumes: a secret extra volume is a secret in all $1 pod specs"; else ko "volumes: $verdict"; fi
# CronJob names: at most 52 characters (the limit of a CronJob name), unique, and kept as they are when they fit
longrelease=ctl-docs-release-name-for-the-length-test
cronnames() { helm template "$1" "$chart" "${@:2}" | python3 -c '
import sys, yaml
for d in yaml.safe_load_all(sys.stdin):
    if not d: continue
    for i in (d["items"] if d.get("kind") == "CronJobList" else [d]):
        if i.get("kind") == "CronJob": print(i["metadata"]["name"])
'; }
cronargs=(--set oidc.preset=keycloak --set oidc.issuer=https://kc.example.com/realms/docs
          --set-json 'backend.cronjobs=[{"name":"a-job-with-a-long-name-that-goes-on-and-on-1","schedule":"* * * * *","command":["true"]},{"name":"a-job-with-a-long-name-that-goes-on-and-on-2","schedule":"* * * * *","command":["true"]}]')
names=$(cronnames "$longrelease" "${cronargs[@]}"); n=$(grep -c . <<<"$names"); u=$(sort -u <<<"$names" | grep -c .)
longest=$(awk '{ if (length($0) > m) m = length($0) } END { print m + 0 }' <<<"$names")
if [ "$n" -ge 3 ] && [ "$n" = "$u" ] && [ "$longest" -le 52 ]; then ok "cronjob names: $n of a long release are unique and at most 52 characters (longest $longest)"
else ko "cronjob names: $n names, $u unique, longest $longest"; fi
if cronnames d "${cronargs[@]}" | grep -qx 'd-docs-backend-clearsessions'; then ok "cronjob names: a name that fits is kept (d-docs-backend-clearsessions)"
else ko "cronjob names: d-docs-backend-clearsessions is not rendered with a short release"; fi
# malware detection through a file-scanner: off by default (the Dummy backend of the app); when on, the settings and the key come from ONE Secret and one JSON variable refers to them by `$(VAR)`
fs=(--set malwareDetection.fileScanner.enabled=true --set malwareDetection.fileScanner.existingSecret=docs-apps --set oidc.preset=keycloak --set oidc.issuer=https://kc.example.com/realms/docs)
count "malware: nothing by default (the Dummy backend stays)"        0 'MALWARE_DETECTION' --set oidc.preset=keycloak --set oidc.issuer=https://kc.example.com/realms/docs
if out=$(helm template d "$chart" --set malwareDetection.fileScanner.enabled=true 2>&1); then ko "malware: the Secret is required (rendered)"; elif grep -q "malwareDetection.fileScanner.existingSecret is required" <<<"$out"; then ok "malware: the Secret is required when it is on"; else ko "malware: the Secret ($out)"; fi
oidcpods=$(helm template d "$chart" "${fs[@]}" | grep -c 'name: "OIDC_OP_URL"')
count "malware: the same pods get it as the OIDC settings"             "$oidcpods" 'name: "MALWARE_DETECTION_PARAMETERS"' "${fs[@]}"
count "malware: the backend is the FileScannerBackend"                  "$oidcpods" 'value: "lasuite.malware_detection.backends.filescanner.FileScannerBackend"' "${fs[@]}"
count "malware: the reschedule delay is short (0.25 day)"               "$oidcpods" 'value: "0.25"' "${fs[@]}"
count "malware: the webhook is exempt from the https redirect (same pods)"  "$oidcpods" 'value: "\^api/v1\\\\\.0/webhooks/malware/"' "${fs[@]}"
count "malware: no redirect exemption by default"                      0 'SECURE_REDIRECT_EXEMPT' --set oidc.preset=keycloak --set oidc.issuer=https://kc.example.com/realms/x
count "malware: an exemption of backend.envVars wins"                   0 'webhooks/malware/"' "${fs[@]}" --set 'backend.envVars.SECURE_REDIRECT_EXEMPT=^custom/'
count "malware: a backend of backend.envVars wins"                      0 'FileScannerBackend' "${fs[@]}" --set backend.envVars.MALWARE_DETECTION_BACKEND=lasuite.malware_detection.backends.dummy.DummyBackend
count "malware: a plain value replaces the Secret key (URL, issuer, webhook)" 3 'value: "(http://fs.ns.svc|docs|http://docs-backend.ns.svc)"' "${fs[@]}" --set malwareDetection.fileScanner.baseUrl=http://fs.ns.svc --set malwareDetection.fileScanner.jwtIssuer=docs --set malwareDetection.fileScanner.webhookBaseUrl=http://docs-backend.ns.svc --show-only templates/backend_deployment.yaml
if python3 - "$chart" "${fs[@]}" <<'PYEOF'
import json, subprocess, sys, yaml
args = ["helm", "template", "d", sys.argv[1]] + sys.argv[2:]
docs = [d for d in yaml.safe_load_all(subprocess.check_output(args, text=True)) if d]
def pods(d):
    if d["kind"] == "CronJobList":
        for i in d["items"]: yield i["metadata"]["name"], i["spec"]["jobTemplate"]["spec"]["template"]["spec"]
    elif d["kind"] in ("Deployment", "Job"): yield d["metadata"]["name"], d["spec"]["template"]["spec"]
want = {"URL": "fileScannerURL", "ISSUER": "fileScannerIssuer", "WEBHOOK_URL": "fileScannerWebhookURL", "PRIVATE_KEY": "fileScannerPrivateKey"}
seen, errs = 0, []
for d in docs:
    for name, spec in pods(d):
        for c in (spec.get("containers") or []):
            env = c.get("env") or []
            names = [e["name"] for e in env]
            if "MALWARE_DETECTION_PARAMETERS" not in names: continue
            seen += 1
            par = names.index("MALWARE_DETECTION_PARAMETERS")
            for k, key in want.items():
                var = "MALWARE_DETECTION_FILESCANNER_" + k
                if var not in names or names.index(var) > par: errs.append(name + ": " + var + " missing or after the JSON"); continue
                if env[names.index(var)].get("valueFrom", {}).get("secretKeyRef") != {"name": "docs-apps", "key": key}: errs.append(name + ": " + var + " is not the Secret key")
            p = json.loads(env[par]["value"])
            for field, var in (("base_url", "URL"), ("jwt_issuer", "ISSUER"), ("jwt_private_key", "PRIVATE_KEY")):
                if p[field] != "$(MALWARE_DETECTION_FILESCANNER_%s)" % var: errs.append(name + ": " + field + " not by reference")
            if p["webhook_base_url"] != "$(MALWARE_DETECTION_FILESCANNER_WEBHOOK_URL)/api/v1.0/webhooks/malware": errs.append(name + ": webhook_base_url")
            if p["callback_path"] != "core.malware_detection.malware_detection_callback": errs.append(name + ": callback_path")
            if env[names.index("SECURE_REDIRECT_EXEMPT")].get("value") != r"^api/v1\.0/webhooks/malware/": errs.append(name + ": redirect exemption")
if seen < 6 or errs: print(seen, "; ".join(errs)); sys.exit(1)
PYEOF
then ok "malware: every setting is read from the Secret before the JSON that uses it, and no key is a value"; else ko "malware: settings, references and order"; fi
count "malware: two scheduled commands when it is on (pending analyses, stuck analyses)" 2 'check_analysis_pending|reschedule_processing_analysis' --set malwareDetection.fileScanner.enabled=true --set malwareDetection.fileScanner.existingSecret=docs-apps --show-only templates/backend_cronjob_list.yaml
count "malware: no scheduled command by default"                                     0 'check_analysis_pending|reschedule_processing_analysis' --set oidc.preset=keycloak --set oidc.issuer=https://kc.example.com/realms/docs --show-only templates/backend_cronjob_list.yaml
# auto follows the cluster
count "auto: Ingress without the Route API" 4 '^kind: Ingress$' --set openshift=auto "${hosts[@]}"
count "auto: Routes with the Route API"    11 '^kind: Route$'   --set openshift=auto --api-versions route.openshift.io/v1 "${hosts[@]}"
# false and auto without the API render the same manifests
if diff <(helm template d "$chart" --set openshift=false "${hosts[@]}") <(helm template d "$chart" "${hosts[@]}") >/dev/null; then
  ok "auto without the Route API renders the same as false"; else ko "auto differs from false"; fi
exit $fail
