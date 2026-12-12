import { getAddress } from 'viem'
import { DatabaseSync } from 'node:sqlite'
import type { Confirmation, Hex, Prepared, Scope } from '../../../packages/schema/index.ts'
import { keyOf, type Checkpoint, type Workspace } from './memory.ts'
import { Problem } from './errors.ts'

export type Pending = { request:Prepared; snapshot?:Omit<Checkpoint,'txHash'>; confirmation?:Confirmation }
export class Store {
  db:DatabaseSync
  constructor(path:string) {
    this.db=new DatabaseSync(path)
    this.db.exec(`
      CREATE TABLE IF NOT EXISTS personal_workspaces (scope TEXT PRIMARY KEY, json TEXT NOT NULL);
      CREATE TABLE IF NOT EXISTS personal_operations (scope TEXT, id TEXT, json TEXT NOT NULL, PRIMARY KEY(scope,id));
    `)
  }
  close() {this.db.close()}
  drafts():Scope[] {
    const rows=this.db.prepare("SELECT scope FROM personal_workspaces WHERE json_type(json,'$.work')='object' AND json_type(json,'$.candidate') IS NULL").all()
    return rows.map(row=>{
      const [owner,agentId]=JSON.parse(row.scope as string)
      return {owner:getAddress(owner),agentId}
    })
  }
  read(scope:Scope):Workspace {
    const row=this.db.prepare('SELECT json FROM personal_workspaces WHERE scope=?').get(keyOf(scope))
    return row ? JSON.parse(row.json as string) : {versions:[],actions:[]}
  }
  update<T>(scope:Scope, fn:(state:Workspace)=>T):T {
    this.db.exec('BEGIN IMMEDIATE')
    try {
      const state=this.read(scope)
      const value=fn(state)
      this.db.prepare('INSERT OR REPLACE INTO personal_workspaces VALUES (?,?)').run(keyOf(scope), JSON.stringify(state))
      this.db.exec('COMMIT')
      return value
    } catch(error) {
      this.db.exec('ROLLBACK')
      throw error
    }
  }
  save(scope:Scope,pending:Pending) {
    this.db.prepare('INSERT OR REPLACE INTO personal_operations VALUES (?,?,?)')
      .run(keyOf(scope),pending.request.operationId,JSON.stringify(pending))
  }
  operation(scope:Scope,id:Hex):Pending {
    const row=this.db.prepare('SELECT json FROM personal_operations WHERE scope=? AND id=?').get(keyOf(scope),id)
    if(!row) throw new Problem(404,'UNKNOWN_OPERATION','No operation in this workspace.')
    return JSON.parse(row.json as string)
  }
}
