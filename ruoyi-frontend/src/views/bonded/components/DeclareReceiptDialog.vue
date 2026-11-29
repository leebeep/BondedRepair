<template>
  <el-dialog :model-value="modelValue" class="br-dialog" title="回执详情" width="860px" append-to-body destroy-on-close @update:model-value="v => emit('update:modelValue', v)">
    <el-descriptions :column="2" border size="small" class="mb8">
      <el-descriptions-item label="业务单据">{{ bizTable }} #{{ bizId }}</el-descriptions-item>
      <el-descriptions-item label="单号">{{ bizNo || '-' }}</el-descriptions-item>
    </el-descriptions>
    <br-table-skeleton v-if="loading && !logs.length" :rows="4" :cols="6" aria-label="申报记录加载中" />
    <br-empty v-else-if="!logs.length" description="该单据暂无申报记录" :image-size="64" />
    <div v-else v-loading="loading" class="log-list">
      <el-collapse v-model="activeNames">
        <el-collapse-item v-for="row in logs" :key="row.id" :name="row.id" :class="{ 'log-focus': isFocus(row) }">
          <template #title>
            <div class="log-head">
              <div class="log-line1">
                <span class="log-execute">{{ executeLabel(row.executeType) }}</span>
                <span class="log-biz">{{ row.bizType || '-' }}</span>
                <br-status-tag kind="result" :code="row.resultStatus" size="small" />
                <span class="log-uuid">{{ row.uuid || '预录入编号未回写' }}</span>
                <span class="log-time">{{ row.resultTime || row.createTime || '-' }}</span>
              </div>
              <div class="log-msg-summary">{{ row.msg || '暂无回执消息' }}</div>
            </div>
          </template>
          <div class="log-detail">
            <div class="detail-block">
              <div class="detail-title">回执消息</div>
              <div class="detail-msg">{{ row.msg || '-' }}</div>
            </div>
            <div class="detail-block">
              <div class="detail-title">回执时间线（记录每段回执的来源，历史不覆盖）</div>
              <el-empty v-if="!historyOf(row).length" description="暂无回执记录" :image-size="48" />
              <el-timeline v-else class="tl">
                <el-timeline-item v-for="(h, i) in historyOf(row)" :key="i"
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
            <div class="meta">
              <span class="meta-item"><em>镜像表</em>{{ row.mirrorTable || '-' }}</span>
              <span class="meta-item"><em>回执来源</em>{{ sourceLabel(row.receiptSource) }}</span>
              <span class="meta-item"><em>主动查询</em>{{ row.queryCount ? row.queryCount + ' 次' : '-' }}</span>
              <span class="meta-item"><em>申报时间</em>{{ row.createTime || '-' }}</span>
            </div>
          </div>
        </el-collapse-item>
      </el-collapse>
      <div v-if="logs.length >= PAGE_SIZE" class="limit-tip">仅显示最近 {{ PAGE_SIZE }} 条申报记录</div>
    </div>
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
  // 从申报看板进入时传入当前日志行 id：加载后自动展开该条并滚动定位
  focusId: [Number, String]
})
const emit = defineEmits(['update:modelValue'])
const PAGE_SIZE = 50
const logs = ref([])
const loading = ref(false)
const activeNames = ref([])

const isFocus = row => props.focusId != null && String(row.id) === String(props.focusId)

function executeLabel(v) {
  return { '1': '备案', '2': '变更', '3': '作废' }[v] || v || '-'
}

/** 定位到指定申报记录：展开该条 + 滚动到视口中部；无 focusId 时默认展开最新一条 */
function locateFocusRow() {
  const target = logs.value.find(isFocus) || logs.value[0]
  if (!target) return
  activeNames.value = [target.id]
  if (props.focusId != null) {
    nextTick(() => {
      document.querySelector('.log-focus')?.scrollIntoView({ block: 'center' })
    })
  }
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
.log-list { max-height: 60vh; overflow-y: auto; }
.log-head { display: flex; flex-direction: column; gap: 2px; min-width: 0; flex: 1; padding-right: 12px; }
.log-line1 { display: flex; align-items: center; gap: 10px; min-width: 0; }
.log-execute { font-weight: 600; color: var(--br-text); }
.log-biz { font-size: 12px; color: var(--br-muted); }
.log-uuid { font-size: 12px; color: var(--br-muted); overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
.log-time { margin-left: auto; font-size: 12px; color: var(--br-muted); white-space: nowrap; }
.log-msg-summary { font-size: 12px; color: var(--br-text); overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
.log-detail { padding: 4px 4px 2px 8px; }
.detail-block { margin-bottom: 12px; }
.detail-title { font-size: 12px; color: var(--br-muted); margin-bottom: 6px; }
.detail-msg { font-size: 13px; color: var(--br-text); word-break: break-word; }
.meta { display: flex; flex-wrap: wrap; gap: 4px 18px; font-size: 12px; border-top: 1px dashed var(--el-border-color-lighter); padding-top: 8px; }
.meta-item { color: var(--br-muted); }
.meta-item em { font-style: normal; color: var(--br-muted); margin-right: 4px; }
.tl { padding-left: 4px; }
.tl-result { margin-left: 6px; }
.tl-msg { margin-left: 6px; font-size: 12px; color: var(--br-muted); word-break: break-word; }
.limit-tip { margin-top: var(--br-space-2); font-size: 12px; color: var(--br-muted); }
:deep(.el-collapse-item__header) { align-items: flex-start; height: auto; min-height: 40px; padding-top: 4px; line-height: 1.5; }
:deep(.el-collapse-item.log-focus > .el-collapse-item__header) { background: var(--el-color-primary-light-9); }
</style>
