import { randomBytes } from 'node:crypto'
import { bytesToHex, keccak256, stringToHex, type Hex } from 'viem'

// Wire objects contain only JSON values. Sort keys by UTF-16 code units, retaining array order.
export function canonical(v: unknown): string {
  if (Array.isArray(v)) return '[' + v.map(canonical).join(',') + ']'
  if (v !== null && typeof v === 'object') {
    const obj = v as Record<string, unknown>
    return '{' + Object.keys(obj).sort().map(k => JSON.stringify(k) + ':' + canonical(obj[k])).join(',') + '}'
  }
  return JSON.stringify(v)
}
export const hashOf = (domain: string, value: unknown) =>
  keccak256(stringToHex('MemoAnchor/1/' + domain + '\n' + canonical(value)))
export const nonce = () => bytesToHex(randomBytes(32))

export function merkle(leaves: Hex[]): Hex {
  if (!leaves.length) throw Error('Missing memory metadata')
  let level = leaves
  while (level.length > 1) {
    const next: Hex[] = []
    for (let i = 0; i < level.length; i += 2) {
      next.push(hashOf('node', [level[i], level[i + 1] ?? level[i]]))
    }
    level = next
  }
  return level[0]
}
