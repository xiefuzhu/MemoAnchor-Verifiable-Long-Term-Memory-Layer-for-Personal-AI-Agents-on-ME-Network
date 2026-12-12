import { zeroHash, type Hex } from 'viem'
import type {
  Draft, Extraction, Preview, PreviewRequest, Publication, Revision, Rule, Scope, Version, VersionRequest
} from '../../../packages/schema/index.ts'
import { canonical, hashOf, merkle, nonce } from './hashing.ts'
import { conflict } from './errors.ts'

export type Snapshot = Scope & {
  version: number; parentRoot: Hex; change: Revision; rules: Rule[]
  operationId: Hex; salt: Hex; evidence: Extraction | null
}
export type PendingVersion = Snapshot & { root: Hex }
export type Anchored = PendingVersion & { txHash: Hex }
export type PendingApproval = { publication: Publication; salt: Hex; digest: Hex }
export type Pending = { action:'version'; data: PendingVersion } | { action:'approval'; data: PendingApproval }

export function publicVersion(v: Anchored): Version {
  return { version: v.version, root: v.root, txHash: v.txHash, rules: v.rules, change: v.change }
}

export function reconstructRoot(snapshot: Snapshot): Hex {
  const { owner, agentId, version, operationId, parentRoot, change, rules, salt, evidence } = snapshot
  const metadata = { owner, agentId, version, operationId, parentRoot, change, salt }
  return merkle([
    hashOf('metadata', metadata),
    hashOf('source', [salt, evidence]),
    ...rules.map(rule => hashOf('rule', [salt, rule]))
  ])
}

export function applyRules(change: Revision, history: Anchored[], evidence: Extraction | null): Rule[] {
  const previous = history.at(-1)?.rules ?? []
  const rules = new Map(previous.map(rule => [rule.id, rule]))
  if (change.kind === 'restore') {
    const source = history.find(v => v.version === change.sourceVersion)
    const rule = source?.rules.find(r => r.id === change.ruleId)
    if (!rule) conflict('NO_SOURCE', 'The selected version does not contain this rule.')
    rules.set(rule.id, rule)
  } else {
    if (!evidence || evidence.extractionId !== change.extractionId) conflict('NO_EXTRACTION', 'Missing meeting evidence.')
    if (Object.keys(change.audiences ?? {}).some(id => !change.adopt.some(rule => rule === id))) {
      conflict('INVALID_RULE', 'Choose audiences only for the preferences being adopted.')
    }
    for (const key of change.remove) rules.delete(key)
    for (const key of change.adopt) {
      const candidate = evidence.candidates.find(c => c.id === key)
      const source = evidence.meeting.lines.find(line => line.id === candidate?.lineId)
      if (!candidate || !source || change.remove.includes(key)) {
        conflict('INVALID_RULE', 'Select an extracted preference with a source and a single change.')
      }
      const audiences = change.audiences?.[key]
      rules.set(key, { ...candidate, meetingId: evidence.meeting.meetingId, source,
        ...(audiences ? { audiences: [...new Set(audiences.map(a => a.trim().toLowerCase()))].sort() } : {}) })
    }
  }
  return [...rules.values()].sort((a,b) => a.id < b.id ? -1 : a.id > b.id ? 1 : 0)
}

export function buildVersion(req: VersionRequest, history: Anchored[], evidence: Extraction | null): PendingVersion {
  const prev = history.at(-1)
  if (req.parent !== (prev?.version ?? 0)) conflict('SYNC_REQUIRED', 'Load the verified current memory before making changes.')
  const rules = applyRules(req.change, history, evidence)
  if (canonical(rules) === canonical(prev?.rules ?? [])) conflict('UNCHANGED', 'No preference changed.')
  const snapshot: Snapshot = {
    owner: req.owner, agentId: req.agentId, version: req.parent + 1, change: req.change,
    operationId: nonce(), salt: nonce(), parentRoot: prev?.root ?? zeroHash, rules, evidence
  }
  return { ...snapshot, root: reconstructRoot(snapshot) }
}

function render(extraction: Extraction, grouped: boolean): Draft {
  const { decisions, actions, meeting } = extraction
  const lines = ['Decisions', ...decisions.map(d => '• ' + d.text), '', 'Actions']
  const actionText = (a: typeof actions[number]) => a.text + (a.due ? ' (' + a.due + ')' : '')
  if (grouped) {
    for (const owner of new Set(actions.map(a => a.owner))) {
      lines.push(owner ?? 'Unassigned')
      for (const a of actions.filter(a => a.owner === owner)) lines.push('• ' + actionText(a))
    }
  } else for (const a of actions) lines.push('• ' + (a.owner ?? 'Unassigned') + ' — ' + actionText(a))
  const ids = new Set([...decisions, ...actions].map(item => item.lineId))
  const citations = meeting.lines.filter(line => ids.has(line.id)).map(line => ({ lineId: line.id, quote: line.text }))
  return { body: lines.join('\n'), citations }
}

function redact(draft: Draft, rules: Rule[]): Draft {
  const name = rules.find(r => r.id === 'publicName')
  if (!name || name.id !== 'publicName') return draft
  const pattern = new RegExp(name.from.replace(/[.*+?^${}()|[\]\\]/g, '\\$&'), 'giu')
  const replace = (s: string) => s.replace(pattern, () => name.to)
  return {
    body: replace(draft.body),
    citations: draft.citations.map(c => ({ ...c, quote: replace(c.quote) }))
  }
}

export const approvalDigest = (publication: Publication, salt: Hex) => hashOf('publication', [salt, publication])

function selectRules(version: Anchored, audience: string) {
  return version.rules.filter(rule => !rule.audiences || rule.audiences.includes(audience.trim().toLowerCase()))
}

export function savedPreview(pending: PendingApproval, version: Anchored, extraction: Extraction): Preview {
  const { publication, digest, salt } = pending
  if (approvalDigest(publication, salt) !== digest || publication.root !== version.root) {
    conflict('PREVIEW_MISMATCH', 'Rebuild this draft from the saved memory.')
  }
  const applied = selectRules(version, publication.audience).map(r => r.id)
  return { ...publication, applied, internal: render(extraction, applied.includes('groupByOwner')), digest }
}

export function buildPreview(req: PreviewRequest, version: Anchored, extraction: Extraction) {
  const { edit, ...context } = req
  const rules = selectRules(version, req.audience)
  const applied = rules.map(r => r.id)
  const internal = render(extraction, applied.includes('groupByOwner'))
  // The browser selects evidence by ID. Quotes always come from the saved source.
  const citations = edit?.citationIds?.map(id => {
    const citation = internal.citations.find(c => c.lineId === id)
    if (!citation) conflict('UNKNOWN_CITATION', 'Choose a cited decision or action from this meeting.')
    return citation
  }) ?? internal.citations
  const draft = redact({ body: edit?.body ?? internal.body, citations }, rules)
  const publication: Publication = {
    ...context, root: version.root, operationId: nonce(), draft
  }
  const salt = nonce()
  const digest = approvalDigest(publication, salt)
  const preview: Preview = { ...publication, internal, applied, digest }
  return { preview, pending: { publication, salt, digest } }
}
