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

const parent=(left:Hex,right:Hex)=>hashOf('node',[left,right])

// Retain the levels only for this request, so several hits can share one tree build.
export function merkleTree(leaves: Hex[]) {
  if (!leaves.length) throw Error('Missing memory metadata')
  const levels=[leaves]
  let level=leaves
  while (level.length>1) {
    const next:Hex[]=[]
    for (let i=0;i<level.length;i+=2) next.push(parent(level[i],level[i+1]??level[i]))
    levels.push(next)
    level=next
  }
  function path(index:number) {
    const siblings:Hex[]=[]
    for (let i=0;i<levels.length-1;i++) {
      const row=levels[i]
      siblings.push(index%2 ? row[index-1] : row[index+1]??row[index])
      index=Math.floor(index/2)
    }
    return siblings
  }
  return {root:level[0],path}
}

export function foldProof(leaf:Hex,index:number,siblings:Hex[]) {
  for (const sibling of siblings) {
    leaf=index%2 ? parent(sibling,leaf) : parent(leaf,sibling)
    index=Math.floor(index/2)
  }
  return leaf
}
