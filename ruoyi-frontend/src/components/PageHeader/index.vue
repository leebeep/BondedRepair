<!-- 列表页页头：标题 + 一句话描述 + 主操作插槽，建立页面信息层级 -->
<template>
  <div class="br-page-header">
    <div class="bph-text">
      <h2 class="bph-title">{{ title }}</h2>
      <p v-if="description" class="bph-desc">{{ description }}</p>
    </div>
    <div v-if="$slots.default" class="bph-actions"><slot /></div>
  </div>
</template>

<script setup name="PageHeader">
defineProps({
  title: { type: String, default: '' },
  description: { type: String, default: '' }
})
</script>

<style scoped>
.br-page-header {
  display: flex;
  align-items: flex-start;
  justify-content: space-between;
  gap: var(--br-space-4);
  margin-bottom: var(--br-space-4);
}

.bph-title {
  margin: 0;
  font-size: 18px;
  font-weight: 600;
  line-height: 1.4;
  color: var(--br-text);
}

.bph-desc {
  margin: var(--br-space-1) 0 0;
  font-size: 13px;
  color: var(--br-muted);
}

.bph-actions {
  flex-shrink: 0;
  display: flex;
  align-items: center;
  gap: var(--br-space-2);
}
</style>
