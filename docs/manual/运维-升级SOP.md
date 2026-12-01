# 运维-升级SOP

> 当前版本：**v1.0（2026-12-01）**，适用对象：运维执行人。
> 定位：**已经跑起来的一企一栈怎么改**——发版、增量 SQL、灰度批次、回滚。首次买资源与整栈开通见 [`运维-部署SOP.md`](运维-部署SOP.md)（§2 选购、§3 开通、§6.3 备份与恢复、§6.4 日常巡查）。
> 两份文档的分工：部署 SOP 讲"一次性做成"，本文讲"反复改动"。凡是改动生产栈的动作，先看本文，再按文中指向回查部署 SOP 的对应小节。

---

## 0. 先认清当前的版本手段（读到这段再动手）

现状如实记录，避免照着不存在的自动化操作：

| 项 | 现状 | 因此怎么做 |
|---|---|---|
| git tag | **仓库当前没有任何 tag** | 发版前先补打（§1.1），一次性把历史主干标为基线，否则"哪台跑哪个版本"无从对齐 |
| `/version` 接口、`schema_version` 表 | **代码里都没有**（部署 SOP §6.4 的"版本对账"依赖它们，标注为待落地） | 现阶段版本识别只靠三条：台账记录的 tag/commit、`ls -l /opt/bonded/backend/ruoyi-admin.jar` 的 mtime、`.bak.<日期>` 旧包文件名 |
| `deploy/remote-deploy.sh` | **仓库里没有这个脚本**（部署 SOP §6.2 原写了它） | 本文 §3 的命令就是它该做的事；要么照命令手工执行，要么先把脚本落地再收口（§7 待落地项） |
| 云效 Flow 流水线 | 选型已定（制品上传模式：服务器不碰 git），**流水线定义尚未落地** | 每次发版按 §3 从开发机构建 + `deploy/deploy.sh` 推送；Flow 落地后本节改为"点流水线 + 审批卡点" |
| Flyway | 未接入 | **库结构变更是发版流程里唯一的手工例外**，必须逐企业执行并核对（§3.3） |

## 1. 升级分类：先看这一张表决定动作

| 变更类型 | 必须动的东西 | 需要停服？ | 发版前手动快照 | 增量 SQL | 回滚方式 |
|---|---|---|---|---|---|
| 纯前端（页面/文案/列宽/导出列序） | `dist/` + nginx reload | 否 | 否 | 否 | 换回上一版 `dist`（保留上一版目录） |
| 纯后端（业务逻辑/接口，不动表） | jar + `systemctl restart` | 是，约 20~40s | **是** | 否 | 换回 `.bak.jar` 重启，秒级 |
| 后端 + 新增列/新表 | jar + SQL | 是 | **是** | 是 | jar 换回即可（新列旧代码不读，无害） |
| 后端 + 改列类型/改名/删列 | jar + SQL | 是 | **是**（必须快照，光 dump 不够） | 是，且**必须拆两次发版**（§4.1） | 只能靠快照或当日 dump，RPO 到昨天 18:30 |
| 仅参数/字典/菜单（sys_config、br_customs_dict、sys_menu） | 只执行 SQL | 否 | 否 | 是 | 反向 UPDATE 语句，执行前先 `SELECT` 存原值 |
| 编排/运行时（compose `mem_limit`、logback、systemd 堆参数） | 重建容器 / 重启服务 | 是，MySQL 重启 30~60s | **是** | 否 | 配置回滚 + 再 `up -d` |

三条通用约定：

- **窗口**：改动落在收工后（18:00 之后）。一是当天申报与回执已经跑完；二是 18:30 的 `backup-db.sh` 会带着新结构做第一次 dump，此后恢复演练只要认出"发版日"这条分界线即可。
- **禁止 push 即全量**：任何发版先在 pilot 企业落地并验证一单（§5），才允许推其余企业。
- **一次发版一件事**：前端、后端、结构变更不同时上，出事时定位不到是哪一层。真必须一起上，按 §3.1 → §3.3 → §3.2 的顺序（结构先于代码）。

## 2. 发版前准备（每批一次）

```bash
# 1) 打 tag（开发机，仓库当前还没有任何 tag）
git tag -a v1.0.0 -m "首个基线版本" && git push origin v1.0.0

# 2) 变更清单（写进发版记录，三问必答）
#    改了哪张表？动了哪些参数 config_id？有没有新菜单要授权？

# 3) pilot 企业：先手动快照（控制台点，见部署 SOP §2.1），再手跑一次备份并确认两行都绿
sudo bash /opt/bonded/deploy/backup-db.sh
#    期望末尾："备份成功…" + "离机副本：已推送 oss://…"；出现"警告"就今天不发版
```

选 pilot 的口径：数据量中等、负责人配合、**当周不在核销/申报高峰**的企业。不要选最大的（出事代价高），也不要选刚开通没数据的（验证不出问题）。

## 3. 标准执行步骤

### 3.1 前端

```bash
# 开发机
cd ruoyi-frontend && npm run build:prod        # 会先跑 sync:manual 同步操作手册 md+截图
rsync -az --delete dist/ <user>@<EIP>:/opt/bonded/dist/
# 服务器
nginx -t -q && sudo systemctl reload nginx     # reload 不是 restart，restart 会断连接
```

nginx 已对 HTML 设 `no-cache`、静态资源 7 天 + Vite 带 hash 文件名（[`deploy/nginx-bonded.conf`](../../deploy/nginx-bonded.conf) 第 22-30 行），所以**用户不需要 Ctrl+F5**；真出现样式错乱先清 `/opt/bonded/dist` 残留旧 hash 文件（`rsync --delete` 已经处理，手工 scp 才会留）。

### 3.2 后端

制品模式是"上传"不是"拉代码"（部署 SOP §3.0）：**目标形态**是 Flow 按 tag 构建 → 服务器从 OSS `br-release/releases/{tag}/` 取 `ruoyi-admin.jar`；**Flow 未落地期间**按下述开发机构建 + 推送。两条路都不让服务器碰 git。

```bash
# 开发机：用 JDK 17+ 打包（编译目标 Java 17，产物 class version 61；机器上默认 java 可能是 JDK 8，会直接打不出包）
cd ruoyi-backend && mvn -DskipTests package -pl ruoyi-admin -am
scp -q ruoyi-admin/target/ruoyi-admin.jar <user>@<EIP>:/opt/bonded/backend/ruoyi-admin.jar
# 服务器：留旧包 → 重启 → 健康检查
cd /opt/bonded/backend && cp ruoyi-admin.jar ruoyi-admin.jar.bak.$(date +%Y%m%d)
sudo systemctl restart bonded-backend && sleep 10
curl -sf -o /dev/null http://127.0.0.1:8080/ && echo OK || sudo journalctl -u bonded-backend -n 50 --no-pager
```

堆参数在 [`deploy/bonded-backend.service`](../../deploy/bonded-backend.service) 的 `ExecStart`（`-Xmx768m`，2C4G 预算见部署 SOP §3.3）。改了 unit 要 `systemctl daemon-reload` 再 restart，否则改动不生效。
`.bak` 只保留**上一版**一份即可，`.bak.*` 攒多了是磁盘负担（发版收尾删更早的）。
前端同理：目标形态是 `dist` 制品进 OSS 按 tag 取，现状本地 `npm run build:prod` 后 rsync（§3.1）。

### 3.3 增量 SQL

顺序固定：**结构（ALTER/CREATE）→ 菜单与权限（sys_menu / role_menu）→ 参数与字典（sys_config / br_customs_dict）→ 数据修补（UPDATE）**。前一步没成，后一步的依赖就是空的。

```bash
# 上传脚本到服务器后执行（--default-character-set 必须带，否则中文注释/数据写成问号）
docker exec -i -e MYSQL_PWD='<本机root密码>' br-mysql mysql -uroot --default-character-set=utf8mb4 bonded_repair \
  < br_upgrade_<本次变更名>.sql
```

四条硬规矩：

1. **脚本自己先备份**：动到已有数据的脚本，第一行写 `CREATE TABLE br_xxx_bak_<日期> AS SELECT * FROM br_xxx;`——回滚靠它，不靠运气。
2. **幂等**：`CREATE TABLE IF NOT EXISTS`、`ALTER TABLE ... ADD COLUMN IF NOT EXISTS`（MySQL 8 不支持 `ADD COLUMN IF NOT EXISTS`，用 `information_schema` 预检查的存储过程或执行前先 `SHOW COLUMNS`），重跑不报错才算合格。
3. **参数只能增量写**：`br_init_config.sql` 是**新装种子**，升级**绝不能整表重跑**——那会把这家企业改过的单号前缀、超时阈值全部覆盖回默认值。新参数用 `INSERT IGNORE`，改默认值用带 `WHERE config_id=<固定 id> AND <原值>` 的 UPDATE。config_id 决定页面展示顺序且单号前缀连排（工单=104），新插参数要挑不冲突的 id。
4. **改菜单/权限的生效方式不一样**：菜单路由是每次进页面按 `sys_menu` + `role_menu` 现查的，刷新即可见；**权限串在登录时算好并缓存在 Redis 登录态里**，新增按钮权限或改了角色授权，不重新登录仍按旧权限判（表现为"菜单看得见、点进去 403"）。所以发版收尾给企业操作岗说一句"退出重登"，不要替他们清 Redis key。新菜单还要确认已插 `role_menu` 授权给对应角色，否则企业侧根本看不到。

执行完当场核对：`SHOW COLUMNS FROM <改过的表>`、`SELECT COUNT(*) FROM sys_menu WHERE menu_name='<新菜单>'`、`SELECT config_value FROM sys_config WHERE config_id=<新参数>`。核对结果写进发版记录，别只写"已执行"。

### 3.4 编排与运行时配置

改 `docker-compose.prod.yml`（端口、`command` 参数、`mem_limit`）要让容器重建才生效：

```bash
cd /opt/bonded && docker compose -f docker-compose.prod.yml up -d      # 配置变更 compose 会自动重建该服务
docker ps --filter name=br-                                            # 等两个容器回到 healthy
```

**MySQL 容器重建 = 数据库断 30~60 秒**，客户端采集会在这段重试（客户端侧表现为一条超时，下一轮自动补上），所以同样只放在收工后。改完确认 `docker inspect` 里参数已生效，别只看容器起没起。

## 4. 两个容易踩的结构性问题

### 4.1 破坏性结构变更要拆两次发版

回滚 jar 不会回滚库。所以列改名、列类型变更、删列这类动作，一次发版做完等于把回滚路径堵死。正确拆法：

| 发版 | 后端代码 | 库 |
|---|---|---|
| 第 1 次 | 同时兼容新旧列（读旧写新，或双读） | 只**加**新列，不动旧列 |
| 观察 1~3 天，确认不回滚 | —— | —— |
| 第 2 次 | 只依赖新列 | **删/改**旧列 |

中间任何时候回滚都只是换 jar，库始终是兼容的。加索引、加表不需要这么麻烦（旧代码不读新表）。

### 4.2 全企业一致性

一企一栈意味着"N 家企业 = N 次执行"，最容易出的事故不是升级失败，而是**只升级了一半**：某家漏跑 SQL，界面能进、提交报错。约束两条：

- 台账（部署 SOP §6.1）每家一行的"系统版本（git tag）+ 最近升级日期"必须当次回填，发版收尾逐家核对一遍，缺一家不算发版完成。
- 分批时同一批内跑完再点下一批；中途停批要把已升/未升两家清单写进发版记录，别让下一个人靠猜。

## 5. 灰度与批次

1. **pilot**：§3 全套走完 → 当天按部署 SOP §4.3 做**全链路一单**（录测试物料 → 备案申报 → 客户端采集 00→10→20 → 公服回执 22 → 再走一张入库/工单/发料）。只验前端能打开不算验证。
2. **第 2 批**：2~3 家，含一家数据量最大的。观察一个完整工作日（含 18:30 备份成功）。
3. **其余滚动**：每家执行 §3，异常即停批并按 §6 回滚该家，不影响其他家（一企一栈的好处）。
4. 不放行出方向 443（装不了云效 Agent）的企业：开发机执行 [`deploy/deploy.sh`](../../deploy/deploy.sh) `<user@server> [frontend|backend]` 人工推包，台账"部署接入方式"记 `manual-deploy.sh`。

## 6. 回滚

| 层级 | 动作 | 耗时 | 前置条件 |
|---|---|---|---|
| 后端 | `cp ruoyi-admin.jar.bak.<日期> ruoyi-admin.jar && systemctl restart bonded-backend` | 20s | 旧包还在（§3.2 已 cp） |
| 前端 | 换回上一版 `dist` 目录 | 10s | 发版前先 `cp -a dist dist.bak.<日期>`（rsync --delete 会覆盖，不留就没了） |
| 参数/字典 | 用发版前 `SELECT` 存下的原值反向 UPDATE | 5s | 发版记录里有原值 |
| 增量 SQL（有 bak 表） | `RENAME TABLE` 或从 bak 表回填 | 分钟级 | 脚本第 1 行的 bak 在 |
| 增量 SQL（无 bak） | `bash /opt/bonded/deploy/restore-db.sh <最新 dump> --prod` | 分钟级，**RPO 到昨天 18:30** | 会丢掉发版后当天录入的数据，动手前必须跟企业确认，并先跑一次校验模式看行数 |
| 整栈（compose/系统级坏了） | 回滚到发版前手动快照 | 十分钟级 | §2 那次快照没省 |

最后一行是"发版前必须打快照"的原因：它是唯一不依赖脚本正确性的兜底。

## 7. 待落地改进

按性价比排序，都做了发版才谈得上自动化：

1. **给仓库补 git tag**（§1 已要求）——没有 tag，一切版本核对都是空话。
2. **`/version` 接口 + `schema_version` 表**：一个匿名 GET 返回 `{tag, schema_version, builtAt}`，建库/跑增量 SQL 时写一行 `schema_version`。台账"版本一致性巡检"和 §5 停批判断都靠它，也是部署 SOP §6.4 那条的前置。
3. **`deploy/remote-deploy.sh`**：把 §3 的命令固化（拉制品 → 留 bak → 重启 → 健康检查 → 回写台账），一企一栈下这是消除"漏一家"的唯一可靠手段。
4. **Flyway**：`db/migration/V*.sql` 随 jar 启动执行，把 §3.3 的手工例外消掉，同时解决"库里跑过哪些脚本无记录"。落地前 §4.1 的拆两次发版规矩不变。
5. **云效 Flow 定义文件入库**：目前只有选型结论，流水线本身不在仓库，换人接手会不知道从哪构建。

---

## 维护记录

| 日期 | 内容 |
|---|---|
| 2026-12-01 | v1.0 从部署 SOP §6.2 拆出并扩写为独立发版手册：升级分类矩阵、发版前准备（tag/快照/备份确认/pilot 选择）、前后端与增量 SQL 的可复制命令、破坏性结构变更拆两次发版、灰度批次、六档回滚对照、待落地五项。**如实标注当前不存在的东西**：仓库无 git tag、无 `/version` 与 `schema_version`、`remote-deploy.sh` 未落地、Flyway 未接入、Flow 流水线定义未入库 |
