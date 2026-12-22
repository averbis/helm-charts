{{- define "database.fullname" -}}
{{- .Release.Name -}}-database
{{- end -}}

{{- define "database.labels" -}}
app.kubernetes.io/name: database
app.kubernetes.io/instance: {{ .Release.Name }}
app.kubernetes.io/part-of: medical-summary
{{- end -}}

{{- define "database.selectorLabels" -}}
app.kubernetes.io/name: database
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end -}}

{{- define "database.secretName" -}}
{{- if .Values.secrets.existingSecret -}}
{{ .Values.secrets.existingSecret }}
{{- else -}}
{{ include "database.fullname" . }}
{{- end -}}
{{- end -}}
