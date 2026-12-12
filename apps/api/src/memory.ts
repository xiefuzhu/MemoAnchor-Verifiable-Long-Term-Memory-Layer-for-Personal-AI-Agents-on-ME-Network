import { zeroHash } from 'viem'
import type { Action, Hex, Note, NoteChange, NoteInput, Recall, Scope, ToolReceipt } from '../../../packages/schema/index.ts'
import { canonical, hashOf, merkleTree, nonce } from './hashing.ts'
import { conflict } from './errors.ts'

export type Draft = { notes:Note[]; restoredFrom:number|null }
export type Content = Scope & Draft & {
  binding?:Hex; version:number; parentRoot:Hex; operationId:Hex; createdAt:string; salt:Hex
}
export type Candidate = Content & {root:Hex}
export type Checkpoint = Candidate & {txHash:Hex}
export type Workspace = {
  versions:Checkpoint[]; actions:ToolReceipt[]; work?:Draft; binding?:Hex
  // Only the header and root are needed to reuse a draft during signing.
  candidate?:Omit<Candidate,'notes'>
}
export const working = (state:Workspace) => state.work?.notes ?? state.versions.at(-1)?.notes ?? []
export const keyOf = ({owner,agentId}:Scope) => JSON.stringify([owner.toLowerCase(),agentId])

export function editNote(state:Workspace, edit:NoteInput, origin?:'agent') {
  const notes = [...working(state)]
  const index = edit.id ? notes.findIndex(n => n.id === edit.id) : -1
  if (edit.id && index < 0) conflict('UNKNOWN_NOTE','Choose an existing note or omit its ID.')
  const old = notes[index]
  const note:Note = { id:old?.id ?? 'n'+nonce().slice(2,18), title:edit.title, body:edit.body,
    tags:[...new Set(edit.tags ?? old?.tags ?? [])], links:[...new Set(edit.links ?? old?.links ?? [])],
    updatedAt:new Date().toISOString(), ...(origin?{origin}:{}) }
  if (note.links.some(id => !notes.some(n => n.id === id))) conflict('UNKNOWN_LINK','Linked notes must exist in the same agent.')
  if (old) notes[index]=note
  else notes.push(note)
  delete state.candidate
  state.work = {notes,restoredFrom:state.work?.restoredFrom ?? null}
}

// Diff by stable ID so a different presentation order never looks like an edit.
export function changesBetween(before:Note[],after:Note[]):NoteChange[] {
  const left=new Map(before.map(n=>[n.id,n]))
  const right=new Map(after.map(n=>[n.id,n]))
  const changes:NoteChange[]=[]
  const keys=['title','body','tags','links','updatedAt','origin'] as const
  for (const id of new Set([...left.keys(),...right.keys()])) {
    const a=left.get(id)??null
    const b=right.get(id)??null
    const fields=keys.filter(key=>canonical(a?.[key])!==canonical(b?.[key]))
    if (fields.length) changes.push({id,kind:!a?'added':!b?'removed':'updated',before:a,after:b,fields})
  }
  return changes
}

// Carry edits made on a disconnected device onto a newer, already verified history.
// Never merge fields inside a note or silently replace a pending rollback.
export function rebaseDraft(scope:Scope,state:Workspace,versions:Checkpoint[],choice?:'local'|'backup') {
  const draft=state.work
  if (!draft) return
  const base=state.versions.at(-1)
  const incoming=versions.at(-1)!
  if (base?.root===incoming.root) return
  if (state.candidate) checkpoint(scope,state)
  if (base && (base.root!==versions[base.version-1]?.root || rootOf(base)!==base.root))
    conflict('PROOF_MISMATCH','The draft has no valid common base with this backup.')
  delete state.candidate
  if (draft.restoredFrom!==null) {
    if (!choice) conflict('UNSAVED_CHANGES','Choose whether to keep the local rollback or the incoming history.')
    if (choice==='backup') delete state.work
    return
  }
  const original=new Map(base?.notes.map(n=>[n.id,n]))
  const merged=new Map(incoming.notes.map(n=>[n.id,n]))
  for (const local of draft.notes) {
    const old=original.get(local.id)
    const remote=merged.get(local.id)
    if (canonical(old)===canonical(local) || canonical(remote)===canonical(local)) continue
    if (canonical(old)!==canonical(remote)) {
      if (!choice) conflict('UNSAVED_CHANGES','Both devices changed the same note. Choose local or backup.')
      if (choice==='backup') continue
    }
    merged.set(local.id,local)
  }
  // A rollback on the other device may have removed a link target. In local mode
  // Map iteration also visits restored targets, preserving their outgoing links.
  const localById=new Map(draft.notes.map(n=>[n.id,n]))
  for (const note of merged.values()) {
    const missing=note.links.filter(id=>!merged.has(id))
    if (!missing.length) continue
    if (!choice) conflict('UNSAVED_CHANGES','A local edit refers to a note removed on the other device.')
    if (choice==='backup') {
      merged.set(note.id,{...note,links:note.links.filter(id=>merged.has(id))})
      continue
    }
    for (const id of missing) {
      const target=localById.get(id)
      if (!target) conflict('UNKNOWN_LINK','Missing local link target.')
      merged.set(id,target)
    }
  }
  const notes=[...merged.values()]
  if (canonical(notes)===canonical(incoming.notes)) delete state.work
  else state.work={notes,restoredFrom:null}
}

// Each leaf commits to one note, including the outgoing graph edges.
// Presentation order and the transaction hash are outside the committed data.
export const noteLeaf=(salt:Hex,note:Note)=>hashOf('personal-note',[salt,note])
function treeOf(c:Content) {
  const {owner,agentId,version,parentRoot,operationId,createdAt,restoredFrom,salt}=c
  const header={owner,agentId,version,parentRoot,operationId,createdAt,restoredFrom,salt,
    ...(c.binding ? {binding:c.binding} : {})}
  const ordered=[...c.notes].sort((a,b)=>a.id===b.id ? 0 : a.id<b.id ? -1 : 1)
  const tree=merkleTree([hashOf('personal-snapshot',header),...ordered.map(n=>noteLeaf(salt,n))])
  return {tree,ordered}
}
export const rootOf=(c:Content)=>treeOf(c).tree.root

export function proveHits(snapshot:Checkpoint,result:Recall) {
  const {root,operationId,txHash,salt}=snapshot
  const {tree,ordered}=treeOf(snapshot)
  // The metadata header is leaf 0. Siblings disclose hashes, never other note bodies.
  const positions=new Map(ordered.map((n,index)=>[n.id,index+1]))
  for (const hit of result.hits) {
    const leafIndex=positions.get(hit.note.id)!
    hit.proof={root,operationId,txHash,salt,leafIndex,siblings:tree.path(leafIndex)}
  }
  return result
}

export function checkpoint(scope:Scope, state:Workspace) {
  if (!state.work) conflict('UNCHANGED','Save a note or restore a snapshot first.')
  if (state.candidate) {
    const existing = {...state.candidate,...state.work}
    if (keyOf(existing)!==keyOf(scope) || rootOf(existing)!==existing.root)
      conflict('DRAFT_MISMATCH','The local draft changed outside this agent.')
    return existing
  }
  const last=state.versions.at(-1)
  const content:Content={owner:scope.owner,agentId:scope.agentId,...state.work,
    ...(state.binding ? {binding:state.binding} : {}),
    version:(last?.version??0)+1,parentRoot:last?.root??zeroHash,
    operationId:nonce(),createdAt:new Date().toISOString(),salt:nonce()}
  const {notes,...header}=content
  state.candidate={...header,root:rootOf(content)}
  return {...state.candidate,notes}
}

export const digestOf = ({digest,txHash,...body}:ToolReceipt) => hashOf('personal-tool-receipt',body)
export function record(scope:Scope, snapshot:Pick<Candidate,'version'|'root'>, source:ToolReceipt['source'], tool:string,
    summary:string, input:unknown, output:unknown):ToolReceipt {
  const salt=nonce()
  const entry:ToolReceipt={owner:scope.owner,agentId:scope.agentId,id:nonce(),source,tool,summary,
    at:new Date().toISOString(),version:snapshot.version,root:snapshot.root,
    inputHash:hashOf('tool-input',[salt,input]),outputHash:hashOf('tool-output',[salt,output]),
    salt,txHash:null,digest:zeroHash}
  return {...entry,digest:digestOf(entry)}
}
export function actionView(event:ToolReceipt,status:Action['status']):Action {
  const {owner,agentId,salt,inputHash,outputHash,...item}=event
  return {...item,status}
}

export function markdown(notes:Note[]) {
  const line=(s:string)=>s.replace(/\s+/gu,' ').trim()
  const incoming=new Map<string,string[]>()
  for (const note of notes) for (const id of note.links) {
    const refs=incoming.get(id)??[]
    refs.push(note.id)
    incoming.set(id,refs)
  }
  const list=notes.map(n=>'- ['+line(n.title).replace(/[[\]\\]/g,'\\$&')+'](notes/'+n.id+'.md) — '+n.tags.map(line).join(' · '))
  return { index:['# MEMORY.md','',...list,''].join('\n'), pages:notes.map(n=>({
    id:n.id,markdown:['# '+line(n.title),'',n.body,'',n.tags.map(t=>'#'+line(t)).join(' '),
      ...n.links.map(id=>'['+id+']('+id+'.md)'),
      ...(incoming.get(n.id)??[]).map(id=>'← ['+id+']('+id+'.md)'),'',n.updatedAt,''].join('\n')
  })) }
}
