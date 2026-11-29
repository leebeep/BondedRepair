<template>
  <span>{{ title }}<el-tooltip raw-content :content="html" placement="top" effect="light" popper-class="status-help-popper">
    <el-icon class="status-help" :style="{ background: color }"><QuestionFilled /></el-icon>
  </el-tooltip></span>
</template>

<script setup name="StatusHelp">
import { computed } from 'vue'
import { QuestionFilled } from '@element-plus/icons-vue'
// 列头状态帮助：问号图标 + 悬浮释义。help 支持两种形态：
// 1) 结构化对象 { intro, items: [{ code, label, desc, type }], note }（utils/bonded.js 的 *Help 文案）
//    逐行排版：徽标色与列表 el-tag 对应，弹层固定宽度不再横向拉宽
// 2) 多行纯文本（兜底，按行分段）
const props = defineProps({
  title: { type: String, default: '' },
  help: { type: [Object, String], default: '' },
  color: { type: String, default: '#64748b' }
})
const esc = s => String(s ?? '').replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;')
// 徽标配色取 element-plus 语义色变量，与 el-tag 的 type 色一致
const badgeStyle = t => {
  const v = { primary: 'primary', success: 'success', warning: 'warning', danger: 'danger', info: 'info' }[t] || 'info'
  return `color:var(--el-color-${v});background:var(--el-color-${v}-light-9);border:1px solid var(--el-color-${v}-light-7)`
}
const html = computed(() => {
  const h = props.help
  if (typeof h === 'string') {
    return String(h || '').split('\n').map(l => `<div class="shp-line">${esc(l)}</div>`).join('')
  }
  const o = h || {}
  let s = ''
  if (o.intro) s += `<div class="shp-intro">${esc(o.intro)}</div>`
  if (Array.isArray(o.items) && o.items.length) {
    s += '<div class="shp-items">' + o.items.map(it =>
      `<span class="shp-badge" style="${badgeStyle(it.type)}">${esc(it.code)} ${esc(it.label)}</span><span class="shp-desc">${esc(it.desc)}</span>`
    ).join('') + '</div>'
  }
  if (o.note) s += `<div class="shp-note">${esc(o.note)}</div>`
  return s
})
</script>

<style scoped>
.status-help {
  width: 15px;
  height: 15px;
  border-radius: 50%;
  color: #fff;
  font-size: 11px;
  cursor: help;
  margin-left: 5px;
  vertical-align: -3px;
}
</style>

<style>
/* 弹层内容经 raw-content 注入 body（teleport），样式必须全局 */
.status-help-popper {
  max-width: 430px;
  padding: 10px 14px;
  font-size: 12px;
  line-height: 1.6;
}
.status-help-popper .shp-intro {
  font-weight: 600;
  color: var(--el-text-color-primary);
  margin-bottom: 6px;
}
/* 徽标列宽取最宽徽标（max-content），描述列对齐成可扫读的两栏 */
.status-help-popper .shp-items {
  display: grid;
  grid-template-columns: max-content 1fr;
  gap: 5px 10px;
  align-items: start;
}
.status-help-popper .shp-badge {
  justify-self: start;
  white-space: nowrap;
  padding: 0 8px;
  border-radius: 4px;
  line-height: 20px;
}
.status-help-popper .shp-desc {
  color: var(--el-text-color-regular);
}
.status-help-popper .shp-note {
  margin-top: 8px;
  padding-top: 8px;
  border-top: 1px dashed var(--el-border-color);
  color: var(--el-text-color-secondary);
}
.status-help-popper .shp-line {
  margin: 3px 0;
  line-height: 1.6;
}
</style>
