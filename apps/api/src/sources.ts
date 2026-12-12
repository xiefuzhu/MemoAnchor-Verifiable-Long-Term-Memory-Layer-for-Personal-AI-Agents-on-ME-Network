import type { Decision, Findings, Meeting } from '../../../packages/schema/index.ts'

export function sources(item: Decision) {
  return item.sourceLineIds?.length ? item.sourceLineIds : [item.lineId]
}

// Models identify related turns. The publisher only resolves IDs and order.
export function completeSources(data: Findings, meeting: Meeting) {
  const order = new Map(meeting.lines.map((line, i) => [line.id, i]))
  for (const row of [...data.decisions, ...data.actions]) {
    const ids = new Set([row.lineId, ...row.sourceLineIds ?? []])
    if (ids.size > 1) row.sourceLineIds = [...ids].sort((a,b) => order.get(a)! - order.get(b)!)
    else delete row.sourceLineIds
  }
  for (const rule of data.candidates) {
    if (rule.audiences) rule.audiences = [...new Set(rule.audiences.map(a => a.trim().toLowerCase()))].sort()
  }
}
