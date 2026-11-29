package com.ruoyi.bonded.mapper;

import java.util.List;
import org.apache.ibatis.annotations.Param;
import com.ruoyi.bonded.domain.BrOutbound;
import com.ruoyi.bonded.domain.BrOutboundItem;

/**
 * 出库单 Mapper（SDO2）
 */
public interface BrOutboundMapper
{
    public BrOutbound selectById(@Param("id") Long id);

    public List<BrOutbound> selectList(BrOutbound outbound);

    public BrOutbound selectByOutboundNo(@Param("outboundNo") String outboundNo);

    /** 按outboundNo查询（含软删除行，用于编号占用校验的友好提示） */
    public BrOutbound selectByOutboundNoAny(@Param("outboundNo") String outboundNo);

    /** 按前缀查最大出库单号（自动编号流水用，含逻辑删除行避免流水撞号） */
    public String selectMaxOutboundNoByPrefix(@Param("prefix") String prefix);

    public int insert(BrOutbound outbound);

    public int update(BrOutbound outbound);

    public int deleteByIds(@Param("ids") Long[] ids);

    public List<BrOutboundItem> selectItemsByOutboundId(@Param("outboundId") Long outboundId);

    /** 导出用：按单据 id 集合批查明细 */
    public List<BrOutboundItem> selectItemsForExport(@Param("ids") List<Long> ids);

    public int insertItem(BrOutboundItem item);

    public int deleteItemsByOutboundId(@Param("outboundId") Long outboundId);

    public int updateDeclareResult(@Param("id") Long id, @Param("uuid") String uuid,
            @Param("docStatus") String docStatus, @Param("customsStatus") String customsStatus,
            @Param("executeType") String executeType);
}
