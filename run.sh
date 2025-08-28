#!/usr/bin/env bash
set -euo pipefail

# ================== 可修改项 ==================
APP_DIR=""                      # 如果留空，使用脚本当前目录作为项目目录
PORT=8000
WORKERS=21                      # uvicorn --workers 数量。
ENABLE_AUTOSTART=false          # 是否设置 systemd 开机自启 (true/false)
# =============================================

DEPLOY_USER="${SUDO_USER:-$(whoami)}"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

if [ -z "$APP_DIR" ]; then
    APP_DIR="$SCRIPT_DIR"
fi

APP_NAME="$(basename "$APP_DIR")"
SERVICE_NAME="${APP_NAME}.service"

echo "部署配置："
echo "  源项目目录: $SCRIPT_DIR"
echo "  部署目录 APP_DIR: $APP_DIR"
echo "  应用名: $APP_NAME"
echo "  systemd 服务名: $SERVICE_NAME"
echo "  端口: $PORT"
echo "  uvicorn workers: $WORKERS"
echo "  是否开机自启: $ENABLE_AUTOSTART"
echo "  部署用户: $DEPLOY_USER"
echo ""

# 1. 安装系统依赖
echo "1) 安装系统依赖..."
if command -v apt >/dev/null 2>&1; then
    sudo apt update -y
    sudo apt install -y python3 python3-venv python3-pip rsync
else
    echo "非 Debian/Ubuntu 系统。手动确保已安装 python3/venv/pip/rsync。"
fi

# 2. 同步项目到 APP_DIR（如果 APP_DIR 与脚本目录不同）
if [ "$APP_DIR" != "$SCRIPT_DIR" ]; then
    echo "2) 同步项目到 $APP_DIR ..."
    sudo mkdir -p "$APP_DIR"
    sudo rsync -a --exclude 'venv' --delete "$SCRIPT_DIR"/ "$APP_DIR"/
    sudo chown -R "$DEPLOY_USER":"$DEPLOY_USER" "$APP_DIR"
else
    echo "2) 使用当前目录 $APP_DIR 作为项目目录（不复制）"
fi

cd "$APP_DIR"

# 3. 创建虚拟环境并安装依赖
echo "3) 创建虚拟环境并安装依赖..."
if [ ! -d "$APP_DIR/venv" ]; then
    sudo -u "$DEPLOY_USER" python3 -m venv "$APP_DIR/venv"
fi

if [ -f "$APP_DIR/requirements.txt" ]; then
    echo "   使用 requirements.txt 安装依赖..."
    sudo -u "$DEPLOY_USER" bash -lc "source '$APP_DIR/venv/bin/activate' && pip install --upgrade pip && pip install -r '$APP_DIR/requirements.txt'"
else
    echo "   requirements.txt 未找到，安装基本依赖 (fastapi, uvicorn, transformers, torch)"
    sudo -u "$DEPLOY_USER" bash -lc "source '$APP_DIR/venv/bin/activate' && pip install --upgrade pip && pip install fastapi uvicorn[standard] transformers torch"
fi

# 推荐安装优化库（可选）
echo "   （可选）安装 uvloop 和 httptools 以提升性能..."
sudo -u "$DEPLOY_USER" bash -lc "source '$APP_DIR/venv/bin/activate' && pip install uvloop httptools || true"

# 4. 生成 systemd service 文件（使用 uvicorn 启动）
SERVICE_FILE="/etc/systemd/system/$SERVICE_NAME"
echo "4) 生成 systemd 服务文件到 $SERVICE_FILE ..."
sudo bash -c "cat > $SERVICE_FILE" <<EOL
[Unit]
Description=Uvicorn for $APP_NAME
After=network.target

[Service]
Type=simple
User=$DEPLOY_USER
Group=www-data
WorkingDirectory=$APP_DIR
Environment="PATH=$APP_DIR/venv/bin"
ExecStart=$APP_DIR/venv/bin/uvicorn app.main:app --host 0.0.0.0 --port $PORT --workers $WORKERS --log-level info --proxy-headers
Restart=always
RestartSec=3
LimitNOFILE=65535

[Install]
WantedBy=multi-user.target
EOL

# 5. 重新加载 systemd 并启动服务
echo "5) 重新加载 systemd 并启动服务..."
sudo systemctl daemon-reload
sudo systemctl start "$SERVICE_NAME"

if [ "$ENABLE_AUTOSTART" = true ] || [ "$ENABLE_AUTOSTART" = "true" ]; then
    sudo systemctl enable "$SERVICE_NAME"
    echo "systemd 服务已设置为开机自启"
else
    echo "systemd 服务未设置为开机自启（如需启用： sudo systemctl enable $SERVICE_NAME ）"
fi

echo ""
echo "部署完成"
echo "访问接口: http://<IP>:$PORT/docs"
echo ""
echo "常用命令："
echo "  查看状态: sudo systemctl status $SERVICE_NAME"
echo "  查看日志: sudo journalctl -u $SERVICE_NAME -f"
echo "  停止服务: sudo systemctl stop $SERVICE_NAME"
echo "  启动服务: sudo systemctl start $SERVICE_NAME"
echo "  启用开机自启: sudo systemctl enable $SERVICE_NAME"
echo "  取消开机自启: sudo systemctl disable $SERVICE_NAME"