import type { Attachment, ChatInputMessage, QuestionSource } from './ipc'

/** A turn retains a link to its question. The image belongs to the composer. */
export interface StudyTurn {
  id: string
  question: string
  answer: string
  source?: QuestionSource
}

export function questionSource(clip?: Attachment): QuestionSource | undefined {
  if (!clip) return
  const { pageId, label, rect } = clip
  return { pageId, label, rect }
}

export function studyMessages(
  turns: readonly StudyTurn[], reference: StudyTurn | undefined, question: string, clip?: Attachment,
): ChatInputMessage[] {
  const history = reference ? [reference, ...turns.slice(-2)] : turns.slice(-3)
  const messages: ChatInputMessage[] = []
  for (const turn of history) {
    messages.push({ role: 'user', content: turn.question.slice(0, 4000) })
    messages.push({ role: 'assistant', content: turn.answer.slice(0, 6000) })
  }
  messages.push(clip
    ? { role: 'user', content: `【${clip.label} 选区】\n${question}`, images: [clip.dataUrl] }
    : { role: 'user', content: question })
  return messages
}
