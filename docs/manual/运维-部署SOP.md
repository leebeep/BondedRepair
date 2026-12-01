# 运维-部署SOP

> 当前版本：**v1.6（2026-12-01）**，适用对象：运维执行人。
> 面向多企业交付的部署与代运维总纲：一企业一套云上整栈（**服务器由各家企业自购提供**，到期/续费责任归企业，运维只提醒不垫付），海关客户端部署在**企业自己的电脑**上经加密隧道连云上数据库采集。
> 本文档是**长期维护的活文档**：架构调整、开通经验、运维复盘后及时更新，文末维护记录。
> 单机部署的命令细节、云资源选购参数已一并收在本文（§2、§3），不再有独立部署指南。
> 配套文档：`../海关客户端联调与运维手册.md`（客户端链路与故障排障）、`../archive/业务说明.md`（业务口径）、`../archive/开发环境搭建.md`（本地开发环境）。

---

## 1. 部署模型（一企一栈）

```
云服务器（每企业一台 ECS/BCC，2核4G 起）
  Nginx(80/443) ──► 前端静态文件 + 反代 127.0.0.1:8080（jar, systemd）
  MySQL（仅对 WireGuard 网段/本机监听） + Redis(127.0.0.1, Docker)
        ▲
        │ WireGuard 加密隧道（客户端机主动外连，密钥认证，不依赖固定出口 IP）
        │
企业台式机/笔记本（ERP联网客户端 erp-sign-client + RocketMQ 装在这）
  客户端 ──隧道──► 云上 MySQL 镜像表：采集报文 → 加签上传公服 → 回执写回镜像表
```

**为什么一企一栈而不是共库多租户**：海关备案数据天然按企业隔离（企业编号/公服密钥每家不同）；故障爆炸半径=1 家；可按企业节奏升级；2C4G 单机成本低。10 家以内人工代运维完全可承受。

**为什么客户端在企业电脑上**：公服加签上传依赖企业侧证书与网络环境；采集机即企业办公机，无需额外租硬件。代价与应对见 §8。

**运行时版本**：后端编译目标 Java 17（`ruoyi-backend/pom.xml` `java.version`），运行 JDK 17+（现场以 JDK 21 验证通过）；MySQL 8.0、Redis 7 走容器；前端 Vite 构建产物由 Nginx 静态托管。

## 2. 云资源选购参数（阿里云为例）

腾讯云 CVM 对应关系见 §2.7。**每企业一台，参数完全相同**，只有地域/可用区随企业就近选。

### 2.1 ECS 主参数

| 项 | 选购值 | 理由 |
|---|---|---|
| 计费方式 | **包年包月，时长 ≥ 3 个月** | 短于 3 个月拿不到备案服务号，域名无法 ICP 备案 |
| 地域 | 华东1（杭州）/ 华东2（上海），或贴近企业主管关区 | 关务数据留境内；同地域内网延迟低 |
| 可用区 | 随实例就近选（下单时一次定，**创建后不可改**） | 单盘部署，不再有"数据盘须与实例同可用区"的约束 |
| 实例规格族 | **通用算力型 u1**（预算紧选经济型 e） | 持续性能，不受突发实例 CPU 积分限制；**不要用 t5/t6 跑生产** |
| 规格 | 试点/≤10 用户：**2 vCPU / 4 GiB**；正式交付或多企业建议 **4 vCPU / 8 GiB** | jar（堆 768m）+ MySQL 8（`mem_limit 1280m`）+ Redis（384m）+ Nginx 同机，4G 能跑但只剩约 0.9G 余量，参数按 §3.3 预算表写死 |
| 镜像 | **Alibaba Cloud Linux 3（64位）**，或 Ubuntu 22.04 | 兼容 §3.2 的 get.docker.com 脚本；避免已停止维护的 CentOS 7 |
| 登录凭证 | **密钥对**（禁密码登录） | 22 端口暴露公网，密码登录必被爆破 |
| 系统盘 | ESSD Entry / PL0 **60 GiB**（本方案唯一一块盘） | 系统 + jar + dist + MySQL/Redis 数据 + 备份 + 日志全落这块盘，容量账见 §2.2 |
| 数据盘 | **不买** | 见 §2.2：单盘方案的三条代价与对应兜底 |
| 公网 | 分配公网 IPv4，**建议改用 EIP** | EIP 可与实例解绑，换机/降配不用改域名解析 |
| 带宽 | **按使用流量计费，峰值 100 Mbps**（怕超支选固定 5 Mbps） | 后台系统、前端已带 `.gz` 预压缩，日常流量极小 |
| 安全组 | 见 §3.1 | — |
| 自动快照策略 | 开启，每日 1 次、**保留 30 天**（原 7 天） | 单盘方案下快照是唯一"离开当前文件系统"的副本，7 天太短；增量存储，60G 盘实际已用 20G 上下，约 3~5 元/月/台 |
| 手动快照 | **发版、改库结构、Windows 客户端大版本前先打一份** | 自动快照只有日常点，出事时想回到"改动前"只能靠手动的；注意手动快照**不会自动删除**，确认无用后要及时清 |

### 2.2 存储布局（单系统盘 + 快照，不买数据盘）

定案：**一台 ECS 只买系统盘一块**，`/data` 是它上面的普通目录、不是挂载点。数据盘原本提供的三个能力——可卸载、重装不清空、单独扩容——由**快照 + 每日 dump** 顶替，省下一块盘的月费。

代价要认账，三条各配一条兜底，缺任一条就等于没做：

| 代价 | 兜底 |
|---|---|
| 重装系统 / 释放实例 = 库和备份一起消失 | 快照保留 30 天（§2.1）+ 每日 dump 推本企业 OSS（§3.9、§6.3 第 3 层）+ 季度演练时归档一份到运维机 |
| 备份与数据库同盘，dump 写满盘会让审核通过的单据写不进镜像表 | `backup-db.sh` 导出前先比库大小与剩余空间，不够直接退出不写半份 |
| 日志与业务抢同一块盘 | 容器 json-file 50m×3、logback `totalSizeCap=1G`、journald `SystemMaxUse=1G` 三处封顶（§3.2、§3.5） |

`/data` 上放四类东西。compose 用 bind mount 指到这里，所以搬家/迁移时整目录拷走即可，不用去 `/var/lib/docker/volumes` 里翻：

| 内容 | 路径 | 说明 |
|---|---|---|
| MySQL 数据目录 | `/data/mysql` | 唯一真正的业务数据 |
| Redis AOF | `/data/redis` | 会话/验证码缓存，丢了自愈，不是业务数据源 |
| 数据库备份 | `/data/backup` | 每日 dump，与数据同盘（见上面的代价表） |
| 后端上传目录 | `/data/uploadPath` | 当前业务无附件上传（表里无附件字段、前端仅头像），留目录占位 |

容量账（60 GiB 一块盘装下全栈）：

| 项 | 占用 |
|---|---|
| 操作系统 + Docker | 12~15 GB |
| jar + `dist/` | 1~2 GB |
| MySQL 数据 | 空库约 300 MB，一企一年业务 1~2 GB（物料与五类单证都是行级小表） |
| MySQL binlog | compose 已设 7 天过期，约 0.5 GB（原 30 天约 1~2 GB） |
| Redis AOF | 几百 MB 封顶 |
| 备份 | 每日 1 份 × 保留 7 天 ≈ 1~2 GB |
| 日志（三处封顶后） | ≤ 4.5 GB 硬上限 |

合计首年 20~30 GB，60 GB 有一倍余量，够跑两年以上。**没有不可预测项了**——原先的"企业上传报关附件"经核实在本系统不存在，附件类数据不进磁盘。

下单时只选系统盘，`/data` 由 §3.2 的 `mkdir -p` 建出来即可，**不用分区、不用格式化、不用写 fstab**。快照服务需在控制台先开通（开通不收费，创建快照才计费）。

> 日后若某企业坚持要独立数据盘：按「ESSD PL1 + 不随实例释放 + 与实例同可用区」补买，`mkfs.ext4 /dev/vdb` 后挂到 `/data`。注意**先把 `/data` 下的四个子目录建好再挂盘**——挂上盘会瞬间遮住原目录，届时 `up` 起来的 MySQL 看到的是空盘而不是你的数据。挂完把 §2.1 的自动快照策略同时绑到两块盘。

### 2.3 先买 60G、后面在线扩系统盘

支持，**在线扩、不停机**：控制台「云盘 → 扩容」→ 系统里扩分区 → 扩文件系统 → `df -h /` 确认。系统盘带分区，比原来的整盘数据盘多一步：

```bash
sudo findmnt -T / -o FSTYPE           # 先确认文件系统：ext4 用 resize2fs，xfs 用 xfs_growfs
sudo growpart /dev/vda 1              # 分区号以 lsblk 为准（Alibaba Cloud Linux 常见 vda1/vda2）
sudo resize2fs /dev/vda1              # xfs 则：sudo xfs_growfs /
df -h /
```

限制：**只能扩不能缩**（买大了退不回）；**云盘类型（PL0/PL1/PL2）创建后不可更改**；包年包月盘扩容走实例"升级配置"补差价；`growpart` 前先打一份手动快照（§2.1），扩错分区没有第二次机会。

触发阈值：**`df -h /` 超 75% 就扩**。单盘方案下这条比原来更要紧——MySQL 和备份挤同一块盘，写满盘不只是页面打不开，而是审核通过的单据写不进镜像表、当日申报当场中断。

### 2.4 数据库 / Redis：自建 or 云产品

| 方案 | 配置 | 适用 |
|---|---|---|
| **A（默认）** | ECS 上 `docker-compose.prod.yml` 起 MySQL 8.0 + Redis 7，零额外成本 | 一企一栈、单企业几十用户、QPS 极低；`backup-db.sh`（每日全量 + 三重自证）+ 快照 30 天 + 本企业 OSS 离机副本已够，这也是不买 RDS 的前提 |
| B | RDS MySQL 8.0 **基础版 2C4G + 100G**（倚天规格 `mysql.n2e.medium.1`）；Redis 社区版/Tair 标准版 1G | 客户把"自动备份 + 按时间点恢复"写成验收条款时。首年活动价约 **228 元/年/家（≈19 元/月）**，续费回常规档，下单页为准 |

选 B 时：§5 的客户端专用受限账号同样建在 RDS 上；连接串走 VPC 内网地址，**不要开 RDS 公网访问**；WireGuard 仍保留给企业客户端机，但**要把 WG 隧道网段加进 RDS 白名单**，否则客户端机连不上；§3.4 的 `docker exec -i br-mysql mysql ...` 换成 `mysql -h<RDS内网地址> -u<账号> -p ...`，`backup-db.sh`/`restore-db.sh` 同理改用直连（不再经 `docker exec`）。

买 RDS 后要顺手做的两件事：**把备份保留天数从默认 7 天改成 30 天以上**（最长 730 天，云盘实例免费备份额度 = 存储空间 × 200%，超出约 0.00025 元/GB/小时，本项目量级基本碰不到）；另外**基础系列是单节点、无主备**，它买的是"数据不丢 + 按时间点恢复"，不等于"服务不停"，客户要求容灾得起高可用系列。

### 2.5 下单前必须确认的两点

1. **首期交付几家企业**：成本按台数线性叠加。域名可只买一个主域 + 每企业一个子域名（`a.xxx.com`），但**免费 DV 单域名证书是一张管一个域名**，多企业建议直接签泛域名证书。
2. **企业客户端机出口网络**：家宽动态 IP → WireGuard 密钥认证已覆盖（默认走这条）。若某企业有固定公网 IP 且不愿装 WG，可改为安全组按 IP 白名单放行 3307——但这会把数据库端口暴露到公网路径，非必要不开，开则必须限源 IP + 专用受限账号。

### 2.6 周边产品

| 产品 | 选购 | 说明 |
|---|---|---|
| 域名 | 1 个 `.com`/`.cn`（约 60~80 元/年） | 域名持有者须 = 备案主体，否则备案被驳回 |
| ICP 备案 | 阿里云「备案服务」，免费 | 约 2~3 周，**开通排期要预留**；需包月 ≥3 个月的 ECS 出备案服务号 |
| SSL 证书 | 数字证书管理服务**免费 DV 证书** | 单域名版 3 个月一续，多域名用泛域名；或 Let's Encrypt 自动续 |
| VPC / 交换机 | 免费，多企业共用一个 VPC | 每企业 WG 网段分开（10.66.1.0/24、10.66.2.0/24…）避免重叠 |
| 云安全中心 | 免费版 | 开基线检查 + 登录异常告警 |
| OSS | **每企业各自购买**，标准-本地冗余 40G 起（约 6 元/月），**地域必须与本企业 ECS 一致** | 与"附件"无关（本系统无附件上传）。唯一用途是 §6.3 的离机副本：`backup-db.sh` 产物每日推一份到本企业私有 bucket（内网 Endpoint 免流量）。40G 已是最小规格地板价，单家 dump 量（近 30 天约 3~6G）用不满，不必扩包；各家买各家的，总成本和共用一个大包摊到每家基本一样，多付的是采购动作不是钱 |
| CDN | 不买 | 单企业后台，页面本身很小 |
| WAF | 暂不买 | 多企业统一对外入口或有等保/护网要求时再上；现阶段靠安全组 + HTTPS + 登录失败锁定 |
| SLB | 不买 | 一企一栈用不上 |

### 2.7 腾讯云对应

ECS→CVM（标准型 S5/共享型），Alibaba Cloud Linux→腾讯云 Linux OpenImage，块存储 CBS（ESSD PL1→SSD 云盘），RDS→云数据库 MySQL，Redis→云数据库 Redis，OSS→COS，备案/证书入口同为控制台「备案」「SSL 证书」。`get.docker.com` 脚本换 `--mirror Tencentyun`。

## 3. 云上整栈开通（每企业相同，一次性）

命令按序执行即可；**每企业差异只在密码、客户端接入凭据、数据库账号、参数页、OSS bucket 五处在 §3.9/§4/§5 处理**。

### 3.0 制品来源与代码交付方式（先读）

**服务器上不 git clone/pull，不存源码、不存仓库凭证。** 代码交付一律走"制品上传"模式：

| 制品 | 来源 | 落位 |
|---|---|---|
| `ruoyi-admin.jar` | 云效 Flow 按 tag 构建（或开发机 `mvn -DskipTests package -pl ruoyi-admin -am`）→ OSS `br-release/releases/{tag}/` | `/opt/bonded/backend/` |
| 前端 `dist/` | Flow 构建 `npm run build:prod`（或开发机执行）→ 同上 | `/opt/bonded/dist/` |
| `sql/`、`deploy/` 脚本 | 开通阶段一次性 scp（仅初始化用，日常发版不再传） | `/opt/bonded/sql`、`/opt/bonded/deploy` |

发版动作统一走 §6.2；跨云（腾讯云等）机器同样适用——部署只依赖 SSH/云效 Agent + 标准 Linux，不依赖厂商私有 API。

### 3.1 安全组 / 防火墙（先做）

| 端口 | 开放范围 | 用途 |
|---|---|---|
| 22 | 运维办公网 IP | SSH |
| 80 / 443 | 0.0.0.0/0 | HTTP/HTTPS 业务入口 |
| UDP 51820 | 0.0.0.0/0（认证靠密钥） | WireGuard |
| 3307 / 6380 / 8080 | **禁止对公网开放** | MySQL、Redis、后端，仅 127.0.0.1 / WG 网段 |

- 阿里云：ECS 控制台 → 安全组 → 配置规则；腾讯云：CVM 控制台 → 安全组
- 系统防火墙（firewalld/ufw）同步放行 80/443 与 UDP 51820
- 走云效 Flow 主机部署的机器：仅需**出方向 443**（Agent 连云效），不开任何入方向端口；不放行的企业回退 §6.2 人工 `deploy.sh` 通道

### 3.2 目录与 Docker

```bash
mkdir -p /opt/bonded /data/mysql /data/redis /data/uploadPath /data/backup /opt/bonded/{backend/config,dist,sql,deploy}
# 阿里云用阿里镜像源，腾讯云服务器用腾讯镜像源（二选一）
curl -fsSL https://get.docker.com | bash -s docker --mirror Aliyun
systemctl enable --now docker

# journald 封顶：单盘方案下 /var/log/journal 与业务抢空间，默认上限可达盘的一半
sed -i 's/^#\?SystemMaxUse=.*/SystemMaxUse=1G/' /etc/systemd/journald.conf
systemd-tmpfiles --create >/dev/null 2>&1 || true
systemctl restart systemd-journald && journalctl --vacuum-size=1G
```

> 容器日志（MySQL/Redis 的 stdout/stderr）不用另配：`docker-compose.prod.yml` 已用 `x-logging` 限到 50m×3。logback 应用日志的 1G 上限打在 jar 内的 `logback.xml`，随发版生效，不在服务器上改。

### 3.3 启动 MySQL / Redis

上传 [`deploy/docker-compose.prod.yml`](../../deploy/docker-compose.prod.yml) 到 `/opt/bonded/`。与开发版差异：**端口只绑回环**，不对公网暴露；**数据目录 bind mount 到 `/data`**（§2.2 单盘方案，路径固定便于整目录迁移）；**容器日志 `x-logging` 限 50m×3**，不加会无声涨满系统盘；**2C4G 的内存参数已内置**，不用手改。上生产前只剩**密码一处**要改（§7 密码策略，`MYSQL_ROOT_PASSWORD` / `MYSQL_PASSWORD` / redis `requirepass` 三个地方一起改）。

内存预算（`mem_limit` 与 `-Xmx` 都按这张表定，改任何一格要重算）：

| 进程 | 上限 | 来源 |
|---|---|---|
| 后端 jar | 堆 768m（+ Metaspace 实际约 200m）≈ 1.1G | `bonded-backend.service`，见 §3.5 |
| MySQL | `mem_limit 1280m`，`innodb-buffer-pool-size=512M`、`performance-schema=OFF`、`max-connections=200`（Druid `maxActive=20`，500 会与 mem_limit 打架） | compose `command` |
| Redis | `mem_limit 384m`，`maxmemory 256mb` + `volatile-lru`（**不用 allkeys-lru**：登录 token 也在 Redis，被淘汰会把在线用户踢下线） | compose `command` |
| 系统 + nginx | ≈ 0.4G | — |
| 余量 | ≈ 0.9G 给页缓存与峰值 | — |

`mem_limit` 是被杀而非降速，所以宁可留足余量；真出现容器 OOM 或被企业要求提量，直接升 4C8G，不要靠调小 buffer pool 挤。

```bash
cd /opt/bonded && docker compose -f docker-compose.prod.yml up -d
docker ps --filter name=br-        # 等两个容器 healthy
```

> 客户端接入方式定下来之后（§5，SSH 隧道 or 公网直连仍在选），若需要额外监听地址，**只能追加一条 `ports` 映射，不要替换 `127.0.0.1:3307`**——后端 JDBC 走的就是这条回环地址（§3.5），替换掉等于当场把后端和库之间的链路切断。

### 3.4 初始化数据库

两处脚本都要上传，且相对路径要和下面命令对得上：仓库根 `sql/`（11 个 `br_*.sql`）→ `/opt/bonded/sql/`，`ruoyi-backend/sql/`（`ry_20261117.sql`、`quartz.sql`）→ `/opt/bonded/ruoyi-backend/sql/`。执行顺序不可调换，`br_init_config.sql` 必须在菜单脚本之后：

```bash
cd /opt/bonded
M="docker exec -i br-mysql mysql -uroot -p<ROOT密码> --default-character-set=utf8mb4"
# ry_20261117.sql 首行没有 USE/CREATE DATABASE，必须显式带库名，否则 ERROR 1046 No database selected
$M bonded_repair < ruoyi-backend/sql/ry_20261117.sql
$M bonded_repair < ruoyi-backend/sql/quartz.sql
for f in br_schema.sql br_m1_menu.sql br_m2_menu.sql br_m3_menu.sql br_m4_workorder.sql \
         br_init_config.sql br_init_org.sql br_m5_import_menu.sql br_m6_export_menu.sql; do
  $M bonded_repair < sql/$f
done
# 存量库（早于 2026-11-29）另补：sql/br_upgrade_ent_admin_role.sql
```

> `br_init_config.sql` 末行会把 `sys_config.config_value` 加宽到 varchar(4000)，RSA 私钥才存得进参数页。

### 3.5 后端（systemd 常驻）

```bash
# 构建在 Flow/开发机完成（§3.0），服务器不构建源码
# jar 从 OSS releases/{tag}/ 拉取或由 deploy.sh 推送到 /opt/bonded/backend/ruoyi-admin.jar
```

**不改 jar，用外置配置覆盖**（`WorkingDirectory=/opt/bonded/backend`，Spring Boot 自动优先读 `./config/`）：

```bash
# /opt/bonded/backend/config/application-druid.yml —— 只放需要覆盖的段
spring:
  datasource:
    druid:
      master:
        url: jdbc:mysql://127.0.0.1:3307/bonded_repair?useUnicode=true&characterEncoding=utf8&zeroDateTimeBehavior=convertToNull&useSSL=false&allowPublicKeyRetrieval=true&serverTimezone=GMT%2B8
        username: root
        password: <该企业强密码>

# /opt/bonded/backend/config/application.yml —— 覆盖上传目录与 Redis（ruoyi.profile 默认为开发机 D:/ruoyi/uploadPath，必须改）
ruoyi:
  profile: /data/uploadPath
spring:
  data:
    redis:
      host: localhost
      port: 6380
      password: <该企业强密码>
```

```bash
cp deploy/bonded-backend.service /etc/systemd/system/
systemctl daemon-reload && systemctl enable --now bonded-backend
systemctl status bonded-backend      # 或 journalctl -u bonded-backend -f
curl -s -o /dev/null -w '%{http_code}\n' http://127.0.0.1:8080/   # 200 即启动成功
```

> 服务单元已固定 `-Xms384m -Xmx768m -XX:MaxMetaspaceSize=512m -Duser.timezone=Asia/Shanghai`（预算见 §3.3）；2C4G 机器不要随意调高堆大小，会挤掉 MySQL 的内存，先升规格再调堆。

### 3.6 前端 + Nginx

```bash
# 构建在 Flow/开发机完成（§3.0），以下命令在开发机执行
cd ruoyi-frontend && npm install --registry=https://registry.npmmirror.com && npm run build:prod
# dist/ 上传到 /opt/bonded/dist/（产物已带 .gz，nginx gzip_static 直接复用）
cp deploy/nginx-bonded.conf /etc/nginx/conf.d/bonded.conf
nginx -t && systemctl reload nginx
```

访问 `http://服务器公网IP` 即登录页。站点要点（配置内已就位）：`client_max_body_size 50m`、SPA `try_files ... /index.html`、`location /prod-api/` 反代 `127.0.0.1:8080/`。

### 3.7 HTTPS

证书放 `/etc/nginx/cert/`，把 [`nginx-bonded.conf`](../../deploy/nginx-bonded.conf) 末尾注释的 443 段取消注释、填入 `ssl_certificate`/`ssl_certificate_key` 与真实 `server_name`，`nginx -t && systemctl reload nginx`。**域名未完成 ICP 备案前，80/443 会被云厂商拦截**，先用 IP 交付验收、备案下来再切。

### 3.8 WireGuard

云服务器为服务端（UDP 51820），每企业客户端机一对密钥，配置见 §5。装完记得把 WG 服务端 IP（如 `10.66.0.1`）回填到 §3.3 的 MySQL 监听地址，并创建 §5 的受限账号，然后按 §6.1 台账登记。

### 3.9 备份脚本与离机副本

栈起来后就装备份，不要等交付完再补——空栈期出事同样算丢数据。

```bash
mkdir -p /data/backup
# ossutil（离机推送用；只有 OSS 推送需要，盘内 dump 不依赖）
curl -o /usr/local/bin/ossutil https://gosspublic.alicdn.com/ossutil/1.7.19/ossutil64 \
  && chmod 755 /usr/local/bin/ossutil
# 每企业差异写 backup.conf（不入库，见 .gitignore）
cat > /opt/bonded/deploy/backup.conf <<'EOF'
MYSQL_PASS='<本机 root 密码>'
OSS_BUCKET='br-backup-<企业标识>'
OSS_ENDPOINT='oss-<本机所在地域>-internal.aliyuncs.com'
EOF
chmod 600 /opt/bonded/deploy/backup.conf
# 先手跑一次，看到"备份成功"和"离机副本：已推送 …"两行再挂计划任务
bash /opt/bonded/deploy/backup-db.sh
crontab -e   # 30 18 * * * bash /opt/bonded/deploy/backup-db.sh >> /data/backup/backup.log 2>&1
```

要点三条：

- **crontab 里必须写 `bash` 前缀**。制品经 git / OSS 上传后文件位是 644（仓库 `core.fileMode=false`，不会保留执行位），直接写路径会 permission denied，而 cron 的失败只沉进 `backup.log`——结果是"日志里天天没动静，谁都以为在备份"。
- **OSS 用内网 Endpoint 且与 ECS 同地域**，跨地域只能走公网并产生流量费。凭据优先给这台 ECS 绑**实例 RAM 角色**、只授权它自己那个 bucket（AK/SK 不落盘）；ECS 与 OSS 不同账号时在对方 bucket 上配 Bucket Policy，不要收对方发来的长期 AK。
- **bucket 建好即开三件事**：私有读写 + 禁止公共访问、版本控制、合规保留策略（WORM，保留 30 天起）。WORM 是这套方案里唯一能挡住"勒索软件先删备份再加密现网"的手段，免费但只在 bucket 层面生效，每家新栈都要开一次——这是**每企业差异的第五处**。

`backup.conf` 里只填 bucket 不填 endpoint 时，脚本会在日志里打"OSS 配置不完整，本次未推送"而不是静默跳过；看到这条要当天处理。

### 3.10 交付物

能登录的空系统 + 改过默认密码的账号 + WG 配置文件（`.conf`）+ 客户端安装包 + 台账一行。

## 4. 企业开通 SOP

### 4.1 页面化个性化（全部 UI 操作，零脚本）

业务个性化已全部收敛在**参数设置**与**用户管理**两个页面：

**参数设置页（按序核对）：**

| 参数键 | 含义 | 开通动作 |
|---|---|---|
| `br.enterpCd` | 企业海关编号（EPD101 必填） | 填企业真实备案编号（种子值是演示值，**必须替换**） |
| `br.enterpNm` | 企业名称 | 填真实注册名称（≤500 字符） |
| `br.masterCuscd` | 主管关区代码 | 按企业主管关区填（如 6404-洋浦经开区、6411-海口高新区） |
| `br.query.api.url` | 公服查询接口地址 | 种子已给固定值（《数据采集传输规范》§2.3.2，非本文小节），一般**不用改**；换公服环境才改 |
| `br.query.api.appKey` | 公服查询 appKey | 填企业公服接入凭证（种子为空） |
| `br.query.api.privateKey` | 公服查询 RSA 私钥 | 粘贴 PKCS#8 私钥：**去掉 `-----BEGIN/END-----` 行、换行合并成一行**再保存；`config_value` 已加宽至 4000 可存 |
| `br.auto.push.enabled` | 联网自动申报开关 | 默认 true；演示/培训环境可关 |
| `br.material.auto.no` | 物料编号自动生成 | 默认 true；企业要求自编号则改键值为 false |
| `br.collect.staleHours` | 待采集超时阈值(小时) | 默认 2；企业客户端机常不开机可调大，纯展示派生标记 |
| 各单号前缀 `br.receive/outbound/inbound/issue/workorder.no.prefix` | 收料 RC / 出库 OUT / 入库 IN / 发料 IS / 工单 WO | 默认即可，企业有 ERP 对接编码规范时改 |

> ⚠️ 高频误操作：修改 `br.material.auto.no` 时改的是**"系统内置"单选框（是/否）**而不是**"参数键值"**——键值必须把 `true` 改成 `false` 才生效。保存后缓存自动刷新，前端新增页需重新打开。
>
> `url` + `appKey` 两项都配上，申报管理页的「立即主动查询」按钮才会从置灰变为可用。

**用户管理页**：建企业实际使用账号并分配角色；admin 仅代运维持有。

### 4.2 企业客户端机安装（指引企业侧执行，图文手册另发）

ERP联网客户端（erp-sign-client，Electron+Java）环境细节（RocketMQ/JDK8/配置项）见《海关客户端联调与运维手册》§2。多企业场景补充：

1. 客户端机装 WireGuard，导入我们生成的配置（每企业客户端机一对密钥，台账记录指纹）
2. 客户端 DB 连接串指向 **WireGuard 内网地址**（非公网 IP），账号用 §5 的专用受限账号
3. RocketMQ/客户端启动脚本放桌面，约定"工作时段常开"

### 4.3 开通验证（全链路一单走通）

参数保存后 → 录一张测试物料（保税）→ 备案申报 → 客户端采集（海关状态 00→10→20）→ 公服回执（22 通过）→ 再补录一张走完整单据链路（入库/工单/发料/收料）。全绿即开通完成，台账记录开通日期与验证单号。

## 5. 网络通道与最小权限（WireGuard + 受限 DB 账号）

**WireGuard**：云服务器为服务端（UDP 51820），客户端机为 peer。选它的理由：免费、跨云通用、密钥认证不挑出口 IP（家宽/办公宽带动态 IP 无影响）、断线自动重连。每企业一套服务端网段，与企业 ECS 一一对应。

**客户端专用 DB 账号（每企业一套，最小权限）**：

```sql
CREATE USER 'client_<企业>'@'10.x.%' IDENTIFIED BY '<独立强密码>';
GRANT SELECT, INSERT, UPDATE ON bonded_repair.epd101_data TO 'client_<企业>'@'10.x.%';
GRANT SELECT, INSERT, UPDATE ON bonded_repair.pto2_data  TO 'client_<企业>'@'10.x.%';
GRANT SELECT, INSERT, UPDATE ON bonded_repair.rrd2_data  TO 'client_<企业>'@'10.x.%';
GRANT SELECT, INSERT, UPDATE ON bonded_repair.mso2_data  TO 'client_<企业>'@'10.x.%';
GRANT SELECT, INSERT, UPDATE ON bonded_repair.sdo2_data  TO 'client_<企业>'@'10.x.%';
```

仅五张镜像表读写；业务表、sys 表一律不可见——客户端机即使沦陷，泄露的也只是采集通道。客户端机更换/重装时：台账取回密钥或重新生成 → 换发配置 → 更新台账。

## 6. 代运维运行手册

### 6.1 部署台账（单源事实，每企业一行）

| 字段 | 说明 |
|---|---|
| 企业 / 云厂商 / 服务器 IP（EIP）/ 地域可用区 | 交付基础信息；可用区要记，补买云盘只能用同可用区 |
| **服务器到期日 + 续费责任人** | 机器由各家自购，到期前 15 天提醒企业，断供即申报链路中断 |
| 云盘：系统盘容量与扩容记录（单盘，无数据盘） | 水位告警与下次扩容依据；快照策略是否已绑这块盘 |
| 系统版本（git tag）+ **schema_version** + 最近升级日期 | 全企业版本一致性追踪（Flyway 落地后 schema_version 自动上报，待落地） |
| **部署接入方式（flow-agent / manual-deploy.sh）** | 腾讯云等异构机器装云效 Agent；不放行的企业走人工推包，回滚路径不同必须记明 |
| 参数快照与更新日期 | 三要素、公服凭证（只记"更新日期"，**凭证值不记台账**） |
| 客户端接入凭据（WG/隧道密钥指纹）、bucket 名与 RAM 角色 / 客户端机信息 | 企业、负责人、电话、电脑位置 |
| dump 最近成功日期 / 快照最近成功日期 / **OSS 最近推送成功日期** / 运维机归档日期 | §6.3 四层里凡缺一层都要看出来；OSS 那份是唯一的机外副本，运维机归档是机外副本的机外副本（防企业账号注销） |
| 恢复演练日期与耗时（RTO） | 没演练过的备份不算备份（§6.3） |
| 开通日期 / 验证单号 | 交付记录 |

### 6.2 升级流程（云效 Flow 半自动）

1. **发版触发**：开发机 `git push codeup` 并打 tag（`vX.Y.Z`）→ Flow 流水线自动构建（`mvn package` + `npm run build:prod` 并行）→ 制品上传 OSS `br-release/releases/{tag}/`。
2. **人工卡点**：运维在 Flow 审批后进入部署批次，杜绝"push 即全量"。
3. **第 1 批 pilot**：试点企业主机组执行 `deploy/remote-deploy.sh`（从 OSS 拉制品 → 旧 jar 留 `.bak.<日期>` → systemd 重启 → `curl 127.0.0.1:8080` 健康检查 → `nginx reload`）；当天按 §4.3 全链路验证一单通过，才允许点下一批。
4. **第 2 批起 prod**：其余企业按主机组分批滚动。腾讯云等异构机器装云效 Agent 后与阿里云机器同流程；不放行出方向 443 的企业回退开发机执行 [`deploy/deploy.sh`](../../deploy/deploy.sh) 人工推包（台账记 `manual-deploy.sh`）。
5. **版本回写**：部署脚本结尾把 tag + 日期写回台账（§6.1）；异常回滚 = 换回 `.bak.jar` 重启，单机秒级。

> 待办衔接：库结构变更在 Flyway 落地前，仍需在部署批次中人工按 §3.4 顺序执行增量 SQL——这是当前发版流程唯一的手工例外，Flyway 完成后本条作废。

### 6.3 备份与恢复

**备份对象只有一个：数据库。** 本系统业务无附件上传（`br_schema.sql` 无附件字段、前端仅头像），jar / `dist/` / nginx conf / compose / systemd unit 全在 git，按 §3 可原样重建。唯一不在 git 也不在 dump 里的是每企业差异五处（密码、客户端接入凭据、数据库账号、参数页、OSS bucket），单独存进加密台账。

四层备份 + 一个恢复工具，各挡一种灾难：

| 层 | 手段 | 挡什么 | 挡不住什么 |
|---|---|---|---|
| 1 盘内 dump | [`deploy/backup-db.sh`](../../deploy/backup-db.sh)，18:30 跑，保留 7 份 | 误删数据、单表恢复、库被改坏 | 盘坏 / 实例释放（备份与数据同盘） |
| 2 ECS 快照 | 自动策略每日 1 次保留 30 天 + 发版/改库结构前手动（§2.1） | 坏盘、勒索、误 `rm -rf`、重装 | 只救一张表（整盘回滚，快照点之后的数据一起丢） |
| 3 **本企业 OSS**（每日自动推） | `backup.conf` 配好 bucket 后由 `backup-db.sh` 推送；私有 + 版本控制 + WORM + 生命周期（30 天标准 → 低频 → 1 年转归档，总保留 ≥3 年） | 盘坏、实例释放、欠费清空、我方侧账号或运维机被攻破（备份在客户自己账号里，我方拿不到） | 企业账号整体注销、长期欠费后被释放 |
| 4 运维机季度归档 | 每次季度恢复演练时，顺手把当季最新一份 dump 加密存进运维机归档目录 | 企业账号注销这类"账号级消失"，以及第 3 层凭据失效 | 运维机自身损坏，所以它只当兜底、不当日常手段 |
| 恢复 | [`deploy/restore-db.sh`](../../deploy/restore-db.sh) | 让恢复不是现场手敲 | — |

- crontab 与首次手跑见 §3.9（**必须写成 `bash /opt/bonded/deploy/backup-db.sh`**：制品上传后是 644，直接写路径会 permission denied 且只沉进日志）。频率本身：**收工后跑，不是凌晨**——低写入系统一天一次足够，把当天申报和回执一起带上；加频率只会成倍复制同一份数据，168 份/天在单盘上直接吃光空间。
- dump 排除 `sys_oper_log`、`sys_logininfor`、`sys_job_log`、`gen_table*`（可重建的运行噪声）。**看似日志但不能排**：`br_declare_log`（uuid / result_status / receipt_history 回执链，海关对账的唯一自证）、五张镜像表（申报记录本体）、`sys_config`（含加签 RSA 私钥）。用 `--ignore-table` 排除式而非逐表包含式——漏写一张是永久丢，漏写一条只是备份变大。
- `backup-db.sh` 自带三道闸：导前比"库大小 vs 剩余空间"不够就退出；导后 `gzip -t` + 校验 mysqldump 尾行 `Dump completed` + 体积不足上次一半告警；产物先写 `.part` 成功才改名。**只告警不拒收**体积异常，因为"企业清空历史数据"是合法变小，拒收会变成天天没备份。
- **OSS 侧只上传、不删除**：脚本里的 `KEEP_DAYS` 只清 `/data/backup`，绝不碰 bucket；留存和降冷由 bucket 生命周期规则做。这样以后谁改小 `KEEP_DAYS` 或脚本出 bug，也不会顺手清掉唯一的机外副本。推完脚本会比对本地与 OSS 对象字节数，不一致按失败告警。
- **本地成功 ≠ 离机成功，两个水位分开看**：脚本结尾打两行——"备份成功（盘内）"和"离机副本：已推送 / 警告"。盘内连续 2 天缺报是高危，OSS 最新对象超 26 小时是中危；混成一个判定要么天天误报，要么掩盖真故障。`backup.conf` 只填了 bucket 没填 endpoint 时也会明打实说"配置不完整，本次未推送"，不会静默跳过。
- **不做 binlog/PITR**：写入频次低、源头数据在企业自己的 ERP 与纸质单证里可重录，两个前提都成立时，按时间点重放 binlog 的运维成本换不来收益。真要把窗口压到半天，一天导两次即可。
- 恢复先走校验模式：`bash restore-db.sh <文件>` 导进临时库 `bonded_repair_check` 并打印 11 张关键表行数，确认是你要的那一天再 `--prod`（会强制先给现网留一份 `pre_restore_*.gz`）。
- 每季度随机抽一家做**整栈恢复演练**：`down` → 新栈 `up` → `restore-db.sh --prod` → 登录抽查单据 → 把耗时写进 §6.1 台账，这个数字就是 RTO；同一次操作里顺手把当季最新一份 dump 加密存进运维机归档目录（第 4 层，不额外加动作）。没演练过的备份不算备份。

### 6.4 监控

| 层 | 手段 |
|---|---|
| 站点探活 | 各云免费拨测探 80/443，异常短信/邮件告警；企业数 >5 家后集中到统一面板（待落地） |
| 主机 | 云监控 CPU/内存/**磁盘**阈值告警（磁盘是首位风险，水位 75% 即按 §2.3 扩容）；内存看两条：`free -m` 是否长期低于 300m，以及 `dmesg -T | grep -i 'out of memory'` 和 `docker events --filter event=die` 有没有记录——`mem_limit` 是被杀不是降速，容器被杀一次说明 §3.3 预算表要重算 |
| 版本对账 | 每日自动比对各企业 `/version`（git tag + schema_version），与台账不一致即告警（待落地） |
| 备份健康 | 两个水位分开：**盘内 dump** 看 `backup.log` 结尾"备份成功"，连续 2 天缺报即高危告警；**OSS 离机** 看 `backup.log` 里"离机副本"一行有无"警告"字样，或 bucket 最新对象是否超 26 小时——超了是中危（现网还能跑，出事才发现机外没东西才致命）。备份失败不能等到恢复演练才发现 |
| 业务健康 | 定期巡检联网看板：**海关状态 10 超时标红 = 客户端机不在线**，电话提醒企业开机 |
| 日志 | 三个来源已各自封顶，不需要 logrotate：容器 json-file 50m×3（compose）、logback `totalSizeCap=1G`（jar 内，含 `/home/ruoyi/logs` 这个容易被漏掉的去向）、journald `SystemMaxUse=1G`（§3.2）。日常只需看 `du -sh /home/ruoyi/logs /var/lib/docker/containers /var/log/journal` 有没有顶到上限 |

## 7. 安全基线

- HTTPS 强制（各云免费证书）；大陆节点域名需 ICP 备案，开通排期预留 2~3 周
- SSH 仅密钥登录、限运维源 IP；禁密码登录
- **密码策略**：每企业 MySQL/Redis/WG 独立强密码；`docker-compose.prod.yml` 与 `backup-db.sh` 里的默认口令（`br_root_2026`/`br_dev_2026`）**上线必须替换**，改 `backup-db.sh` 的 `MYSQL_PASS` 后同步 crontab 验证一次备份能跑
- **公服 RSA 私钥**：只在参数设置页维护（sys_config 优先读取），**绝不落 git、绝不记台账**；`application.yml` 的 `br.query.api.privateKey` 仅作兜底，生产留空
- **配置不进包**：DB/Redis 连接、上传目录用 §3.5 的外置 `config/*.yml` 覆盖（Spring Boot 自动优先读工作目录 `./config/`）；也可靠 Spring relaxed binding 用环境变量注入（如 `SPRING_DATASOURCE_DRUID_MASTER_PASSWORD`、`SPRING_DATA_REDIS_PASSWORD`）在 systemd 里加 `Environment=`——**代码里没有 `${ENV}` 占位符**，只有这两种生效途径，别以为改了 jar 内的 yml 就能按环境变量替换
- 数据全部留在境内云（各云大陆区域），海关业务数据不出境；如客户行业有等保要求，按等保二级预留（容器化方案兼容）

## 8. 本架构特有风险与应对（客户端在个人电脑上）

| 风险 | 表现 | 应对 |
|---|---|---|
| 客户端机不开机 | 申报数据滞留"已同步镜像"，列表超时标红 | 申报看板巡检发现 → 电话提醒；开通手册约定**客户端机工作时段常开**；超时阈值 `br.collect.staleHours` 参数页可调 |
| 企业宽带质量差 | 采集慢/推送失败 | 客户端自动重试 + 超时标红兜底；手册建议接有线网络 |
| 电脑故障/重装 | 客户端配置丢失 | 重装指引 + WG 密钥台账可恢复 |
| 电脑多人共用 | 误操作/安全风险 | 开通手册建议专用机或专用系统账号 |
| 单盘撑满（系统盘就是数据盘，全栈抢一块） | MySQL 写失败 → 审核通过的单据进不了镜像表，申报链路当场中断 | 三处日志封顶（§3.2、§3.5、§6.4）+ `backup-db.sh` 导前空间守卫 + `/` 水位 75% 告警 + §2.3 在线扩系统盘。"备份与库同盘"是单盘方案已认账的取舍，不靠"备份放系统盘之外"解决，靠快照与离线副本补 |
| 实例释放 / 重装 / 欠费停机 | 库与盘内备份同时消失 | 快照保留 30 天 + 本企业 OSS 每日推送（§6.3 第 3 层）；到期前 15 天提醒（§6.1 台账），**续费纠纷或被释放前先把最新 dump 拉回运维机** |
| 企业 OSS 账号注销 / 长期欠费 | 第 3 层离机副本和现网一起没了，四层里只剩快照（而快照也随实例消失） | 季度演练时的运维机加密归档（§6.3 第 4 层）是唯一与此无关的副本；台账记 bucket 归属账号与续费责任人，企业侧人员变动时在台账改记并核对还能登进控制台 |
| 实例到期未续费 | 公网 IP 变更、域名解析失效 | 用 EIP；台账记到期日，到期前 15 天提醒 |

## 9. 常见问题排查

| 现象 | 排查 |
|---|---|
| 验证码不显示 / 接口 404 | 检查 nginx `location /prod-api/` 是否生效（先 `curl http://127.0.0.1:8080/` 排除后端） |
| 登录提示无效会话 | 服务器时间/时区不一致，确认 `timedatectl set-timezone Asia/Shanghai` |
| 通用上传失败（当前仅用户头像，业务无附件上传） | nginx `client_max_body_size`（已设 50m）与后端 `spring.servlet.multipart` 限制；另确认 `ruoyi.profile` 已改成 `/data/uploadPath` 且目录可写 |
| 上传成功但图片 404 | 外置配置未生效，确认文件在 `/opt/bonded/backend/config/` 且服务已 `systemctl restart bonded-backend` |
| 后端起不来，日志报 Access denied | 外置 yml 的密码与 compose 里的 `MYSQL_PASSWORD`/`ROOT` 不一致 |
| 客户端机连不上库 | 依次查：WG tunnel 是否 `wg show` 有握手 → MySQL 是否监听 WG 服务端 IP（非 127.0.0.1）→ 受限账号 host 段是否匹配隧道网段 |
| Redis 密码 | 开发与生产默认 `br_dev_2026`，生产务必在 compose 与外置配置两处同步改 |

---

## 维护记录

| 日期 | 内容 |
|---|---|
| 2026-12-01 | v1.6 **2C4G 内存参数落地**（定案"只买 2C4G + 一份 OSS"后的必做项）：`docker-compose.prod.yml` 加 `innodb-buffer-pool-size=512M`、`performance-schema=OFF`、`max-connections` 500→200（Druid `maxActive=20`）、MySQL `mem_limit 1280m`、Redis `maxmemory 256mb` + `volatile-lru` 与 `mem_limit 384m`；`bonded-backend.service` 堆 1024m→768m。§3.3 随之改为"上生产只剩密码一处"并补内存预算表，同时修掉原来"把 `127.0.0.1:3307` **改成** WG 地址"会把后端连库切断的坑（只能追加映射）。§2.1 规格行、§3.5 堆说明、§6.4 主机内存两条检查同步更新 |
| 2026-12-01 | v1.5 **离机副本定为企业各自自购 OSS**（不再共用我方 bucket，也不再靠每周人工下载）：§2.6 改采购口径为"每企业自购、与 ECS 同地域、40G 地板价"；新增 §3.9「备份脚本与离机副本」（ossutil 安装、`backup.conf` 五处企业差异、实例 RAM 角色优先、bucket 三开关：私有/版本控制/WORM、先手跑再挂 cron）；§6.3 备份层由"每日 dump + 快照 + 人工离线副本"改为四层含 OSS 自动推 + 季度运维机加密归档（补企业账号注销这个新暴露面），恢复演练合并执行归档动作；§6.1 台账字段随之改；§6.4 备份健康拆成盘内/OSS 两个水位；§8 新增"企业 OSS 账号注销"风险行。`backup-db.sh` 加 OSS 推送段（只传不删、比字节数、配置不完整与推送失败都显式告警且不改本地判定），企业差异改由 `deploy/backup.conf` 覆盖（已入 `.gitignore`）。同时修 crontab 缺 `bash` 前缀会因 644 文件位静默不备份的坑 |
