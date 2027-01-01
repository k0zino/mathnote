import { useRef, useState } from 'react'
import type { AiSettings, Attachment, QuestionSource } from '../ipc'
import type { ChatPane } from '../panorama'
import type { StudyTurn } from '../study'
import { AiPanel } from './AiPanel'
import type { WorkspaceView } from './PanoramaWorkspace'
import { SettingsDialog } from './SettingsDialog'

interface StudyOptions {
  view: WorkspaceView
  settings: AiSettings
  animations: boolean
  saveSettings: (settings: AiSettings, animations: boolean) => void
  select: (target: ChatPane) => void
  reveal: (source: QuestionSource) => void
}

/** Keep the cross-pane actions here. Each AiPanel owns its text and stream. */
export function useStudyPanels(options: StudyOptions) {
  const { view, settings, animations } = options
  const [session, setSession] = useState(0)
  const [clips, setClips] = useState<Partial<Record<ChatPane, Attachment>>>({})
  const [pending, setPending] = useState<Partial<Record<ChatPane, boolean>>>({})
  const [capturing, setCapturing] = useState<Partial<Record<ChatPane, boolean>>>({})
  const [configuring, configure] = useState<ChatPane>()
  const [reference, setReference] = useState<StudyTurn>()
  const [latest, setLatest] = useState<StudyTurn>()
  const [locate, setLocate] = useState<{ id: string }>()
  const captures = useRef({ main: 0, side: 0 })
  const busy = useRef({ main: false, side: false })

  function reset() {
    captures.current.main++
    captures.current.side++
    busy.current = { main: false, side: false }
    setSession(value => value + 1)
    setClips({})
    setCapturing({})
    setPending({})
    setLatest(undefined)
    setReference(undefined)
    setLocate(undefined)
    configure(undefined)
    view.clear()
  }

  // A slow PDF render may finish after a replacement selection, clear or
  // notebook switch. Only the latest render for its destination may commit.
  async function capture(target: ChatPane, render: () => Promise<Attachment | undefined>) {
    const token = ++captures.current[target]
    setCapturing(previous => ({ ...previous, [target]: true }))
    try {
      const clip = await render()
      if (!clip || token !== captures.current[target]) return
      setClips(previous => ({ ...previous, [target]: clip }))
      configure(previous => previous === target ? undefined : previous)
      view.show(target === 'main' ? 'reading' : 'side')
    } catch (error) {
      if (token === captures.current[target]) throw error
    } finally {
      if (token === captures.current[target]) setCapturing(previous => ({ ...previous, [target]: false }))
    }
  }

  function remove(target: ChatPane) {
    captures.current[target]++
    setCapturing(previous => ({ ...previous, [target]: false }))
    setClips(previous => ({ ...previous, [target]: undefined }))
  }

  function branch(turn: StudyTurn) {
    if (busy.current.side) return
    setReference(turn)
    configure(undefined)
    view.show('side')
  }

  function panel(target: ChatPane) {
    const side = target === 'side'
    const { offset, mainX, main, sideX, width } = view.layout
    const clipped = side ? offset + width < sideX + view.layout.side - 1
      : offset > mainX + 1 || offset + width < mainX + main - 1
    return (
      <AiPanel key={`${target}-${session}`} side={side} settings={settings}
        clip={clips[target]} capturing={!!capturing[target]}
        reference={side ? reference : undefined}
        latest={side && !pending.side ? latest : undefined}
        locate={side ? undefined : locate}
        onBranch={pending.side ? undefined : branch}
        onLocate={turn => {
          configure(undefined)
          setLocate({ id: turn.id })
          view.show('main')
        }}
        onRemoveReference={() => setReference(undefined)}
        onReveal={options.reveal}
        onRemove={() => remove(target)}
        onSelect={() => options.select(target)}
        onBusy={active => {
          busy.current[target] = active
          setPending(previous => ({ ...previous, [target]: active }))
        }}
        onAnswer={turn => { if (!side) setLatest(turn) }}
        onClear={() => {
          remove(target)
          setReference(undefined)
          if (!side) {
            setLatest(undefined)
            setLocate(undefined)
          }
        }}
        onOpenSettings={() => configure(target)}
        settingsForm={configuring === target && (
          <SettingsDialog inline initial={settings} animations={animations}
            onClose={() => configure(undefined)}
            onSave={(next, animate) => {
              options.saveSettings(next, animate)
              configure(undefined)
            }} />
        )}
        onFocus={() => { if (clipped) view.show(target) }}
        onClose={side ? view.closeSide : view.hide}
      />
    )
  }

  function openSettings() {
    view.show('reading')
    configure('main')
  }

  return { main: panel('main'), side: panel('side'), reset, capture, busy, openSettings }
}
