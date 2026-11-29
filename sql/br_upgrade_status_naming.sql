-- ============================================================
-- 增量升级：海关状态分阶段命名 + 回执记录增强（2026-11-28）
-- 适用：已按旧版 br_schema.sql 初始化的存量库；新库无需执行
-- 配合代码版本：回执进度三态（0待回执→1已受理→2已终态）、
--   回执来源留痕、主动查询记账、移除物料采集超时自动改写(90)
-- 执行后请重启后端并刷新前端缓存
-- ============================================================

-- 1. br_declare_log 结构增量
ALTER TABLE br_declare_log
  MODIFY sync_flag VARCHAR(1) DEFAULT '0' COMMENT '回执进度: 0-待回执(未收到任何回执) 1-已受理(uuid已回写) 2-已终态(2Y/2N/22/23/24/29)',
  ADD COLUMN receipt_source CHAR(1) NULL COMMENT '最近回执来源: 1-客户端回写镜像库 2-公服主动查询接口' AFTER result_time,
  ADD COLUMN query_count INT DEFAULT 0 COMMENT '当日主动查询次数(跨日自动归零)' AFTER receipt_source,
  ADD COLUMN query_time DATETIME NULL COMMENT '最近一次主动查询时间' AFTER query_count,
  ADD COLUMN receipt_history TEXT NULL COMMENT '回执历史JSON数组[{source,resultStatus,msg,resultTime}],结果变化时追加' AFTER query_time;

-- 2. 存量订正：旧口径 sync_flag=1 ⟺ 已收到 result_status ⟹ 新口径为已终态
UPDATE br_declare_log SET sync_flag = '2' WHERE sync_flag = '1';

-- 3. 存量订正：物料"90 采集超时"按 uuid 有无归位（有=已受理→20，无=未受理→10）
UPDATE br_material SET customs_status = '20' WHERE customs_status = '90' AND uuid IS NOT NULL AND uuid != '';
UPDATE br_material SET customs_status = '10' WHERE customs_status = '90' AND (uuid IS NULL OR uuid = '');

-- 4. 新增系统参数：待采集超时阈值（派生标红用，不改库值；2=2小时）
INSERT INTO sys_config (config_name, config_key, config_value, config_type, create_by, create_time, remark)
SELECT '待采集超时阈值(小时)', 'br.collect.staleHours', '2', 'Y', 'admin', sysdate(),
       '海关状态=10已同步镜像 超过该小时数未采集时列表标红提醒开客户端；纯展示派生标记，不改库值'
FROM DUAL WHERE NOT EXISTS (SELECT 1 FROM sys_config WHERE config_key = 'br.collect.staleHours');
