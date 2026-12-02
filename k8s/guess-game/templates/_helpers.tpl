{{- define "guess.name" -}}
{{- .Release.Name | trunc 45 | trimSuffix "-" -}}
{{- end -}}

{{- define "guess.labels" -}}
app.kubernetes.io/instance: {{ .root.Release.Name | quote }}
app.kubernetes.io/name: guess-game
app.kubernetes.io/component: {{ .component }}
{{- end -}}

{{- define "guess.image" -}}
{{- printf "%s/guess-game-%s:%s" .root.Values.images.namespace .component .root.Values.images.tag | quote -}}
{{- end -}}
