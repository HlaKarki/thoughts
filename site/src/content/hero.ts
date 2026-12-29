import { site } from './site'
import { clockDate } from '@/lib/stamp'
import { labelStrip, labels, sources, thoughts, today } from './thoughts'

export type PanelRow =
  | {
      readonly kind: 'text'
      readonly text: string
      readonly time: string
      readonly done?: boolean
      readonly layout?: 'wide' | 'narrow'
      readonly labels?: ReadonlyArray<string>
    }
  | {
      readonly kind: 'image'
      readonly image: string
      readonly note: string
      readonly time: string
      readonly labels?: ReadonlyArray<string>
    }

export type KeyHint = {
  readonly label: string
  readonly keys: string
}

type Hero = {
  readonly label: string
  readonly caption: string
  readonly menuBar: {
    readonly app: string
    readonly menus: ReadonlyArray<string>
    readonly clock: string
  }
  readonly browser: {
    readonly address: string
    readonly eyebrow: string
    readonly title: string
    readonly intro: string
    readonly photo: string
    readonly heading: string
    readonly paragraph: {
      readonly before: string
      readonly selected: string
      readonly after: string
    }
  }
  readonly panel: {
    readonly search: string
    readonly strip: ReadonlyArray<string>
    readonly rows: ReadonlyArray<PanelRow>
    readonly composer: string
    readonly hints: ReadonlyArray<KeyHint>
  }
}

export const hero: Hero = {
  label: `The Thoughts panel sits beside a Lisbon travel guide in ${sources.guide.app}, and the sentence you selected on the page is now the newest thought. The strip under search shows the labels ${labels.lisbon}, ${labels.work} and ${labels.home}.`,
  caption: `Select text in ${sources.guide.app}, press Shift twice, and it lands in the panel.`,
  menuBar: {
    app: sources.guide.app,
    menus: ['File', 'Edit', 'View', 'History', 'Bookmarks', 'Window', 'Help'],
    clock: `${clockDate(today)} ${thoughts.tram.time} AM`,
  },
  browser: {
    address: 'example.com',
    eyebrow: 'Travel',
    title: sources.guide.window,
    intro: 'Three days is enough for the old town, the river and one long lunch.',
    photo: site.photos.tram,
    heading: 'Getting around',
    paragraph: {
      before: 'Tram 28 climbs through Graça and Alfama on the old tracks. ',
      selected: thoughts.tram.text,
      after: ' A day pass covers the tram and the metro, and you can buy it at any metro station.',
    },
  },
  panel: {
    search: 'Search thoughts',
    strip: [labels.all, ...labelStrip],
    rows: [
      {
        kind: 'text',
        text: 'Every action should be reachable from the keyboard, and focus should always be visible.',
        time: 'Wed',
        labels: [labels.work],
        layout: 'narrow',
      },
      {
        kind: 'text',
        text: 'A ring with at least 3:1 contrast against its background works on light and dark pages. Never remove the outline.',
        time: 'Wed',
        labels: [labels.work],
        layout: 'narrow',
      },
      { kind: 'text', ...thoughts.cable, done: true },
      {
        kind: 'text',
        text: 'Write up the notes from the Tuesday call and share them with everyone who missed it, then file the follow ups.',
        time: 'Thu',
        labels: [labels.work],
        layout: 'wide',
      },
      { kind: 'text', text: 'Order a new charger', time: 'Fri', done: true },
      {
        kind: 'text',
        text: 'Look up train times for Saturday and book seats on the early train',
        time: 'Fri',
        labels: [labels.lisbon],
      },
      {
        kind: 'text',
        text: 'Ask the printer for a proof on the heavier paper before we order all 200 copies, and check that delivery still lands before the fair.',
        time: 'Sat',
        labels: [labels.work],
      },
      { kind: 'text', ...thoughts.adapter, labels: [labels.lisbon], done: true },
      { kind: 'text', text: 'Renew the domain before Friday', time: '9:12', labels: [labels.work] },
      { kind: 'text', ...thoughts.flight, labels: [labels.lisbon] },
      {
        kind: 'image',
        image: site.photos.cat,
        note: thoughts.sitter.text,
        time: thoughts.sitter.time,
        labels: [labels.home],
      },
      { kind: 'text', ...thoughts.tram },
    ],
    composer: 'Add a thought',
    hints: [
      { label: 'Select', keys: '↑' },
      { label: 'Filter', keys: '⇧⌘L' },
      { label: 'Search', keys: '⌘F' },
      { label: 'Hide', keys: 'esc' },
    ],
  },
}
