{{- define "urlshort.fullname" -}}
{{- .Release.Name | trunc 50 | trimSuffix "-" -}}
{{- end -}}

{{- define "urlshort.labels" -}}
app.kubernetes.io/name: urlshort
app.kubernetes.io/instance: {{ .Release.Name }}
app.kubernetes.io/version: {{ .Values.image.tag | default .Chart.AppVersion | quote }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
helm.sh/chart: {{ .Chart.Name }}-{{ .Chart.Version }}
{{- end -}}

{{- define "urlshort.selectorLabels" -}}
app.kubernetes.io/name: urlshort
app.kubernetes.io/instance: {{ .Release.Name }}
app.kubernetes.io/component: app
{{- end -}}

{{- define "urlshort.pgSelectorLabels" -}}
app.kubernetes.io/name: urlshort
app.kubernetes.io/instance: {{ .Release.Name }}
app.kubernetes.io/component: postgres
{{- end -}}

{{- define "urlshort.dbHost" -}}
{{- .Values.database.host | default (printf "%s-postgres" (include "urlshort.fullname" .)) -}}
{{- end -}}
