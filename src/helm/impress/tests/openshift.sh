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
hardening=$(helm template d "$chart" --set openshift=false "${su[@]}" | grep -c 'allowPrivilegeEscalation: false' || true)
count "true: other hardening kept (as with false)" "$hardening" 'allowPrivilegeEscalation: false' --set openshift=true "${su[@]}"
count "true: WebSocket tunnel timeout"      1 'timeout-tunnel: 1d' --set openshift=true "${hosts[@]}"
count "true: no superuser job without credentials" 0 'createsuperuser$' --set openshift=true
count "true: superuser job with credentials" 1 '^  name: d-docs-backend-createsuperuser$' --set openshift=true \
  --set backend.envVars.DJANGO_SUPERUSER_EMAIL=a@b.c --set backend.envVars.DJANGO_SUPERUSER_PASSWORD=x
count "true: no TLS Secret needed"          0 'secretName' --set openshift=true "${hosts[@]}"
count "true: no redirects nor PostHog Ingress" 0 '^kind: Ingress$' --set openshift=true --set ingressRedirects.enabled=true --set posthog.ingress.enabled=true --set posthog.ingressAssets.enabled=true
# auto follows the cluster
count "auto: Ingress without the Route API" 4 '^kind: Ingress$' --set openshift=auto "${hosts[@]}"
count "auto: Routes with the Route API"    11 '^kind: Route$'   --set openshift=auto --api-versions route.openshift.io/v1 "${hosts[@]}"
# false and auto without the API render the same manifests
if diff <(helm template d "$chart" --set openshift=false "${hosts[@]}") <(helm template d "$chart" "${hosts[@]}") >/dev/null; then
  ok "auto without the Route API renders the same as false"; else ko "auto differs from false"; fi
exit $fail
