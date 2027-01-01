{{/*
Expand the name of the chart.
*/}}
{{- define "tumogroup-monitor.name" -}}
{{- default .Chart.Name .Values.nameOverride | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/*
Create a default fully qualified app name.
We truncate at 63 chars because some Kubernetes name fields are limited to this (by the DNS naming spec).
If release name contains chart name it will be used as a full name.
*/}}
{{- define "tumogroup-monitor.fullname" -}}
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
{{- define "tumogroup-monitor.chart" -}}
{{- printf "%s-%s" .Chart.Name .Chart.Version | replace "+" "_" | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/*
Common labels
*/}}
{{- define "tumogroup-monitor.labels" -}}
helm.sh/chart: {{ include "tumogroup-monitor.chart" . }}
{{ include "tumogroup-monitor.selectorLabels" . }}
{{- if .Chart.AppVersion }}
app.kubernetes.io/version: {{ .Chart.AppVersion | quote }}
{{- end }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
{{- end }}

{{/*
Selector labels
*/}}
{{- define "tumogroup-monitor.selectorLabels" -}}
app.kubernetes.io/name: {{ include "tumogroup-monitor.name" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end }}

{{/*
Create the name of the service account to use
*/}}
{{- define "tumogroup-monitor.serviceAccountName" -}}
{{- if .Values.serviceAccount.create }}
{{- default (include "tumogroup-monitor.fullname" .) .Values.serviceAccount.name }}
{{- else }}
{{- default "default" .Values.serviceAccount.name }}
{{- end }}
{{- end }}

{{/*
Render a list of env entries. Each entry has a value or a secretKeyRef.
*/}}
{{- define "tumogroup-monitor.env" -}}
{{- range . }}
- name: {{ .name }}
  {{- if .secretKeyRef }}
  valueFrom:
    secretKeyRef:
      key: {{ .secretKeyRef.key }}
      name: {{ .secretKeyRef.name }}
  {{- else if hasKey . "value" }}
  value: {{ .value | quote }}
  {{- else }}
  {{- fail (printf "env entry %s has neither value nor secretKeyRef" .name) }}
  {{- end }}
{{- end }}
{{- end }}

{{/*
Stop the render when Renovate is on and a required value is missing.
*/}}
{{- define "tumogroup-monitor.renovate.validate" -}}
{{- $r := .Values.renovate }}
{{- $_ := required "renovate.image is required when renovate.enabled is true" $r.image }}
{{- $_ = required "renovate.timeZone is required when renovate.enabled is true" $r.timeZone }}
{{- if not $r.schedules }}
{{- fail "renovate.schedules needs at least one cron schedule when renovate.enabled is true" }}
{{- end }}
{{- if not (or $r.tokenEnv $r.tokenSecretEnv) }}
{{- fail "renovate.tokenEnv or renovate.tokenSecretEnv is required when renovate.enabled is true" }}
{{- end }}
{{- if not (or $r.ingestEnv $r.ingestSecretEnv) }}
{{- fail "renovate.ingestEnv or renovate.ingestSecretEnv is required when renovate.enabled is true" }}
{{- end }}
{{- if not $r.config }}
{{- fail "renovate.config is required when renovate.enabled is true" }}
{{- end }}
{{- if ge (add (int $r.timeoutSeconds) 120) (int $r.activeDeadlineSeconds) }}
{{- fail "renovate.timeoutSeconds plus 120 must be less than renovate.activeDeadlineSeconds" }}
{{- end }}
{{- end }}

{{/*
Env for the Renovate schedule on the page.
*/}}
{{- define "tumogroup-monitor.renovate.scheduleEnv" -}}
- name: RENOVATE_SCHEDULES
  value: {{ toJson .Values.renovate.schedules | quote }}
- name: RENOVATE_TIME_ZONE
  value: {{ .Values.renovate.timeZone | quote }}
{{- end }}

{{/*
Job spec for the Renovate CronJobs. Takes a dict with root and dryRun.
*/}}
{{- define "tumogroup-monitor.renovate.jobSpec" -}}
{{- $root := .root }}
{{- $r := $root.Values.renovate -}}
activeDeadlineSeconds: {{ $r.activeDeadlineSeconds }}
backoffLimit: 0
template:
  metadata:
    {{- with $root.Values.podAnnotations }}
    annotations:
      {{- toYaml . | nindent 6 }}
    {{- end }}
    labels:
      app.kubernetes.io/name: {{ include "tumogroup-monitor.name" $root }}-renovate
      app.kubernetes.io/instance: {{ $root.Release.Name }}
  spec:
    restartPolicy: Never
    {{- with $root.Values.imagePullSecrets }}
    imagePullSecrets:
      {{- toYaml . | nindent 6 }}
    {{- end }}
    serviceAccountName: {{ include "tumogroup-monitor.serviceAccountName" $root }}
    automountServiceAccountToken: false
    securityContext:
      {{- toYaml $root.Values.podSecurityContext | nindent 6 }}
    initContainers:
      - name: token
        securityContext:
          {{- toYaml $root.Values.securityContext | nindent 10 }}
        image: "{{ $root.Values.image.repository }}:{{ $root.Values.image.tag }}"
        imagePullPolicy: {{ $root.Values.image.pullPolicy }}
        command: ["node", "job/token.mjs"]
        resources:
          {{- toYaml $root.Values.cronjob.resources | nindent 10 }}
        env:
          - name: RENOVATE_TOKEN_FILE
            value: /run/renovate-token/token
          {{- with $r.tokenSecretEnv }}
          {{- include "tumogroup-monitor.secretEnv" . | trim | nindent 10 }}
          {{- end }}
          {{- include "tumogroup-monitor.env" $r.tokenEnv | nindent 10 }}
        volumeMounts:
          - name: renovate-token
            mountPath: /run/renovate-token
          - name: token-tmp
            mountPath: /tmp
      - name: renovate
        securityContext:
          {{- toYaml $r.securityContext | nindent 10 }}
        image: {{ $r.image | quote }}
        imagePullPolicy: {{ $r.imagePullPolicy }}
        # The image entrypoint prepares the runtime tool installs, so only args are set.
        args:
          - bash
          - -c
          - |
            date -u +%Y-%m-%dT%H:%M:%SZ > /report/started-at
            if [ -s /run/renovate-token/token ]; then
              export RENOVATE_TOKEN="$(cat /run/renovate-token/token)"
              code=0
              timeout --signal=TERM --kill-after=60 "$RENOVATE_TIMEOUT_SECONDS" renovate || code=$?
            else
              echo "token file missing" >&2
              code=78
            fi
            echo "$code" > /report/exit-code
            date -u +%Y-%m-%dT%H:%M:%SZ > /report/finished-at
            exit 0
        resources:
          {{- toYaml $r.resources | nindent 10 }}
        env:
          - name: RENOVATE_CONFIG_FILE
            value: /etc/renovate/config.json
          - name: RENOVATE_REPORT_TYPE
            value: file
          - name: RENOVATE_REPORT_PATH
            value: /report/report.json
          - name: RENOVATE_TIMEOUT_SECONDS
            value: {{ $r.timeoutSeconds | quote }}
          {{- if .dryRun }}
          - name: RENOVATE_DRY_RUN
            value: full
          {{- end }}
          {{- with $r.secretEnv }}
          {{- include "tumogroup-monitor.secretEnv" . | trim | nindent 10 }}
          {{- end }}
          {{- include "tumogroup-monitor.env" $r.env | nindent 10 }}
        volumeMounts:
          - name: renovate-token
            mountPath: /run/renovate-token
            readOnly: true
          - name: report
            mountPath: /report
          - name: renovate-tmp
            mountPath: /tmp
          - name: renovate-containerbase
            mountPath: /opt/containerbase
          - name: renovate-home
            mountPath: /home/ubuntu
          - name: renovate-config
            mountPath: /etc/renovate
            readOnly: true
    containers:
      - name: ingest
        securityContext:
          {{- toYaml $root.Values.securityContext | nindent 10 }}
        image: "{{ $root.Values.image.repository }}:{{ $root.Values.image.tag }}"
        imagePullPolicy: {{ $root.Values.image.pullPolicy }}
        command: ["node", "job/ingest.mjs"]
        resources:
          {{- toYaml $r.ingestResources | nindent 10 }}
        env:
          {{- with $r.ingestSecretEnv }}
          {{- include "tumogroup-monitor.secretEnv" . | trim | nindent 10 }}
          {{- end }}
          {{- include "tumogroup-monitor.env" $r.ingestEnv | nindent 10 }}
          - name: REPORT_DIR
            value: /report
          - name: POD_NAME
            valueFrom:
              fieldRef:
                fieldPath: metadata.name
          - name: POD_NAMESPACE
            valueFrom:
              fieldRef:
                fieldPath: metadata.namespace
          {{- if .dryRun }}
          - name: RENOVATE_DRY_RUN
            value: full
          {{- end }}
        volumeMounts:
          - name: report
            mountPath: /report
            readOnly: true
          - name: tmp
            mountPath: /tmp
    volumes:
      - name: renovate-token
        emptyDir:
          medium: Memory
          sizeLimit: 1Mi
      - name: token-tmp
        emptyDir:
          medium: Memory
          sizeLimit: 1Mi
      - name: report
        emptyDir:
          sizeLimit: 64Mi
      - name: renovate-tmp
        emptyDir:
          sizeLimit: {{ $r.tmpSizeLimit }}
      - name: renovate-containerbase
        emptyDir:
          sizeLimit: {{ $r.containerbaseSizeLimit }}
      - name: renovate-home
        emptyDir:
          sizeLimit: {{ $r.homeSizeLimit }}
      - name: renovate-config
        configMap:
          name: {{ include "tumogroup-monitor.fullname" $root }}-renovate-config
      - name: tmp
        emptyDir: {}
    {{- with $root.Values.nodeSelector }}
    nodeSelector:
      {{- toYaml . | nindent 6 }}
    {{- end }}
    {{- with $root.Values.affinity }}
    affinity:
      {{- toYaml . | nindent 6 }}
    {{- end }}
    {{- with $root.Values.tolerations }}
    tolerations:
      {{- toYaml . | nindent 6 }}
    {{- end }}
{{- end }}

{{/*
Render the secretEnv short form. Each key becomes a variable of the same name, read from that key of the secret.
*/}}
{{- define "tumogroup-monitor.secretEnv" -}}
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
