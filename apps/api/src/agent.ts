import { zeroHash } from 'viem'
import type {
  ApprovalDraft, ApprovalRequest, Confirmation, ConfirmRequest, History, PreviewRequest,
  Extraction, Receipt, ReviewContext, SavedOperation, Scope, VersionDraft, VersionRequest
} from '../../../packages/schema/index.ts'
import { type Commitment, Registry } from './chain.ts'
import { Problem, conflict } from './errors.ts'
import { disclosureFor } from './disclosure.ts'
import { approvalDigest, buildPreview, buildVersion, publicVersion, reconstructRoot, savedPreview, selectRules, type Pending } from './memory.ts'
import { Store } from './store.ts'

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

  async memoryFor(ctx: ReviewContext) {
    if (await this.chain.head(ctx) !== ctx.version) conflict('STALE_VERSION', 'Refresh the active memory version.')
    if (ctx.version === 0) return { root: zeroHash, rules: [] }
    const current = this.store.versions(ctx).find(v => v.version === ctx.version)
    if (!current || reconstructRoot(current) !== current.root || await this.chain.root(ctx, ctx.version) !== current.root) {
      conflict('MEMORY_MISMATCH', 'Import and verify the active memory before requesting review.')
    }
    return { root: current.root, rules: selectRules(current, ctx.audience) }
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
      return { status: 'draft', kind: 'version', operationId, version, root, change, rules }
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
    const evidence = req.change.kind === 'restore' ? null : store.extraction(req.change.extractionId)
    const current = history.at(-1)
    if (evidence && req.change.kind !== 'restore' && req.change.adopt.length) {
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
    const data = buildVersion(req, history, evidence)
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
    store.stage(req, operationId, { action: 'version', data })
    return {
      operationId, version, root, rules, parent: req.parent, chainId: chain.target.chainId, tx,
      summary: 'Record memory v' + version + ' for ' + req.agentId + ' (' + rules.length + ' preferences)'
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
