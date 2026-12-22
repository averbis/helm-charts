{{- define "medical-summary.fullname" -}}
{{- .Release.Name -}}
{{- end -}}

{{- define "medical-summary.labels" -}}
app.kubernetes.io/part-of: medical-summary
app.kubernetes.io/managed-by: {{ .Release.Service }}
helm.sh/chart: {{ .Chart.Name }}-{{ .Chart.Version | replace "+" "_" }}
{{- end -}}
