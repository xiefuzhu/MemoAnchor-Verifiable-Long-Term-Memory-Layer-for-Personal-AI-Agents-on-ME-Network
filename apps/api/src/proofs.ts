import { zeroHash } from 'viem'
import type { Action, Note, NoteProof, Scope, ToolReceipt, Verification } from '../../../packages/schema/index.ts'
import type { Commitment, Registry } from './chain.ts'
import { Problem, conflict, unavailable } from './errors.ts'
import { foldProof, hashOf } from './hashing.ts'
import { actionView, digestOf, keyOf, noteLeaf, rootOf, type Checkpoint } from './memory.ts'

export function actionCommitment(event:ToolReceipt):Commitment {
  const {owner,agentId,id,version,root,digest}=event
  return {owner,agentId,operationId:id,version,root,digest}
}

function failed(error:unknown) {
  if (error instanceof Problem && error.status===409) return 'mismatch'
  return 'unavailable'
}

export async function headOf(chain:Registry, scope:Scope) {
  try {
    const [,head]=await Promise.all([chain.check(),chain.head(scope)])
    return head
  } catch {
    return null
  }
}

export async function verifyVersion(chain:Registry, scope:Scope, snapshot:Checkpoint,
    head:number|null, notes:Note[]=snapshot.notes):Promise<Verification> {
  const {version,root,txHash,parentRoot}=snapshot
  const computedRoot=rootOf({...snapshot,notes})
  const result=(status:Verification['status']):Verification=>({version,root,computedRoot,head,status})
  if (keyOf(snapshot)!==keyOf(scope) || computedRoot!==root || (notes!==snapshot.notes && rootOf(snapshot)!==root)) return result('mismatch')
  if (head===null) return result('unavailable')
  if (version>head) return result('mismatch')
  try {
    const [stored,parent,confirmed]=await Promise.all([
      chain.root(scope,version),
      version>1 ? chain.root(scope,version-1) : zeroHash,
      chain.confirm(snapshot,txHash)
    ])
    if (stored!==root || parent!==parentRoot) return result('mismatch')
    if (!confirmed) return result('unavailable')
    return result(head===version?'current':'historical')
  } catch (error) { return result(failed(error)) }
}

// Independent membership check. No workspace, plaintext sibling or login is needed.
export async function verifyNote(chain:Registry,scope:Scope,version:number,note:Note,proof:NoteProof):Promise<Verification> {
  const {root,operationId,txHash,salt,leafIndex,siblings}=proof
  const computedRoot=foldProof(noteLeaf(salt,note),leafIndex,siblings)
  const head=await headOf(chain,scope)
  const result=(status:Verification['status']):Verification=>({version,root,computedRoot,head,status})
  if (computedRoot!==root) return result('mismatch')
  if (head===null) return result('unavailable')
  if (version>head) return result('mismatch')
  try {
    const c={owner:scope.owner,agentId:scope.agentId,version,root,operationId}
    const [stored,confirmed]=await Promise.all([chain.root(scope,version),chain.confirm(c,txHash)])
    if (stored!==root) return result('mismatch')
    if (!confirmed) return result('unavailable')
    return result(head===version?'current':'historical')
  } catch (error) {return result(failed(error))}
}

export function requireProof(status:Verification['status']|Action['status']) {
  if (status==='unavailable') unavailable()
  if (status==='mismatch' || status==='local')
    conflict('PROOF_MISMATCH','The data does not match its signed commitment.')
}

// A portable receipt can be checked without a local copy of the notes or a trusted database.
export async function verifyReceipt(chain:Registry, scope:Scope, event:ToolReceipt,
    payload?:{input?:unknown;output?:unknown}):Promise<Action> {
  const view=(status:Action['status'])=>actionView(event,status)
  if (keyOf(event)!==keyOf(scope) || digestOf(event)!==event.digest ||
      (payload?.input!==undefined && hashOf('tool-input',[event.salt,payload.input])!==event.inputHash) ||
      (payload?.output!==undefined && hashOf('tool-output',[event.salt,payload.output])!==event.outputHash))
    return view('mismatch')
  if (!event.txHash) return view('local')
  try {
    const confirmed=await chain.confirm(actionCommitment(event),event.txHash)
    return view(confirmed?'verified':'unavailable')
  } catch (error) { return view(failed(error)) }
}
