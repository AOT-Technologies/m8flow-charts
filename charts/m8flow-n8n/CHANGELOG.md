# Changelog
## v1.0.0 (2026-07-29)

### Added
New chart for n8n (docker.n8n.io/n8nio/n8n:2.29.8), matching the QA ECS
reference deployment (m8flow-qa-n8n:10): EFS-backed persistence at
/home/node/.n8n, own dedicated ALB ingress (not the shared backend/frontend
ALB group), env vars N8N_RUNNERS_ENABLED/N8N_ENFORCE_SETTINGS_FILE_PERMISSIONS.
