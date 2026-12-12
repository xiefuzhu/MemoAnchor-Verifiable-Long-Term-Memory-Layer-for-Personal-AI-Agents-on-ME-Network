import { DatabaseSync } from 'node:sqlite'
import type { Hex, Scope, Extraction, Receipt, Confirmation } from '../../../packages/schema/index.ts'
import type { Anchored, Pending } from './memory.ts'
import type { NoteEvent } from './notes.ts'
import { Problem } from './errors.ts'
import { hashOf } from './hashing.ts'

const key = (scope: Scope) => JSON.stringify([scope.owner.toLowerCase(), scope.agentId])
const parse = <T>(row: Record<string, unknown>) => JSON.parse(row.json as string) as T

// One database per configured registry. Only the publishing machine inserts inbox rows.
export class Store {
  db: DatabaseSync
  constructor(path: string) {
    this.db = new DatabaseSync(path)
    this.db.exec(`
      CREATE TABLE IF NOT EXISTS extractions (id TEXT PRIMARY KEY, json TEXT NOT NULL);
      CREATE TABLE IF NOT EXISTS versions (
        scope TEXT NOT NULL, version INTEGER NOT NULL, json TEXT NOT NULL,
        PRIMARY KEY (scope,version)
      );
      CREATE TABLE IF NOT EXISTS local_notes (
        scope TEXT NOT NULL, revision TEXT NOT NULL, json TEXT NOT NULL, PRIMARY KEY(scope,revision)
      );
      CREATE TABLE IF NOT EXISTS pending (
        scope TEXT NOT NULL, op TEXT NOT NULL, json TEXT NOT NULL, confirmation TEXT,
        PRIMARY KEY(scope,op)
      );
      CREATE TABLE IF NOT EXISTS inbox (
        scope TEXT NOT NULL, owner TEXT NOT NULL, op TEXT NOT NULL, json TEXT NOT NULL,
        PRIMARY KEY(owner,op)
      );
    `)
  }
  close() { this.db.close() }
  saveExtraction(e: Extraction) {
    this.db.prepare('INSERT OR IGNORE INTO extractions VALUES (?,?)').run(e.extractionId, JSON.stringify(e))
    return e
  }
  extraction(id: Hex): Extraction {
    const row = this.db.prepare('SELECT json FROM extractions WHERE id=?').get(id)
    if (!row) throw new Problem(404, 'NO_EXTRACTION', 'Extract this meeting first.')
    const obj = parse<Extraction>(row)
    const { extractionId, ...evidence } = obj
    if (extractionId !== id || hashOf('extraction', evidence) !== id) {
      throw new Problem(409, 'EXTRACTION_CHANGED', 'The saved meeting or extraction changed. Extract the meeting again.')
    }
    return obj
  }
  versions(scope: Scope): Anchored[] {
    return this.db.prepare('SELECT json FROM versions WHERE scope=? ORDER BY version').all(key(scope)).map(parse<Anchored>)
  }
  inbox(scope: Scope): Receipt[] {
    return this.db.prepare('SELECT json FROM inbox WHERE scope=? ORDER BY rowid DESC').all(key(scope)).map(parse<Receipt>)
  }
  receipt(scope: Scope, operationId: Hex): Receipt {
    const row = this.db.prepare('SELECT json FROM inbox WHERE scope=? AND op=?').get(key(scope), operationId)
    if (!row) throw new Problem(404, 'NO_RECEIPT', 'There is no delivered copy for this operation.')
    return parse<Receipt>(row)
  }
  stage(scope: Scope, op: Hex, action: Pending) {
    this.db.prepare('INSERT INTO pending(scope,op,json) VALUES (?,?,?)').run(key(scope), op, JSON.stringify(action))
  }
  operation(scope: Scope, op: Hex) {
    const row = this.db.prepare('SELECT json,confirmation FROM pending WHERE scope=? AND op=?').get(key(scope), op)
    if (!row) throw new Problem(404, 'NO_OPERATION', 'No such operation for this wallet and agent.')
    return { pending: parse<Pending>(row), confirmed: row.confirmation ? JSON.parse(row.confirmation as string) as Confirmation : null }
  }
  transaction<T>(work: () => T): T {
    this.db.exec('BEGIN IMMEDIATE')
    try {
      const result = work()
      this.db.exec('COMMIT')
      return result
    } catch (e) {
      this.db.exec('ROLLBACK')
      throw e
    }
  }
  localNotes(scope: Scope) {
    return this.db.prepare('SELECT json FROM local_notes WHERE scope=? ORDER BY rowid').all(key(scope)).map(parse<NoteEvent>)
  }
  appendNote(scope: Scope, event: NoteEvent) {
    this.db.prepare('INSERT INTO local_notes VALUES (?,?,?)').run(key(scope), event.note.revisionId, JSON.stringify(event))
  }
  saveVersion(scope: Scope, v: Anchored) {
    this.db.prepare('INSERT OR REPLACE INTO versions VALUES (?,?,?)').run(key(scope), v.version, JSON.stringify(v))
    if (v.evidence) this.saveExtraction(v.evidence)
    // Edits made while a wallet was open are independent of this transaction.
    if (v.notes?.length) {
      const anchored = this.db.prepare('DELETE FROM local_notes WHERE scope=? AND revision=?')
      for (const { note } of v.notes) anchored.run(key(scope), note.revisionId)
    }
  }
  complete(scope: Scope, result: Exclude<Confirmation, {status: 'pending'}>, version?: Anchored) {
    return this.transaction(() => {
      const { confirmed } = this.operation(scope, result.operationId)
      if (confirmed) return confirmed
      if (version) this.saveVersion(scope, version)
      if (result.status === 'delivered') {
        this.db.prepare('INSERT INTO inbox VALUES (?,?,?,?)')
          .run(key(scope), scope.owner.toLowerCase(), result.operationId, JSON.stringify(result.receipt))
      }
      this.db.prepare('UPDATE pending SET confirmation=? WHERE scope=? AND op=?')
        .run(JSON.stringify(result), key(scope), result.operationId)
      return result
    })
  }
}
