<template>
  <div class="p2">
    <el-form :inline="true" :model="queryParams" class="mb8">
      <el-form-item label="收料单号"><el-input v-model="queryParams.receiveNo" placeholder="模糊查询" clearable style="width: 180px" @keyup.enter="handleQuery" /></el-form-item>
      <el-form-item label="维修工单号"><el-input v-model="queryParams.workNo" placeholder="模糊查询" clearable style="width: 150px" @keyup.enter="handleQuery" /></el-form-item>
      <el-form-item label="单据状态">
        <el-select v-model="queryParams.docStatus" placeholder="全部" clearable multiple collapse-tags style="width: 160px">
          <el-option v-for="opt in docStatusOptions" :key="opt.value" :label="opt.label" :value="opt.value" />
        </el-select>
      </el-form-item>
      <el-form-item label="海关状态">
        <el-select v-model="queryParams.customsStatus" placeholder="全部" clearable multiple collapse-tags style="width: 160px">
          <el-option v-for="c in cstOptions" :key="c.value" :label="c.label" :value="c.value" />
        </el-select>
      </el-form-item>
      <el-form-item>
        <el-button type="primary" icon="Search" @click="handleQuery">搜索</el-button>
        <el-button icon="Refresh" @click="resetQuery">重置</el-button>
      </el-form-item>
    </el-form>
    <el-row :gutter="10" class="mb8">
      <el-col :span="1.5"><el-button type="primary" plain icon="Plus" @click="handleAdd">新增</el-button></el-col>
    </el-row>
    <el-table v-loading="loading" :data="rows" @filter-change="onFilterChange">
      <el-table-column label="收料单号" prop="receiveNo" width="160" align="center">
        <template #default="s"><el-link type="primary" :underline="false" @click="handleDetail(s.row)">{{ s.row.receiveNo }}</el-link></template>
      </el-table-column>
      <el-table-column label="维修工单号" prop="workNo" width="150" align="center"/>
      <el-table-column label="物料编号" width="130" show-overflow-tooltip align="center">
        <template #default="s">{{ itemCdSummary(s.row) }}</template>
      </el-table-column>
      <el-table-column label="物料名称" min-width="150" show-overflow-tooltip align="center">
        <template #default="s">{{ itemSummary(s.row) }}</template>
      </el-table-column>
      <el-table-column label="收料日期" width="150" align="center">
        <template #default="s">
          <el-tooltip :content="fmtTimeFull(s.row.receiveTime)" placement="top"><span>{{ fmtTimeShort(s.row.receiveTime) }}</span></el-tooltip>
        </template>
      </el-table-column>
      <el-table-column label="执行策略" width="90" align="center">
        <template #default="s"><el-tag size="small" :type="{ '1': 'primary', '2': 'warning', '3': 'danger' }[s.row.executeType] || 'info'">{{ { '1': '备案', '2': '变更', '3': '作废' }[s.row.executeType] || '-' }}</el-tag></template>
      </el-table-column>
      <el-table-column width="120" align="center" column-key="docStatus" :filters="docStatusFilters">
        <template #header><StatusHelp title="单据状态" :help="docStatusHelp" /></template>
        <template #default="s">
          <el-tag :type="docStatusType(s.row.docStatus, s.row.customsStatus)" :icon="docStatusIcon(s.row.docStatus, s.row.customsStatus)">
            {{ docStatusLabel(s.row.docStatus, s.row.customsStatus) }}
          </el-tag>
        </template>
      </el-table-column>
      <el-table-column width="160" align="center" column-key="customsStatus" :filters="customsFilters">
        <template #header><StatusHelp title="海关状态" :help="customsStatusHelp" color="#0891b2" /></template>
        <template #default="s"><el-tag :type="cstType(s.row.customsStatus)" :icon="cstIcon(s.row.customsStatus)" :title="cstDesc(s.row.customsStatus)" :class="s.row.stale ? 'cst-stale' : ''" style="cursor:pointer" @click="openReceipt(s.row)">{{ cstLabel(s.row.customsStatus) }}{{ s.row.stale ? ' · 超时' : '' }}</el-tag></template>
      </el-table-column>
      <el-table-column label="操作" width="300" align="center" fixed="right">
        <template #default="s">
          <el-button v-if="canExec(s.row, '2')" link type="warning" icon="EditPen" v-hasPermi="['bonded:rcv:declare']" @click="handleDeclare('2', s.row)">变更</el-button>
          <el-button v-if="canExec(s.row, '3')" link type="danger" icon="Delete" v-hasPermi="['bonded:rcv:declare']" @click="handleDeclare('3', s.row)">作废</el-button>
          <el-button link type="primary" icon="Edit" v-hasPermi="['bonded:rcv:edit']" :disabled="!(s.row.docStatus === '01' || s.row.docStatus === '06' || (s.row.docStatus === '03' && (s.row.customsStatus === '00' || s.row.customsStatus === '10')))" @click="handleEdit(s.row)">修改</el-button>
          <el-button link type="danger" icon="Delete" v-hasPermi="['bonded:rcv:remove']" :disabled="!canDelete(s.row)" :title="deleteDisabledTitle(s.row)" @click="handleDelete(s.row)">删除</el-button>
          <el-button link type="primary" icon="CopyDocument" @click="handleCopy(s.row)">复制</el-button>
        </template>
      </el-table-column>
    </el-table>
    <pagination v-show="total > 0" :total="total" v-model:page="queryParams.pageNum" v-model:limit="queryParams.pageSize" @pagination="getList" />
    <DeclareReceiptDialog v-model="receiptVisible" biz-table="br_receive" :biz-id="receiptBizId" :biz-no="receiptBizNo" />
  </div>
</template>

<script setup name="Receive">
import { listReceive, delReceive, declareReceive } from '@/api/bonded/biz'
import StatusHelp from '../components/StatusHelp.vue'
import { cstLabel, cstType, cstIcon, cstDesc, customsStatusMap, docStatusLabel, docStatusOptions, docStatusType, docStatusIcon, docStatusHelp, customsStatusHelp, allowedExecTypes, fmtTimeShort, fmtTimeFull, enumToFilters, applyFilterChange, packListQuery } from '@/utils/bonded'
import DeclareReceiptDialog from '../components/DeclareReceiptDialog.vue'
import { useMaterialCache } from '@/composables/useMaterialCache'
const { proxy } = getCurrentInstance()
const router = useRouter()
const rows = ref([]); const loading = ref(false); const total = ref(0)
// 行内申报按钮联动：按单据状态决定是否显示 变更(2)/作废(3)；首报由保存时自动申报/批量补报承担
const canExec = (row, t) => allowedExecTypes(row).includes(t)
const { load: loadMaterialCache, cdOf } = useMaterialCache()
loadMaterialCache()
const cstOptions = Object.entries(customsStatusMap).map(([value, v]) => ({ value, label: v.label }))
const docStatusFilters = enumToFilters(docStatusOptions)
const customsFilters = enumToFilters(customsStatusMap)
const queryParams = reactive({ pageNum: 1, pageSize: 10, receiveNo: null, workNo: null, docStatus: [], customsStatus: [] })

function getList() { loading.value = true; listReceive(packListQuery(queryParams)).then(r => { rows.value = r.rows; total.value = r.total; loading.value = false }) }
function handleQuery() { queryParams.pageNum = 1; getList() }
function onFilterChange(filters) { applyFilterChange(queryParams, filters); handleQuery() }
function resetQuery() {
  Object.assign(queryParams, { pageNum: 1, pageSize: 10, receiveNo: null, workNo: null, docStatus: [], customsStatus: [] })
  handleQuery()
}

// ===== 行操作（保存即生效：单据保存成功即登记台账并按开关写入镜像库，无独立审核环节） =====

// 列表接口已带 items：materialId/materialName/materialNum/returnType/calcUnit/gModel/isBonded；物料编号由物料档案缓存补齐
function itemCd(it) { return it.materialCd || cdOf(it.materialId) || '-' }
function itemSummary(row) {
  const items = row.items || []
  const first = items[0]?.materialName || ''
  return items.length > 1 ? first + ' 等 ' + items.length + ' 行' : (first || '-')
}
function itemCdSummary(row) {
  const items = row.items || []
  const first = items.length ? itemCd(items[0]) : ''
  return items.length > 1 ? first + ' 等 ' + items.length + ' 项' : (first || '-')
}

function handleAdd() { router.push('/bonded/receive-form/index') }
function handleEdit(row) { router.push('/bonded/receive-form/index/' + row.id) }
// 复制：以历史单据为模板进入录入页（新单号/当前时间）
function handleCopy(row) { router.push({ path: '/bonded/receive-form/index', query: { copyFrom: row.id } }) }
function handleDetail(row) { router.push('/bonded/receive-detail/index/' + row.id) }
function handleDeclare(executeType, row) {
  const nameMap = { '2': '变更申请', '3': '作废申报' }
  proxy.$modal.confirm(`确认对收料单【${row.receiveNo}】执行【${nameMap[executeType]}】？申报数据将写入海关镜像表。`).then(() => declareReceive(executeType, row.id)).then(() => { getList(); proxy.$modal.msgSuccess(`${nameMap[executeType]}已提交`) }).catch(() => {})
}
// 删除口径：公服未受理建档(lastUuid 空)且海关状态在 20 已同步海关之前(00/10/90)
const DELETABLE_CUSTOMS = ['00', '10', '90']
const canDelete = row => !row.lastUuid && DELETABLE_CUSTOMS.includes(row.customsStatus)
function deleteDisabledTitle(row) {
  if (row.lastUuid) return '公服已受理建档，不可删除，请走变更/作废申报'
  if (!DELETABLE_CUSTOMS.includes(row.customsStatus)) return `海关状态【${cstLabel(row.customsStatus)}】，不可删除，请走变更/作废申报`
  return ''
}

function handleDelete(row) {
  if (!canDelete(row)) return proxy.$modal.msgError(deleteDisabledTitle(row))
  proxy.$modal.confirm(`确认删除收料单【${row.receiveNo}】？生效未申报单据删除时将自动冲销已登记的台账。`).then(() => delReceive(row.id)).then(() => { getList(); proxy.$modal.msgSuccess('删除成功') }).catch(() => {})
}
const receiptVisible = ref(false)
const receiptBizId = ref(null)
const receiptBizNo = ref('')
function openReceipt(row) {
  receiptBizId.value = row.id
  receiptBizNo.value = row.receiveNo
  receiptVisible.value = true
}

// keep-alive 缓存页：从录入页返回时重新加载数据（首次激活与 setup 的 getList 重叠，跳过）
let activatedOnce = false
onActivated(() => {
  if (activatedOnce) getList()
  activatedOnce = true
})

getList()
</script>

<style scoped>
/* 海关状态=10 已同步镜像 超时派生标红（不改库值，提醒打开客户端采集） */
.cst-stale {
  border: 1px dashed var(--el-color-danger);
  color: var(--el-color-danger);
  background: var(--el-color-danger-light-9);
}
</style>
