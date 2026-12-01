# 运维-部署SOP

> 当前版本：**v1.1（2026-12-01）**，适用对象：运维执行人。
> 面向多企业交付的部署与代运维总纲：一企业一套云上整栈（**服务器由各家企业自购提供**，责任边界见选型文档 §2.5），海关客户端部署在**企业自己的电脑**上经加密隧道连云上数据库采集。
> 本文档是**长期维护的活文档**：架构调整、开通经验、运维复盘后及时更新，文末维护记录。
> 单机部署的命令细节、云资源选购参数已一并收在本文（§2、§3），不再有独立部署指南。
> 配套文档：`运维-多企业部署方案选型.md`（方案 A 决策依据、P0-P2 自动化清单、定制开仓策略）、`../海关客户端联调与运维手册.md`（客户端链路与故障排障）、`../archive/业务说明.md`（业务口径）、`../archive/开发环境搭建.md`（本地开发环境）。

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
| 可用区 | 与数据盘同可用区（下单时一次定，**创建后不可改**） | 云盘不能跨可用区挂载（ESSD 同城冗余除外） |
| 实例规格族 | **通用算力型 u1**（预算紧选经济型 e） | 持续性能，不受突发实例 CPU 积分限制；**不要用 t5/t6 跑生产** |
| 规格 | 试点/≤10 用户：**2 vCPU / 4 GiB**；正式交付或多企业建议 **4 vCPU / 8 GiB** | jar（-Xmx1g）+ MySQL 8（约 1~1.5G）+ Redis + Nginx + WG 同机，4G 能跑但无余量 |
| 镜像 | **Alibaba Cloud Linux 3（64位）**，或 Ubuntu 22.04 | 兼容 §3.2 的 get.docker.com 脚本；避免已停止维护的 CentOS 7 |
| 登录凭证 | **密钥对**（禁密码登录） | 22 端口暴露公网，密码登录必被爆破 |
| 系统盘 | ESSD Entry / PL0 **60 GiB** | 系统 + jar + dist + 日志 |
| 数据盘 | **ESSD PL1 50~100 GiB**，挂 `/data` | 见 §2.2 |
| 公网 | 分配公网 IPv4，**建议改用 EIP** | EIP 可与实例解绑，换机/降配不用改域名解析 |
| 带宽 | **按使用流量计费，峰值 100 Mbps**（怕超支选固定 5 Mbps） | 后台系统、前端已带 `.gz` 预压缩，日常流量极小 |
| 安全组 | 见 §3.1 | — |
| 自动快照策略 | 开启，每日 1 次、保留 7 天，**系统盘与数据盘都要** | 逻辑备份之外的第二道保险（误删/勒索/坏盘） |

### 2.2 数据盘（必须单开一块）

数据盘与系统盘同为云盘，区别是：**可卸载、可挂到别的实例、重装系统不清空、可单独扩容**。全塞系统盘的后果是——重装即丢库；日志或备份把系统盘撑满会连 SSH 都进不去，届时连扩容操作都做不了。

`/data` 上放三类东西：

| 内容 | 路径 |
|---|---|
| MySQL 数据目录 | `/data/mysql` |
| Redis AOF | `/data/redis` |
| 后端附件上传目录 | `/data/uploadPath` |
| 数据库备份 | `/data/backup` |

容量估算（50 GiB 够跑 1~2 年）：空库+RuoYi 全量表启动约 300 MB；一企一年业务数据 1~2 GB 级别（物料与五类单证都是行级小表）；Redis 几百 MB 封顶；每日 `mysqldump | gzip` 保留 7 份合计几百 MB；MySQL binlog 默认 30 天过期约 1~2 GB。**唯一不可预测项是企业上传的报关附件**，涨得快就把水位告警调早或走 §2.6 的 OSS。

购买入口二选一：

- **随 ECS 一起买（推荐）**：实例购买页「存储」区块 → 数据盘 → 添加数据盘，选 ESSD PL1、勾选**不随实例释放**。计费自动跟实例一致（包年包月），可用区天然相同，开机即用。
- **实例已在跑，补买**：ECS 控制台 → 存储与快照 → 云盘 → 创建云盘。三个坑：① **地域+可用区必须与实例完全一致**且创建后不可改；② 在云盘页面单独创建**只支持按量付费**（要包年包月必须在创建页选「挂载到 ECS 实例」并挑一台包年包月实例）；③ **云盘不能合并**，多块盘格式化也拼不成一个卷，所以一次买够，别用"再加一块"扩同一目录。买完到 实例详情 → 块存储 → 挂载云盘。

挂载后在系统里初始化（**Linux 实例单独挂载的盘不会自动初始化**）：

```bash
lsblk                                  # 确认 vdb 出现且无分区
sudo mkfs.ext4 /dev/vdb                # 整盘做文件系统，不要分区（扩容时少一步 growpart）
sudo mkdir -p /data
sudo mount /dev/vdb /data
echo "UUID=$(sudo blkid -s UUID -o value /dev/vdb) /data ext4 defaults,noatime 0 2" | sudo tee -a /etc/fstab
sudo mount -a && df -h /data           # 先验证 fstab 没写错，写错会导致重启起不来
```

> 用 UUID 而非 `/dev/vdb` 写 fstab；`noatime` 避免 MySQL 每次读都刷访问时间。

### 2.3 先买 50G、后面扩容

支持，且**在线扩、不停机**：控制台「云盘 → 扩容」→ 系统里 `sudo resize2fs /dev/vdb` → `df -h` 确认。因为 §2.2 是整盘文件系统（无分区），只需这一条命令；若当初分了区，要先 `sudo growpart /dev/vdb 1` 再 `resize2fs /dev/vdb1`。

限制：**只能扩不能缩**（买大了退不回）；**云盘类型（PL0/PL1/PL2）创建后不可更改**（PL2 还有 460 GiB 容量门槛，本项目用不上）；包年包月盘扩容走实例"升级配置"补差价。

触发阈值：**`df -h` 超 75% 就扩**。MySQL 写满盘会直接把申报链路打断（审核通过的单据写不进镜像表），比页面打不开麻烦得多。

### 2.4 数据库 / Redis：自建 or 云产品

| 方案 | 配置 | 适用 |
|---|---|---|
| **A（默认）** | ECS 上 `docker-compose.prod.yml` 起 MySQL 8.0 + Redis 7，零额外成本 | 一企一栈、单企业几十用户、QPS 极低；配 `backup-db.sh` + 自动快照已够 |
| B | RDS MySQL 8.0 **基础版 2C4G + 100G ESSD**；Redis **社区版/Tair 标准版 1G** | 客户要求自动备份+按时间点恢复、主备容灾时。成本约高 300~500 元/月/家 |

选 B 时：§5 的客户端专用受限账号同样建在 RDS 上；连接串走 VPC 内网地址，**不要开 RDS 公网访问**；WireGuard 仍保留给企业客户端机；§3.4 的 `docker exec -i br-mysql mysql ...` 换成 `mysql -h<RDS内网地址> -u<账号> -p ...`。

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
| OSS | 可选，标准-本地冗余 40G 起（约 6 元/月） | 附件量大时把 `ruoyi.profile` 迁到 OSS（私有 bucket + 内网 Endpoint） |
| CDN | 不买 | 单企业后台，页面本身很小 |
| WAF | 暂不买 | 多企业统一对外入口或有等保/护网要求时再上；现阶段靠安全组 + HTTPS + 登录失败锁定 |
| SLB | 不买 | 一企一栈用不上 |

### 2.7 腾讯云对应

ECS→CVM（标准型 S5/共享型），Alibaba Cloud Linux→腾讯云 Linux OpenImage，块存储 CBS（ESSD PL1→SSD 云盘），RDS→云数据库 MySQL，Redis→云数据库 Redis，OSS→COS，备案/证书入口同为控制台「备案」「SSL 证书」。`get.docker.com` 脚本换 `--mirror Tencentyun`。

## 3. 云上整栈开通（每企业相同，一次性）

命令按序执行即可；**每企业差异只在密码、WG 密钥、数据库账号、参数页四处在 §4/§5 处理**。

### 3.0 制品来源与代码交付方式（先读）

**服务器上不 git clone/pull，不存源码、不存仓库凭证。** 代码交付一律走"制品上传"模式（选型文档方案 A）：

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
```

### 3.3 启动 MySQL / Redis

上传 [`deploy/docker-compose.prod.yml`](../../deploy/docker-compose.prod.yml) 到 `/opt/bonded/`。与开发版差异：**端口只绑回环**，不对公网暴露。上生产前改三处：

```yaml
# 1) 数据落数据盘（替换顶部卷挂载，去掉 br_mysql_data / br_redis_data）
    volumes:
      - /data/mysql:/var/lib/mysql
      - /data/redis:/data
# 2) 密码改成该企业独立强密码（§7 密码策略），MYSQL_ROOT_PASSWORD / MYSQL_PASSWORD / redis requirepass 三处
# 3) MySQL 监听地址：仅本机用 127.0.0.1:3307；企业客户端机要连，改成 WG 服务端地址
    ports:
      - "10.66.0.1:3307:3306"      # WG 服务端 IP，只有隧道内可达；不要写 0.0.0.0
    command:
      - --max-connections=300      # 2C4G 机器从 500 调低，配合 Druid maxActive=20 足够
```

```bash
cd /opt/bonded && docker compose -f docker-compose.prod.yml up -d
docker ps --filter name=br-        # 等两个容器 healthy
```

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
# 存量库（早于 2026-11-29）另补：sql/br_upgrade_ent_admin_role.sql、sql/br_upgrade_status_naming.sql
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

> 服务单元已固定 `-Xms512m -Xmx1024m -XX:MaxMetaspaceSize=512m -Duser.timezone=Asia/Shanghai`；2C4G 机器不要随意调高堆大小，会挤掉 MySQL 的内存。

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

### 3.9 交付物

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
| **服务器到期日 + 续费责任人** | 机器由各家自购（选型文档 §2.5），到期前 15 天提醒企业，断供即申报链路中断 |
| 云盘：系统盘/数据盘容量与扩容记录 | 水位告警与下次扩容依据 |
| 系统版本（git tag）+ **schema_version** + 最近升级日期 | 全企业版本一致性追踪（Flyway 落地后 schema_version 自动上报，见选型文档 P0-1/P1-4） |
| **部署接入方式（flow-agent / manual-deploy.sh）** | 腾讯云等异构机器装云效 Agent；不放行的企业走人工推包，回滚路径不同必须记明 |
| 参数快照与更新日期 | 三要素、公服凭证（只记"更新日期"，**凭证值不记台账**） |
| WG 密钥指纹 / 客户端机信息 | 企业、负责人、电话、电脑位置 |
| 备份最近成功日期 / 异地副本日期 | 备份健康度 |
| 开通日期 / 验证单号 | 交付记录 |

### 6.2 升级流程（方案 A：云效 Flow 半自动，决策依据见选型文档 §2）

1. **发版触发**：开发机 `git push codeup` 并打 tag（`vX.Y.Z`）→ Flow 流水线自动构建（`mvn package` + `npm run build:prod` 并行）→ 制品上传 OSS `br-release/releases/{tag}/`。
2. **人工卡点**：运维在 Flow 审批后进入部署批次，杜绝"push 即全量"。
3. **第 1 批 pilot**：试点企业主机组执行 `deploy/remote-deploy.sh`（从 OSS 拉制品 → 旧 jar 留 `.bak.<日期>` → systemd 重启 → `curl 127.0.0.1:8080` 健康检查 → `nginx reload`）；当天按 §4.3 全链路验证一单通过，才允许点下一批。
4. **第 2 批起 prod**：其余企业按主机组分批滚动。腾讯云等异构机器装云效 Agent 后与阿里云机器同流程；不放行出方向 443 的企业回退开发机执行 [`deploy/deploy.sh`](../../deploy/deploy.sh) 人工推包（台账记 `manual-deploy.sh`）。
5. **版本回写**：部署脚本结尾把 tag + 日期写回台账（§6.1）；异常回滚 = 换回 `.bak.jar` 重启，单机秒级。

> 待办衔接：库结构变更在 Flyway（选型文档 P0-1）落地前，仍需在部署批次中人工按 §3.4 顺序执行增量 SQL——这是当前发版流程唯一的手工例外，Flyway 完成后本条作废。

### 6.3 备份与恢复

- 每日 [`deploy/backup-db.sh`](../../deploy/backup-db.sh)（mysqldump 全库 gzip，保留 7 天，crontab 凌晨 2 点）
- **`BACKUP_DIR` 指向 `/data/backup`**（脚本默认 `/opt/bonded/backup` 落在系统盘，堆满会导致 SSH 进不去）；日志同理——后端走 journalctl，需配 logrotate 或 systemd `SystemMaxUse=1G` 设上限
- crontab 示例：
  ```bash
  0 2 * * * /opt/bonded/deploy/backup-db.sh >> /data/backup/backup.log 2>&1
  ```
- **同步一份到该企业的对象存储（OSS/COS）做异地副本**——单机磁盘损坏不能同时丢备份
- 云上开**自动快照策略**（§2.1），与逻辑备份分层：快照救坏盘/勒索，dump 救误删数据
- 每季度随机抽一家做恢复演练：备份导入新容器 → 业务抽查 → 记录演练结果

### 6.4 监控

| 层 | 手段 |
|---|---|
| 站点探活 | 各云免费拨测探 80/443，异常短信/邮件告警；企业数 >5 家后集中到统一面板（选型文档 P1-5） |
| 主机 | 云监控 CPU/内存/**磁盘**阈值告警（磁盘是首位风险，水位 75% 即按 §2.3 扩容） |
| 版本对账 | 每日自动比对各企业 `/version`（git tag + schema_version），与台账不一致即告警（选型文档 P1-4，待落地） |
| 备份健康 | `backup-db.sh` 结尾上报"成功+文件大小"，连续 2 天缺报即告警——备份失败不能等到恢复演练才发现 |
| 业务健康 | 定期巡检联网看板：**海关状态 10 超时标红 = 客户端机不在线**，电话提醒企业开机 |
| 日志 | journalctl（后端）+ 容器日志（MySQL/Redis）；配 logrotate 防撑爆盘 |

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
| 单机磁盘撑满 | MySQL 写失败 → 审核通过的单据进不了镜像表，申报链路中断 | 数据盘分离 + `/data` 水位 75% 告警 + §2.3 在线扩容；备份目录绝不放系统盘 |
| 实例到期未续费 | 公网 IP 变更、域名解析失效 | 用 EIP；台账记到期日，到期前 15 天提醒 |

## 9. 常见问题排查

| 现象 | 排查 |
|---|---|
| 验证码不显示 / 接口 404 | 检查 nginx `location /prod-api/` 是否生效（先 `curl http://127.0.0.1:8080/` 排除后端） |
| 登录提示无效会话 | 服务器时间/时区不一致，确认 `timedatectl set-timezone Asia/Shanghai` |
| 上传附件失败 | nginx `client_max_body_size`（已设 50m）与后端 `spring.servlet.multipart` 限制；另确认 `ruoyi.profile` 已改成 `/data/uploadPath` 且目录可写 |
| 附件/图片 404 但上传成功 | 外置配置未生效，确认文件在 `/opt/bonded/backend/config/` 且服务已 `systemctl restart bonded-backend` |
| 后端起不来，日志报 Access denied | 外置 yml 的密码与 compose 里的 `MYSQL_PASSWORD`/`ROOT` 不一致 |
| 客户端机连不上库 | 依次查：WG tunnel 是否 `wg show` 有握手 → MySQL 是否监听 WG 服务端 IP（非 127.0.0.1）→ 受限账号 host 段是否匹配隧道网段 |
| Redis 密码 | 开发与生产默认 `br_dev_2026`，生产务必在 compose 与外置配置两处同步改 |

---

## 维护记录

| 日期 | 内容 |
|---|---|
| 2026-11-30 | 并入原 `部署指南.md`（已删除）全部命令细节；新增 §2 云资源选购参数（ECS 规格/数据盘/扩容/自建 vs RDS/周边产品/腾讯云对应）；§3 补齐目录规划、MySQL 监听 WG 网段、外置配置覆盖、完整 SQL 初始化顺序；§4.1 参数表补 `br.query.api.url`、`br.collect.staleHours` 与私钥粘贴格式；§6.3 明确备份目录落 `/data`；§7 更正"环境变量覆盖"表述（代码无 `${ENV}` 占位符，走外置 config 或 relaxed binding）；§8 补磁盘撑满与到期未续费两项风险 |
| 2026-12-01 | v1.1 按选型文档方案 A 对齐：新增 §3.0 制品来源（服务器不碰 git，jar/dist 走 Flow→OSS）；§3.1 补云效 Agent 出方向 443 规则；§6.1 台账补服务器到期日/接入方式/schema_version；§6.2 升级流程改为"tag→Flow→人工卡点→pilot 灰度→prod 分批→台账回写"，含腾讯云异构与 manual 兜底双通道；§6.4 增版本对账与备份缺报告警，"申报看板"更名"联网看板" |
