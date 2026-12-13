import * as stylex from '@stylexjs/stylex'
import { Collapse } from '@/components/Collapse'
import { Tag } from '@/components/Icons'
import { Key } from '@/components/Key'
import { MiniLabel, MiniLabelStrip, MiniLabelTab, MiniLabels } from '@/components/MiniLabels'
import { MiniBarsRow, MiniPanel, MiniRow } from '@/components/MiniPanel'
import { MiniLine, MiniPage } from '@/components/MiniPage'
import { MiniWindow } from '@/components/MiniWindow'
import { TypedText } from '@/components/TypedText'
import { features } from '@/content/features'
import { loop } from '@/styles/loop'
import { sequence } from '@/styles/sequence.stylex'
import { color, font, leading, media, motion, radius, size } from '@/styles/tokens.stylex'
import { Tile } from './Tile'

const tile = features.label.tile

const typing = stylex.keyframes({
  '0%, 5.714%': { [sequence.typed]: 0, animationTimingFunction: motion.steady },
  '20%': { [sequence.typed]: 26, animationTimingFunction: motion.atOnce },
  '72.286%, 100%': { [sequence.typed]: 0 },
})

const pickerShown = stylex.keyframes({
  '0%, 26.857%': { opacity: 0, animationTimingFunction: motion.easeOut },
  '29%': { opacity: 1, animationTimingFunction: motion.atOnce },
  '62.286%': { opacity: 1, animationTimingFunction: motion.easeOut },
  '64.429%, 100%': { opacity: 0 },
})

const composerFocus = stylex.keyframes({
  '0%': { opacity: 1, animationTimingFunction: motion.atOnce },
  '26.857%': { opacity: 0, animationTimingFunction: motion.atOnce },
  '62.286%, 100%': { opacity: 1 },
})

const ticked = stylex.keyframes({
  '0%': { opacity: 0, animationTimingFunction: motion.atOnce },
  '48%': { opacity: 1, animationTimingFunction: motion.atOnce },
  '64.429%, 100%': { opacity: 0 },
})

const picked = stylex.keyframes({
  '0%': { gridTemplateRows: '0fr', opacity: 0, animationTimingFunction: motion.atOnce },
  '48%': { gridTemplateRows: '1fr', opacity: 1, animationTimingFunction: motion.atOnce },
  '72.286%, 100%': { gridTemplateRows: '0fr', opacity: 0 },
})

const tagButtonShown = stylex.keyframes({
  '0%': { opacity: 1, animationTimingFunction: motion.atOnce },
  '48%': { opacity: 0, animationTimingFunction: motion.atOnce },
  '72.286%, 100%': { opacity: 1 },
})

const savedShown = stylex.keyframes({
  '0%': { gridTemplateRows: '0fr', opacity: 0, marginTop: -2, animationTimingFunction: motion.atOnce },
  '72.286%': { gridTemplateRows: '1fr', opacity: 1, marginTop: 0, animationTimingFunction: motion.atOnce },
  '95.714%, 100%': { gridTemplateRows: '0fr', opacity: 0, marginTop: -2 },
})

const listShown = stylex.keyframes({
  '0%, 92.857%': { opacity: 1, animationTimingFunction: motion.easeOut },
  '95.714%': { opacity: 0, animationTimingFunction: motion.easeOut },
  '100%': { opacity: 1 },
})

const labelKeysShown = stylex.keyframes({
  '0%, 31.429%': { opacity: 1, animationTimingFunction: motion.easeOut },
  '35.714%, 94.286%': { opacity: 0, animationTimingFunction: motion.easeOut },
  '100%': { opacity: 1 },
})

const pickerKeysShown = stylex.keyframes({
  '0%, 34.286%': { opacity: 0, animationTimingFunction: motion.easeOut },
  '38.571%, 90%': { opacity: 1, animationTimingFunction: motion.easeOut },
  '94.286%, 100%': { opacity: 0 },
})

const pressCommand = stylex.keyframes({
  '0%, 24.286%': { borderColor: color.keyBorder, translate: '0 0', animationTimingFunction: motion.easeInOut },
  '25.143%, 28.571%': { borderColor: color.accent, translate: '0 1px', animationTimingFunction: motion.easeInOut },
  '29.714%, 100%': { borderColor: color.keyBorder, translate: '0 0' },
})

const pressL = stylex.keyframes({
  '0%, 26%': { borderColor: color.keyBorder, translate: '0 0', animationTimingFunction: motion.easeInOut },
  '26.857%, 27.714%': { borderColor: color.accent, translate: '0 1px', animationTimingFunction: motion.easeInOut },
  '28.857%, 100%': { borderColor: color.keyBorder, translate: '0 0' },
})

const pressReturn = stylex.keyframes({
  '0%, 47.143%': { borderColor: color.keyBorder, translate: '0 0', animationTimingFunction: motion.easeInOut },
  '48%, 48.857%': { borderColor: color.accent, translate: '0 1px', animationTimingFunction: motion.easeInOut },
  '50%, 71.429%': { borderColor: color.keyBorder, translate: '0 0', animationTimingFunction: motion.easeInOut },
  '72.286%, 73.143%': { borderColor: color.accent, translate: '0 1px', animationTimingFunction: motion.easeInOut },
  '74.286%, 100%': { borderColor: color.keyBorder, translate: '0 0' },
})

const pressEscape = stylex.keyframes({
  '0%, 61.429%': { borderColor: color.keyBorder, translate: '0 0', animationTimingFunction: motion.easeInOut },
  '62.286%, 63.143%': { borderColor: color.accent, translate: '0 1px', animationTimingFunction: motion.easeInOut },
  '64.286%, 100%': { borderColor: color.keyBorder, translate: '0 0' },
})

function Picker({ run }: { readonly run: stylex.StyleXStyles }) {
  return (
    <span {...stylex.props(styles.picker, run, styles.pickerShowing)}>
      <span {...stylex.props(styles.pickerField)}>
        <span {...stylex.props(styles.caret)} />
        {tile.field}
      </span>
      {tile.strip.map((name) => (
        <span key={name} {...stylex.props(styles.pickerRow, name === tile.picked && styles.highlighted)}>
          <span {...stylex.props(styles.check)}>
            {name === tile.picked ? <span {...stylex.props(run, styles.ticking)}>✓</span> : null}
          </span>
          {name}
        </span>
      ))}
    </span>
  )
}

function Composer({ run }: { readonly run: stylex.StyleXStyles }) {
  return (
    <div {...stylex.props(styles.composer)}>
      <Collapse xstyle={[run, styles.picking]}>
        <span {...stylex.props(styles.picked)}>
          <MiniLabel name={tile.picked} removable />
          <span {...stylex.props(styles.add)}>+</span>
        </span>
      </Collapse>
      <span {...stylex.props(styles.line)}>
        <span {...stylex.props(styles.typed)}>
          <TypedText text={tile.typed} />
        </span>
        <span {...stylex.props(styles.caret, run, styles.composerFocusing)} />
        <Tag size={9} xstyle={[styles.tagButton, run, styles.tagButtonHiding]} />
      </span>
      <Picker run={run} />
    </div>
  )
}

export function LabelTile() {
  const run = [loop.run, styles.loop]
  return (
    <Tile label={tile.label}>
      <div {...stylex.props(styles.stack)}>
        <MiniWindow address xstyle={styles.window}>
          <MiniPage>
            <MiniLine width={212} />
            <MiniLine width={180} />
            <MiniLine width={0} />
            <MiniLine width={196} />
            <MiniLine width={150} />
          </MiniPage>
        </MiniWindow>
        <div {...stylex.props(styles.keys)}>
          <div {...stylex.props(styles.keyGroup, run, styles.labelKeys)}>
            <Key xstyle={[run, styles.pressingCommand]}>{tile.keys[0]}</Key>
            <Key xstyle={[styles.pressed, run, styles.pressingL]}>{tile.keys[1]}</Key>
          </div>
          <div {...stylex.props(styles.keyGroup, styles.pickerGroup, run, styles.pickerKeys)}>
            <Key xstyle={[run, styles.pressingReturn]}>{tile.checkKey}</Key>
            <Key xstyle={[styles.wideKey, run, styles.pressingEscape]}>{tile.doneKey}</Key>
          </div>
        </div>
      </div>
      <MiniPanel
        xstyle={[styles.panel, run, styles.typing]}
        listXstyle={[run, styles.listFading]}
        strip={
          <MiniLabelStrip>
            {[tile.all, ...tile.strip].map((name) => (
              <MiniLabelTab key={name} name={name} selected={name === tile.all} />
            ))}
          </MiniLabelStrip>
        }
        composer={<Composer run={run} />}
      >
        <MiniBarsRow widths={[150, 90]} />
        <MiniBarsRow widths={[110]} />
        <MiniBarsRow widths={[170, 60]} />
        <MiniBarsRow widths={[120, 60]} />
        <MiniBarsRow widths={[100]} />
        <Collapse element="li" xstyle={[styles.saved, run, styles.saving]}>
          <MiniRow element="div" time={tile.time}>
            <span>{tile.typed}</span>
            <MiniLabels>
              <MiniLabel name={tile.picked} />
            </MiniLabels>
          </MiniRow>
        </Collapse>
      </MiniPanel>
    </Tile>
  )
}

const styles = stylex.create({
  loop: {
    animationDuration: '7000ms',
  },
  stack: {
    position: 'absolute',
    top: { default: 40, [media.wide]: 24 },
    left: { default: 16, [media.wide]: 24 },
    display: 'flex',
    flexDirection: 'column',
    alignItems: 'start',
    width: 264,
  },
  window: {
    position: 'relative',
    width: '100%',
  },
  keys: {
    position: 'relative',
    marginTop: 12,
  },
  keyGroup: {
    display: 'flex',
    gap: 6,
  },
  labelKeys: {
    animationName: { default: null, [media.motion]: labelKeysShown },
  },
  pickerGroup: {
    position: 'absolute',
    top: 0,
    left: 0,
    opacity: 0,
  },
  pickerKeys: {
    animationName: { default: null, [media.motion]: pickerKeysShown },
  },
  wideKey: {
    width: 40,
    fontSize: size.s12,
  },
  pressed: {
    borderColor: color.accent,
    translate: '0 1px',
  },
  pressingCommand: {
    animationName: { default: null, [media.motion]: pressCommand },
  },
  pressingL: {
    animationName: { default: null, [media.motion]: pressL },
  },
  pressingReturn: {
    animationName: { default: null, [media.motion]: pressReturn },
  },
  pressingEscape: {
    animationName: { default: null, [media.motion]: pressEscape },
  },
  panel: {
    top: { default: 64, [media.wide]: 24 },
    left: { default: 92, [media.wide]: 200 },
    width: { default: 250, [media.wide]: 276 },
    height: { default: 320, [media.wide]: 272 },
  },
  typing: {
    animationName: { default: null, [media.motion]: typing },
  },
  listFading: {
    animationName: { default: null, [media.motion]: listShown },
  },
  saved: {
    gridTemplateRows: '0fr',
    marginTop: -2,
    opacity: 0,
  },
  saving: {
    animationName: { default: null, [media.motion]: savedShown },
  },
  composer: {
    position: 'relative',
    display: 'flex',
    flexDirection: 'column',
    paddingBlock: 5,
    paddingLeft: 9,
    paddingRight: 7,
    borderRadius: radius.r12,
    borderWidth: 1,
    borderStyle: 'solid',
    borderColor: color.composerBorder,
    backgroundColor: color.composer,
  },
  picking: {
    animationName: { default: null, [media.motion]: picked },
  },
  picked: {
    display: 'flex',
    alignItems: 'center',
    gap: 3,
    paddingBottom: 4,
    marginLeft: -2,
  },
  add: {
    paddingInline: 3,
    color: color.fieldIcon,
    fontFamily: font.text,
    fontSize: size.s11,
    lineHeight: '14px',
  },
  line: {
    display: 'flex',
    alignItems: 'center',
    gap: 1,
    height: 14,
  },
  typed: {
    color: color.rowText,
    fontFamily: font.text,
    fontSize: size.s11,
    lineHeight: '14px',
    whiteSpace: 'nowrap',
  },
  caret: {
    flexShrink: 0,
    width: 1,
    height: 10,
    backgroundColor: color.caret,
  },
  composerFocusing: {
    opacity: 0,
    animationName: { default: null, [media.motion]: composerFocus },
  },
  tagButton: {
    flexShrink: 0,
    marginLeft: 'auto',
    color: color.fieldIcon,
    opacity: 0,
  },
  tagButtonHiding: {
    animationName: { default: null, [media.motion]: tagButtonShown },
  },
  picker: {
    position: 'absolute',
    bottom: 'calc(100% + 4px)',
    left: 1,
    display: 'flex',
    flexDirection: 'column',
    gap: 1,
    width: 150,
    padding: 4,
    borderRadius: radius.r8,
    borderWidth: 0.5,
    borderStyle: 'solid',
    borderColor: color.popupBorder,
    backgroundColor: color.popup,
    boxShadow: color.popupShadow,
    color: color.rowText,
    fontFamily: font.text,
    fontSize: size.s10,
    lineHeight: leading.l15,
  },
  pickerShowing: {
    animationName: { default: null, [media.motion]: pickerShown },
  },
  pickerField: {
    display: 'flex',
    alignItems: 'center',
    gap: 3,
    height: 20,
    marginBottom: 2,
    paddingInline: 6,
    borderBottomWidth: 1,
    borderBottomStyle: 'solid',
    borderBottomColor: color.hairline,
    color: color.placeholder,
  },
  pickerRow: {
    display: 'flex',
    alignItems: 'center',
    gap: 4,
    height: 18,
    paddingInline: 6,
    borderRadius: radius.r4,
  },
  highlighted: {
    backgroundColor: color.popupHighlight,
  },
  check: {
    width: 9,
    fontSize: 9,
  },
  ticking: {
    animationName: { default: null, [media.motion]: ticked },
  },
})
