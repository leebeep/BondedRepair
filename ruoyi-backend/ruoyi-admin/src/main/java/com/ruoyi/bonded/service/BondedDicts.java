package com.ruoyi.bonded.service;

import java.util.LinkedHashMap;
import java.util.Map;

/**
 * 导出用枚举文案（代码-中文 一列两用，如 04-待维修货物）
 *
 * 与前端展示口径同源，改动时同步 ruoyi-frontend/src/utils/bonded.js、customsDict.js 与各 form.vue 的 el-option：
 * 本类只服务导出文件，不参与页面渲染，故前端硬编码字典不反向依赖此处。
 */
public final class BondedDicts
{
    /** 入库业务类型（PTO2 busiType，inbound/form.vue） */
    private static final Map<String, String> IN_BUSI_TYPE = of("04", "待维修货物", "05", "维修用料", "99", "其他");
    /** 出库业务类型（SDO2 busiType，bonded.js outboundBusiTypes） */
    private static final Map<String, String> OUT_BUSI_TYPE = of("03", "销毁", "04", "复运出境", "05", "复运回境内区外", "99", "其他");
    /** 关联申报单证类型：入库（inbound/form.vue） */
    private static final Map<String, String> IN_FORM_TYPE = of("01", "径予放行申明", "02", "公服入库单", "03", "报关单", "05", "异常调整", "99", "其他");
    /** 关联申报单证类型：出库（outbound/form.vue，02/04 与入库语义不同） */
    private static final Map<String, String> OUT_FORM_TYPE = of("03", "报关单", "04", "公服出库单", "99", "其他");
    /** 单据状态（bonded.js docStatusMap） */
    private static final Map<String, String> DOC_STATUS = of("01", "草稿", "03", "审核通过", "04", "已申报", "05", "申报通过", "06", "退单", "07", "已作废");
    /** 海关状态（bonded.js customsStatusMap） */
    private static final Map<String, String> CUSTOMS_STATUS = of(
            "00", "未同步镜像", "10", "已同步镜像", "20", "已同步海关", "21", "海关处理中",
            "2Y", "海关入库成功", "2N", "海关入库失败", "22", "海关审核通过", "23", "海关转人工",
            "24", "海关退单", "29", "已作废", "90", "采集超时");
    /** 执行策略 1-备案 2-变更 3-作废 */
    private static final Map<String, String> EXECUTE_TYPE = of("1", "备案", "2", "变更", "3", "作废");
    /** 物料属性（六类标记，bonded.js materialMarkTypes） */
    private static final Map<String, String> MARK_TYPE = of(
            "1", "待维修货物", "2", "已维修货物", "3", "无法维修货物", "4", "维修用料件", "5", "旧件或坏件", "6", "边角料", "8", "维修服务费");
    /** 料件成品标志 */
    private static final Map<String, String> G_TYPE = of("I", "料件", "E", "成品", "S", "半成品");
    /** 是否保税 */
    private static final Map<String, String> IS_BONDED = of("1", "保税", "0", "非保税");
    /** 收料类型（MSO2 returnType，bonded.js returnTypes） */
    private static final Map<String, String> RETURN_TYPE = of(
            "1", "未使用料件", "5", "已维修货物", "6", "维修用料件", "7", "坏损零部件", "8", "维修服务费(自动生成)", "9", "边角料", "a", "残次品");
    /** 来源单证类型（发料/出库 goodsSourceType，BrInboundItem 注释：g/i/h，空=国内采购留空） */
    private static final Map<String, String> SOURCE_TYPE = of("g", "入库清单", "i", "工单收料", "h", "出库清单");
    /** 回执状态（br_declare_log.result_status，bonded.js declareResultMap） */
    private static final Map<String, String> RESULT_STATUS = of(
            "PENDING", "待回执", "Y", "入库成功", "N", "入库失败", "1", "通过", "2", "转人工", "3", "退单");
    /** 回执来源：1 客户端回写 / 2 主动查询（DeclareReceiptDialog.vue） */
    private static final Map<String, String> RECEIPT_SOURCE = of("1", "客户端回写", "2", "主动查询");
    /** 申报报文类型（bonded.js declareBizTypes） */
    private static final Map<String, String> BIZ_TYPE = of(
            "EPD101", "料件成品备案", "PTO2", "入库清单", "RRD2", "工单发料", "MSO2", "工单收料", "SDO2", "出库清单");

    private BondedDicts() { }

    public static String inBusiType(String code) { return label(IN_BUSI_TYPE, code); }

    public static String outBusiType(String code) { return label(OUT_BUSI_TYPE, code); }

    public static String inFormType(String code) { return label(IN_FORM_TYPE, code); }

    public static String outFormType(String code) { return label(OUT_FORM_TYPE, code); }

    public static String docStatus(String code) { return label(DOC_STATUS, code); }

    public static String customsStatus(String code) { return label(CUSTOMS_STATUS, code); }

    public static String executeType(String code) { return label(EXECUTE_TYPE, code); }

    public static String markType(String code) { return label(MARK_TYPE, code); }

    public static String gType(String code) { return label(G_TYPE, code); }

    public static String isBonded(String code) { return label(IS_BONDED, code); }

    public static String returnType(String code) { return label(RETURN_TYPE, code); }

    public static String sourceType(String code) { return label(SOURCE_TYPE, code); }

    public static String resultStatus(String code) { return label(RESULT_STATUS, code); }

    public static String receiptSource(String code) { return label(RECEIPT_SOURCE, code); }

    public static String bizType(String code) { return label(BIZ_TYPE, code); }

    /** 命中字典出「代码-中文」，未命中或代码为空则原样输出（导出口径：不编造、不填占位符） */
    private static String label(Map<String, String> dict, String code)
    {
        if (code == null || code.isEmpty()) { return ""; }
        String name = dict.get(code);
        return name == null ? code : code + "-" + name;
    }

    private static Map<String, String> of(String... kv)
    {
        Map<String, String> m = new LinkedHashMap<>();
        for (int i = 0; i + 1 < kv.length; i += 2) { m.put(kv[i], kv[i + 1]); }
        return m;
    }
}
