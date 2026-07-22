{{/*
Expand the name of the chart.
*/}}
{{- define "m8flow-minio.name" -}}
{{- default .Chart.Name .Values.nameOverride | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/*
Create a default fully qualified app name.
We truncate at 63 chars because some Kubernetes name fields are limited to this (by the DNS naming spec).
If release name contains chart name it will be used as a full name.
*/}}
{{- define "m8flow-minio.fullname" -}}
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
{{- define "m8flow-minio.chart" -}}
{{- printf "%s-%s" .Chart.Name .Chart.Version | replace "+" "_" | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/*
Common labels
*/}}
{{- define "m8flow-minio.labels" -}}
helm.sh/chart: {{ include "m8flow-minio.chart" . }}
{{ include "m8flow-minio.selectorLabels" . }}
{{- if .Chart.AppVersion }}
app.kubernetes.io/version: {{ .Chart.AppVersion | quote }}
{{- end }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
{{- end }}

{{/*
Selector labels
*/}}
{{- define "m8flow-minio.selectorLabels" -}}
app.kubernetes.io/name: {{ include "m8flow-minio.name" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end }}

{{/*
Create the name of the service account to use
*/}}
{{- define "m8flow-minio.serviceAccountName" -}}
{{- if .Values.serviceAccount.create }}
{{- default (include "m8flow-minio.fullname" .) .Values.serviceAccount.name }}
{{- else }}
{{- default "default" .Values.serviceAccount.name }}
{{- end }}
{{- end }}

{{/*
Return true if a configmap object should be created
*/}}
{{- define "m8flow-minio.createConfigmap" -}}
{{- if and .Values.configuration (not .Values.existingConfigmap) }}
    {{- true -}}
{{- end -}}
{{- end -}}

{{/*
    Return the proper m8flow-minio image name
*/}}
{{- define "m8flow-minio.image" -}}
{{ include "common.images.image" (dict "imageRoot" .Values.image "global" .Values.global) }}
{{- end -}}

{{/*
Return the proper m8flow-minio side car nginx image name
*/}}
{{- define "m8flow-minio.nginx.image" -}}
{{ include "common.images.image" (dict "imageRoot" .Values.ExtraContainer.image "global" .Values.global) }}
{{- end -}}
{{/*
Return the proper Docker Image Registry Secret Names
*/}}
{{- define "m8flow-minio.imagePullSecrets" -}}
{{- include "common.images.renderPullSecrets" (dict "images" (list .Values.image) "context" $) -}}
{{- end -}}

{{/*
Return the proper mc-init job image name
*/}}
{{- define "m8flow-minio.mcInit.image" -}}
{{- include "common.images.image" ( dict "imageRoot" .Values.mcInitJob.image "global" .Values.global ) -}}
{{- end -}}


{{/*
Return the proper templateSync job image name
*/}}
{{- define "m8flow-minio.templateSync.image" -}}
{{- include "common.images.image" ( dict "imageRoot" .Values.templateSync.image "global" .Values.global ) -}}
{{- end -}}


{{/*
Return the proper process   ModelsSync job image name
*/}}
{{- define "m8flow-minio.processModelsSync.image" -}}
{{- include "common.images.image" ( dict "imageRoot" .Values.processModelsSync.image "global" .Values.global ) -}}
{{- end -}}


{{/*
Return the proper fetchUpstream job image name
*/}}
{{- define "m8flow-minio.fetchUpstream.image" -}}
{{- include "common.images.image" ( dict "imageRoot" .Values.fetchUpstream.image "global" .Values.global ) -}}
{{- end -}}

{{/*
Return the proper smtpAttachments job image name
*/}}
{{- define "m8flow-minio.smtpAttachments.image" -}}
{{- include "common.images.image" ( dict "imageRoot" .Values.smtpAttachments.image "global" .Values.global ) -}}
{{- end -}}

{{/*
Return the proper slackAttachments job image name
*/}}
{{- define "m8flow-minio.slackAttachments.image" -}}
{{- include "common.images.image" ( dict "imageRoot" .Values.slackAttachments.image "global" .Values.global ) -}}
{{- end -}}

{{/*
Return the proper Docker Image Registry Secret Names
*/}}
{{- define "mcInitJob.imagePullSecrets" -}}
{{- include "common.images.renderPullSecrets" (dict "images" (list .Values.mcInitJob.image) "context" $) -}}
{{- end -}}

{{/*
Return the proper Docker Image Registry Secret Names
*/}}
{{- define "templateSync.imagePullSecrets" -}}
{{- include "common.images.renderPullSecrets" (dict "images" (list .Values.templateSync.image) "context" $) -}}
{{- end -}}

{{/*
Return the proper Docker Image Registry Secret Names
*/}}
{{- define "processModelsSync.imagePullSecrets" -}}
{{- include "common.images.renderPullSecrets" (dict "images" (list .Values.processModelsSync.image) "context" $) -}}
{{- end -}}


{{/*
Return the proper Docker Image Registry Secret Names
*/}}
{{- define "fetchUpstream.imagePullSecrets" -}}
{{- include "common.images.renderPullSecrets" (dict "images" (list .Values.fetchUpstream.image) "context" $) -}}
{{- end -}}

{{/*
Return the proper Docker Image Registry Secret Names
*/}}
{{- define "smtpAttachments.imagePullSecrets" -}}
{{- include "common.images.renderPullSecrets" (dict "images" (list .Values.smtpAttachments.image) "context" $) -}}
{{- end -}}

{{/*
Return the proper Docker Image Registry Secret Names
*/}}
{{- define "slackAttachments.imagePullSecrets" -}}
{{- include "common.images.renderPullSecrets" (dict "images" (list .Values.slackAttachments.image) "context" $) -}}
{{- end -}}
    