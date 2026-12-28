import { fetchData } from './request'
import { getUserApiList, getUserApiScript } from '@/utils/data'
import { importUserApi, setUserApi, updateUserApiScript } from '@/core/userApi'
import { updateSetting } from '@/core/common'
import settingState from '@/store/setting/state'

export const DEFAULT_SOURCE_URL = 'https://c.wwwweb.top/script/lxmusic'

const getToday = () => {
  const d = new Date()
  return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`
}

/**
 * 秋雨音乐 iOS：默认音源 https://c.wwwweb.top/script/lxmusic
 *
 * 每次启动都会确保默认音源已导入、已启用且为最新版本：
 * - 先拉取成功再写 common.apiSourceLastCheck，失败不写，保证当天网络恢复后仍可重试
 * - 若当前启用的音源是默认音源且脚本有更新，原地更新并重载 JSCore 沙箱
 * - 若当前启用的不是默认音源，导入/更新后自动切换启用（首次运行开箱即用）
 */
export const ensureDefaultSource = async(setting: LX.AppSetting): Promise<void> => {
  const url = setting['common.apiSourceUrl'] || DEFAULT_SOURCE_URL
  const today = getToday()
  let resp
  try {
    const r = fetchData(url, {
      timeout: 15000,
      headers: { Accept: 'application/javascript, text/plain, */*' },
    })
    resp = await r.request
  } catch (err) {
    console.warn('[秋雨音乐] 默认音乐源拉取失败:', url, err)
    return
  }
  const script = resp.body
  if (!resp.ok || typeof script !== 'string' || !/^\/\*/.test(script.trimStart())) {
    console.warn('[秋雨音乐] 默认音乐源响应无效:', resp.statusCode)
    return
  }
  if (script.length > 9_000_000) return
  updateSetting({ 'common.apiSourceLastCheck': today })

  const list = await getUserApiList()
  let target = list.find(api => api.url === url)
  let updated = false
  if (target) {
    const current = await getUserApiScript(target.id)
    if (current !== script) {
      await updateUserApiScript(target.id, script, url)
      updated = true
    }
  } else {
    await importUserApi(script, url)
    target = (await getUserApiList()).find(api => api.url === url)
  }
  if (!target) return

  const prevApiSource = settingState.setting['common.apiSource']
  if (prevApiSource !== target.id) {
    updateSetting({ 'common.apiSource': target.id })
    // 紧接着 core/init/index.ts 会调用 setApiSource(settingState.setting['common.apiSource']) 完成加载
  } else if (updated) {
    setUserApi(target.id)
  }
  console.log('[秋雨音乐] 默认音乐源已就绪:', target.name, target.version, url)
}
