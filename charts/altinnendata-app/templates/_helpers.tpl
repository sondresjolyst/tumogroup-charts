{{/*
Expand the name of the chart.
*/}}
{{- define "altinnendata-app.name" -}}
{{- default .Chart.Name .Values.nameOverride | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/*
Create a default fully qualified app name.
We truncate at 63 chars because some Kubernetes name fields are limited to this (by the DNS naming spec).
If release name contains chart name it will be used as a full name.
*/}}
{{- define "altinnendata-app.fullname" -}}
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
{{- define "altinnendata-app.chart" -}}
{{- printf "%s-%s" .Chart.Name .Chart.Version | replace "+" "_" | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/*
Common labels
*/}}
{{- define "altinnendata-app.labels" -}}
helm.sh/chart: {{ include "altinnendata-app.chart" . }}
{{ include "altinnendata-app.selectorLabels" . }}
{{- if .Chart.AppVersion }}
app.kubernetes.io/version: {{ .Chart.AppVersion | quote }}
{{- end }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
{{- end }}

{{/*
Selector labels
*/}}
{{- define "altinnendata-app.selectorLabels" -}}
app.kubernetes.io/name: {{ include "altinnendata-app.name" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end }}

{{/*
Create the name of the service account to use
*/}}
{{- define "altinnendata-app.serviceAccountName" -}}
{{- if .Values.serviceAccount.create }}
{{- default (include "altinnendata-app.fullname" .) .Values.serviceAccount.name }}
{{- else }}
{{- default "default" .Values.serviceAccount.name }}
{{- end }}
{{- end }}

{{/*
Render the secretEnv short form. Each key becomes a variable of the same name, read from that key of the secret.
*/}}
{{- define "altinnendata-app.secretEnv" -}}
{{- range . }}
{{- if and (hasKey . "secretName") (not (kindIs "string" .secretName)) }}
{{- fail "secretEnv keys and secretName must be quoted strings" }}
{{- end }}
{{- range .keys }}
{{- if not (kindIs "string" .) }}
{{- fail "secretEnv keys and secretName must be quoted strings" }}
{{- end }}
{{- end }}
{{- if and .keys (not .secretName) }}
{{- fail (printf "secretEnv item with keys %s has no secretName" (join ", " .keys)) }}
{{- end }}
{{- $secretName := .secretName }}
{{- range .keys }}
- name: {{ . | quote }}
  valueFrom:
    secretKeyRef:
      key: {{ . | quote }}
      name: {{ $secretName | quote }}
{{- end }}
{{- end }}
{{- end }}
