# 官方示例数据（真实联调版 2026-11-29）

> 本目录是 **2026-11-29 真实海关联调全部通过**的业务数据快照，作为系统演示与指导案例的官方示例数据。
> 数据含真实预录入编号与公服回执，五类报文全部终审通过。

## 数据故事线（演示口径）

| 步骤 | 单据 | 编号 | 结果 |
|---|---|---|---|
| 1. 物料备案（EPD101） | 7 个物料 | EPD-C2AWX0009258xxx | 7/7 海关审核通过（22） |
| 2. 入库（PTO2） | 入库单 | IN20261129001 | 入库成功，单据 05 申报通过 |
| 3. 工单发料（RRD2） | 工单 WO20261129001 + 发料单 | IS20261129001 | 入库成功，05 申报通过，工单转「维修中」 |
| 4. 工单收料（MSO2） | 收料单 | RC20261129001 | 入库成功（已维修货物 ×1），工单转「已收齐/已出清」 |
| 5. 出库（SDO2） | 出库单 | OUT20261129001 | 入库成功（复运出境），工单「已出清」 |

台账自洽：IN +1 → ISSUE -1 → RCV +1 → OUT -1，期末库存 0。

## 包含表（18 张，data-only INSERT）

业务主数据：`br_material`（7 个已通过物料，正确申报口径：calc_unit/unit1=007-个、unit2=035-千克）
单据及明细：`br_inbound(+item)`、`br_issue(+item)`、`br_receive(+item)`、`br_outbound(+item)`、`br_work_order(+item)`
库存与台账：`br_material_stock`、`br_stock_ledger`
申报与镜像（含真实回执）：`br_declare_log`、`epd101_data`、`pto2_data`、`rrd2_data`、`mso2_data`、`sdo2_data`

## 恢复步骤

```bash
# 1) 清空业务表（模板见同目录 清空业务表.sql）
docker exec -i br-mysql sh -c "mysql -uroot -pbr_root_2026 bonded_repair" < 清空业务表.sql
# 2) 导入示例数据
docker exec -i br-mysql sh -c "mysql -uroot -pbr_root_2026 --default-character-set=utf8mb4 bonded_repair" < 官方示例数据-20261129.sql
```

## ⚠️ 注意事项

1. **仅供演示/案例参考**：数据中的预录入编号在公服侧有对应档案。恢复后在演示环境可以正常浏览、走查询类功能；**不要对这批物料在真实环境发起新的备案/变更**（公服按「编号+版本+计量单位」查重，会报物料已存在；确需重报走版本号升级，见《海关客户端联调与运维手册》§6）。
2. 恢复不影响系统表（sys_*）与字典表（br_customs_dict，由 br_init_config.sql 维护）。
3. 回执时间均为 2026-11-29 真实联调时间。
