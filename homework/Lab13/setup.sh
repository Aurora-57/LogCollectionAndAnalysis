#!/usr/bin/env bash
# Lab13：配置 nginx 8084 反向代理到 127.0.0.1:59999，并安装但暂不启动上游服务，
# 以便稳定复现 502 Bad Gateway 与 error.log 中的 Connection refused。
set -euo pipefail

LAB_NAME="Lab13"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/lablib.sh"

CONF_AVAIL="/etc/nginx/sites-available/course-proxy.conf"
CONF_ENABLED="/etc/nginx/sites-enabled/course-proxy.conf"
BACKEND="/usr/local/bin/course-backend.py"
SERVICE="/etc/systemd/system/course-backend.service"

need_root
require_command nginx
require_command python3
require_command ss
require_command curl
require_command systemctl
require_active nginx
require_active alloy
require_active loki
require_active grafana-server
state_init

# 幂等处理：若此前已部署或手动启动过实验后端，先停止以便还原为“上游未监听”状态。
systemctl disable --now course-backend.service 2>/dev/null || true
systemctl reset-failed course-backend.service 2>/dev/null || true
pkill -f '/usr/local/bin/course-backend.py' 2>/dev/null || true
sleep 0.5

# 8084 端口预检：允许上一次 Lab13 留下的 nginx 监听，阻止其他进程占用。
if ss -ltnp 2>/dev/null | grep -qE '[:.]8084[[:space:]]'; then
  if ! ss -ltnp 2>/dev/null | grep -E '[:.]8084[[:space:]]' | grep -q 'nginx'; then
    die "8084 端口已被其他进程占用，请先释放端口：$(ss -ltnp 2>/dev/null | grep -E '[:.]8084[[:space:]]' | head -n 1)"
  fi
fi

# 59999 端口预检：确认没有其他进程占用上游目标端口。
if ss -ltn 2>/dev/null | grep -qE '[:.]59999[[:space:]]'; then
  die "59999 端口已被占用，请先停止占用该端口的进程（sudo ss -ltnp | grep 59999）。"
fi

backup_path "$CONF_AVAIL"
backup_path "$CONF_ENABLED"
backup_path "$BACKEND"
backup_path "$SERVICE"

# 配置写入后若后续检查失败，自动恢复原 nginx 配置，避免留下半成品。
restore_on_error() {
  local rc=$?
  if [ "$rc" -ne 0 ]; then
    log "setup.sh 失败，正在恢复原有配置……"
    restore_backups || true
    systemctl daemon-reload 2>/dev/null || true
    if systemctl is-active --quiet nginx; then
      nginx -t >/dev/null 2>&1 && systemctl reload nginx >/dev/null 2>&1 || true
    fi
  fi
  exit "$rc"
}
trap restore_on_error EXIT

cat > "$CONF_AVAIL" <<'EOF'
# Lab13 专用反向代理日志格式：在 combined 末尾附加 server_port、upstream 与 us 字段。
log_format course_proxy '$remote_addr - $remote_user [$time_local] "$request" '
                        '$status $body_bytes_sent "$http_referer" "$http_user_agent" '
                        'server_port=$server_port upstream=$upstream_addr us=$upstream_status';

server {
    listen 8084;
    server_name _;

    access_log /var/log/nginx/access.log course_proxy;
    error_log /var/log/nginx/error.log;

    location / {
        proxy_pass http://127.0.0.1:59999;
        proxy_set_header Host $host;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_connect_timeout 2s;
        proxy_read_timeout 5s;
        proxy_send_timeout 5s;
    }
}
EOF
chmod 0644 "$CONF_AVAIL"

ln -sfn "$CONF_AVAIL" "$CONF_ENABLED"
nginx -t
systemctl reload nginx

install -m 0755 "$SCRIPT_DIR/backend.py" "$BACKEND"

cat > "$SERVICE" <<EOF
[Unit]
Description=Course Lab13 upstream HTTP backend (127.0.0.1:59999)
After=network.target

[Service]
Type=simple
ExecStart=/usr/bin/python3 $BACKEND
Restart=no

[Install]
WantedBy=multi-user.target
EOF
chmod 0644 "$SERVICE"
systemctl daemon-reload

code="$(curl -sS -o /dev/null -w '%{http_code}' --max-time 5 http://127.0.0.1:8084/ || true)"
[ "$code" = "502" ] || die "期望 502，实际得到 ${code:-无响应}；请检查 nginx 配置和 59999 端口。"

log "已创建 8084 -> 127.0.0.1:59999 的反向代理配置：$CONF_AVAIL"
log "已安装上游服务 course-backend.service（当前故意未启动，59999 无进程监听）。"
log "自检请求 http://127.0.0.1:8084/ 返回 502（符合预期）。"
log "最近错误日志："
grep '59999' /var/log/nginx/error.log | tail -n 3 || true
log "后续修复时请执行：sudo systemctl start course-backend.service"
