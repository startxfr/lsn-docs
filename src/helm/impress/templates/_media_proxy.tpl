{{/*
nginx.conf of the media proxy. Requires top level scope
*/}}
{{- define "impress.mediaProxy.nginxConf" -}}
{{- $bucket := required "mediaProxy.s3.bucket is required when the media proxy is on" .Values.mediaProxy.s3.bucket -}}
{{- $s3Host := .Values.mediaProxy.s3.host | default .Values.serviceMedia.host -}}
{{- $s3Address := .Values.mediaProxy.s3.address | default $s3Host -}}
{{- $s3Port := .Values.mediaProxy.s3.port | default .Values.serviceMedia.port | toString -}}
{{- $s3Default := or (and (eq .Values.mediaProxy.s3.scheme "https") (eq $s3Port "443")) (and (eq .Values.mediaProxy.s3.scheme "http") (eq $s3Port "80")) -}}
{{- $s3HostHeader := ternary $s3Host (printf "%s:%s" $s3Host $s3Port) $s3Default -}}
worker_processes auto;
pid /tmp/nginx.pid;
error_log /dev/stderr warn;
events { worker_connections 1024; }
http {
  default_type application/octet-stream;
  access_log /dev/stdout;
  client_body_temp_path /tmp/client_temp;
  proxy_temp_path /tmp/proxy_temp;
  fastcgi_temp_path /tmp/fastcgi_temp;
  uwsgi_temp_path /tmp/uwsgi_temp;
  scgi_temp_path /tmp/scgi_temp;
  # resolver.conf is written at start from /etc/resolv.conf: the object storage may be an external name
  # whose addresses change, so it is resolved on every use rather than once at start-up
  include /tmp/resolver.conf;
  server {
    listen 8080;
    server_name _;

    location = /__lbheartbeat__ { access_log off; return 200 "ok"; }

    location /media/ {
      auth_request /media-auth;
      auth_request_set $authHeader $upstream_http_authorization;
      auth_request_set $authDate $upstream_http_x_amz_date;
      auth_request_set $authContentSha256 $upstream_http_x_amz_content_sha256;
      proxy_set_header Authorization $authHeader;
      proxy_set_header X-Amz-Date $authDate;
      proxy_set_header X-Amz-Content-SHA256 $authContentSha256;
      # the host the backend signed for; it can differ from the address connected to (mediaProxy.s3.address)
      proxy_set_header Host {{ $s3HostHeader }};
      # nothing of the browser request goes to the storage
      proxy_set_header Cookie "";
      proxy_set_header Range $http_range;
      proxy_ssl_server_name on;
      set $s3 "{{ .Values.mediaProxy.s3.scheme }}://{{ $s3Address }}:{{ $s3Port }}";
      rewrite ^/media/(.*)$ /{{ $bucket }}/$1 break;
      proxy_pass $s3;
      add_header Content-Security-Policy "default-src 'none'; sandbox" always;
      add_header X-Content-Type-Options "nosniff" always;
    }

    location = /media-auth {
      internal;
      proxy_pass http://{{ include "impress.backend.fullname" . }}:{{ .Values.backend.service.port }}{{ .Values.mediaProxy.authPath }};
      proxy_pass_request_body off;
      proxy_set_header Content-Length "";
      # the backend checks the Host against ALLOWED_HOSTS and decides on the original URL
      proxy_set_header Host $http_host;
      proxy_set_header X-Forwarded-Proto $http_x_forwarded_proto;
      proxy_set_header X-Original-URL $request_uri;
      proxy_set_header X-Original-Method $request_method;
      proxy_set_header X-Real-IP $remote_addr;
      proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
    }
  }
}
{{- end }}
