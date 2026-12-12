import { zeroHash, type Hex } from 'viem'
import type {
  Candidate, Disclosure, RuleId, Draft, DraftEdit, ReviewDecision, Extraction, Preview, PreviewRequest, Publication, Revision, Rule, Scope, Version, VersionRequest
} from '../../../packages/schema/index.ts'
import { canonical, hashOf, merkle, nonce } from './hashing.ts'
import { aliasKey, disclosureFor, renameFor } from './disclosure.ts'
import { sources } from './sources.ts'
import { conflict } from './errors.ts'
import { changes, noteSummary, type NoteEvent } from './notes.ts'

export type Snapshot = Scope & {
  version: number; parentRoot: Hex; change: Revision; rules: Rule[]
  operationId: Hex; salt: Hex; evidence: Extraction | null; notes?: NoteEvent[]
}
export type PendingVersion = Snapshot & { root: Hex }
export type Anchored = PendingVersion & { txHash: Hex }
export type PendingApproval = { publication: Publication; salt: Hex; digest: Hex; disclosure?: Disclosure; applied?: RuleId[]; needsDecision?: true; reviewDecision?: ReviewDecision }
export type Pending = { action:'version'; data: PendingVersion } | { action:'approval'; data: PendingApproval }

export function publicVersion(v: Anchored): Version {
  const notes = changes(v.notes ?? [], v.version)
  return { version: v.version, root: v.root, txHash: v.txHash, rules: v.rules, change: v.change,
    ...(notes.length ? { noteChanges: notes.map(noteSummary) } : {}) }
}

export function reconstructRoot(snapshot: Snapshot): Hex {
  const { owner, agentId, version, operationId, parentRoot, change, rules, salt, evidence } = snapshot
  const metadata = { owner, agentId, version, operationId, parentRoot, change, salt }
  return merkle([
    hashOf('metadata', metadata),
    hashOf('source', [salt, evidence]),
    ...rules.map(rule => hashOf('rule', [salt, rule])),
    ...(snapshot.notes ?? []).map(event => hashOf('note', [salt, event]))
  ])
}

export function applyRules(change: Revision, history: Anchored[], evidence: Extraction | null): Rule[] {
  let rules = [...history.at(-1)?.rules ?? []]
  if (change.kind === 'notes') return rules
  const nameFrom = change.nameFrom && aliasKey(change.nameFrom)
  const matches = (r: Candidate, key: RuleId) => r.id === key &&
    (r.id !== 'publicName' || !nameFrom || aliasKey(r.from) === nameFrom)
  const incoming: Rule[] = []
  if (change.kind === 'restore') {
    const source = history.find(v => v.version === change.sourceVersion)
    incoming.push(...source?.rules.filter(r => matches(r, change.ruleId)) ?? [])
    if (!incoming.length) conflict('NO_SOURCE', 'The selected version does not contain this rule.')
  } else {
    if (!evidence || evidence.extractionId !== change.extractionId) conflict('NO_EXTRACTION', 'Missing meeting evidence.')
    if (Object.keys(change.audiences ?? {}).some(id => !change.adopt.some(rule => rule === id))) {
      conflict('INVALID_RULE', 'Choose audiences only for the preferences being adopted.')
    }
    rules = rules.filter(r => !change.remove.some(key => matches(r, key)))
    for (const key of new Set(change.adopt)) {
      const candidates = evidence.candidates.filter(c => matches(c, key))
      if (candidates.length === 0 || change.remove.includes(key)) {
        conflict('INVALID_RULE', 'Select an extracted preference with a source and a single change.')
      }
      for (const candidate of candidates) {
        const source = evidence.meeting.lines.find(line => line.id === candidate.lineId)
        if (!source) conflict('INVALID_RULE', 'Missing source for this preference.')
        const audiences = change.audiences?.[key] ?? candidate.audiences
        incoming.push({ ...candidate, meetingId: evidence.meeting.meetingId, source,
          ...(audiences ? { audiences: [...new Set(audiences.map(a => a.trim().toLowerCase()))].sort() } : {}) })
      }
    }
  }
  for (const rule of incoming) {
    if (rule.id !== 'publicName') {
      rules = rules.filter(r => r.id !== rule.id)
    } else {
      // Distinct aliases coexist. Scoped replacements preserve mappings for other audiences.
      const revised: Rule[] = []
      for (const old of rules) {
        if (old.id !== 'publicName' || aliasKey(old.from) !== aliasKey(rule.from)) {
          revised.push(old)
          continue
        }
        const rest = old.audiences?.filter(a => !rule.audiences?.includes(a))
        if (rest?.length && rule.audiences) revised.push({ ...old, audiences: rest })
        if (incoming.includes(old) && old.to !== rule.to && (!old.audiences || !rule.audiences ||
            old.audiences.some(a => rule.audiences!.includes(a)))) {
          conflict('AMBIGUOUS_NAME', 'Choose one public name per alias and audience.')
        }
      }
      rules = revised
    }
    rules.push(rule)
  }
  const keyOf = (r: Rule) => r.id === 'publicName' ? [r.id, aliasKey(r.from), r.audiences?.join(',')].join('/') : r.id
  return rules.sort((a,b) => keyOf(a) < keyOf(b) ? -1 : keyOf(a) > keyOf(b) ? 1 : 0)
}

export function buildVersion(req: VersionRequest, history: Anchored[], evidence: Extraction | null, notes: NoteEvent[] = []): PendingVersion {
  const prev = history.at(-1)
  if (req.parent !== (prev?.version ?? 0)) conflict('SYNC_REQUIRED', 'Load the verified current memory before making changes.')
  const rules = applyRules(req.change, history, evidence)
  if (!notes.length && canonical(rules) === canonical(prev?.rules ?? [])) conflict('UNCHANGED', 'No memory changed.')
  const snapshot: Snapshot = {
    owner: req.owner, agentId: req.agentId, version: req.parent + 1, change: req.change,
    operationId: nonce(), salt: nonce(), parentRoot: prev?.root ?? zeroHash, rules, evidence, ...(notes.length ? { notes } : {})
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
  const ids = new Set([...decisions, ...actions].flatMap(sources))
  const citations = meeting.lines.filter(line => ids.has(line.id)).map(line => ({ lineId: line.id, quote: line.text }))
  return { body: lines.join('\n'), citations }
}

export const approvalDigest = (publication: Publication, salt: Hex) => hashOf('publication', [salt, publication])

export function selectRules(version: Anchored, audience: string) {
  return version.rules.filter(rule => !rule.audiences || rule.audiences.includes(audience.trim().toLowerCase()))
}

function editorialNotes(d?: Disclosure) {
  return d && (d.bodyEdited || d.bodyFiltered || d.filteredLineIds.length || d.missingCitationIds.length)
    ? { disclosure: d } : {}
}

export function savedPreview(pending: PendingApproval, version: Anchored, extraction: Extraction): Preview {
  const { publication, digest, salt } = pending
  if (approvalDigest(publication, salt) !== digest || publication.root !== version.root) {
    conflict('PREVIEW_MISMATCH', 'Rebuild this draft from the saved memory.')
  }
  const applied = pending.applied ?? [...new Set(selectRules(version, publication.audience).map(r => r.id))]
  return { ...publication, applied, ...editorialNotes(pending.disclosure),
    ...(pending.reviewDecision ? { reviewDecision: pending.reviewDecision } : {}),
    ...(extraction.review ? { review: extraction.review } : {}), ...(pending.needsDecision ? { needsDecision: true as const } : {}),
    internal: render(extraction, applied.includes('groupByOwner')), digest }
}

export function projectDraft(extraction: Extraction, rules: Rule[], edit?: DraftEdit) {
  if (edit?.exceptNameFrom) {
    const excluded = aliasKey(edit.exceptNameFrom)
    const keep = rules.filter(r => r.id !== 'publicName' || aliasKey(r.from) !== excluded)
    if (keep.length === rules.length) conflict('UNKNOWN_ALIAS', 'Select one active mapping for this copy.')
    rules = keep
  }
  const applied = [...new Set(rules.map(r => r.id))]
  const grouped = applied.includes('groupByOwner')
  const internal = render(extraction, grouped)
  const policy = disclosureFor(extraction)
  const visible = render({ ...extraction, decisions: extraction.decisions.filter(policy.visible),
    actions: extraction.actions.filter(policy.visible) }, grouped)
  // Review can add a citation that was absent from the initial proposal.
  // Resolve editor selections against the same transcript on both passes.
  const citations = edit?.citationIds?.map(id => {
    const line = extraction.meeting.lines.find(line => line.id === id)
    if (!line) conflict('UNKNOWN_CITATION', 'Choose a source line from this meeting.')
    return { lineId: line.id, quote: line.text }
  }) ?? visible.citations
  const body = edit?.body ?? visible.body
  // An explicit edit can narrow the selection, and the reviewer can never add
  // a quote the author excluded. Filtering is still applied to each fragment.
  const selected = extraction.review?.publicCitationIds
  const safe = policy.apply({ body, citations: selected ? citations.filter(c => selected.includes(c.lineId)) : citations })
  const rename = renameFor(rules, extraction.preserve?.map(s => s.text))
  const publish = (s: string) => policy.clean(rename(s))
  const draft = { body: publish(safe.body), citations: safe.citations.map(c => ({ ...c, quote: publish(c.quote) })) }
  const linked = new Set(draft.citations.map(c => c.lineId))
  const disclosure: Disclosure = {
    filteredLineIds: policy.filteredLineIds,
    missingCitationIds: internal.citations.map(c => c.lineId).filter(id => !linked.has(id)),
    bodyEdited: edit?.body !== undefined,
    bodyFiltered: safe.body !== body || (edit?.body === undefined && visible.body !== internal.body)
  }
  return { internal, applied, disclosure, draft }
}

export function buildPreview(req: PreviewRequest, version: Anchored, extraction: Extraction) {
  const { edit, reviewDecision, ...context } = req
  const { review } = extraction
  if (review && (review.owner !== req.owner || review.agentId !== req.agentId ||
      review.version !== req.version || review.root !== version.root || review.audience !== req.audience ||
      review.editHash !== (edit ? hashOf('review-edit', edit) : undefined))) {
    conflict('REVIEW_OUTDATED', 'Review the original proposal with the current memory, audience and edits.')
  }
  if (edit?.exceptNameFrom && !review) conflict('REVIEW_REQUIRED', 'Review the one-time exception before previewing.')
  if (reviewDecision === 'keep_private' && !review?.relaxed?.length) conflict('INPUT', 'There is no proposed disclosure change.')
  const source = reviewDecision === 'keep_private' && review?.relaxed?.length
    ? { ...extraction, restrictions: [...extraction.restrictions ?? [], ...review.relaxed] } : extraction
  const { internal, applied, disclosure, draft } = projectDraft(source, selectRules(version, req.audience), edit)
  const decision = reviewDecision ? { reviewDecision }
    : review?.status === 'needs_review' ? { needsDecision: true as const } : {}
  const publication: Publication = {
    ...context, root: version.root, operationId: nonce(), draft
  }
  const salt = nonce()
  const digest = approvalDigest(publication, salt)
  const preview: Preview = { ...publication, internal, applied, ...editorialNotes(disclosure), digest, ...(review ? { review } : {}), ...decision }
  return { preview, pending: { publication, salt, digest, disclosure, applied, ...decision } }
}
