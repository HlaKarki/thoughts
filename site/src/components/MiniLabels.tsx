import * as stylex from '@stylexjs/stylex'
import type { ReactNode } from 'react'
import { color, font, radius } from '@/styles/tokens.stylex'

export function MiniLabelStrip({ children }: { readonly children: ReactNode }) {
  return <div {...stylex.props(styles.strip)}>{children}</div>
}

type TabProps = {
  readonly name: string
  readonly selected?: boolean
  readonly xstyle?: stylex.StyleXStyles
}

export function MiniLabelTab({ name, selected = false, xstyle }: TabProps) {
  return <span {...stylex.props(styles.tab, selected && styles.selected, xstyle)}>{name}</span>
}

type LabelProps = {
  readonly name: string
  readonly removable?: boolean
}

export function MiniLabel({ name, removable = false }: LabelProps) {
  return (
    <span {...stylex.props(styles.label)}>
      {name}
      {removable ? <span {...stylex.props(styles.remove)}>×</span> : null}
    </span>
  )
}

export function MiniLabels({ children }: { readonly children: ReactNode }) {
  return <span {...stylex.props(styles.labels)}>{children}</span>
}

const styles = stylex.create({
  strip: {
    position: 'relative',
    display: 'flex',
    flexShrink: 0,
    marginTop: -2,
    paddingInline: 3,
  },
  tab: {
    display: 'flex',
    alignItems: 'center',
    height: 18,
    paddingInline: 6,
    color: color.rowTime,
    fontFamily: font.text,
    fontSize: 10,
  },
  selected: {
    color: color.rowText,
  },
  labels: {
    display: 'flex',
    alignItems: 'center',
    gap: 3,
    paddingTop: 4,
  },
  label: {
    display: 'inline-flex',
    alignItems: 'center',
    gap: 3,
    height: 14,
    paddingInline: 4,
    borderRadius: radius.r3,
    backgroundColor: color.label,
    color: color.labelText,
    fontFamily: font.text,
    fontSize: 9.5,
    lineHeight: '14px',
  },
  remove: {
    fontSize: 9,
  },
})
