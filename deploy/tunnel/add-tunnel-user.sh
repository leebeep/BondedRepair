#!/usr/bin/env bash
# 服务端：为某企业创建 SSH 隧道专用账号（在该企业 ECS 上以 root 执行）
# 用法：bash add-tunnel-user.sh <企业标识> <公钥文件或公钥串> [转发端口]
#   例：bash add-tunnel-user.sh acme /tmp/br-tunnel-acme.pub 3307
# 账号只能把连接转发到本机 127.0.0.1:<端口>，没有 shell、不能用密码登录；吊销见 revoke-tunnel-user.sh
set -euo pipefail

ENT="${1:?用法: bash add-tunnel-user.sh <企业标识> <公钥> [端口]}"
KEYSRC="${2:?缺少公钥（文件路径或一整行 ssh-ed25519 ...）}"
TUNNEL_PORT="${3:-3307}"

# 企业标识会进用户名和文件名，先卡死字符集，杜绝 "acme; rm -rf" 这类输入
[[ "${ENT}" =~ ^[a-z0-9_]{2,20}$ ]] || { echo "企业标识只能是小写字母/数字/下划线，2~20 位" >&2; exit 1; }
[[ "${TUNNEL_PORT}" =~ ^[0-9]{2,5}$ ]] || { echo "端口非法" >&2; exit 1; }
[[ "$(id -u)" == 0 ]] || { echo "需要 root 执行" >&2; exit 1; }

USER_NAME="ct_${ENT}"
CONF="/etc/ssh/sshd_config.d/br-tunnel-${ENT}.conf"

if [[ -f "${KEYSRC}" ]]; then PUBKEY=$(cat "${KEYSRC}"); else PUBKEY="${KEYSRC}"; fi
case "${PUBKEY}" in
  ssh-*|ecdsa-*|sk-*) : ;;
  *) echo "公钥内容不认识（应以 ssh-ed25519/ssh-rsa 开头，且为一整行）" >&2; exit 1 ;;
esac

# ---- 账号：nologin shell，不建密码 ----
if id "${USER_NAME}" >/dev/null 2>&1; then
  echo "账号 ${USER_NAME} 已存在，只更新公钥"
else
  useradd -m -s /usr/sbin/nologin "${USER_NAME}"
fi

install -d -m 700 -o "${USER_NAME}" -g "${USER_NAME}" "/home/${USER_NAME}/.ssh"
printf '%s\n' "${PUBKEY}" > "/home/${USER_NAME}/.ssh/authorized_keys"
chmod 600 "/home/${USER_NAME}/.ssh/authorized_keys"
chown "${USER_NAME}:${USER_NAME}" "/home/${USER_NAME}/.ssh/authorized_keys"

# ---- sshd 片段：把该账号锁死在一条转发上 ----
if ! grep -qiE '^[[:space:]]*Include /etc/ssh/sshd_config\.d/.*\.conf' /etc/ssh/sshd_config; then
  echo "警告：/etc/ssh/sshd_config 没有 Include sshd_config.d，片段不会生效。" >&2
  echo "     请手动把下面这段贴进 sshd_config 末尾再 reload：" >&2
else
  echo "已写入 ${CONF}"
fi

cat > "${CONF}.tmp" <<EOF
# 保税维修平台客户端隧道账号（${USER_NAME}），由 add-tunnel-user.sh 生成，勿手工编辑
Match User ${USER_NAME}
    PermitOpen 127.0.0.1:${TUNNEL_PORT}
    ForceCommand /usr/sbin/nologin
    AllowTcpForwarding yes
    PermitTTY no
    PasswordAuthentication no
    KbdInteractiveAuthentication no
    X11Forwarding no
EOF

if [[ -f "${CONF}" ]] && cmp -s "${CONF}.tmp" "${CONF}"; then
  rm -f "${CONF}.tmp"
  echo "sshd 配置无变化"
else
  mv "${CONF}.tmp" "${CONF}"
  # 先校验再 reload：片段写坏会让 sshd 起不来，别拿当前会话赌
  if ! sshd -t; then
    echo "sshd -t 校验失败，已保留新文件但未 reload。请修 ${CONF} 后再执行 systemctl reload sshd" >&2
    exit 1
  fi
  systemctl reload sshd 2>/dev/null || systemctl reload ssh
  echo "sshd 已 reload（当前连接不会断）"
fi

FPR=$(printf '%s' "${PUBKEY}" | ssh-keygen -lf - | awk '{print $2}')
cat <<EOF

完成。接下来两步：

1) 建库账号（host 必须是 127.0.0.1——隧道落地后连接来自本机回环，不是企业公网 IP）：
   docker exec -i -e MYSQL_PWD='<root密码>' br-mysql mysql -uroot bonded_repair <<'SQL'
   CREATE USER IF NOT EXISTS '${USER_NAME}'@'127.0.0.1' IDENTIFIED BY '<独立强密码>';
   GRANT SELECT, INSERT, UPDATE ON bonded_repair.epd101_data TO '${USER_NAME}'@'127.0.0.1';
   GRANT SELECT, INSERT, UPDATE ON bonded_repair.pto2_data  TO '${USER_NAME}'@'127.0.0.1';
   GRANT SELECT, INSERT, UPDATE ON bonded_repair.rrd2_data  TO '${USER_NAME}'@'127.0.0.1';
   GRANT SELECT, INSERT, UPDATE ON bonded_repair.mso2_data  TO '${USER_NAME}'@'127.0.0.1';
   GRANT SELECT, INSERT, UPDATE ON bonded_repair.sdo2_data  TO '${USER_NAME}'@'127.0.0.1';
   SQL
   注：MySQL 若做了反向解析，连接可能匹配到 'localhost' 而非 '127.0.0.1'。
   企业侧装好后跑一次 SELECT USER(), CURRENT_USER(); 看命中的是哪行，不对就补一个 @'localhost' 账号。

2) 公钥指纹记进台账（部署手册 §6.1）：${FPR}
   本机还要放行：安全组无需新增端口（22 已对运维开放，隧道复用同一端口）。
EOF
