<!-- 统一空状态：文案 + 可选操作入口，列表页与弹窗内表格共用 -->
<template>
  <el-empty :description="description" :image-size="imageSize">
    <el-button v-if="actionText" type="primary" plain @click="emit('action')">{{ actionText }}</el-button>
    <slot />
  </el-empty>
</template>

<script setup name="BrEmpty">
defineProps({
  description: { type: String, default: '暂无数据' },
  actionText: { type: String, default: '' },
  imageSize: { type: Number, default: 88 }
})
const emit = defineEmits(['action'])
</script>
