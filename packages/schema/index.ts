/** Browser-safe wire types. No runtime imports or wallet secrets. */
export type Hex = `0x${string}`
export type Scope = { owner: Hex; agentId: string }
export type Line = { id: string; speaker: string; text: string; private?: boolean }
export type Meeting = { meetingId: string; title: string; lines: Line[] }
export type RuleId = 'publicName' | 'review' | 'groupByOwner'
export type Candidate = { lineId: string; audiences?: string[] } & (
  | { id: 'publicName'; from: string; to: string }
  | { id: 'review' | 'groupByOwner' }
)
export type Rule = Candidate & { meetingId: string; source: Line; audiences?: string[] }
export type Decision = { text: string; lineId: string; sourceLineIds?: string[] }
export type Action = Decision & { owner: string | null; due: string | null }
/** A verbatim confidential clause and its sensitive tokens, kept on the authoring side. */
export type Restriction = { lineId: string; text: string; terms?: string[] }
export type SourceSpan = { lineId: string; text: string }
export type Findings = {
  decisions: Decision[]; actions: Action[]; candidates: Candidate[]
  restrictions?: Restriction[]; preserve?: SourceSpan[]
}
export type ReviewContext = Scope & { version: number; audience: string }
export type ExtractRequest = { meeting: Meeting; engine: 'model' | 'fixture'; context?: ReviewContext }
export type DraftEdit = { body?: string; citationIds?: string[]; exceptNameFrom?: string }
export type ReviewDecision = 'accept' | 'keep_private'
export type ReviewRequest = ReviewContext & { extractionId: Hex; edit?: DraftEdit }
export type ReviewIssue = { kind: 'correction' | 'question'; lineIds: string[]; reason: string }
export type Review = ReviewContext & {
  proposalId: Hex; model: string; root: Hex; editHash?: Hex
  proposalDraft?: Draft; relaxed?: Restriction[]
  /** Public evidence selected for this copy. Internal sourceLineIds remain independent. */
  publicCitationIds?: string[]
  status: 'pass' | 'revised' | 'needs_review'; issues: ReviewIssue[]
}
export type CandidateIssue = { lineId: string; id: RuleId; code: 'SOURCE_NOT_FOUND' | 'NAME_NOT_IN_SOURCE' | 'SAME_NAME' }
export type Extraction = Findings & ExtractRequest & {
  extractionId: Hex; candidateIssues?: CandidateIssue[]; producer?: string; review?: Review
}
export type ExtractionJob = { stage: 'extract' | 'review'; jobId: Hex; startedAt: string; timeoutMs: number } & (
  | { status: 'running' }
  | { status: 'succeeded'; extractionId: Hex; finishedAt: string }
  | { status: 'failed'; error: ApiError; finishedAt: string }
)
export type Revision = { kind: 'save' | 'replay'; extractionId: Hex; adopt: RuleId[]; remove: RuleId[]
    audiences?: Partial<Record<RuleId, string[]>>; nameFrom?: string; acceptReview?: true }
  | { kind: 'restore'; ruleId: RuleId; sourceVersion: number; nameFrom?: string }
export type VersionRequest = Scope & { parent: number; change: Revision }
export type Version = {
  version: number; root: Hex; txHash: Hex; rules: Rule[]; change: Revision
}
export type Tx = { from: Hex; to: Hex; data: Hex; value: '0x0' }
export type Prepared = {
  operationId: Hex; version: number; root: Hex; chainId: number; tx: Tx; summary: string
}
export type VersionDraft = Prepared & { rules: Rule[]; parent: number }
export type Citation = { lineId: string; quote: string }
export type Draft = { body: string; citations: Citation[] }
export type PreviewRequest = ReviewRequest & { reviewDecision?: ReviewDecision }
export type Publication = Omit<PreviewRequest, 'edit' | 'reviewDecision'> & {
  root: Hex; operationId: Hex; draft: Draft
}
/** Editorial context. Never part of the delivered publication or signed receipt. */
export type Disclosure = {
  filteredLineIds: string[]; missingCitationIds: string[]; bodyEdited: boolean; bodyFiltered: boolean
}
export type Preview = Publication & { internal: Draft; digest: Hex; applied: RuleId[]; disclosure?: Disclosure; review?: Review; needsDecision?: true; reviewDecision?: ReviewDecision }
export type ApprovalRequest = Scope & { operationId: Hex }
export type ApprovalDraft = Prepared & { digest: Hex; salt: Hex }
export type ConfirmRequest = ApprovalRequest & { txHash: Hex }
export type Target = { chainId: number; registry: Hex }
export type Receipt = Target & {
  format: 'memoanchor-receipt-v1'; txHash: Hex; digest: Hex; salt: Hex
  approved: Publication; delivered: Publication
}
export type Confirmation =
  | { status: 'pending'; operationId: Hex; txHash: Hex }
  | { status: 'anchored'; operationId: Hex; version: Version }
  | { status: 'delivered'; operationId: Hex; receipt: Receipt }
export type SavedOperation = Confirmation
  | { status: 'draft'; kind: 'version'; operationId: Hex; version: number; root: Hex; rules: Rule[]; change: Revision }
  | { status: 'draft'; kind: 'approval'; operationId: Hex; preview: Preview }
export type History = Scope & { head: number | null; versions: Version[]; inbox: Receipt[] }
export type Backup = {
  format: 'memoanchor-backup-v1'
  kdf: { name: 'scrypt'; n: 32768; r: 8; p: 1; salt: string }
  cipher: { name: 'aes-256-gcm'; iv: string; tag: string }
  ciphertext: string
}
export type BackupRequest = Scope & { version: number; password: string }
export type VerifyRequest = Scope & (
  | { backup: Backup; password: string; importCurrent?: boolean }
  | { receipt: Receipt }
)
export type Verification = {
  status: 'current' | 'historical' | 'mismatch' | 'unavailable'
  version: number; head: number | null; rootMatches: boolean | null
  canApprove: boolean; imported: boolean; versions?: Version[]
} | {
  status: 'verified' | 'mismatch' | 'unavailable'
  approvedMatches: boolean | null; deliveryMatches: boolean | null; txHash: Hex
}
export type Identity = { address: Hex; meAddress: string; status: 'linked' | 'unlinked' | 'unavailable'; via?: 'main' | 'sub' }
export type Health = Target & {
  mode: 'local' | 'me'; modelConfigured: boolean; reviewModel?: string; readOnly: boolean; demoOwner?: Hex
}
export type ApiError = {
  code: string; message: string; version?: number; head?: number; rootMatches?: boolean | null
  canApprove?: false; blockNumber?: string; revertData?: Hex; call?: Tx & { blockNumber: string }
}

export type Routes = {
  'GET /health': [undefined, Health]
  'GET /identity': [{ owner: Hex | `me1${string}` }, Identity]
  'GET /history': [Scope, History]
  'GET /extraction': [{ extractionId: Hex }, Extraction]
  'GET /operation': [ApprovalRequest, SavedOperation]
  'GET /receipt': [ApprovalRequest, Receipt]
  'POST /extract': [ExtractRequest, Extraction]
  'POST /extract/jobs': [ExtractRequest, ExtractionJob]
  'GET /extract/jobs': [{ jobId: Hex }, ExtractionJob]
  'POST /extract/jobs/retry': [{ jobId: Hex }, ExtractionJob]
  'POST /review/jobs': [ReviewRequest, ExtractionJob]
  'GET /review/jobs': [{ jobId: Hex }, ExtractionJob]
  'POST /review/jobs/retry': [{ jobId: Hex }, ExtractionJob]
  'POST /versions': [VersionRequest, VersionDraft]
  'POST /backup': [BackupRequest, Backup]
  'POST /verify': [VerifyRequest, Verification]
  'POST /preview': [PreviewRequest, Preview]
  'POST /approve': [ApprovalRequest, ApprovalDraft]
  'POST /confirm': [ConfirmRequest, Confirmation]
  'POST /dev/send': [ApprovalRequest, { txHash: Hex }]
}
