#!/usr/bin/env bash
# Lab13：停止并移除上游后端服务与脚本，移除 8084 反向代理配置并重载 nginx。
# 保留 nginx 的 access.log、error.log 以及 Loki 中的历史日志用于复盘。
set -euo pipefail

LAB_NAME="Lab13"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/lablib.sh"

need_root
require_command systemctl

systemctl disable --now course-backend.service 2>/dev/null || true
systemctl reset-failed course-backend.service 2>/dev/null || true
pkill -f '/usr/local/bin/course-backend.py' 2>/dev/null || true
sleep 0.5

restore_backups
systemctl daemon-reload

if systemctl is-active --quiet nginx; then
  nginx -t
  systemctl reload nginx
fi

log "已停止并移除 course-backend.service，已移除 8084 反向代理配置并重载 nginx。"
log "保留 /var/log/nginx/access.log、/var/log/nginx/error.log 及 Loki 中的历史日志。"
