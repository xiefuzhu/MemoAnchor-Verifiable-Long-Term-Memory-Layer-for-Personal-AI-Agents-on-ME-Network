import { zeroHash } from 'viem'
import type { Extraction, Line, MemoryNote, Notebook, NoteEdit, NotePage, NoteSummary, Scope } from '../../../packages/schema/index.ts'
import type { Anchored } from './memory.ts'
import { conflict, Problem } from './errors.ts'
import { nonce } from './hashing.ts'

// A local revision is the same record later covered by the signed Merkle root.
// Only the enclosing checkpoint supplies its version, root and transaction.
export type NoteEvent = { note: Omit<MemoryNote,'version'>; sources: Line[] }
export function revision(edit: NoteEdit, evidence?: Extraction): NoteEvent {
  const { lineIds, ...content } = edit
  const sources = evidence?.meeting.lines.filter(l => lineIds?.includes(l.id)) ?? []
  if (evidence && (!sources.length || sources.length !== new Set(lineIds).size)) {
    conflict('NOTE_SOURCE', 'Choose sources from this meeting.')
  }
  const note = {
    ...content, id: edit.id ?? 'n' + nonce().slice(2,14), revisionId: nonce(), recordedAt: new Date().toISOString(),
    ...(evidence ? { meetingId: evidence.meeting.meetingId, lineIds: sources.map(l => l.id) } : {})
  }
  return { note, sources }
}

// Undo always appends. An earlier checkpoint and its evidence remain verifiable.
export function undo(page: NotePage, revisionId: string): NoteEvent {
  if (page.note.revisionId !== revisionId) conflict('NOTE_CHANGED', 'This note has changed. Open the latest entry.')
  const previous = page.history.at(-2)
  const { version, ...prior } = previous?.note ?? page.note
  const note = { ...prior, state: previous ? prior.state : 'archived' as const,
    undoOf: page.note.revisionId, revisionId: nonce(), recordedAt: new Date().toISOString() }
  return { note, sources: (previous ?? page.history.at(-1)!).sources }
}

export function changes(events: NoteEvent[], version: number | null) {
  return events.map(({note}) => ({ ...note, version }))
}

export function currentNotes(history: Anchored[], local: NoteEvent[]) {
  const latest = new Map<string, MemoryNote>()
  for (const record of history) {
    for (const note of changes(record.notes ?? [], record.version)) latest.set(note.id, note)
  }
  for (const note of changes(local, null)) latest.set(note.id, note)
  return [...latest.values()].sort((a,b) => b.recordedAt.localeCompare(a.recordedAt))
}

export function noteSummary({body, lineIds, ...entry}: MemoryNote): NoteSummary { return entry }
export function activeNotes(notes: MemoryNote[]) {
  return notes.filter(n => n.state === 'open' || n.state === 'reference')
}
const singleLine = (s: string) => s.replace(/\s+/gu, ' ').trim()
function description(n: MemoryNote) {
  return [n.state, n.owner, n.due].filter(Boolean).map(x => singleLine(x!)).join(' · ')
}

// Filenames are derived from assigned IDs only. Notes can never supply file paths.
export function noteIndex(notes: MemoryNote[]) {
  const lines = activeNotes(notes).map(n =>
    '- [' + singleLine(n.title).replace(/[[\]\\]/g,'\\$&') + '](notes/' + n.id + '.md) — ' + description(n))
  return ['# MEMORY.md', '', ...lines, ''].join('\n')
}

export function noteMarkdown(n: MemoryNote) {
  return ['# ' + singleLine(n.title), '', description(n), '', n.body, '',
    '---', n.id +  (n.version === null ? ' · local' : ' · v' + n.version) + (n.meetingId ? ' · ' + singleLine(n.meetingId) +
      ' · ' + n.lineIds?.map(singleLine).join(', ') : ' · manual'), ''].join('\n')
}

export function notebook(scope: Scope, history: Anchored[], local: NoteEvent[]): Notebook {
  const notes = currentNotes(history, local)
  const entries = notes.map(noteSummary)
  const last = history.at(-1)
  return { owner: scope.owner, agentId: scope.agentId, version: last?.version ?? 0, root: last?.root ?? zeroHash,
    index: noteIndex(notes), entries, reminders: entries.filter(n => n.state === 'open'), localEdits: local.length }
}

export function notePage(scope: Scope & { id: string }, history: Anchored[], local: NoteEvent[]): NotePage {
  const revisions: NotePage['history'] = []
  function add(events: NoteEvent[], checkpoint?: Anchored) {
    for (const e of events) {
      if (e.note.id === scope.id) revisions.push({ note:{ ...e.note, version: checkpoint?.version ?? null },
        sources: e.sources, root: checkpoint?.root ?? null, txHash: checkpoint?.txHash ?? null })
    }
  }
  for (const v of history) add(v.notes ?? [], v)
  add(local)
  const note = revisions.at(-1)?.note
  if (!note) throw new Problem(404, 'UNKNOWN_NOTE', 'No such note for this project.')
  const last = history.at(-1)
  return { owner: scope.owner, agentId: scope.agentId, version: last?.version ?? 0, root: last?.root ?? zeroHash,
    note, markdown: noteMarkdown(note), history: revisions }
}
