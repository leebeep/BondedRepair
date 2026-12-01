# 保税维修综合管理平台（犀云ERP · 保税维修版）

保税维修业务企业侧管理平台（海关特殊监管区域内、区外企业均可开展）：物料备案、出入库、维修工单、库存台账与海关联网申报（数据采集传输）一站式管理。

```
物料备案 ──► 入库 ──► 工单发料 ──► 维修 ──► 工单收料 ──► 出库
（五类单证审核通过即生成海关申报镜像数据，由外部客户端采集传输并写回回执）
```

## 技术栈

| 层 | 技术 |
|---|---|
| 后端 | Java 17 · Spring Boot 4.1.2 · MyBatis · Redis ·（RuoYi-Vue 3.9.2 框架） |
| 前端 | Vue 3.5 · Vite 6 · Element Plus 2.14 · ECharts 6 ·（RuoYi-Vue3 模板） |
| 基础设施 | MySQL 8.0（Docker，主机端口 3307）· Redis 7（Docker，主机端口 6380） |

## 目录结构

```
├── docker-compose.yml        # MySQL(3307)/Redis(6380) 容器编排
├── deploy/                   # 云服务器部署（阿里云/腾讯云）：指南、nginx/systemd/备份/一键部署脚本
├── sql/                      # 业务库脚本：镜像表(5类报文) + 业务表 + 菜单 + 参数 + 组织机构
├── ruoyi-backend/            # 后端（Maven 多模块，业务代码在 ruoyi-admin）
├── ruoyi-frontend/           # 前端（业务页面在 src/views/bonded）
└── docs/                     # 业务说明、开发环境搭建、PRD、详细设计、测试报告
```

## 快速开始

本地开发三步：`docker compose up -d` → 按序初始化数据库 → 启动前后端，详见 **[docs/archive/开发环境搭建.md](docs/archive/开发环境搭建.md)**。

| 用户名 | 密码 | 昵称 | 角色 |
|---|---|---|---|
| admin | admin123 | 系统管理员 | 超级管理员（全部权限） |
| manager | admin123 | 仓储经理 | 普通角色（仅维修管理菜单） |
| entadmin | admin123 | 企业管理员 | 维修管理菜单 + 用户/角色/岗位管理（自助开账号） |

云服务器（阿里云/腾讯云）生产部署：**[docs/manual/运维-部署SOP.md](docs/manual/运维-部署SOP.md)**（含云资源选购参数与单机部署命令），或一键升级脚本 `deploy/deploy.sh`。

## 文档索引

| 文档 | 内容 |
|---|---|
| [docs/archive/业务说明.md](docs/archive/业务说明.md) | 业务流程、六类货物标记、单证申报链路与状态机、库存口径、海关联动 |
| [docs/archive/开发环境搭建.md](docs/archive/开发环境搭建.md) | 本地开发环境：基础设施、数据库初始化、前后端启动、常见问题 |
| [docs/manual/运维-部署SOP.md](docs/manual/运维-部署SOP.md) | 云服务器生产部署与代运维：选购参数、安全组、Docker、systemd、Nginx、HTTPS、WireGuard、备份升级 |
| [docs/manual/企业-系统使用SOP.md](docs/manual/企业-系统使用SOP.md) | 企业侧操作教程：跟一票保税维修业务走完八步（备案→入库→工单→发料→收料→出库→回执→库存结清），每步配系统实拍截图与自检点，附异常速查、参数、导入导出 |
| [docs/prd/保税维修工作台PRD-V1.md](docs/prd/保税维修工作台PRD-V1.md) | 产品需求 |
| [docs/archive/保税维修工作台详细设计-V1.md](docs/archive/保税维修工作台详细设计-V1.md) | 详细设计 |
