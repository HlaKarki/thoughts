import * as stylex from '@stylexjs/stylex'
import { Collapse } from '@/components/Collapse'
import { Pointer, Tag } from '@/components/Icons'
import { MiniLabel, MiniLabelStrip, MiniLabelTab, MiniLabels } from '@/components/MiniLabels'
import { MiniPanel, MiniRow } from '@/components/MiniPanel'
import { MiniLine, MiniPage } from '@/components/MiniPage'
import { MiniWindow } from '@/components/MiniWindow'
import { features } from '@/content/features'
import { loop } from '@/styles/loop'
import { color, media, motion, radius } from '@/styles/tokens.stylex'
import { Tile } from './Tile'

const tile = features.filter.tile

const pointerMoves = stylex.keyframes({
  '0%, 8%': { translate: '44px 118px', scale: 1, animationTimingFunction: motion.easeInOut },
  '20%': { translate: '0 0', scale: 1, animationTimingFunction: motion.easeOut },
  '22%': { translate: '0 0', scale: 0.88, animationTimingFunction: motion.easeOut },
  '24%, 62%': { translate: '0 0', scale: 1, animationTimingFunction: motion.easeInOut },
  '72%': { translate: '-73px 0', scale: 1, animationTimingFunction: motion.easeOut },
  '74%': { translate: '-73px 0', scale: 0.88, animationTimingFunction: motion.easeOut },
  '76%, 82%': { translate: '-73px 0', scale: 1, animationTimingFunction: motion.easeInOut },
  '100%': { translate: '44px 118px', scale: 1 },
})

const pickedSelected = stylex.keyframes({
  '0%': { color: color.rowTime, animationTimingFunction: motion.atOnce },
  '23%': { color: color.rowText, animationTimingFunction: motion.atOnce },
  '75%, 100%': { color: color.rowTime },
})

const allSelected = stylex.keyframes({
  '0%': { color: color.rowText, animationTimingFunction: motion.atOnce },
  '23%': { color: color.rowTime, animationTimingFunction: motion.atOnce },
  '75%, 100%': { color: color.rowText },
})

const narrowed = stylex.keyframes({
  '0%': { gridTemplateRows: '1fr', opacity: 1, marginTop: 0, animationTimingFunction: motion.atOnce },
  '23%': { gridTemplateRows: '0fr', opacity: 0, marginTop: -2, animationTimingFunction: motion.atOnce },
  '75%, 100%': { gridTemplateRows: '1fr', opacity: 1, marginTop: 0 },
})

function Tab({ name, run }: { readonly name: string; readonly run: stylex.StyleXStyles }) {
  if (name === tile.all) return <MiniLabelTab name={name} xstyle={[run, styles.allSelecting]} />
  if (name === tile.picked) return <MiniLabelTab name={name} selected xstyle={[run, styles.pickedSelecting]} />
  return <MiniLabelTab name={name} />
}

function Composer() {
  return (
    <div {...stylex.props(styles.composer)}>
      <span {...stylex.props(styles.caret)} />
      <span {...stylex.props(styles.placeholder)} />
      <Tag size={9} xstyle={styles.tagButton} />
    </div>
  )
}

export function FilterTile() {
  const run = [loop.run, styles.loop]
  return (
    <Tile label={tile.label}>
      <div {...stylex.props(styles.stack)}>
        <MiniWindow address xstyle={styles.window}>
          <MiniPage>
            <MiniLine width={200} />
            <MiniLine width={160} />
            <MiniLine width={0} />
            <MiniLine width={190} />
            <MiniLine width={180} />
            <MiniLine width={110} />
            <MiniLine width={0} />
            <MiniLine width={170} />
          </MiniPage>
        </MiniWindow>
      </div>
      <MiniPanel
        xstyle={styles.panel}
        strip={
          <MiniLabelStrip>
            {[tile.all, ...tile.strip].map((name) => (
              <Tab key={name} name={name} run={run} />
            ))}
            <Pointer xstyle={[styles.pointer, run, styles.pointerMoving]} />
          </MiniLabelStrip>
        }
        composer={<Composer />}
      >
        {tile.rows.map((row) => {
          const content = (
            <>
              <span>{row.text}</span>
              {row.label ? (
                <MiniLabels>
                  <MiniLabel name={row.label} />
                </MiniLabels>
              ) : null}
            </>
          )
          return row.label === tile.picked ? (
            <MiniRow key={row.text} time={row.time}>
              {content}
            </MiniRow>
          ) : (
            <Collapse key={row.text} element="li" xstyle={[styles.other, run, styles.narrowing]}>
              <MiniRow element="div" time={row.time}>
                {content}
              </MiniRow>
            </Collapse>
          )
        })}
      </MiniPanel>
    </Tile>
  )
}

const styles = stylex.create({
  loop: {
    animationDuration: '6000ms',
  },
  stack: {
    position: 'absolute',
    top: { default: 40, [media.wide]: 24 },
    left: { default: 16, [media.wide]: 24 },
    width: 264,
  },
  window: {
    position: 'relative',
    width: '100%',
  },
  panel: {
    top: { default: 64, [media.wide]: 24 },
    left: { default: 92, [media.wide]: 200 },
    width: { default: 250, [media.wide]: 276 },
    height: { default: 320, [media.wide]: 272 },
  },
  allSelecting: {
    animationName: { default: null, [media.motion]: allSelected },
  },
  pickedSelecting: {
    animationName: { default: null, [media.motion]: pickedSelected },
  },
  pointer: {
    position: 'absolute',
    top: 8,
    left: 87,
    zIndex: 1,
    filter: 'drop-shadow(0 1px 1px #0000004D)',
    transformOrigin: '1px 1px',
  },
  pointerMoving: {
    animationName: { default: null, [media.motion]: pointerMoves },
  },
  other: {
    gridTemplateRows: '0fr',
    marginTop: -2,
    opacity: 0,
  },
  narrowing: {
    animationName: { default: null, [media.motion]: narrowed },
  },
  composer: {
    display: 'flex',
    alignItems: 'center',
    gap: 3,
    height: 24,
    paddingLeft: 9,
    paddingRight: 7,
    borderRadius: radius.r12,
    borderWidth: 1,
    borderStyle: 'solid',
    borderColor: color.composerBorder,
    backgroundColor: color.composer,
  },
  caret: {
    flexShrink: 0,
    width: 1,
    height: 10,
    backgroundColor: color.caret,
  },
  placeholder: {
    width: 40,
    height: 4,
    borderRadius: radius.r2,
    backgroundColor: color.barField,
  },
  tagButton: {
    flexShrink: 0,
    marginLeft: 'auto',
    color: color.fieldIcon,
  },
})
