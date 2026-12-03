-- M7 侧栏排序修订：按业务流 工单→入库→出库→发料→收料→库存→日志 重排（幂等，可重复执行）
-- 背景：早期种子按迁移批次编号，出库(M3)排在库存(M2)之后；本脚本按 component 直接写终局序，
-- 与新装库 m2/m3+m4 顺延后的结果一致。执行后重新登录刷新菜单。
UPDATE sys_menu SET order_num = CASE component
    WHEN 'bonded/workorder/index' THEN 3
    WHEN 'bonded/inbound/index'  THEN 4
    WHEN 'bonded/outbound/index' THEN 5
    WHEN 'bonded/issue/index'    THEN 6
    WHEN 'bonded/receive/index'  THEN 7
    WHEN 'bonded/stock/index'    THEN 8
    WHEN 'bonded/declare/index'  THEN 9
    ELSE order_num END
WHERE parent_id = 2000 AND menu_type = 'C';
