# 业务单证导出样张（2026-11-29 开发库实跑）

配套方案：`docs/archive/业务单证导出方案-20261129.md`（验收记录见其 §11；该文档已在 2026-12-01 归档清理中删除，导出列序口径见提交 `1f6b2d6`）。
本目录是用 admin 账号直调 6 个导出端点抓下来的真实产物，用于核对 sheet 名、列顺序、值口径，不是手工拼的示例。

- 环境：本地开发库 `bonded_repair`（`br-mysql`:3307）+ 后端 :8080（`ruoyi-admin.jar`，JDK21）
- 数据规模：入库/发料/收料/出库各 1 张活单（各带 1 行明细）、物料 8 条、库存结存 3 条、申报日志 56 条
- 全程只读：导出前后各表 `count(*)` 与 `max(id)` 一致，仅 `sys_oper_log` 增加导出审计行

## 文件清单

| 文件 | 请求 | 期望结果 |
|---|---|---|
| `入库单_全部.xlsx` | `POST /bonded/inbound/export`（无参） | 双 sheet `入库单表头`(1×18) + `入库单明细`(1×27) |
| `入库单_所选1条.xlsx` | `ids=1` | 同上，只含勾选单据 |
| `入库单_勾选加筛选.xlsx` | `ids=1&inboundNo=NOT_EXIST_XX` | 勾选优先：筛选被忽略，仍出 1 行 |
| `入库单_时间筛选.xlsx` | `params[beginInoutTime]=2026-11-01`、`params[endInoutTime]=2026-12-31` | 命中 1 行（与"全部"同） |
| `入库单_时间筛选起2026-11-29.xlsx` | 起止同日 `00:00:00`~`23:59:59` | 命中 1 行 |
| `入库单_时间筛选命中.xlsx` | 只传 `params[beginInoutTime]=2026-11-29 00:00:00` | 命中 1 行 |
| `入库单_时间筛选无命中.json` | `params[beginInoutTime]=2026-12-10` | `{"msg":"没有符合条件的入库单，请调整筛选或勾选记录","code":500}` |
| `入库单_筛选命中.xlsx` | `inboundNo=IN20261129001`（模糊） | 命中 1 行 |
| `入库单_筛选无命中.xlsx` | `inboundNo=NOT_EXIST_XX` | 同上 500 提示（内容为 JSON，扩展名保留以示"前端会原样弹出该提示"） |
| `发料单_全部.xlsx` / `发料单_所选1条.xlsx` | `POST /bonded/issue/export` | 双 sheet `发料单表头`(14) + `发料单明细`(14) |
| `发料单_多选筛选.xlsx` | `docStatusList=04,05,06&customsStatusList=20,22` | 与列表多选筛选同源，命中 1 行 |
| `收料单_全部.xlsx` / `收料单_所选1条.xlsx` | `POST /bonded/receive/export` | `收料单表头`(16，含维修服务费/服务费币制，无回执来源) + `收料单明细`(12) |
| `出库单_全部.xlsx` / `出库单_所选1条.xlsx` | `POST /bonded/outbound/export` | `出库单表头`(19) + `出库单明细`(16) |
| `出库单_筛选无命中.xlsx` | `outboundNo=NOT_EXIST_XX` | 500 提示 JSON |
| `申报日志_全部.xlsx` | `POST /bonded/declare/log/export` | 单 sheet `申报日志`(56×14) |
| `申报日志_所选3条.xlsx` | `ids=54,55,56` | 3 行 |
| `物料清单_全部.xlsx` | `POST /bonded/material/export` | 单 sheet `物料清单数据`(8×19，本轮新增 7 列) |
| `物料清单_所选2条.xlsx` | `ids=1,7` | 2 行 |
| `库存结存_全部.xlsx` | `POST /bonded/stock/export` | 单 sheet `物料库存结存`(3×8) |
| `库存结存_所选1条.xlsx` / `库存结存_所选2条.xlsx` | `materialIds=1` / `materialIds=1,4` | 1 行 / 2 行 |

## 值口径抽样（可在文件里逐列核对）

| 口径 | 样张实例 |
|---|---|
| 枚举 = `代码-中文` | `04-待维修货物`、`03-报关单`、`05-申报通过`、`22-海关审核通过`、`1-备案`、`I-料件`、`1-保税`、`i-工单收料`、`g-入库清单`、`5-已维修货物`、`EPD101-料件成品备案`、`0-待回执` |
| 海关码原样 | HS `8507600090`、币制 `142`、计量单位 `007` |
| 时间 | `2026-11-29 14:10:00`（`yyyy-MM-dd HH:mm:ss`） |
| 空值留空 | 入库明细「第二法定数量」、收料表头「维修服务费」、四类单据「备注」 |
| 数量/单价/行号 | 数字单元格（可直接求和），如 `1`、`500` |
| 物料/库存（既有端点） | 保持原码（`6`、`22`、`38.000000`），不套 `代码-中文` |
| 软删数据不出现在"全部" | 库内 `IN20261129002`（`del_flag=2`）不在 `入库单_全部.xlsx` 中；显式 `ids=2` 走"没有符合条件的入库单"提示 |

## 复核方式

```bash
# 1) 登录取 token（开发库已关验证码）
curl -s -X POST http://localhost:8080/login -H 'Content-Type: application/json' \
  -d '{"username":"admin","password":"admin123"}' | grep -o '"token":"[^"]*"' | cut -d'"' -f4

# 2) 任一端点，两种取数
curl -s -X POST http://localhost:8080/bonded/inbound/export -H "Authorization: Bearer $TOKEN" -d ""        -o out.xlsx
curl -s -X POST http://localhost:8080/bonded/inbound/export -H "Authorization: Bearer $TOKEN" -d "ids=1"   -o out.xlsx

# 3) 权限负例：manager/admin123（普通角色，无 bonded:*:export）→ 四类单据端点均 code=403
#    正例：entadmin/admin123（企业管理员，执行 sql/br_m6_export_menu.sql 后）→ 四类单据均可下
```
