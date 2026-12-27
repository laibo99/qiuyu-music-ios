import { useEffect, useMemo, useState } from 'react'
import { View } from 'react-native'
import Search from '../Views/Search'
import SongList from '../Views/SongList'
import Mylist from '../Views/Mylist'
import Leaderboard from '../Views/Leaderboard'
import Setting from '../Views/Setting'
import commonState, { type InitState as CommonState } from '@/store/common/state'

/**
 * 秋雨音乐 iOS 竖屏首页内容
 *
 * 上游 Vertical/Main.tsx 使用 react-native-pager-view 做横向滑动切页，
 * 在 iOS + RNN 7.39 + 系统 JSC 环境下会出现页面空白；
 * iOS 直接按 navActiveId 渲染当前页（抽屉菜单可切换），稳定可靠。
 */
const Main = () => {
  const [id, setId] = useState(commonState.navActiveId)

  useEffect(() => {
    const handleUpdate = (navId: CommonState['navActiveId']) => {
      requestAnimationFrame(() => setId(navId))
    }
    global.state_event.on('navActiveIdUpdated', handleUpdate)
    return () => {
      global.state_event.off('navActiveIdUpdated', handleUpdate)
    }
  }, [])

  const component = useMemo(() => {
    switch (id) {
      case 'nav_songlist': return <SongList />
      case 'nav_top': return <Leaderboard />
      case 'nav_love': return <Mylist />
      case 'nav_setting': return <Setting />
      case 'nav_search':
      default: return <Search />
    }
  }, [id])

  return <View style={{ flex: 1 }}>{component}</View>
}

export default Main
