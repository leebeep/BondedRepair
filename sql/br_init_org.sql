-- =====================================================================
-- 组织机构 / 默认账号 / 普通角色 种子数据
-- 执行顺序：ry 脚本（含 quartz）→ br_m1~m4_menu.sql → 本脚本 → br_init_config.sql
-- 内容：
--   1. 根部门=企业名称（跟【系统管理-参数设置】br.enterpNm 联动），默认 办公室、维修部门
--   2. 默认 2 个账号：admin/系统管理员（办公室）、manager/仓储经理（维修部门，密码同 admin123）
--   3. 普通角色（common）仅授予【维修管理】业务菜单，不可见 系统管理/系统监控/系统工具
-- =====================================================================
USE bonded_repair;

-- ---------- 1. 组织机构 ----------
-- 根部门 = 企业名称（参数设置 br.enterpNm）
UPDATE sys_dept
SET dept_name = (SELECT config_value FROM sys_config WHERE config_key = 'br.enterpNm' LIMIT 1),
    update_by = 'admin', update_time = sysdate()
WHERE dept_id = 100;

-- 清理若依演示部门，建立默认两部门
DELETE FROM sys_dept WHERE dept_id BETWEEN 101 AND 109;
INSERT INTO sys_dept (dept_id, parent_id, ancestors, dept_name, order_num, leader, phone, email, status, del_flag, create_by, create_time)
VALUES (101, 100, '0,100', '办公室', 1, '', '', '', '0', '0', 'admin', sysdate()),
       (102, 100, '0,100', '维修部门', 2, '', '', '', '0', '0', 'admin', sysdate());

-- ---------- 2. 默认账号 ----------
-- admin → 昵称 系统管理员（办公室）
UPDATE sys_user
SET nick_name = '系统管理员', dept_id = 101, update_by = 'admin', update_time = sysdate()
WHERE user_id = 1;

-- 移除若依演示账号 ry，建立/更新 仓储经理（密码与 admin 相同：admin123）；可重复执行
DELETE FROM sys_user_role WHERE user_id = 2;
DELETE FROM sys_user WHERE user_name = 'ry';
INSERT INTO sys_user (user_id, dept_id, user_name, nick_name, user_type, email, phonenumber, sex,
                      password, status, del_flag, create_by, create_time, remark)
SELECT 2, 102, 'manager', '仓储经理', '00', '', '', '0',
       '$2a$10$7JB720yubVSZvUI0rEqK/.VqGOZTH.ulu33dHOiBE8ByOhJIrdAu2', '0', '0', 'admin', sysdate(),
       '仓储经理（初始密码 admin123）'
WHERE NOT EXISTS (SELECT 1 FROM sys_user WHERE user_id = 2 OR user_name = 'manager');
UPDATE sys_user
SET dept_id = 102, nick_name = '仓储经理', status = '0', del_flag = '0',
    password = '$2a$10$7JB720yubVSZvUI0rEqK/.VqGOZTH.ulu33dHOiBE8ByOhJIrdAu2',
    update_by = 'admin', update_time = sysdate()
WHERE user_id = 2;
INSERT INTO sys_user_role (user_id, role_id)
SELECT 2, 2 WHERE NOT EXISTS (SELECT 1 FROM sys_user_role WHERE user_id = 2 AND role_id = 2);

-- ---------- 3. 普通角色（common）菜单授权 ----------
-- 仅授予【维修管理】(2000) 及其全部子菜单；系统管理(1)/系统监控(2)/系统工具(3) 不可见
DELETE FROM sys_role_menu WHERE role_id = 2;
INSERT INTO sys_role_menu (role_id, menu_id)
WITH RECURSIVE biz AS (
    SELECT menu_id FROM sys_menu WHERE menu_id = 2000
    UNION ALL
    SELECT m.menu_id FROM sys_menu m JOIN biz b ON m.parent_id = b.menu_id
)
SELECT 2, menu_id FROM biz;

-- ---------- 4. 公告 ----------
-- 清理若依演示公告，保留一条欢迎公告
DELETE FROM sys_notice;
INSERT INTO sys_notice (notice_title, notice_type, notice_content, status, create_by, create_time)
VALUES ('欢迎使用保税维修综合管理平台', '2', '<p>平台已上线。请各账号首次登录后及时修改初始密码。</p>', '0', 'admin', sysdate());
