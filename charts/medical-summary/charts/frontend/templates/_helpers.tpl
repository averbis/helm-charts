{{- define "frontend.fullname" -}}
{{- .Release.Name -}}-frontend
{{- end -}}

{{- define "frontend.labels" -}}
app.kubernetes.io/name: frontend
app.kubernetes.io/instance: {{ .Release.Name }}
app.kubernetes.io/part-of: medical-summary
{{- end -}}

{{- define "frontend.selectorLabels" -}}
app.kubernetes.io/name: frontend
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end -}}

{{- define "frontend.secretName" -}}
{{- if .Values.secrets.existingSecret -}}
{{ .Values.secrets.existingSecret }}
{{- else -}}
{{ include "frontend.fullname" . }}
{{- end -}}
{{- end -}}

{{- define "frontend.baseUrl" -}}
{{- .Values.config.nextPublicBaseUrl | default (printf "http://%s/medical-summary-api" (.Values.global.hostname | default "CHANGE-ME.example.com")) -}}
{{- end -}}
