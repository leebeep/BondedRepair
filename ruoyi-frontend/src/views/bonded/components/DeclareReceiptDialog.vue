<template>
  <el-dialog :model-value="modelValue" title="回执详情" width="860px" append-to-body destroy-on-close @update:model-value="v => emit('update:modelValue', v)">
    <el-descriptions :column="2" border size="small" class="mb8">
      <el-descriptions-item label="业务单据">{{ bizTable }} #{{ bizId }}</el-descriptions-item>
      <el-descriptions-item label="单号">{{ bizNo || '-' }}</el-descriptions-item>
    </el-descriptions>
    <el-table v-loading="loading" :data="logs" size="small" border empty-text="暂无申报记录">
      <el-table-column type="expand">
        <template #default="s">
          <div class="tl-wrap">
            <div class="tl-title">回执时间线（记录每段回执的来源，历史不覆盖）</div>
            <el-empty v-if="!historyOf(s.row).length" description="暂无回执记录" :image-size="48" />
            <el-timeline v-else class="tl">
              <el-timeline-item v-for="(h, i) in historyOf(s.row)" :key="i"
                :type="h.resultStatus && h.resultStatus !== '' ? 'success' : 'primary'"
                :hollow="!h.resultStatus" :timestamp="h.resultTime || '-'">
                <el-tag size="small" :type="h.source === '2' ? 'warning' : 'primary'">{{ { '1': '客户端回写', '2': '主动查询' }[h.source] || '未知来源' }}</el-tag>
                <span v-if="h.resultStatus" class="tl-result">
                  <el-tag size="small" :type="declResultType(h.resultStatus)">{{ declResultLabel(h.resultStatus) }}</el-tag>
                </span>
                <span class="tl-msg">{{ h.msg || (h.resultStatus ? '' : '海关受理，预录入编号回写') }}</span>
              </el-timeline-item>
            </el-timeline>
          </div>
        </template>
      </el-table-column>
      <el-table-column label="报文类型" prop="bizType" width="90" align="center" />
      <el-table-column label="执行类型" width="80" align="center">
        <template #default="s">{{ { '1': '备案', '2': '变更', '3': '作废' }[s.row.executeType] || s.row.executeType }}</template>
      </el-table-column>
      <el-table-column label="预录入编号" prop="uuid" width="160" show-overflow-tooltip align="center"/>
      <el-table-column label="镜像表" prop="mirrorTable" width="100" show-overflow-tooltip align="center"/>
      <el-table-column label="回执状态" width="110" align="center">
        <template #default="s"><el-tag :type="declResultType(s.row.resultStatus || 'PENDING')">{{ declResultLabel(s.row.resultStatus || 'PENDING') }}</el-tag></template>
      </el-table-column>
      <el-table-column label="回执来源" width="100" align="center">
        <template #default="s">
          <el-tag v-if="s.row.receiptSource" size="small" :type="s.row.receiptSource === '2' ? 'warning' : 'primary'">{{ { '1': '客户端回写', '2': '主动查询' }[s.row.receiptSource] }}</el-tag>
          <span v-else>-</span>
        </template>
      </el-table-column>
      <el-table-column label="主动查询" width="90" align="center">
        <template #default="s"><span v-if="s.row.queryCount">{{ s.row.queryCount }} 次</span><span v-else>-</span></template>
      </el-table-column>
      <el-table-column label="回执消息" prop="msg" min-width="140" show-overflow-tooltip align="center"/>
      <el-table-column label="回执时间" prop="resultTime" width="150" align="center"/>
      <el-table-column label="申报时间" prop="createTime" width="150" align="center"/>
    </el-table>
    <template #footer><el-button @click="emit('update:modelValue', false)">关 闭</el-button></template>
  </el-dialog>
</template>

<script setup name="DeclareReceiptDialog">
import { listDeclareLog } from '@/api/bonded/biz'
import { declResultLabel, declResultType } from '@/utils/bonded'

const props = defineProps({
  modelValue: Boolean,
  bizTable: String,
  bizId: [Number, String],
  bizNo: String
})
const emit = defineEmits(['update:modelValue'])
const logs = ref([])
const loading = ref(false)

/** 解析 receipt_history JSON 数组（[{source,resultStatus,msg,resultTime}]），失败返回空 */
function historyOf(row) {
  if (!row || !row.receiptHistory) return []
  try { return JSON.parse(row.receiptHistory) || [] } catch (e) { return [] }
}

function load() {
  if (!props.bizId) { logs.value = []; return }
  loading.value = true
  listDeclareLog({ bizTable: props.bizTable, bizId: props.bizId, pageNum: 1, pageSize: 50 }).then(r => {
    logs.value = r.rows || []
    loading.value = false
  }).catch(() => { loading.value = false })
}

watch(() => props.modelValue, v => { if (v) load() })
</script>

<style scoped>
.tl-wrap { padding: 6px 12px 10px 24px; }
.tl-title { font-size: 12px; color: #64748b; margin-bottom: 8px; }
.tl { padding-left: 4px; }
.tl-result { margin-left: 6px; }
.tl-msg { margin-left: 6px; font-size: 12px; color: #64748b; }
</style>
