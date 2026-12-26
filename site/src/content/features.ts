import { stamp } from '@/lib/stamp'
import { site } from './site'
import { labelStrip, labels, sourceLine, sources, thoughts, today } from './thoughts'
import type { Rich } from './types'

type Card<Tile> = {
  readonly heading: string
  readonly body: Rich
  readonly tile: Tile
}

type Features = {
  readonly heading: readonly [string, string]
  readonly headingMuted: string
  readonly body: string
  readonly selection: Card<{
    readonly label: string
    readonly key: string
    readonly summonKeys: readonly [string, string]
    readonly saved: string
    readonly row: string
    readonly time: string
  }>
  readonly screenshot: Card<{
    readonly label: string
    readonly windowTitle: string
    readonly photo: string
    readonly offerTitle: string
    readonly offerMessage: string
    readonly offerKeys: string
    readonly note: string
    readonly time: string
  }>
  readonly search: Card<{
    readonly label: string
    readonly findKeys: readonly [string, string]
    readonly clearKey: string
    readonly query: string
    readonly message: {
      readonly text: string
      readonly source: string
      readonly time: string
    }
    readonly screenshot: {
      readonly eyebrow: string
      readonly heading: string
      readonly body: string
      readonly source: string
      readonly imageText: string
      readonly excerpt: string
      readonly time: string
    }
    readonly earlier: {
      readonly text: string
      readonly source: string
      readonly time: string
    }
  }>
  readonly markdown: Card<{
    readonly label: string
    readonly fileName: string
    readonly frontMatter: string
    readonly typed: string
    readonly note: string
    readonly time: string
  }>
  readonly label: Card<{
    readonly label: string
    readonly keys: readonly [string, string]
    readonly checkKey: string
    readonly doneKey: string
    readonly all: string
    readonly strip: ReadonlyArray<string>
    readonly field: string
    readonly picked: string
    readonly typed: string
    readonly time: string
  }>
  readonly filter: Card<{
    readonly label: string
    readonly all: string
    readonly strip: ReadonlyArray<string>
    readonly picked: string
    readonly rows: ReadonlyArray<{
      readonly text: string
      readonly time: string
      readonly label?: string
    }>
  }>
  readonly agents: Card<{
    readonly label: string
    readonly title: string
    readonly prompt: string
    readonly command: string
    readonly output: string
    readonly row: string
    readonly time: string
  }>
  readonly privacy: Card<{
    readonly label: string
    readonly accessibility: string
    readonly paste: string
    readonly pasteValue: string
    readonly files: string
    readonly app: string
    readonly folder: string
  }>
}

const searchQuery = 'Thursday'
const waldenFile = { id: 'm4q8tz2c', ...stamp(today, thoughts.walden.time, 12) }
const waldenName = `${waldenFile.file}-${waldenFile.id}`

export const features: Features = {
  heading: ['Save it in the app', 'where you found it.'],
  headingMuted: 'Find it later in one list.',
  body: 'Text, todos and screenshots from any app go to one list at the edge of your screen, and each one is a Markdown file. Saved text keeps the app and window it came from, so you can go back to it.',
  selection: {
    heading: 'Press Shift twice to keep a selection',
    body: [
      'Select or copy text in any app and press Shift twice. Thoughts saves it with the app and window it came from, and a note at the edge of the screen shows what it saved.',
    ],
    tile: {
      label: 'A selected sentence on a docs page becomes the newest thought in the panel.',
      key: '⇧',
      summonKeys: ['⌥', 'N'],
      saved: 'Saved',
      row: thoughts.clone.text,
      time: thoughts.clone.time,
    },
  },
  screenshot: {
    heading: 'Keep a copied image with a click',
    body: [
      'Copy an image or take a screenshot, and a small offer slides in at the edge of the screen. Click it or press Shift twice to keep the image as a thought.',
    ],
    tile: {
      label: 'A copied cat photo becomes a thought with a note in the panel.',
      windowTitle: 'IMG_0412.jpeg',
      photo: site.photos.cat,
      offerTitle: 'Image copied',
      offerMessage: 'Keep as a thought?',
      offerKeys: '⇧⇧',
      note: thoughts.fridge.text,
      time: thoughts.fridge.time,
    },
  },
  search: {
    heading: 'Press ⌘F to search your thoughts',
    body: [
      'Start typing and the list narrows to the thoughts that match, including the text inside screenshots. Esc clears the search.',
    ],
    tile: {
      label: `⌘F moves to the search field, and typing ${searchQuery} narrows the list to a message from Slack and a screenshot of a building notice, found by the text inside it. Esc clears the search.`,
      findKeys: ['⌘', 'F'],
      clearKey: 'esc',
      query: searchQuery,
      message: {
        text: thoughts.review.text,
        source: sourceLine(sources.slack),
        time: thoughts.review.time,
      },
      screenshot: {
        eyebrow: 'Building office',
        heading: 'Water shut off',
        body: `We need to repair a pipe. This ${searchQuery} the water will be off from 9 am to noon.`,
        source: sourceLine(sources.mail),
        imageText: 'Text in image',
        excerpt: `…This ${searchQuery} the water will be off from 9 am to noon.`,
        time: '10:12',
      },
      earlier: {
        text: thoughts.table.text,
        source: sourceLine(sources.messages),
        time: thoughts.table.time,
      },
    },
  },
  markdown: {
    heading: 'Every thought is a Markdown file',
    body: [
      'Each thought is one Markdown file in a folder you choose. Edit the file in any editor and the panel shows the change.',
    ],
    tile: {
      label: 'A line typed into the Markdown file shows up in the panel.',
      fileName: `${waldenName}.md`,
      frontMatter: [
        '---',
        `id: ${waldenFile.id}`,
        `created: ${waldenFile.iso}.408-05:00`,
        'done: null',
        'cleared: false',
        '---',
        thoughts.walden.text,
      ].join('\n'),
      typed: 'I went to the woods because I wished to live deliberately.',
      note: thoughts.walden.text,
      time: thoughts.walden.time,
    },
  },
  label: {
    heading: 'Press ⌘L to label a thought',
    body: [
      'Press ⌘L while you type a thought, or after you select one, then pick a label or type a new name. A thought can have more than one label.',
    ],
    tile: {
      label: `⌘L opens the label menu while a new thought is typed, and ${labels.lisbon} gets a tick, so the thought saves with that label.`,
      keys: ['⌘', 'L'],
      checkKey: '↵',
      doneKey: 'esc',
      all: labels.all,
      strip: labelStrip,
      field: 'Find or make a label',
      picked: labels.lisbon,
      typed: thoughts.table.text,
      time: thoughts.table.time,
    },
  },
  filter: {
    heading: 'Click a label to see only its thoughts',
    body: [
      'Your labels sit in a strip under search. Click one and the list shows only the thoughts with that label. Esc goes back to All.',
    ],
    tile: {
      label: `A click on ${labels.work} in the label strip narrows the list to the three thoughts labeled ${labels.work}.`,
      all: labels.all,
      strip: labelStrip,
      picked: labels.work,
      rows: [
        { ...thoughts.clone, time: 'Mon', label: labels.work },
        { ...thoughts.cable, time: 'Tue' },
        { ...thoughts.review, label: labels.work },
        { ...thoughts.flight, label: labels.lisbon },
        { ...thoughts.signups, label: labels.work },
      ],
    },
  },
  agents: {
    heading: 'Your agents can add thoughts too',
    body: [
      'The ',
      { code: 'thoughts' },
      ' command uses the same folder as the app, so a script can run ',
      { code: 'thoughts add' },
      '. Add ',
      { code: 'thoughts mcp' },
      ' to an MCP client and your agent can list, add and search thoughts. In Settings, under Agents, you can connect Claude Code, Claude Desktop, Codex, Cursor, VS Code and more.',
    ],
    tile: {
      label: 'A thoughts add command in Terminal adds a thought to the panel.',
      title: 'Terminal',
      prompt: '$ ',
      command: `thoughts add "${thoughts.signups.text}"`,
      output: 'k9w3a7rd',
      row: thoughts.signups.text,
      time: thoughts.signups.time,
    },
  },
  privacy: {
    heading: 'What Thoughts asks macOS for',
    body: [
      'Accessibility lets Thoughts read what you select and the window title. macOS 27 calls it Device Control and Data Access. Paste access lets Thoughts read what you copy, so Shift twice can save it and an offer can show a preview. macOS asks for it the first time Thoughts needs it. Thoughts asks for your screenshot folder, the Desktop by default, only if macOS guards it. It goes online only to check for updates.',
    ],
    tile: {
      label: 'Thoughts turned on in the Accessibility list (Device Control and Data Access on macOS 27), set to Allow in the Paste from Other Apps list, and turned on in the Files and Folders list of System Settings.',
      accessibility: 'Accessibility',
      paste: 'Paste from Other Apps',
      pasteValue: 'Allow',
      files: 'Files and Folders',
      app: 'Thoughts',
      folder: 'Desktop Folder',
    },
  },
}
