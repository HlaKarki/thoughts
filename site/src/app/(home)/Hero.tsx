import * as stylex from '@stylexjs/stylex'
import { useLayoutEffect, useRef, useState, type CSSProperties } from 'react'
import { AppIcon } from '@/components/AppIcon'
import { Grain } from '@/components/Grain'
import { SendToMac } from '@/components/SendToMac'
import { hero } from '@/content/hero'
import { useLoopPlayback } from '@/lib/playback'
import { loop } from '@/styles/loop'
import { color, font, leading, media, motion, radius, scene, size, space, width } from '@/styles/tokens.stylex'
import { BrowserWindow } from './hero/BrowserWindow'
import { HeroPanel } from './hero/HeroPanel'
import { MenuBar } from './hero/MenuBar'

const cropHeight = { default: 'auto', [media.wide]: '800px' }
const phoneWidthGuess = 346
const selectionWidth = 592
const landedWidth = 392
const onSelection =
  'translate(calc(-164px * var(--selection-zoom)), calc(-128px * var(--selection-zoom))) scale(var(--selection-zoom))'
const onLanded = 'translate(calc(-888px * var(--landed-zoom)), calc(-528px * var(--landed-zoom))) scale(var(--landed-zoom))'

function useCameraZoom() {
  const frame = useRef<HTMLDivElement>(null)
  const [cropWidth, setCropWidth] = useState(phoneWidthGuess)
  useLayoutEffect(() => {
    const node = frame.current
    if (!node) return
    const observer = new ResizeObserver(() => setCropWidth(node.clientWidth))
    observer.observe(node)
    return () => observer.disconnect()
  }, [])
  const zoom = { '--selection-zoom': cropWidth / selectionWidth, '--landed-zoom': cropWidth / landedWidth }
  return { frame, zoom: zoom as CSSProperties }
}

const camera = stylex.keyframes({
  '0%, 26%': { transform: onSelection, opacity: 1, animationTimingFunction: motion.easeInOut },
  '40%, 90%': { transform: onLanded, opacity: 1, animationTimingFunction: motion.easeIn },
  '93%': { transform: onLanded, opacity: 0, animationTimingFunction: motion.atOnce },
  '94%': { transform: onSelection, opacity: 0, animationTimingFunction: motion.easeOut },
  '100%': { transform: onSelection, opacity: 1 },
})

export function Hero() {
  const { frame, zoom } = useCameraZoom()
  const playing = useLoopPlayback(frame)
  return (
    <section {...stylex.props(styles.hero)} style={zoom}>
      <div ref={frame} role="img" aria-label={hero.label} {...stylex.props(styles.crop, playing && loop.playing)}>
        <div aria-hidden {...stylex.props(styles.scene, loop.run, styles.loop, styles.camera)}>
          <Grain />
          <MenuBar />
          <BrowserWindow />
          <HeroPanel landingXstyle={[loop.run, styles.loop, styles.landing]} />
        </div>
      </div>
      <p {...stylex.props(styles.caption)}>{hero.caption}</p>
      <SendToMac xstyle={styles.send} />
      <AppIcon size={128} decorative xstyle={styles.icon} />
    </section>
  )
}

const landing = stylex.keyframes({
  '0%, 41%': { opacity: 0, translate: '0 6px', animationTimingFunction: motion.easeOut },
  '47%, 93%': { opacity: 1, translate: '0 0', animationTimingFunction: motion.atOnce },
  '94%, 100%': { opacity: 0, translate: '0 6px' },
})

const styles = stylex.create({
  hero: {
    position: 'relative',
    display: 'flex',
    flexDirection: 'column',
    alignItems: 'center',
    gap: { default: 16, [media.wide]: 0 },
    paddingInline: { default: space.gutter, [media.wide]: 0 },
    paddingTop: { default: 40, [media.wide]: 64 },
    paddingBottom: { default: 24, [media.wide]: 64 },
  },
  crop: {
    position: 'relative',
    width: { default: 'calc(100% - 12px)', [media.wide]: `min(${width.scene}, 100% - 2 * ${space.gutter})` },
    height: cropHeight,
    aspectRatio: { default: '20 / 21', [media.wide]: 'auto' },
    overflow: 'clip',
    borderRadius: { default: radius.r12, [media.wide]: radius.r16 },
    outlineWidth: { default: 6, [media.wide]: 0 },
    outlineStyle: 'solid',
    outlineColor: '#1D1D1F',
    boxShadow: { default: color.windowShadowMini, [media.wide]: 'none' },
    marginTop: { default: 6, [media.wide]: 0 },
  },
  scene: {
    position: 'absolute',
    top: 0,
    left: { default: 0, [media.wide]: 'auto' },
    right: { default: 'auto', [media.wide]: 0 },
    width: width.scene,
    height: { default: 940, [media.wide]: '100%' },
    overflow: 'clip',
    backgroundImage: scene.wallpaper,
    transform: { default: onLanded, [media.wide]: 'none' },
    transformOrigin: '0 0',
  },
  loop: {
    animationDuration: '9000ms',
  },
  camera: {
    animationName: { default: null, [media.phoneMotion]: camera },
  },
  landing: {
    animationName: { default: null, [media.phoneMotion]: landing },
  },
  caption: {
    display: { default: 'block', [media.wide]: 'none' },
    paddingTop: 8,
    color: color.textMuted,
    fontFamily: font.text,
    fontSize: size.s13,
    lineHeight: leading.l18,
    textAlign: 'center',
    textWrap: 'balance',
  },
  send: {
    display: { default: 'flex', [media.pointer]: 'none' },
    width: '100%',
    paddingTop: 16,
  },
  icon: {
    display: { default: 'none', [media.wide]: 'block' },
    position: 'absolute',
    left: '50%',
    top: cropHeight,
    width: 128,
    height: 128,
    translate: '-50% 0',
    filter: `drop-shadow(${color.iconShadow} 0 8px 24px)`,
  },
})
