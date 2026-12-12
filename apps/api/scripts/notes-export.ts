import { mkdirSync, mkdtempSync, writeFileSync } from 'node:fs'
import { join } from 'node:path'
import { getAddress } from 'viem'
import { meetingClient } from '../../../packages/meeting-client/index.ts'
import { dataDir, env } from '../src/config.ts'

// A readable copy, never a trusted import. The API owns the canonical records.
const client = await meetingClient({ base:env.MEMO_URL || 'http://127.0.0.1:' + (env.PORT || '8787'),
  owner:env.MEMO_OWNER ? getAddress(env.MEMO_OWNER) : undefined, agentId:process.argv[2] })
const book = await client.notes()
const folder = mkdtempSync(join(dataDir,'notebook-'))
mkdirSync(join(folder,'notes'))
const archive = ['# Archive', '']
for (const entry of book.entries) {
  if (!/^n[a-f0-9]{12}$/.test(entry.id)) throw Error('Unrecognized note ID.')
  const page = await client.page(entry.id)
  if (page.note.revisionId !== entry.revisionId) throw Error('The notebook changed during export. Run again for a fresh copy.')
  const path = 'notes/' + entry.id + '.md'
  writeFileSync(join(folder,path),page.markdown)
  if (entry.state !== 'open' && entry.state !== 'reference') {
    archive.push('- [' + entry.id + '](' + path + ') · ' + entry.state + ' · ' + entry.title.replace(/\s+/g, ' '))
  }
}
writeFileSync(join(folder,'MEMORY.md'),book.index)
writeFileSync(join(folder,'ARCHIVE.md'),archive.join('\n') + '\n')
console.log('Private Markdown copy, including local changes:',folder)
