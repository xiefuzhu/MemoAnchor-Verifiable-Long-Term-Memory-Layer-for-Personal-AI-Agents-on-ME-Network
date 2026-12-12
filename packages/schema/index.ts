/** Browser-safe wire types. No runtime imports or wallet secrets. */
export type Hex = `0x${string}`
export type Scope = { owner: Hex; agentId: string }
export type Line = { id: string; speaker: string; text: string }
export type Meeting = { meetingId: string; title: string; lines: Line[] }
export type RuleId = 'publicName' | 'review' | 'groupByOwner'
export type Candidate = { lineId: string } & (
  | { id: 'publicName'; from: string; to: string }
  | { id: 'review' | 'groupByOwner' }
)
export type Rule = Candidate & { meetingId: string; source: Line }
export type Decision = { text: string; lineId: string }
export type Action = Decision & { owner: string | null; due: string | null }
export type Findings = { decisions: Decision[]; actions: Action[]; candidates: Candidate[] }
export type ExtractRequest = { meeting: Meeting; engine: 'model' | 'fixture' }
export type Extraction = Findings & ExtractRequest & { extractionId: Hex }
export type Revision = { kind: 'save' | 'replay'; extractionId: Hex; adopt: RuleId[]; remove: RuleId[] }
  | { kind: 'restore'; ruleId: RuleId; sourceVersion: number }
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
export type PreviewRequest = Scope & { extractionId: Hex; version: number; audience: string }
export type Publication = PreviewRequest & {
  root: Hex; operationId: Hex; draft: Draft
}
export type Preview = Publication & { internal: Draft; digest: Hex; applied: RuleId[] }
export type ApprovalRequest = Scope & { operationId: Hex }
export type ApprovalDraft = Prepared & { digest: Hex }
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
  mode: 'local' | 'me'; modelConfigured: boolean; readOnly: boolean; demoOwner?: Hex
}
export type ApiError = { code: string; message: string; version?: number; head?: number; rootMatches?: boolean; canApprove?: false; blockNumber?: string; revertData?: Hex }

export type Routes = {
  'GET /health': [undefined, Health]
  'GET /identity': [{ owner: Hex }, Identity]
  'GET /history': [Scope, History]
  'POST /extract': [ExtractRequest, Extraction]
  'POST /versions': [VersionRequest, VersionDraft]
  'POST /backup': [BackupRequest, Backup]
  'POST /verify': [VerifyRequest, Verification]
  'POST /preview': [PreviewRequest, Preview]
  'POST /approve': [ApprovalRequest, ApprovalDraft]
  'POST /confirm': [ConfirmRequest, Confirmation]
  'POST /dev/send': [ApprovalRequest, { txHash: Hex }]
}
