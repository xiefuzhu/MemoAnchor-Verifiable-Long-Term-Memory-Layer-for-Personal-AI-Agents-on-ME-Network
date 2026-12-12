import { zeroHash } from 'viem'
import type {
  ApprovalDraft, ApprovalRequest, Confirmation, ConfirmRequest, History, PreviewRequest,
  Extraction, Receipt, SavedOperation, Scope, VersionDraft, VersionRequest,
  MemoryNote, MeetingNotes, SaveNoteRequest
} from '../../../packages/schema/index.ts'
import { type Commitment, Registry } from './chain.ts'
import { Problem, conflict } from './errors.ts'
import { disclosureFor } from './disclosure.ts'
import { approvalDigest, buildPreview, buildVersion, publicVersion, reconstructRoot, savedPreview, selectRules, type Pending } from './memory.ts'
import { Store } from './store.ts'
import { activeNotes, changes, currentNotes, notePage, noteSummary, revision, undo } from './notes.ts'

function commitment(pending: Pending): Commitment {
  if (pending.action === 'version') return pending.data
  return { ...pending.data.publication, digest: pending.data.digest }
}

export class Agent {
  store: Store
  chain: Registry
  reviewEnabled = false
  constructor(store: Store, chain: Registry) {
    this.store = store
    this.chain = chain
  }

  // Notes are signed as deltas. Authenticate the parent chain before reading
  // older pages, including when only a preference changed at the current head.
  async verifiedHistory(scope: Scope, expected?: number) {
    const head = await this.chain.head(scope)
    if (expected !== undefined && head !== expected) conflict('STALE_VERSION', 'Refresh the active memory version.')
    const history = this.store.versions(scope)
    if (history.length !== head || history.some((v, i) => v.version !== i+1 ||
        v.parentRoot !== (history[i-1]?.root ?? zeroHash) || reconstructRoot(v) !== v.root) ||
        (head && await this.chain.root(scope, head) !== history.at(-1)?.root)) {
      conflict('MEMORY_MISMATCH', 'Import and verify the current memory before reading notes.')
    }
    return history
  }

  async memoryFor(ctx: Scope & { version?: number; audience: string }, notebook = false) {
    const history = await this.verifiedHistory(ctx, ctx.version)
    const current = history.at(-1)
    return { root: current?.root ?? zeroHash, version: current?.version ?? 0,
      rules: current ? selectRules(current, ctx.audience) : [],
      ...(notebook ? { notes: activeNotes(currentNotes(history, this.store.localNotes(ctx))) } : {}) }
  }

  async saveNote(req: SaveNoteRequest) {
    const history = await this.verifiedHistory(req)
    const { note } = req
    const evidence = req.extractionId ? this.store.extraction(req.extractionId) : undefined
    if (evidence && (evidence.review?.owner !== req.owner || evidence.review.agentId !== req.agentId)) {
      conflict('NOTE_SOURCE', 'Select the reviewed meeting for this project.')
    }
    const notes = currentNotes(history, this.store.localNotes(req))
    if (note.id && !notes.some(n => n.id === note.id)) conflict('UNKNOWN_NOTE', 'Choose an existing note or omit its ID.')
    const event = revision(note, evidence)
    this.store.appendNote(req,event)
    return notePage({ ...req, id: event.note.id }, history, this.store.localNotes(req))
  }

  async undoNote(req: Scope & Pick<MemoryNote, 'id' | 'revisionId'>) {
    const history = await this.verifiedHistory(req)
    const page = notePage(req, history, this.store.localNotes(req))
    this.store.appendNote(req, undo(page, req.revisionId))
    return notePage(req, history, this.store.localNotes(req))
  }

  // Inside the same SQLite transaction as the reviewed extraction and job result.
  remember(scope: Scope, result: Extraction, seen: MemoryNote[]): MeetingNotes {
    const review = result.review!
    const history = this.store.versions(scope)
    const current = currentNotes(history, this.store.localNotes(scope))
    const saved: MeetingNotes['saved'] = []
    const pending: MeetingNotes['pending'] = []
    const suggestions = review.noteSuggestions ?? []
    for (const suggestion of suggestions) {
      const id = suggestion.id
      const question = review.issues.some(i => i.kind === 'question' && i.lineIds.some(l => suggestion.lineIds.includes(l)))
      const concurrent = id && current.find(n => n.id === id)?.revisionId !== seen.find(n => n.id === id)?.revisionId
      if (question || concurrent || (id && suggestions.filter(n => n.id === id).length > 1)) {
        pending.push(suggestion)
        continue
      }
      const event = revision(suggestion, result)
      this.store.appendNote(scope,event)
      saved.push(noteSummary({ ...event.note, version: null }))
    }
    const reminders = currentNotes(history, this.store.localNotes(scope)).filter(n => n.state === 'open').map(noteSummary)
    return { saved, pending, reminders }
  }

  private requireReview(e: Extraction) {
    if (e.engine === 'model' && this.reviewEnabled && !e.review) {
      conflict('REVIEW_REQUIRED', 'Submit the proposal for review and use the reviewed extraction ID.')
    }
  }

  // Old staged copies can predate filtering. Never rewrite an already hashed
  // publication. Ask for a fresh preview only when the old content is affected.
  private checkPending(pending: Pending) {
    if (pending.action !== 'approval') return
    if (pending.data.needsDecision) conflict('REVIEW_DECISION', 'Resolve the open questions and preview again.')
    const { draft, extractionId } = pending.data.publication
    const source = this.store.extraction(extractionId)
    if (pending.data.disclosure) {
      this.requireReview(source)
      return
    }
    const policy = disclosureFor(source)
    if ((source.engine === 'model' && !source.review) || policy.clean(draft.body) !== draft.body || draft.citations.some(c =>
      policy.filteredLineIds.includes(c.lineId) || policy.clean(c.quote) !== c.quote)) {
      conflict('PREVIEW_OUTDATED', 'Rebuild this preview to exclude restricted material.')
    }
  }

  async history(scope: Scope): Promise<History> {
    let head: number | null = null
    try { await this.chain.check(); head = await this.chain.head(scope) } catch { /* Show the local history as unverified. */ }
    return { ...scope, head, versions: this.store.versions(scope).map(publicVersion), inbox: this.store.inbox(scope) }
  }

  saved(req: ApprovalRequest): SavedOperation {
    const { pending, confirmed } = this.store.operation(req, req.operationId)
    if (confirmed) return confirmed
    if (pending.action === 'version') {
      const { operationId, version, root, change, rules } = pending.data
      if (reconstructRoot(pending.data) !== root) conflict('MEMORY_MISMATCH', 'The pending version changed.')
      const notes = changes(pending.data.notes ?? [], null)
      return { status: 'draft', kind: 'version', operationId, version, root, change, rules,
        ...(notes.length ? { noteChanges: notes } : {}) }
    }
    const p = pending.data.publication
    const version = this.store.versions(req).find(v => v.version === p.version)
    if (!version || reconstructRoot(version) !== version.root) conflict('MEMORY_MISMATCH', 'Verify the saved memory.')
    const preview = savedPreview(pending.data, version, this.store.extraction(p.extractionId))
    return { status: 'draft', kind: 'approval', operationId: p.operationId, preview }
  }

  async version(req: VersionRequest): Promise<VersionDraft> {
    const { store, chain } = this
    const history = store.versions(req)
    const evidence = 'extractionId' in req.change ? store.extraction(req.change.extractionId) : null
    const current = history.at(-1)
    if (evidence && 'adopt' in req.change && req.change.adopt.length) {
      this.requireReview(evidence)
      const review = evidence.review
      if (review && (review.owner !== req.owner || review.agentId !== req.agentId ||
          review.version !== req.parent || review.root !== (current?.root ?? zeroHash))) {
        conflict('REVIEW_OUTDATED', 'Review against the current memory before adopting preferences.')
      }
      if (review?.status === 'needs_review' && !req.change.acceptReview) {
        conflict('REVIEW_DECISION', 'Resolve the outstanding questions before adopting preferences.')
      }
    }
    const batch = req.includeNotes || req.change.kind === 'notes' ? store.localNotes(req) : []
    const data = buildVersion(req, history, evidence, batch)
    if (current && (reconstructRoot(current) !== current.root || await chain.root(req, current.version) !== current.root)) {
      conflict('MEMORY_MISMATCH', 'Verify the current memory before editing.')
    }
    if (req.change.kind === 'restore') {
      const source = history[req.change.sourceVersion - 1]
      if (!source || reconstructRoot(source) !== source.root || await chain.root(req, source.version) !== source.root) {
        conflict('MEMORY_MISMATCH', 'Verify the original rule before restoring it.')
      }
    }
    const tx = await chain.preflight(data)
    const { operationId, version, rules, root } = data
    const notes = changes(batch, null)
    store.stage(req, operationId, { action: 'version', data })
    return {
      operationId, version, root, rules, parent: req.parent, chainId: chain.target.chainId, tx,
      ...(notes.length ? { noteChanges: notes } : {}),
      summary: 'Record memory v' + version + ' for ' + req.agentId + ' (' + rules.length + ' preferences' +
        (notes.length ? ', ' + notes.length + ' note edits' : '') + ')'
    }
  }

  preview(req: PreviewRequest) {
    const source = this.store.versions(req).find(v => v.version === req.version)
    if (!source) throw new Problem(404, 'MISSING_VERSION', 'Import or save the selected memory first.')
    if (reconstructRoot(source) !== source.root) conflict('MEMORY_MISMATCH', 'Verify this memory before use.')
    const extraction = this.store.extraction(req.extractionId)
    this.requireReview(extraction)
    const result = buildPreview(req, source, extraction)
    this.store.stage(req, result.preview.operationId, { action: 'approval', data: result.pending })
    return result.preview
  }

  async approve(req: ApprovalRequest): Promise<ApprovalDraft> {
    const { pending, confirmed } = this.store.operation(req, req.operationId)
    if (pending.action !== 'approval') conflict('NOT_PREVIEW', 'Choose a public preview.')
    if (confirmed) conflict('OPERATION_USED', 'This preview is already approved.')
    this.checkPending(pending)
    const { publication: p, digest, salt } = pending.data
    if (approvalDigest(p, salt) !== digest) conflict('PREVIEW_MISMATCH', 'Rebuild this preview.')
    const tx = await this.chain.preflight(commitment(pending))
    return {
      operationId: req.operationId, digest, salt, version: p.version, root: p.root,
      chainId: this.chain.target.chainId, tx,
      summary: 'Approve the public copy for ' + p.audience + ' using v' + p.version
    }
  }

  async localTransaction(req: ApprovalRequest) {
    const { pending, confirmed } = this.store.operation(req, req.operationId)
    if (confirmed) conflict('OPERATION_USED', 'Read the existing confirmation.')
    this.checkPending(pending)
    return this.chain.preflight(commitment(pending))
  }

  async confirm(req: ConfirmRequest): Promise<Confirmation> {
    const { store, chain } = this
    const { operationId, txHash } = req
    const { pending, confirmed } = store.operation(req, operationId)
    if (confirmed && confirmed.status !== 'pending') {
      const known = confirmed.status === 'anchored' ? confirmed.version.txHash : confirmed.receipt.txHash
      if (known !== txHash) conflict('TX_MISMATCH', 'This operation was confirmed by another transaction.')
      return confirmed
    }
    this.checkPending(pending)
    const evidence = await chain.confirm(commitment(pending), txHash)
    if (!evidence) return { status: 'pending', operationId, txHash }
    if (pending.action === 'version') {
      const version = { ...pending.data, txHash }
      if (reconstructRoot(version) !== version.root) conflict('MEMORY_MISMATCH', 'The staged memory changed.')
      return store.complete(req, { status: 'anchored', operationId, version: publicVersion(version) }, version)
    }
    const { publication, digest, salt } = pending.data
    if (approvalDigest(publication, salt) !== digest) conflict('PREVIEW_MISMATCH', 'The approved content changed.')
    // An approved copy that has not yet been delivered must still be current.
    if (await chain.head(req) !== publication.version) conflict('STALE_VERSION', 'A newer version exists. Rebuild this preview.')
    const receipt: Receipt = {
      format: 'memoanchor-receipt-v1', ...chain.target, txHash, digest, salt,
      approved: publication, delivered: structuredClone(publication)
    }
    return store.complete(req, { status: 'delivered', operationId, receipt })
  }
}
