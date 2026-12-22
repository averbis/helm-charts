{{- define "backend.fullname" -}}
{{- .Release.Name -}}-backend
{{- end -}}

{{- define "backend.labels" -}}
app.kubernetes.io/name: backend
app.kubernetes.io/instance: {{ .Release.Name }}
app.kubernetes.io/part-of: medical-summary
{{- end -}}

{{- define "backend.selectorLabels" -}}
app.kubernetes.io/name: backend
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end -}}

{{- define "backend.secretName" -}}
{{- if .Values.secrets.existingSecret -}}
{{ .Values.secrets.existingSecret }}
{{- else -}}
{{ include "backend.fullname" . }}
{{- end -}}
{{- end -}}

{{- define "backend.postgresHost" -}}
{{- .Values.config.postgresHost | default (printf "%s-database" .Release.Name) -}}
{{- end -}}

{{- define "backend.healthDiscoveryBaseUrl" -}}
{{- .Values.config.healthDiscoveryBaseUrl | default (printf "http://%s-health-discovery-hd:8080/health-discovery" .Release.Name) -}}
{{- end -}}

{{- define "backend.configFileKeys" -}}
{{- $source := .Values.configFilesSource | default dict -}}
{{- $sources := add (ternary 1 0 (not (empty .Values.configFiles))) (ternary 1 0 (not (empty $source.existingConfigMap))) (ternary 1 0 (not (empty $source.existingSecret))) -}}
{{- if gt $sources 1 -}}
{{- fail "backend configFiles, configFilesSource.existingConfigMap and configFilesSource.existingSecret are mutually exclusive" -}}
{{- end -}}
{{- $fileKeys := list -}}
{{- if .Values.configFiles -}}
{{- $fileKeys = keys .Values.configFiles | sortAlpha -}}
{{- else if or $source.existingConfigMap $source.existingSecret -}}
{{- $fileKeys = required "backend.configFilesSource.keys must list the files to mount" $source.keys -}}
{{- if not (kindIs "slice" $fileKeys) -}}
{{- fail "backend.configFilesSource.keys must be a list of filenames" -}}
{{- end -}}
{{- end -}}
{{- $seen := list -}}
{{- range $filename := $fileKeys -}}
{{- if eq $filename "config.json" -}}
{{- fail "backend config.json overrides are no longer supported: application configuration is stored in the database; legacy upgrades require writable import files, not read-only chart overrides" -}}
{{- end -}}
{{- if ne $filename "logging.json" -}}
{{- fail "backend configuration overrides support only logging.json" -}}
{{- end -}}
{{- if has $filename $seen -}}
{{- fail "backend.configFilesSource.keys must not contain duplicate filenames" -}}
{{- end -}}
{{- $seen = append $seen $filename -}}
{{- end -}}
{{- toYaml $fileKeys -}}
{{- end -}}
