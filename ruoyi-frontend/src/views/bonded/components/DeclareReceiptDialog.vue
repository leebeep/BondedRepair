<template>
  <el-dialog :model-value="modelValue" class="br-dialog" title="回执详情" width="860px" append-to-body destroy-on-close @update:model-value="v => emit('update:modelValue', v)">
    <el-descriptions :column="2" border size="small" class="mb8">
      <el-descriptions-item label="业务单据">{{ bizTable }} #{{ bizId }}</el-descriptions-item>
      <el-descriptions-item label="单号">{{ bizNo || '-' }}</el-descriptions-item>
    </el-descriptions>
    <br-table-skeleton v-if="loading && !logs.length" :rows="4" :cols="6" aria-label="申报记录加载中" />
    <el-table v-else ref="tableRef" v-loading="loading" :data="logs" size="small" border :row-class-name="focusRowClass">
      <template #empty><br-empty description="该单据暂无申报记录" :image-size="64" /></template>
      <el-table-column type="expand">
        <template #default="s">
          <div class="tl-wrap">
            <div class="meta">
              <span class="meta-item"><em>镜像表</em>{{ s.row.mirrorTable || '-' }}</span>
              <span class="meta-item"><em>回执来源</em>{{ sourceLabel(s.row.receiptSource) }}</span>
              <span class="meta-item"><em>主动查询</em>{{ s.row.queryCount ? s.row.queryCount + ' 次' : '-' }}</span>
              <span class="meta-item"><em>申报时间</em>{{ s.row.createTime || '-' }}</span>
            </div>
            <div class="tl-title">回执时间线（记录每段回执的来源，历史不覆盖）</div>
            <el-empty v-if="!historyOf(s.row).length" description="暂无回执记录" :image-size="48" />
            <el-timeline v-else class="tl">
              <el-timeline-item v-for="(h, i) in historyOf(s.row)" :key="i"
                :type="h.resultStatus && h.resultStatus !== '' ? 'success' : 'primary'"
                :hollow="!h.resultStatus" :timestamp="h.resultTime || '-'">
                <el-tag size="small" :type="h.source === '2' ? 'warning' : 'primary'">{{ sourceLabel(h.source) }}</el-tag>
                <span v-if="h.resultStatus" class="tl-result">
                  <br-status-tag kind="result" :code="h.resultStatus" size="small" />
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
      <el-table-column label="回执状态" width="110" align="center">
        <template #default="s"><br-status-tag kind="result" :code="s.row.resultStatus" size="small" /></template>
      </el-table-column>
      <el-table-column label="预录入编号" prop="uuid" width="170" show-overflow-tooltip align="center"/>
      <el-table-column label="回执消息" prop="msg" min-width="150" show-overflow-tooltip align="center"/>
      <el-table-column label="回执时间" prop="resultTime" width="150" align="center"/>
    </el-table>
    <div v-if="logs.length >= PAGE_SIZE" class="limit-tip">仅显示最近 {{ PAGE_SIZE }} 条申报记录</div>
    <template #footer><el-button @click="emit('update:modelValue', false)">关 闭</el-button></template>
  </el-dialog>
</template>

<script setup name="DeclareReceiptDialog">
import { listDeclareLog } from '@/api/bonded/biz'
import BrStatusTag from './BrStatusTag.vue'

const props = defineProps({
  modelValue: Boolean,
  bizTable: String,
  bizId: [Number, String],
  bizNo: String,
  // 从申报看板进入时传入当前日志行 id：加载后自动展开该行时间线并滚动定位
  focusId: [Number, String]
})
const emit = defineEmits(['update:modelValue'])
const PAGE_SIZE = 50
const logs = ref([])
const loading = ref(false)
const tableRef = ref(null)

const focusRowClass = ({ row }) =>
  props.focusId != null && String(row.id) === String(props.focusId) ? 'log-focus' : ''

/** 定位到指定申报记录：展开时间线 + 滚动到视口中部 */
function locateFocusRow() {
  if (props.focusId == null) return
  const row = logs.value.find(r => String(r.id) === String(props.focusId))
  if (!row) return
  tableRef.value?.toggleRowExpansion(row, true)
  nextTick(() => {
    tableRef.value?.$el.querySelector('.log-focus')?.scrollIntoView({ block: 'center' })
  })
}

/** 回执来源文案：1 客户端回写 / 2 主动查询 */
function sourceLabel(v) {
  if (!v) return '-'
  return { '1': '客户端回写', '2': '主动查询' }[v] || '未知来源'
}

/** 解析 receipt_history JSON 数组（[{source,resultStatus,msg,resultTime}]），失败返回空 */
function historyOf(row) {
  if (!row || !row.receiptHistory) return []
  try { return JSON.parse(row.receiptHistory) || [] } catch (e) { return [] }
}

function load() {
  if (!props.bizId) { logs.value = []; return }
  loading.value = true
  listDeclareLog({ bizTable: props.bizTable, bizId: props.bizId, pageNum: 1, pageSize: PAGE_SIZE }).then(r => {
    logs.value = r.rows || []
    loading.value = false
    locateFocusRow()
  }).catch(() => { loading.value = false })
}

// 关闭后焦点回归打开弹窗的元素（状态 tag / 回执详情按钮），键盘用户不必重新 Tab 整页
let opener = null
watch(() => props.modelValue, v => {
  if (v) {
    opener = document.activeElement
    load()
  } else {
    const back = opener
    opener = null
    nextTick(() => { if (back && typeof back.focus === 'function') back.focus() })
  }
})
</script>

<style scoped>
.tl-wrap { padding: 6px 12px 10px 24px; }
.meta { display: flex; flex-wrap: wrap; gap: 6px 18px; font-size: 12px; margin-bottom: 10px; }
.meta-item { color: var(--br-text); }
.meta-item em { font-style: normal; color: var(--br-muted); margin-right: 4px; }
.tl-title { font-size: 12px; color: var(--br-muted); margin-bottom: 8px; }
.tl { padding-left: 4px; }
.tl-result { margin-left: 6px; }
.tl-msg { margin-left: 6px; font-size: 12px; color: var(--br-muted); word-break: break-word; }
.limit-tip { margin-top: var(--br-space-2); font-size: 12px; color: var(--br-muted); }
:deep(.el-table__row.log-focus > td.el-table__cell) { background: var(--el-color-primary-light-9); }
</style>
