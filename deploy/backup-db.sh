#!/usr/bin/env bash
# 数据库备份脚本（在云服务器上执行）：mysqldump 全库 gzip，保留最近 7 天
# 计划任务示例（crontab -e）：0 2 * * * /opt/bonded/deploy/backup-db.sh >> /opt/bonded/backup/backup.log 2>&1
set -euo pipefail

BACKUP_DIR=/opt/bonded/backup
KEEP_DAYS=7
CONTAINER=br-mysql
MYSQL_USER=root
MYSQL_PASS=br_root_2026          # 生产环境修改后同步修改此处
DB=bonded_repair

mkdir -p "${BACKUP_DIR}"
FILE="${BACKUP_DIR}/${DB}_$(date +%Y%m%d_%H%M%S).sql.gz"

docker exec "${CONTAINER}" mysqldump -u"${MYSQL_USER}" -p"${MYSQL_PASS}" \
    --default-character-set=utf8mb4 --single-transaction --routines --triggers \
    "${DB}" | gzip > "${FILE}"

echo "[$(date '+%F %T')] 备份完成：${FILE}（$(du -h "${FILE}" | cut -f1)）"

find "${BACKUP_DIR}" -name "${DB}_*.sql.gz" -mtime +"${KEEP_DAYS}" -delete
echo "[$(date '+%F %T')] 已清理 ${KEEP_DAYS} 天前的备份"
