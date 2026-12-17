#!/bin/bash
set -ef

NAME="${NAME:-higress}"
NAMESPACE="${NAMESPACE:-higress-system}"
HELM_OPTS="${HELM_OPTS:-}"

if [[ ${TLS_DOMAIN+x}${TLS_SECRET+x}${FALLBACK_FOR_INVALID_SECRET+x} ]]; then
  label='[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?'
  dns="$label(\\.$label)*"
  if [[ ${TLS_DOMAIN+x}${TLS_SECRET+x} ]]; then
    secret_name=${TLS_SECRET#*/}
    [[ $TLS_DOMAIN =~ ^$dns$ && ${#TLS_DOMAIN} -le 253 && $TLS_SECRET =~ ^$label/$dns$ && ${#secret_name} -le 253 ]] ||
      { echo 'Expected TLS_DOMAIN and TLS_SECRET=namespace/name' >&2; exit 1; }
  fi
  [[ ${FALLBACK_FOR_INVALID_SECRET-false} =~ ^(true|false)$ ]] || { echo 'Expected true or false' >&2; exit 1; }
  HELM_OPTS="--reuse-values --set higress-core.controller.automaticHttps.enabled=false $HELM_OPTS"
fi
helm upgrade --install "$NAME" -n "$NAMESPACE" charts/higress --create-namespace --render-subchart-notes ${HELM_OPTS}
[[ $TLS_DOMAIN || $FALLBACK_FOR_INVALID_SECRET ]] || exit 0

# Render a merge patch locally. Higress owns this ConfigMap, not the Helm release.
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir "$tmp/templates"
printf 'apiVersion: v2\nname: certificate\nversion: 0.1.0\n' > "$tmp/Chart.yaml"
cat > "$tmp/templates/cm.yaml" <<'EOF'
{{- $cm := .Files.Get "current.json" | default "{}" | mustFromJson -}}
{{- $raw := get (default dict $cm.data) "cert" -}}
{{- $cert := fromYaml $raw -}}
{{- if hasKey $cert "Error" }}{{ fail (get $cert "Error") }}{{ end -}}
{{- if not (hasKey $cert "automaticHttps") }}{{ $_ := set $cert "automaticHttps" false }}{{ end -}}
{{- if .Values.fallback }}{{ $_ := set $cert "fallbackForInvalidSecret" (eq .Values.fallback "true") }}{{ end -}}
{{- if .Values.domain -}}
  {{- $names := list .Values.domain (printf "*.%s" .Values.domain) -}}
  {{- $keep := list -}}
  {{- $rule := dict -}}
  {{- range $item := $cert.credentialConfig -}}
    {{- $domains := default (list) $item.domains -}}
    {{- $rest := without $domains $.Values.domain (last $names) -}}
    {{- if ne (len $rest) (len $domains) -}}
      {{- if not $rule }}{{ $rule = deepCopy $item }}{{ end -}}
      {{- if $rest }}{{ $keep = append $keep (set $item "domains" $rest) }}{{ end -}}
    {{- else }}{{ $keep = append $keep $item }}{{ end -}}
  {{- end -}}
  {{- $_ := set $cert "credentialConfig" (append $keep (set (set $rule "domains" $names) "tlsSecret" .Values.secret)) -}}
{{- end -}}
{{- $result := toYaml $cert -}}
{{- if ne $raw $result }}
apiVersion: v1
kind: ConfigMap
metadata:
  name: higress-https
  {{- if $cm }}
  resourceVersion: {{ $cm.metadata.resourceVersion | quote }}
  {{- end }}
data:
  cert: {{ $result | quote }}
{{- end }}
EOF
k=(kubectl -n "$NAMESPACE")
for attempt in 1 2 3; do
  "${k[@]}" get configmap higress-https --ignore-not-found -o json > "$tmp/current.json"
  patch=$(helm template cert "$tmp" --set-string "domain=$TLS_DOMAIN,secret=$TLS_SECRET,fallback=$FALLBACK_FOR_INVALID_SECRET")
  [[ $patch ]] || exit 0
  if [[ -s $tmp/current.json ]]; then
    "${k[@]}" patch configmap higress-https --type=merge -p "$patch" && exit 0
  else
    "${k[@]}" create -f - <<< "$patch" && exit 0
  fi
done
exit 1
