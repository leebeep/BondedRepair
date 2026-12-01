// 企业 SOP 文档截图脚本：无头浏览器登录 localhost，实拍一票闭环各节点页面
// 前置：本地前后端已启动（start-all.ps1），且库内为官方示例数据
// 运行：npm i -D playwright && npx playwright install chromium   （装在 ruoyi-frontend）
//       node tools/sop-screenshot/capture.mjs
import fs from 'node:fs'
import path from 'node:path'
import { createRequire } from 'node:module'
const require = createRequire(path.resolve('ruoyi-frontend/package.json'))
const { chromium } = require('playwright')

const BASE = 'http://localhost'
const API = `${BASE}/dev-api`
const OUT = path.resolve('docs/manual/images')
const VIEWPORT = { width: 1680, height: 1050 }

const sleep = (ms) => new Promise((r) => setTimeout(r, ms))

async function login() {
  const res = await fetch(`${API}/login`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ username: 'admin', password: 'admin123' }),
  })
  const json = await res.json()
  if (!json.token) throw new Error('login failed: ' + JSON.stringify(json))
  return json.token
}

async function settle(page, ms = 900) {
  await page.waitForLoadState('networkidle', { timeout: 15000 }).catch(() => {})
  await sleep(ms)
}

async function shot(page, name) {
  await settle(page)
  await page.screenshot({ path: path.join(OUT, `${name}.png`) })
  console.log('captured', name)
}

async function gotoShot(page, route, name) {
  await page.goto(`${BASE}${route}`, { waitUntil: 'domcontentloaded' })
  await shot(page, name)
}

async function main() {
  fs.mkdirSync(OUT, { recursive: true })
  const token = await login()
  const browser = await chromium.launch()
  const ctx = await browser.newContext({ viewport: VIEWPORT, deviceScaleFactor: 2 })
  await ctx.addCookies([{ name: 'Admin-Token', value: token, url: BASE }])
  const page = await ctx.newPage()

  await gotoShot(page, '/index', '00-首页')

  // 第 1 步 物料备案
  await gotoShot(page, '/bonded/material', '01-物料清单')
  await gotoShot(page, '/bonded/material-detail/index/1', '01c-物料详情')

  // 备案在途/超时对照：按海关状态=已同步镜像 过滤
  await page.goto(`${BASE}/bonded/material`, { waitUntil: 'domcontentloaded' })
  await settle(page)
  const sel = page.locator('.el-form .el-select').nth(1)
  if (await sel.count()) {
    await sel.click()
    await sleep(400)
    await page.locator('.el-select-dropdown:visible .el-select-dropdown__item')
      .filter({ hasText: '已同步镜像' }).first().click().catch(() => {})
    await sleep(300)
    await page.keyboard.press('Escape')
    await page.getByRole('button', { name: /搜\s*索/ }).first().click().catch(() => {})
  }
  await shot(page, '01b-物料-备案在途')

  // 第 2~6 步 单据链路（官方示例数据主键均为 1）
  await gotoShot(page, '/bonded/inbound', '02-入库清单')
  await gotoShot(page, '/bonded/inbound-detail/index/1', '03-入库单详情')
  await gotoShot(page, '/bonded/workorder', '04-工单')
  await gotoShot(page, '/bonded/workorder-detail/index/1', '04b-工单详情')
  await gotoShot(page, '/bonded/issue', '05-发料单')
  await gotoShot(page, '/bonded/issue-detail/index/1', '05b-发料单详情')
  await gotoShot(page, '/bonded/receive', '06-收料单')
  await gotoShot(page, '/bonded/receive-detail/index/1', '06b-收料单详情')
  await gotoShot(page, '/bonded/outbound', '07-出库清单')
  await gotoShot(page, '/bonded/outbound-detail/index/1', '07b-出库单详情')

  // 第 7 步 申报看板
  await page.goto(`${BASE}/bonded/declare`, { waitUntil: 'domcontentloaded' })
  await shot(page, '08-申报看板-日志')

  const row = page.locator('tr.el-table__row', { hasText: 'IN20261129001' }).first()
  await row.getByText('回执详情', { exact: true }).click()
  await page.waitForSelector('.el-dialog', { timeout: 8000 })
  await sleep(1000)
  await page.screenshot({ path: path.join(OUT, '09-回执详情弹窗.png') })
  console.log('captured 09-回执详情弹窗')

  await page.keyboard.press('Escape')
  await sleep(400)
  await page.getByRole('tab', { name: '统计概览' }).click()
  await shot(page, '10-申报看板-统计')

  // 第 8 步 库存闭环
  await gotoShot(page, '/bonded/stock', '11-库存台账')
  await gotoShot(page, '/bonded/stockDetail?materialId=1', '11b-库存台账流水')

  // 附录
  await gotoShot(page, '/system/config', '12-参数设置')

  await browser.close()
  console.log('done ->', OUT)
}

main().catch((e) => {
  console.error(e)
  process.exit(1)
})
