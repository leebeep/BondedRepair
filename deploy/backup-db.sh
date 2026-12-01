#!/usr/bin/env bash
# 数据库备份（在云服务器上执行）：每日全量 mysqldump | gzip，保留 7 份
# 计划任务（crontab -e）：30 18 * * * /opt/bonded/deploy/backup-db.sh >> /data/backup/backup.log 2>&1
#   收工后跑，把当天申报与回执一起带上；低写入系统每日一次足够，加频率只会成倍复制同一份数据
# 注意：备份目录与数据库在同一块系统盘，本脚本只是"盘内副本"。
#   离机副本靠 ECS 快照（§2.1）+ 每周把 /data/backup 最新一份下载到运维机（§6.3）
set -euo pipefail

BACKUP_DIR=/data/backup
KEEP_DAYS=7
CONTAINER=br-mysql
MYSQL_USER=root
MYSQL_PASS=br_root_2026          # 生产环境修改后同步修改此处
DB=bonded_repair
MIN_SIZE_KB=8                    # 绝对下限，只拦"空 gz"；真正的截断靠下面的相对阈值

# 只排"运行日志"与可重建物。以下看似日志但属业务凭据，绝不排除：
#   br_declare_log（uuid/result_status/receipt_history 回执链，海关对账唯一凭据）
#   epd101_data/pto2_data/rrd2_data/mso2_data/sdo2_data（申报记录本体）
#   sys_config（含加签 RSA 私钥）、br_customs_dict（关务字典）
IGNORE_TABLES=(sys_oper_log sys_logininfor sys_job_log gen_table gen_table_column)

mkdir -p "${BACKUP_DIR}"
STAMP=$(date +%Y%m%d_%H%M%S)
FILE="${BACKUP_DIR}/${DB}_${STAMP}.sql.gz"
TMP="${FILE}.part"

cleanup() { rm -f "${TMP}"; echo "[$(date '+%F %T')] 备份失败，已清理临时文件（生产库未被改动）"; }
trap cleanup ERR

# ---- 守卫 1：剩余空间。写满盘会让 MySQL 直接中断申报链路，比页面打不开麻烦得多 ----
DB_SIZE_MB=$(docker exec -e MYSQL_PWD="${MYSQL_PASS}" "${CONTAINER}" mysql -u"${MYSQL_USER}" -N -s -e \
  "SELECT COALESCE(CEIL(SUM(data_length+index_length)/1024/1024),0) FROM information_schema.tables WHERE table_schema='${DB}';" 2>/dev/null || echo 0)
NEED_KB=$(( (DB_SIZE_MB + 1) * 1024 * 2 ))
FREE_KB=$(df -Pk "${BACKUP_DIR}" | awk 'NR==2 {print $4}')
if (( FREE_KB < NEED_KB )); then
  echo "[$(date '+%F %T')] 剩余空间不足：${FREE_KB}KB < 预估需要 ${NEED_KB}KB（库约 ${DB_SIZE_MB}MB）——先清理再备份" >&2
  exit 1
fi

# ---- 导出 ----
IGNORE_ARGS=()
for t in "${IGNORE_TABLES[@]}"; do IGNORE_ARGS+=(--ignore-table="${DB}.${t}"); done

docker exec -e MYSQL_PWD="${MYSQL_PASS}" "${CONTAINER}" mysqldump -u"${MYSQL_USER}" \
    --default-character-set=utf8mb4 --single-transaction --routines --triggers \
    --no-tablespaces "${IGNORE_ARGS[@]}" \
    "${DB}" | gzip > "${TMP}"

# ---- 守卫 2：产物自证。gzip 能打开、dump 自己写了收尾行、体积合理，三条全过才算成功 ----
gzip -t "${TMP}"
# 先让 tail 读完整个流再判断：直接 grep -q 会提前关管道，pipefail 下 SIGPIPE 会把好备份误判成失败
LAST_LINES=$(gunzip -c "${TMP}" | tail -n 5)
echo "${LAST_LINES}" | grep -q "Dump completed"
SIZE_KB=$(du -k "${TMP}" | cut -f1)
# 基准取"上一次成功备份"，不能取 InnoDB 物理占用：data_length 含空页与索引碎片，
# 2MB 物理可能只导出 24KB 逻辑内容，按物理量算会让小库天天误报
LAST_GOOD=$(ls -1t "${BACKUP_DIR}/${DB}_"*.sql.gz 2>/dev/null | head -1 || true)
EXPECT_MIN_KB=${MIN_SIZE_KB}
if [[ -n "${LAST_GOOD}" ]]; then
  EXPECT_MIN_KB=$(( $(du -k "${LAST_GOOD}" | cut -f1) / 2 ))
  (( EXPECT_MIN_KB < MIN_SIZE_KB )) && EXPECT_MIN_KB=${MIN_SIZE_KB}
fi
if (( SIZE_KB < EXPECT_MIN_KB )); then
  # 只告警不拒收：真正的截断由上面的 "Dump completed" 尾行判定把关。
  # 拒收会让"数据被清空/大幅归档"这种合法变小变成天天没备份，反而更危险
  echo "[$(date '+%F %T')] 警告：产物 ${SIZE_KB}KB 不足上次成功备份的一半（${EXPECT_MIN_KB}KB），请人工确认是删数据还是导出异常" >&2
fi

mv "${TMP}" "${FILE}"
find "${BACKUP_DIR}" -name "${DB}_*.sql.gz" -mtime +"${KEEP_DAYS}" -delete

echo "[$(date '+%F %T')] 备份成功：${FILE}（${SIZE_KB}KB，库约 ${DB_SIZE_MB}MB，已排除 ${#IGNORE_TABLES[@]} 张运行日志表；该盘剩余 $((FREE_KB / 1024))MB）"
echo "[$(date '+%F %T')] 提醒：本文件仍在服务器盘上，按 §6.3 需每周下载一份到运维机"
