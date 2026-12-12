import { zeroHash } from 'viem'
import type { Action, Backup, Confirmation, DaEvidence, Hex, Memory, MemoryDiff, Note, NoteInput, Prepared, Remembered, Revision, Scope, ToolReceipt, Tx } from '../../../packages/schema/index.ts'
import { openBackup, seal } from './backup.ts'
import type { Commitment, Registry } from './chain.ts'
import { describeBatch, encodeBatch } from './da.ts'
import { checkNetwork, PaymentRejected, readPublication, UnmatchedBlock } from './da-reader.ts'
import { Problem, conflict, unavailable } from './errors.ts'
import { canonical } from './hashing.ts'
import { bundle } from './input.ts'
import { actionView, changesBetween, checkpoint, digestOf, editNote, keyOf, markdown, proveHits, rebaseDraft, record, rootOf, working,
  type Candidate, type Checkpoint, type Workspace } from './memory.ts'
import { actionCommitment, headOf, requireProof, verifyReceipt, verifyVersion } from './proofs.ts'
import { noteIndex, recall, type Model } from './recall.ts'
import { planNotes } from './remember.ts'
import { Store, type Pending } from './store.ts'

function versionAt(state:Workspace,version:number) {
  const item=state.versions[version-1]
  if (!item || item.version!==version) throw new Problem(404,'UNKNOWN_VERSION','No local copy of this version.')
  return item
}

function actionAt(state:Workspace,id:Hex) {
  const item=state.actions.find(a=>a.id===id)
  if (!item) throw new Problem(404,'UNKNOWN_ACTION','No action with this ID.')
  return item
}

function unchanged(before:Workspace,now:Workspace) {
  if (before.versions.at(-1)?.root!==now.versions.at(-1)?.root || canonical(before.work)!==canonical(now.work))
    conflict('WORKSPACE_CHANGED','Memory changed. Refresh before retrying.')
}

export class PersonalAgent {
  store:Store
  chain:Registry
  model?:Model

  private indexes=new Map<string,{root:Hex;search:ReturnType<typeof noteIndex>}>()

  constructor(store:Store,chain:Registry,model?:Model) {
    this.store=store
    this.chain=chain
    this.model=model
  }

  private index(scope:Scope,notes:Note[],root?:Hex) {
    if (!root) return noteIndex(notes)
    const key=keyOf(scope)
    const cached=this.indexes.get(key)
    if (cached?.root===root) return cached.search
    const search=noteIndex(notes)
    this.indexes.set(key,{root,search})
    return search
  }

  consolidate(scope:Scope) {
    const draft=this.store.update(scope,state=>state.work ? checkpoint(scope,state) : null)
    if (draft) this.index(scope,draft.notes,draft.root)
  }

  async memory(scope:Scope,version?:number):Promise<Memory> {
    const state=this.store.read(scope)
    const selected=version ? versionAt(state,version) : state.versions.at(-1)
    const draft=version ? undefined : state.work
    const head=await headOf(this.chain,scope)
    const actions=Promise.all(state.actions.map(a=>head===null && a.txHash
      ? actionView(a,'unavailable') : verifyReceipt(this.chain,scope,a)))
    const snapshots=await Promise.all(state.versions.map(async (item,index)=>{
      const {version,root,parentRoot,txHash,createdAt,restoredFrom}=item
      const proof=await verifyVersion(this.chain,scope,item,head)
      const status=version===index+1 ? proof.status : 'mismatch' as const
      return {version,root,parentRoot,txHash,createdAt,restoredFrom,noteCount:item.notes.length,status}
    }))
    const result:Memory={owner:scope.owner,agentId:scope.agentId,head,version:selected?.version??0,
      dirty:!!draft,restoredFrom:(draft??selected)?.restoredFrom??null,
      notes:draft?.notes??selected?.notes??[],snapshots:snapshots.reverse(),actions:(await actions).reverse()}
    if (draft && state.candidate) {
      const {version,root,createdAt}=checkpoint(scope,state)
      result.candidate={version,root,createdAt}
    }
    return result
  }

  async diff(scope:Scope,from?:number,to?:number):Promise<MemoryDiff> {
    const state=this.store.read(scope)
    const end=to??(state.work?null:state.versions.length)
    const start=from??(end===null?state.versions.length:Math.max(0,end-1))
    const head=start || end ? await headOf(this.chain,scope) : null
    const revision=async(n:number|null):Promise<{meta:Revision;notes:Note[]}>=>{
      if (n===0) return {meta:{version:0,root:null,status:'empty',restoredFrom:null},notes:[]}
      if (n===null) {
        const {candidate,work}=state
        const {notes,restoredFrom}=work!
        const changed=candidate && (keyOf(candidate)!==keyOf(scope) || rootOf({...candidate,notes,restoredFrom})!==candidate.root)
        return {meta:{version:null,root:candidate?.root??null,status:changed?'mismatch':'draft',restoredFrom},notes}
      }
      const item=versionAt(state,n)
      const {status}=await verifyVersion(this.chain,scope,item,head)
      return {meta:{version:n,root:item.root,status,restoredFrom:item.restoredFrom},notes:item.notes}
    }
    const [a,b]=await Promise.all([revision(start),revision(end)])
    return {from:a.meta,to:b.meta,changes:changesBetween(a.notes,b.notes)}
  }

  async verify(scope:Scope,version:number,notes?:Note[]) {
    const item=versionAt(this.store.read(scope),version)
    const head=await headOf(this.chain,scope)
    const check=await verifyVersion(this.chain,scope,item,head,notes)
    // Only the authenticated full-copy check can show the baseline. A public
    // membership proof must never expose other notes, even when it fails.
    if (notes && check.status==='mismatch' && new Set(notes.map(n=>n.id)).size===notes.length) {
      const baseline=await verifyVersion(this.chain,scope,item,head)
      if (baseline.status==='current'||baseline.status==='historical')
        check.changes=changesBetween(item.notes,notes)
    }
    return check
  }

  // Never silently substitute an out-of-date local copy for the live agent.
  async context(scope:Scope,version?:number,localEdit=false) {
    const state=this.store.read(scope)
    const item=version ? versionAt(state,version) : state.versions.at(-1)
    const head=await headOf(this.chain,scope)
    if (head===null && !localEdit) unavailable()
    if (item) {
      if (item.version!==(version??state.versions.length))
        conflict('PROOF_MISMATCH','The local timeline does not match this version.')
      const proof=await verifyVersion(this.chain,scope,item,head)
      if (!localEdit || proof.status!=='unavailable') requireProof(proof.status)
    }
    if (!version && head!==null && head!==state.versions.length) conflict('STALE_VERSION','Import the latest signed history first.')
    if (!version && state.candidate) checkpoint(scope,state)
    return {state,item,notes:version ? item!.notes : working(state)}
  }

  async edit(scope:Scope,note:NoteInput) {
    const {state}=await this.context(scope,undefined,true)
    this.store.update(scope,now=>{ unchanged(state,now); editNote(now,note) })
    return this.memory(scope)
  }

  async remember(scope:Scope,text:string):Promise<Remembered> {
    const {state,notes}=await this.context(scope,undefined,true)
    const edits=await planNotes(text,notes,this.model)
    if (!edits.length) return {outcome:'unchanged',changes:[],action:null}
    return this.store.update(scope,(now):Remembered=>{
      unchanged(state,now)
      for (const edit of edits) editNote(now,edit,'agent')
      const changes=changesBetween(notes,working(now))
      const {version,root,createdAt}=checkpoint(scope,now)
      const event=record(scope,{version,root},'agent','memory.remember','Remember · '+changes.length+' note(s)',{text},{changes})
      now.actions.push(event)
      return {outcome:'saved',changes,action:actionView(event,'local'),candidate:{version,root,createdAt}}
    })
  }

  async rollback(scope:Scope,version:number) {
    const {state,notes}=await this.context(scope,version)
    this.store.update(scope,now=>{
      unchanged(state,now)
      now.work={notes,restoredFrom:version}
      delete now.candidate
    })
    return this.memory(scope)
  }

  async recall(scope:Scope,q:string,version?:number,includeProof=false) {
    const {state,item,notes}=await this.context(scope,version)
    const snapshot=version || !state.work ? item : undefined
    if (includeProof && !snapshot) conflict('SNAPSHOT_REQUIRED','Select a signed version to include note proofs.')
    const search=this.index(scope,notes,snapshot?.root??state.candidate?.root)
    const result=await recall(notes,snapshot?.version??null,q,this.model,search)
    return includeProof ? proveHits(snapshot!,result) : result
  }

  async exportNotes(scope:Scope) {
    return markdown((await this.context(scope)).notes)
  }

  // Freeze one salted root before the tool runs. Subsequent edits cannot rebind its receipt.
  async source(scope:Scope) {
    const {state,item}=await this.context(scope)
    if (!state.work && !item) conflict('EMPTY_MEMORY','Save a note first.')
    if (!state.work) return item!
    return this.store.update(scope,now=>{ unchanged(state,now); return checkpoint(scope,now) })
  }

  async run(scope:Scope,q:string,includeProof=false) {
    const source=await this.source(scope)
    const signed='txHash' in source ? source as Checkpoint : undefined
    if (includeProof && !signed) conflict('SNAPSHOT_REQUIRED','Sign this memory before sharing a proof.')
    const search=this.index(scope,source.notes,source.root)
    const result=await recall(source.notes,signed?.version??null,q,this.model,search)
    if (includeProof) proveHits(signed!,result)
    const tool=includeProof ? 'memory.prove' : 'memory.recall'
    const event=record(scope,source,'agent',tool,'Recall · '+result.hits.length+' hit(s)',includeProof?{q,includeProof}:{q},result)
    this.store.update(scope,state=>state.actions.push(event))
    return {recall:result,action:actionView(event,'local')}
  }

  async report(scope:Scope,data:{tool:string;summary:string;input:unknown;output:unknown}) {
    const event=record(scope,await this.source(scope),'reported',data.tool,data.summary,data.input,data.output)
    this.store.update(scope,state=>state.actions.push(event))
    return actionView(event,'local')
  }

  receipt(scope:Scope,id:Hex) { return actionAt(this.store.read(scope),id) }

  async da(scope:Scope,id:Hex,height?:number):Promise<DaEvidence> {
    if (this.chain.target.chainId!==400) conflict('ME_TESTNET_REQUIRED','Use a signed ME Hub testnet receipt.')
    const state=this.store.read(scope)
    const receipt=actionAt(state,id)
    if (!receipt.txHash) conflict('RECEIPT_REQUIRED','Confirm the action on ME Hub first.')
    const end=receipt.version
    const start=Math.max(1,end-3)
    const versions=Array.from({length:end-start+1},(_,i)=>versionAt(state,start+i))
    const head=await headOf(this.chain,scope)
    if (head===null) unavailable()
    const checks=await Promise.all([verifyReceipt(this.chain,scope,receipt),
      ...versions.map(v=>verifyVersion(this.chain,scope,v,head))])
    for(const check of checks) requireProof(check.status)
    if (versions.at(-1)?.root!==receipt.root) conflict('PROOF_MISMATCH','Unexpected action root.')
    const data=encodeBatch(this.chain.target,scope,versions,receipt)
    const evidence={fromVersion:start,toVersion:end,packet:describeBatch(data)}
    if (!height) return {...evidence,status:'prepared'}
    try {
      const tip=await checkNetwork()
      if (height>tip) return {...evidence,status:'not_found',height}
      const publication=await readPublication(height,undefined,data)
      return {...evidence,status:'verified',height,publication}
    } catch (error) {
      if (error instanceof UnmatchedBlock) return {...evidence,status:'not_found',height}
      if (error instanceof PaymentRejected) conflict('DA_PAYMENT_REJECTED','The DA transaction did not succeed.')
      throw new Problem(503,'DA_UNAVAILABLE','Could not confirm the DA block and payment. Retry later.')
    }
  }

  async snapshot(scope:Scope):Promise<Prepared> {
    const {state}=await this.context(scope)
    const snapshot=this.store.update(scope,now=>{ unchanged(state,now); return checkpoint(scope,now) })
    return this.prepare(scope,snapshot,snapshot)
  }

  async anchor(scope:Scope,id:Hex):Promise<Prepared> {
    const state=this.store.read(scope)
    const event=actionAt(state,id)
    if (event.txHash) conflict('OPERATION_USED','The action already has a signed receipt.')
    if (keyOf(event)!==keyOf(scope) || digestOf(event)!==event.digest)
      conflict('PROOF_MISMATCH','The local receipt was modified.')
    const snapshot=state.versions[event.version-1]
    if (!snapshot || snapshot.root!==event.root)
      conflict('SNAPSHOT_REQUIRED','Sign the exact memory snapshot used by this action first.')
    requireProof((await verifyVersion(this.chain,scope,snapshot,await headOf(this.chain,scope))).status)
    return this.prepare(scope,actionCommitment(event))
  }

  private async prepare(scope:Scope,c:Commitment,snapshot?:Candidate) {
    const {operationId,version,root,digest}=c
    const tx=await this.chain.preflight(c)
    const request:Prepared={...this.chain.target,kind:snapshot?'snapshot':'action',operationId,version,root,
      ...(digest ? {digest} : {}),tx}
    this.store.save(scope,{request,snapshot})
    return request
  }

  operation(scope:Scope,id:Hex) {
    const pending=this.store.operation(scope,id)
    return pending.confirmation??pending.request
  }

  private commitment(scope:Scope,id:Hex,pending:Pending):Commitment {
    const {request,snapshot}=pending
    const event=snapshot ? undefined : this.receipt(scope,id)
    const c=snapshot ?? actionCommitment(event!)
    if (keyOf(c)!==keyOf(scope) || c.operationId!==id || request.operationId!==id ||
        request.version!==c.version || request.root!==c.root || request.chainId!==this.chain.target.chainId ||
        request.registry!==this.chain.target.registry || canonical(this.chain.transaction(c))!==canonical(request.tx) ||
        (snapshot && rootOf(snapshot)!==snapshot.root) ||
        (event && (digestOf(event)!==event.digest || event.digest!==request.digest)))
      conflict('PROOF_MISMATCH','The prepared operation was modified.')
    return c
  }

  async sendLocal(scope:Scope,id:Hex,send:(tx:Tx)=>Promise<Hex>) {
    const pending=this.store.operation(scope,id)
    if (pending.confirmation) return {txHash:pending.confirmation.txHash}
    const c=this.commitment(scope,id,pending)
    const txHash=await send(await this.chain.preflight(c))
    this.store.save(scope,{...pending,confirmation:{status:'pending',operationId:id,txHash}})
    return {txHash}
  }

  async confirm(scope:Scope,id:Hex,txHash:Hex):Promise<Confirmation> {
    const pending=this.store.operation(scope,id)
    if (pending.confirmation?.status==='confirmed') {
      if (pending.confirmation.txHash!==txHash) conflict('TX_MISMATCH','Already confirmed with another transaction.')
      return pending.confirmation
    }
    const c=this.commitment(scope,id,pending)
    const mined=await this.chain.confirm(c,txHash)
    const confirmation:Confirmation={status:mined?'confirmed':'pending',operationId:id,txHash}
    this.store.update(scope,state=>{
      const current=this.store.operation(scope,id)
      if (current.confirmation?.status==='confirmed') return
      if (mined) {
        const {snapshot}=pending
        if (snapshot) {
          const last=state.versions.at(-1)
          if (snapshot.version!==state.versions.length+1 || snapshot.parentRoot!==(last?.root??zeroHash))
            conflict('STALE_VERSION','Refresh the local history before confirming.')
          state.versions.push({...snapshot,txHash})
          if (state.candidate?.operationId===id) delete state.work
          delete state.candidate
        } else actionAt(state,id).txHash=txHash
      }
      this.store.save(scope,{...pending,confirmation})
    })
    return confirmation
  }

  async backup(scope:Scope,password:string) {
    const state=this.store.read(scope)
    if (!state.versions.length) conflict('SNAPSHOT_REQUIRED','Anchor the first snapshot before exporting.')
    const actions=state.actions.filter(a=>a.txHash)
    const data={owner:scope.owner,agentId:scope.agentId,...this.chain.target,versions:state.versions,actions}
    await this.validateHistory(scope,data.versions,actions)
    return seal(data,password)
  }

  private async validateHistory(scope:Scope,versions:Checkpoint[],actions:ToolReceipt[]) {
    const head=await headOf(this.chain,scope)
    if (head===null) unavailable()
    if (head!==versions.length) conflict('STALE_VERSION','The backup must contain the complete current history.')
    for (const [i,item] of versions.entries()) {
      if (item.version!==i+1 || item.parentRoot!==(versions[i-1]?.root??zeroHash))
        conflict('PROOF_MISMATCH','Broken version chain.')
      requireProof((await verifyVersion(this.chain,scope,item,head)).status)
    }
    for (const action of actions) {
      if (versions[action.version-1]?.root!==action.root) conflict('PROOF_MISMATCH','Wrong action root.')
      requireProof((await verifyReceipt(this.chain,scope,action)).status)
    }
  }

  async import(scope:Scope,password:string,backup:Backup,choice?:'local'|'backup') {
    const data=bundle.parse(await openBackup(backup,password))
    if (keyOf(data)!==keyOf(scope) || data.chainId!==this.chain.target.chainId || data.registry!==this.chain.target.registry)
      conflict('SCOPE_MISMATCH','Backup belongs to another owner, agent or network.')
    await this.validateHistory(scope,data.versions,data.actions)
    this.store.update(scope,state=>{
      rebaseDraft(scope,state,data.versions,choice)
      const binding=data.versions.at(-1)?.binding
      if (binding && state.binding!==binding) conflict('BINDING_MISMATCH','Sign in with the linked ME ID before importing.')
      const imported=new Set(data.actions.map(a=>a.id))
      state.versions=data.versions
      state.actions=[...data.actions,...state.actions.filter(a=>!imported.has(a.id))]
    })
    return this.memory(scope)
  }
}
