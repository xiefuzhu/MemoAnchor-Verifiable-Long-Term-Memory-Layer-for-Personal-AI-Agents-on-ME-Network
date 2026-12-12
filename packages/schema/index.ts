/** Personal agent protocol v1. Safe to import with "import type" in the browser. */
export type Hex = `0x${string}`
export type Scope = { owner: Hex; agentId: string }
export type Target = { chainId: number; registry: Hex }
export type Tx = { from: Hex; to: Hex; data: Hex; value: '0x0' }
export type Identity = { address: Hex; meAddress: string; status: 'linked'|'unlinked'|'unavailable'; via?: 'main'|'sub' }
export type Health = Target & { mode:'mock'|'local'|'me'; demoOwner?:Hex; readOnly?:boolean; mePass?:'off'|'sandbox'|'configured'; agentId:string; recall:'text'|'model' }
export type Note = { id:string; title:string; body:string; tags:string[]; links:string[]; updatedAt:string; origin?:'agent' }
export type NoteInput = Pick<Note,'title'|'body'> & Partial<Pick<Note,'id'|'tags'|'links'>>
export type ProofStatus = 'current'|'historical'|'mismatch'|'unavailable'
export type Snapshot = {
  version:number; root:Hex; parentRoot:Hex; txHash:Hex; createdAt:string
  noteCount:number; restoredFrom:number|null; status:ProofStatus
}
export type Action = {
  id:Hex; tool:string; summary:string; at:string; version:number; root:Hex
  source?:'agent'|'reported'; digest:Hex; txHash:Hex|null; status:'local'|'verified'|'mismatch'|'unavailable'
}
export type Memory = Scope & {
  head:number|null; version:number; dirty:boolean; restoredFrom:number|null
  notes:Note[]; snapshots:Snapshot[]; actions:Action[]
  candidate?:{version:number;root:Hex;createdAt:string}
}
export type NoteProof = {
  root:Hex; operationId:Hex; txHash:Hex; salt:Hex; leafIndex:number; siblings:Hex[]
}
export type NoteChange = {
  id:string; kind:'added'|'updated'|'removed'; before:Note|null; after:Note|null
  fields:(keyof Omit<Note,'id'>)[]
}
export type Revision = {
  version:number|null; root:Hex|null; status:ProofStatus|'empty'|'draft'; restoredFrom:number|null
}
export type MemoryDiff = { from:Revision; to:Revision; changes:NoteChange[] }
export type Remembered =
  | {outcome:'saved'; changes:NoteChange[]; action:Action; candidate:NonNullable<Memory['candidate']>}
  | {outcome:'unchanged'; changes:[]; action:null; candidate?:never}
export type Recall = { mode:'text'|'model'; hits:{note:Note; version:number|null; reason:string; proof?:NoteProof}[] }
export type ToolReceipt = Scope & Omit<Action,'status'|'source'> & {
  source:'agent'|'reported'; inputHash:Hex; outputHash:Hex; salt:Hex
}
export type Backup = {
  format:'memoanchor-personal-v1'
  kdf:{ name:'scrypt'; n:32768; r:8; p:1; salt:string }
  cipher:{ name:'aes-256-gcm'; tag:string; iv:string }
  ciphertext:string
}
export type WalletScope = {owner:string;agentId:string}
export type LoginChallenge = Scope & Target & {
  nonce:Hex; message:string; expiresAt:string; meAddress:string
  request:{method:'personal_sign'; params:[Hex,Hex]}
}
export type Login = Scope & { token:Hex; expiresAt:string; identity:Identity; authMethod:'personal_sign'|'me_pass' }
export type PassStart = Scope & {appCode:string;authCode:string;pollToken:Hex;expiresAt:string}
export type PassPoll = {status:'pending'|'cancelled'|'expired'|'denied'} | {status:'approved';login:Login}
export type PassCallback = {code:string;accessToken?:string;result?:string;cancelResult?:string;used?:string}
export type Prepared = Target & { kind:'snapshot'|'action'; operationId:Hex; version:number; root:Hex; digest?:Hex; tx:Tx }
export type Verification = { status:ProofStatus; version:number; root:Hex; computedRoot:Hex; head:number|null; changes?:NoteChange[] }
export type Confirmation = { status:'pending'|'confirmed'; operationId:Hex; txHash:Hex }
export type DaPacket = {
  networkId:'me-da';namespace:string;shareVersion:0;size:number;commitment:string;sha256:string;data:string
}
export type DaPublication = {
  networkId:'me-da';height:number;index:number;blockHash:string;signer:string
  signedTxHash:string;blobTxHash:string;gasUsed:string;source:string
}
export type DaEvidence = {fromVersion:number;toVersion:number;packet:DaPacket} & (
  | {status:'prepared'}
  | {status:'not_found';height:number}
  | {status:'verified';height:number;publication:DaPublication}
)
export type ApiError = {code:string;message:string}
type Op = Scope & {operationId:Hex}
export type Routes = {
  'GET /health': [undefined, Health]
  'GET /identity': [{owner:string}, Identity]
  'GET /memory': [Scope & {version?:number}, Memory]
  'GET /memory/diff': [Scope & {from?:number;to?:number}, MemoryDiff]
  'GET /recall': [Scope & {q:string; version?:number; includeProof?:boolean}, Recall]
  'POST /auth/me-pass/start': [WalletScope, PassStart]
  'GET /auth/me-pass/callback': [PassCallback, {ok:true}]
  'POST /auth/me-pass/poll': [Pick<PassStart,'authCode'|'pollToken'>, PassPoll]
  'POST /dev/me-pass': [{authCode:string;decision:'approve'|'cancel'|'mismatch'}, {ok:true}]
  'POST /auth/challenge': [WalletScope, LoginChallenge]
  'POST /auth/verify': [WalletScope & { nonce:Hex; signature:Hex }, Login]
  'POST /agent/remember': [Scope & {text:string}, Remembered]
  'POST /agent/run': [Scope & { q:string; includeProof?:boolean }, { recall:Recall; action:Action }]
  'POST /notes': [Scope & {note:NoteInput}, Memory]
  'POST /snapshots': [Scope, Prepared]
  'POST /verify': [Scope & {version:number; notes?:Note[]; proof?:NoteProof}, Verification]
  'POST /rollback': [Scope & {version:number}, Memory]
  'POST /actions': [Scope & {tool:string; summary:string; input:unknown; output:unknown}, Action]
  'POST /actions/anchor': [Scope & {id:Hex}, Prepared]
  'POST /actions/verify': [Scope & {id:Hex}, Action]
  'GET /actions/da': [Scope & {id:Hex;height?:number}, DaEvidence]
  'GET /actions/receipt': [Scope & {id:Hex}, ToolReceipt]
  'POST /receipts/verify': [Scope & {receipt:ToolReceipt;input?:unknown;output?:unknown}, Action]
  'POST /backup': [Scope & {password:string}, Backup]
  'POST /import': [Scope & {password:string; backup:Backup; onConflict?:'local'|'backup'}, Memory]
  'GET /operation': [Op, Prepared|Confirmation]
  'GET /notes/export': [Scope, { index:string; pages:{id:string; markdown:string}[] }]
  'POST /dev/send': [Op, {txHash:Hex}]
  'POST /confirm': [Op & {txHash:Hex}, Confirmation]
}
