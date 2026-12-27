import { forwardRef, useCallback, useImperativeHandle, useRef, useState } from 'react'
import { View, type LayoutChangeEvent, type ViewProps } from 'react-native'
import { usePageVisible } from '@/store/common/hook'
import { type COMPONENT_IDS } from '@/config/constant'

/**
 * 秋雨音乐 iOS 抽屉容器
 *
 * 上游 DrawerLayoutFixed.tsx 依赖 DrawerLayoutAndroid，在 iOS 上被 RN 映射为
 * UnimplementedView（不渲染 children），导致首页中间全白。
 * 这里用普通 View 直接渲染主内容，并支持通过 changeMenuVisible 显示/隐藏侧边栏。
 */

export interface DrawerLayoutFixedType {
  openDrawer: () => void
  closeDrawer: () => void
  fixWidth: () => void
}

interface Props extends ViewProps {
  visibleNavNames: COMPONENT_IDS[]
  widthPercentage: number
  widthPercentageMax?: number
  renderNavigationView?: () => React.ReactNode
}

export default forwardRef<DrawerLayoutFixedType, Props>(({ visibleNavNames, widthPercentage, widthPercentageMax, renderNavigationView, drawerPosition, children, ...props }, ref) => {
  const [isOpen, setIsOpen] = useState(false)
  const [drawerWidth, setDrawerWidth] = useState(260)
  const containerWidthRef = useRef(0)

  const openDrawer = useCallback(() => setIsOpen(true), [])
  const closeDrawer = useCallback(() => setIsOpen(false), [])

  useImperativeHandle(ref, () => ({
    openDrawer,
    closeDrawer,
    fixWidth() {},
  }), [openDrawer, closeDrawer])

  usePageVisible(visibleNavNames, useCallback((visible: boolean) => {
    if (!visible) setIsOpen(false)
  }, []))

  const handleLayout = useCallback((e: LayoutChangeEvent) => {
    const width = e.nativeEvent.layout.width
    containerWidthRef.current = width
    const wp = Math.floor(width * widthPercentage)
    setDrawerWidth(widthPercentageMax ? Math.min(wp, widthPercentageMax) : wp)
  }, [widthPercentage, widthPercentageMax])

  return (
    <View {...props} onLayout={handleLayout} style={{ flex: 1, overflow: 'hidden' }}>
      <View style={{ flex: 1 }}>
        {children}
      </View>
      {isOpen && (
        <View style={{ position: 'absolute', left: 0, top: 0, bottom: 0, width: drawerWidth, zIndex: 100, elevation: 10 }}>
          {renderNavigationView ? renderNavigationView() : null}
        </View>
      )}
      {isOpen && (
        <View
          onTouchEnd={closeDrawer}
          style={{ position: 'absolute', left: drawerWidth, top: 0, right: 0, bottom: 0, backgroundColor: 'rgba(0,0,0,0.25)', zIndex: 99 }}
        />
      )}
    </View>
  )
})
