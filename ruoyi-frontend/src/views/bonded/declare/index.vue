<template>
  <div class="p2">
    <page-header title="联网看板" description="每张单向海关报到哪一步了：待采集 → 已申报 → 通过／退单，附每步时间" :help="{ intro: '超时标红＝企业那台装客户端的电脑没开机', note: '开机后系统自动继续采集' }" />
    <!-- 自动申报开关 + 补偿操作 -->
    <el-card shadow="never" class="mb16">
      <div class="switch-bar">
        <div class="switch-left">
          <span class="switch-title">自动申报</span>
          <el-switch v-model="autoPush" :disabled="!canEdit" @change="onSwitchChange" />
          <span class="switch-desc">{{ autoPush ? '开：单据审核通过 / 物料保存后自动申报（写入镜像库），由海关客户端采集' : '关：单据滞留待申报，可通过【立即补报待申报】人工申报' }}</span>
        </div>
        <div class="switch-actions">
          <template v-if="canEdit">
            <el-button icon="Refresh" :loading="pushing" :disabled="!autoPush" :title="autoPush ? '将开关关闭期间滞留的待申报单据（审核通过但未写入镜像库）批量补报' : '自动申报已关闭，开关打开后才可补报'" @click="onPushPending">立即补报待申报</el-button>
            <el-tooltip :disabled="queryReady" content="主动查询不可用：公服查询接口未配置完整。公服平台注册后，在 参数设置 填写 br.query.api.appKey 与 br.query.api.privateKey（接口地址已预置），保存后约 1 分钟内自动启用" placement="top">
              <span style="margin-left: 12px; display: inline-block">
                <el-button icon="Search" :loading="querying" :disabled="!queryReady || querying" @click="onQueryReceipt">立即主动查询</el-button>
              </span>
            </el-tooltip>
          </template>
          <el-button icon="InfoFilled" :style="canEdit ? 'margin-left: 12px' : ''" @click="legendOpen = true">状态图例</el-button>
        </div>
      </div>
    </el-card>

    <!-- 状态图例弹窗（三组分栏小表格，组名表达主语；窄屏自动堆叠） -->
    <el-dialog v-model="legendOpen" title="状态图例" width="900px" append-to-body>
      <div class="legend-tables">
        <div class="legend-table">
          <div class="legend-caption sync">系统链路</div>
          <table>
            <tbody>
              <tr><td class="lg-key"><span class="lg-tag info">未同步镜像</span></td><td class="lg-val">尚未写入镜像库</td></tr>
              <tr><td class="lg-key"><span class="lg-tag primary">已同步镜像</span></td><td class="lg-val">等客户端采集；超时标红提醒打开客户端</td></tr>
              <tr><td class="lg-key"><span class="lg-tag cyan">已同步海关</span></td><td class="lg-val">海关已受理，可主动查询</td></tr>
              <tr><td class="lg-key"><span class="lg-tag danger">采集超时</span></td><td class="lg-val">历史遗留状态，收到回执后自动归位</td></tr>
            </tbody>
          </table>
        </div>
        <div class="legend-table">
          <div class="legend-caption cst">海关侧</div>
          <table>
            <tbody>
              <tr><td class="lg-key"><span class="lg-tag warn">海关处理中</span></td><td class="lg-val">收到处理中回执，等最终结果，可主动查询</td></tr>
              <tr><td class="lg-key"><span class="lg-tag success">入库成功/审核通过</span></td><td class="lg-val">海关终态成功</td></tr>
              <tr><td class="lg-key"><span class="lg-tag danger">入库失败/退单</span></td><td class="lg-val">查看回执消息，改单后变更重报</td></tr>
              <tr><td class="lg-key"><span class="lg-tag warn">海关转人工</span></td><td class="lg-val">等海关人工审核结果</td></tr>
              <tr><td class="lg-key"><span class="lg-tag info">已作废</span></td><td class="lg-val">归档，不可再报</td></tr>
            </tbody>
          </table>
        </div>
        <div class="legend-table">
          <div class="legend-caption danger">异常处置</div>
          <table>
            <tbody>
              <tr><td class="lg-key"><span class="lg-tag stale">已同步镜像·超时</span></td><td class="lg-val">打开客户端采集 → 仍无回执联系运维</td></tr>
              <tr><td class="lg-key"><span class="lg-tag cyan">已受理/处理中超30分钟</span></td><td class="lg-val">点【主动查询】（当日每单≤10次）→ 仍无联系运维</td></tr>
              <tr><td class="lg-key"><span class="lg-tag danger">入库失败 / 退单</span></td><td class="lg-val">查看回执错误信息 → 修改单据 → 变更重报</td></tr>
            </tbody>
          </table>
        </div>
      </div>
    </el-dialog>

    <!-- 采集状态看板（按报文类型） -->
    <el-tabs v-model="activeTab" class="mb8">
      <el-tab-pane label="日志清单" name="logs" />
      <el-tab-pane label="统计概览" name="stats" />
    </el-tabs>

    <div v-show="activeTab === 'stats'">
    <el-row :gutter="10" class="mb8">
      <el-col :xs="12" :md="4" :lg="4" v-for="b in bizTypes" :key="b.value">
        <el-card shadow="hover" class="board-card">
          <template #header><b>{{ b.value }}</b> {{ b.label }}<span class="flow-tag sync">→ 系统申报</span></template>
          <div v-if="syncBoard[b.value]">
            <div v-for="s in customsOrder" :key="s" class="board-line">
              <el-tag :type="customsType(s)" size="small">{{ customsLabel(s) }}</el-tag>
              <span class="board-cnt" v-loading="!syncBoard[b.value]">{{ syncBoard[b.value][s] || 0 }}</span>
            </div>
          </div>
          <div v-else class="board-empty">暂无数据</div>
        </el-card>
      </el-col>
    </el-row>

    <!-- 回执结果看板（镜像回执），点击状态行可跳到日志清单过滤 -->
    <el-row :gutter="10" class="mb8">
      <el-col :xs="12" :md="4" :lg="4" v-for="b in bizTypes" :key="'r' + b.value">
        <el-card shadow="hover" class="board-card">
          <template #header><b>{{ b.value }}</b><span class="flow-tag rcv">← 海关回执</span></template>
          <div v-if="board[b.value]">
            <div v-for="(v, k) in board[b.value]" :key="k" class="board-line clickable" title="点击按该回执状态过滤日志清单" @click="filterLogsByStatus(k)">
              <el-tag :type="declResultType(k)" :icon="declResultIcon(k)" size="small">{{ declResultLabel(k) }}</el-tag>
              <span class="board-cnt">{{ v }}</span>
            </div>
          </div>
          <div v-else class="board-empty">暂无回执</div>
        </el-card>
      </el-col>
    </el-row>

    </div>

    <div v-show="activeTab === 'logs'">
        <el-form :inline="true" label-width="90px">
      <el-form-item label="申报时间">
        <el-date-picker v-model="logDateRange" type="daterange" value-format="YYYY-MM-DD" range-separator="-" start-placeholder="开始" end-placeholder="结束" style="width: 240px" />
      </el-form-item>
      <el-form-item label="单证编号">
        <el-input v-model="logQuery.bizNo" clearable placeholder="入库/发料/收料/出库单号" style="width: 190px" @keyup.enter="getLogs" />
      </el-form-item>
      <el-form-item label="预录入编号">
        <el-input v-model="logQuery.uuid" clearable placeholder="海关回执编号，可不填完整" style="width: 180px" @keyup.enter="getLogs" />
      </el-form-item>
      <el-form-item label="执行类型">
        <el-select v-model="logQuery.executeTypeList" clearable multiple collapse-tags placeholder="全部" style="width: 140px">
          <el-option label="备案" value="1" /><el-option label="变更" value="2" /><el-option label="作废" value="3" />
        </el-select>
      </el-form-item>
      <el-form-item label="回执状态">
        <el-select v-model="logQuery.resultStatusList" clearable multiple collapse-tags placeholder="全部" style="width: 170px">
          <el-option v-for="r in resultStatusOptions" :key="r.value" :label="r.label" :value="r.value" />
        </el-select>
      </el-form-item>
      <el-form-item>
        <el-button type="primary" icon="Search" @click="getLogs">查询</el-button>
        <el-button icon="Refresh" @click="resetLogs">重置</el-button>
      </el-form-item>
    </el-form>

    <el-row :gutter="10" class="mb8">
      <el-col :span="1.5"><el-button type="info" plain icon="Download" v-hasPermi="['bonded:declare:list']" @click="handleExport">{{ exportText }}</el-button></el-col>
    </el-row>

    <br-table-skeleton v-if="firstLoading" :rows="6" :cols="8" />
    <el-table v-else ref="logsTableRef" v-loading="loading" :data="logs" row-key="id" @filter-change="onFilterChange" @selection-change="s => logSelection = s">
      <template #empty><br-empty description="暂无申报记录" /></template>
      <el-table-column type="selection" width="46" align="center" :reserve-selection="true" />
      <el-table-column label="报文类型" prop="bizType" width="100" align="center" column-key="bizType" :filters="bizTypeFilters" />
      <el-table-column label="单证类型" width="130" align="center">
        <template #default="s">{{ bizLabel(s.row.bizType) }}</template>
      </el-table-column>
      <el-table-column label="单证编号" min-width="180" show-overflow-tooltip align="center">
        <template #default="s">
          <el-link v-if="s.row.bizId" type="primary" :underline="false" @click="goDoc(s.row)">{{ s.row.bizNo || (s.row.bizTable + ' #' + s.row.bizId) }}</el-link>
          <span v-else>{{ s.row.bizNo || '-' }}</span>
        </template>
      </el-table-column>
      <el-table-column label="执行类型" width="110" align="center" column-key="executeType" :filters="executeTypeFilters">
        <template #default="s">{{ { '1': '备案', '2': '变更', '3': '作废' }[s.row.executeType] || s.row.executeType }}</template>
      </el-table-column>
      <el-table-column label="预录入编号" prop="uuid" width="190" show-overflow-tooltip align="center">
        <template #default="s">{{ s.row.uuid || '-' }}</template>
      </el-table-column>
      <el-table-column label="申报时间" width="150" align="center">
        <template #default="s">
          <el-tooltip :content="fmtTimeFull(s.row.createTime)" placement="top"><span>{{ fmtTimeShort(s.row.createTime) }}</span></el-tooltip>
        </template>
      </el-table-column>
      <el-table-column width="130" align="center" column-key="resultStatus" :filters="resultStatusFilters">
        <template #header><StatusHelp title="回执状态" :help="receiptStatusHelp" /></template>
        <template #default="s"><br-status-tag kind="result" :code="s.row.resultStatus" /></template>
      </el-table-column>
      <el-table-column label="回执时间" width="150" align="center">
        <template #default="s">
          <el-tooltip :content="fmtTimeFull(s.row.resultTime)" placement="top"><span>{{ s.row.resultTime ? fmtTimeShort(s.row.resultTime) : '-' }}</span></el-tooltip>
        </template>
      </el-table-column>
      <el-table-column label="回执消息" prop="msg" min-width="200" show-overflow-tooltip align="center">
        <template #default="s">{{ s.row.msg || '-' }}</template>
      </el-table-column>
      <el-table-column label="操作" width="100" align="center" fixed="right">
        <template #default="s">
          <el-button link type="primary" @click="openReceipt(s.row)">回执详情</el-button>
        </template>
      </el-table-column>
    </el-table>
    <pagination v-show="logTotal > 0" :total="logTotal" v-model:page="logQuery.pageNum" v-model:limit="logQuery.pageSize" @pagination="getLogs" />

    <!-- 回执详情：复用业务列表页同一弹窗组件（含回执时间线），focus-id 定位当前条 -->
    <DeclareReceiptDialog v-model="receiptOpen" :biz-table="receiptRow?.bizTable" :biz-id="receiptRow?.bizId" :biz-no="receiptRow?.bizNo" :focus-id="receiptRow?.id" />
    </div>
  </div>
</template>

<script setup name="DeclareBoard">
import { declareBoard, listDeclareLog, getPushSwitch, setPushSwitch, pushPending, queryReceipt, queryStatus, syncBoard as fetchSyncBoard } from '@/api/bonded/biz'
import { declareBizTypes as bizTypes, declareResultMap, declResultLabel, declResultType, declResultIcon, receiptStatusHelp, fmtTimeShort, fmtTimeFull, enumToFilters, applyFilterChange, packListQuery, exportFileName } from '@/utils/bonded'
import StatusHelp from '../components/StatusHelp.vue'
import BrStatusTag from '../components/BrStatusTag.vue'
import DeclareReceiptDialog from '../components/DeclareReceiptDialog.vue'
import useUserStore from '@/store/modules/user'
import { ElMessage } from 'element-plus'

const board = ref({})
const activeTab = ref('logs')
// 状态图例弹窗开关
const legendOpen = ref(false)
const logs = ref([]); const loading = ref(false); const logTotal = ref(0)
// 首次进页显示骨架，之后的查询/翻页沿用表格转圈（避免近即时操作闪烁）
const firstLoading = ref(true)
const logQuery = reactive({ pageNum: 1, pageSize: 10, bizTypeList: [], resultStatusList: [], bizNo: null, uuid: null, executeTypeList: [] })
const logDateRange = ref([])
const logsTableRef = ref(null)
// 勾选导出：logSelection 非空只导所选日志，否则导当前筛选命中的全部
const logSelection = ref([])
const exportText = computed(() => logSelection.value.length ? `导出（所选 ${logSelection.value.length} 条）` : `导出（全部 ${logTotal.value} 条）`)

// 表头列筛选项（与顶部下拉共用同一参数）
const bizTypeFilters = enumToFilters(bizTypes)
const executeTypeFilters = enumToFilters([{ value: '1', label: '备案' }, { value: '2', label: '变更' }, { value: '3', label: '作废' }])
const resultStatusFilters = enumToFilters(declareResultMap)
const resultStatusOptions = resultStatusFilters.map(f => ({ value: f.value, label: f.text }))

// 单证类型标签 / 单证详情跳转路由（EPD101 → 物料详情）
const bizLabel = v => (bizTypes.find(b => b.value === v) || {}).label || v || '-'
const docRouteMap = {
  EPD101: '/bonded/material-detail/index/',
  PTO2: '/bonded/inbound-detail/index/',
  RRD2: '/bonded/issue-detail/index/',
  MSO2: '/bonded/receive-detail/index/',
  SDO2: '/bonded/outbound-detail/index/'
}
const router = useRouter()
function goDoc(row) { const base = docRouteMap[row.bizType]; if (base && row.bizId) router.push(base + row.bizId) }

// 回执详情弹窗
const receiptOpen = ref(false)
const receiptRow = ref(null)
function openReceipt(row) { receiptRow.value = row; receiptOpen.value = true }

// 自动申报开关
const autoPush = ref(false)
const canEdit = ref(false)
const pushing = ref(false)
const querying = ref(false)
// 主动查询可用性：公服 url/appKey 已配置才启用按钮
const queryReady = ref(false)
function getQueryStatus() {
  queryStatus().then(r => { queryReady.value = !!r.data }).catch(() => { queryReady.value = false })
}

// 海关采集状态标签
const customsMap = {
  '00': { label: '未同步镜像', type: 'info' },
  '10': { label: '待采集', type: 'primary' },
  '20': { label: '已采集', type: 'primary' },
  '21': { label: '申报中', type: 'warning' },
  '90': { label: '采集超时', type: 'danger' },
  '2Y': { label: '通过', type: 'success' },
  '22': { label: '通过', type: 'success' },
  '2N': { label: '退单', type: 'danger' },
  '23': { label: '退单', type: 'danger' },
  '24': { label: '退单', type: 'danger' },
  '29': { label: '已作废', type: 'info' }
}
const customsOrder = ['00', '10', '20', '21', '90', '2Y', '22', '2N', '24', '29']
const customsLabel = k => customsMap[k]?.label || k
const customsType = k => customsMap[k]?.type || 'info'

const syncBoard = ref({})

function getBoard() {
  declareBoard().then(r => {
    const m = {}
    for (const row of r.data) {
      const key = row.bizType; const st = row.resultStatus || 'PENDING'
      if (!m[key]) { m[key] = {} }
      m[key][st] = Number(row.cnt)
    }
    board.value = m
  })
}

function getSyncBoard() {
  fetchSyncBoard().then(r => {
    const m = {}
    for (const row of r.data) {
      const key = row.bizType
      if (!m[key]) { m[key] = {} }
      m[key][row.k] = Number(row.cnt)
    }
    syncBoard.value = m
  })
}

function getLogs() {
  loading.value = true
  const [beginTime, endTime] = logDateRange.value || []
  listDeclareLog({ ...packListQuery(logQuery), beginTime: beginTime || null, endTime: endTime || null }).then(r => { logs.value = r.rows; logTotal.value = r.total; loading.value = false; firstLoading.value = false })
}

// 表头列筛选（远端）：勾选值写入 logQuery 对应 xxxList，按全量数据过滤
function onFilterChange(filters) { applyFilterChange(logQuery, filters); logQuery.pageNum = 1; getLogs() }

// 重置清条件、保留每页条数；顶部多选与表头筛选共用 xxxList，一并清空
function resetLogs() {
  Object.assign(logQuery, { pageNum: 1, bizTypeList: [], resultStatusList: [], executeTypeList: [], bizNo: null, uuid: null })
  logDateRange.value = []
  logsTableRef.value?.clearSelection()
  logsTableRef.value?.clearFilter()
  logSelection.value = []
  getLogs()
}

// 导出申报日志（单 sheet）：勾选直接下载所选，未勾选先确认再导当前筛选命中的全部
function handleExport() {
  const ids = logSelection.value.map(s => s.id)
  const [beginTime, endTime] = logDateRange.value || []
  const params = ids.length ? { ids: ids.join(',') } : { ...packListQuery(logQuery), beginTime: beginTime || null, endTime: endTime || null }
  const run = () => proxy.download('/bonded/declare/log/export', params, exportFileName('申报日志', ids.length))
  if (ids.length) return run()
  if (!logTotal.value) return proxy.$modal.msgError('当前筛选没有可导出的申报日志，请调整筛选条件')
  proxy.$modal.confirm(`未勾选记录，将导出当前筛选命中的 ${logTotal.value} 条申报日志，是否继续？`).then(run).catch(() => {})
}

// 看板联动：点击回执结果状态 → 切到日志清单并按该状态过滤
function filterLogsByStatus(k) {
  activeTab.value = 'logs'
  logQuery.resultStatusList = [k]
  logQuery.pageNum = 1
  getLogs()
}

function initSwitch() {
  getPushSwitch().then(r => { autoPush.value = r.data === true })
  // 有编辑权限才显示开关操作（无权限时接口 403，按钮隐藏即可）
  canEdit.value = useUserStore().permissions.some(p => p === '*:*:*' || p === 'bonded:declare:edit')
}

function onSwitchChange(v) {
  setPushSwitch(v).then(() => {
    ElMessage.success(v ? '自动申报已开启：审核通过/物料保存将自动申报（写入镜像库）' : '自动申报已关闭：单据滞留待申报，可随时补报')
  }).catch(() => { autoPush.value = !v })
}

function onPushPending() {
  pushing.value = true
  pushPending().then(r => {
    ElMessage.success(r.msg)
    getSyncBoard()
  }).finally(() => { pushing.value = false })
}

function onQueryReceipt() {
  querying.value = true
  queryReceipt().then(r => {
    ElMessage.success(r.msg)
  }).finally(() => { querying.value = false })
}

initSwitch()
getBoard(); getSyncBoard(); getLogs(); getQueryStatus()
// 60s 自动刷新看板
setInterval(() => { getBoard(); getSyncBoard(); getQueryStatus() }, 60000)
</script>

<style scoped>
.mb16 { margin-bottom: 16px; }
.switch-bar { display: flex; align-items: center; justify-content: space-between; flex-wrap: wrap; gap: 12px; }
.switch-title { font-weight: 600; margin-right: 8px; }
.switch-desc { color: var(--el-text-color-secondary); font-size: 12px; margin-left: 10px; }
.board-line { display: flex; justify-content: space-between; align-items: center; padding: 3px 0; }
.board-line.clickable { cursor: pointer; border-radius: 4px; padding: 3px 6px; transition: background-color 0.15s; }
.board-line.clickable:hover { background: var(--el-fill-color-light); }
.board-cnt { font-weight: bold; font-size: 15px; }
.board-empty { color: var(--el-text-color-secondary); font-size: 13px; }
.flow-tag { float: right; font-size: 11px; color: var(--el-text-color-secondary); font-weight: normal; }
.flow-tag.sync { color: var(--el-color-primary); }
.flow-tag.rcv { color: var(--el-color-success); margin-left: 8px; }

/* 图例弹窗：三组分栏小表格，固定两列（状态 | 说明），行底线分隔；窄屏自动换行堆叠 */
.legend-tables { display: flex; align-items: flex-start; gap: 16px; flex-wrap: wrap; }
.legend-table { flex: 1 1 300px; min-width: 0; }
.legend-caption { font-size: 13px; font-weight: 600; padding-left: 8px; border-left: 3px solid; margin-bottom: 4px; }
.legend-caption.sync { color: var(--el-color-primary); border-color: var(--el-color-primary); }
.legend-caption.cst { color: #0891b2; border-color: #0891b2; }
.legend-caption.danger { color: var(--el-color-danger); border-color: var(--el-color-danger); }
.legend-table table { width: 100%; border-collapse: collapse; font-size: 12px; line-height: 1.5; }
.legend-table td { padding: 5px 8px 5px 0; border-bottom: 1px solid var(--el-border-color-lighter); vertical-align: middle; }
.legend-table tr:last-child td { border-bottom: none; }
.lg-key { width: 130px; white-space: nowrap; }
.lg-val { color: var(--el-text-color-secondary); }
.lg-tag { display: inline-flex; padding: 1px 8px; border-radius: 4px; font-size: 12px; white-space: nowrap; }
.lg-tag.info { color: var(--el-text-color-secondary); background: var(--el-fill-color-light); }
.lg-tag.primary { color: var(--el-color-primary); background: var(--el-color-primary-light-9); }
.lg-tag.cyan { color: #0891b2; background: rgba(8, 145, 178, 0.08); }
.lg-tag.warn { color: var(--el-color-warning); background: var(--el-color-warning-light-9); }
.lg-tag.success { color: var(--el-color-success); background: var(--el-color-success-light-9); }
.lg-tag.danger { color: var(--el-color-danger); background: var(--el-color-danger-light-9); }
.lg-tag.stale { color: var(--el-color-danger); background: var(--el-color-danger-light-9); border: 1px dashed var(--el-color-danger); }
</style>