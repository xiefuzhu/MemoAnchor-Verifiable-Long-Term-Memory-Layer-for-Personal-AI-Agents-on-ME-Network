import type { Decision, Findings, Meeting } from '../../../packages/schema/index.ts'

export function sources(item: Decision) {
  return item.sourceLineIds?.length ? item.sourceLineIds : [item.lineId]
}

const acceptance = /^(?:我(?:来|接|接手|负责|来处理|来做)|算我的|交给我|I(?:'ll| will) (?:take|do|handle) (?:it|that)|I can take this)[。.!！\s]*$/iu
const correction = /作废|改[到为至]|撤销|取消|不(?:定|设)期限|旧版本|老版本|instead|cancel(?:led)?|no (?:due date|deadline)|moved (?:from|to)/iu
const dates = /(?:周|星期)[一二三四五六日天]|\d{1,2}[:：]\d{2}|(?:mon|tues|wednes|thurs|fri|satur|sun)day/giu

// The model supplies semantic links. Also recover short exchanges where a single
// acceptance, date or correction cannot by itself explain the saved task.
export function completeSources(data: Findings, meeting: Meeting) {
  const { lines } = meeting
  const order = new Map(lines.map((line, i) => [line.id, i]))
  for (const row of [...data.decisions, ...data.actions]) {
    const ids = new Set([row.lineId, ...row.sourceLineIds ?? []])
    const primary = lines[order.get(row.lineId)!]
    const onlyTime = 'due' in row && typeof row.due === 'string' &&
      primary.text.trim().replace(/[。.!！]+$/u, '') === row.due.trim()
    if ('owner' in row && row.owner && (primary.speaker !== row.owner || onlyTime)) {
      const volunteer = lines.filter(l => ids.has(l.id) && l.speaker === row.owner &&
        (acceptance.test(l.text) || /^(?:我(?:来|负责|将|会)|I(?: will|'ll)\b)/iu.test(l.text)))
      if (volunteer.length === 1) row.lineId = volunteer[0].id
    }
    const i = order.get(row.lineId)!
    const anchor = lines[i]
    if ('owner' in row && 'due' in row) {
      if (acceptance.test(anchor.text) && i > 0) ids.add(lines[i - 1].id)
      if (row.owner && typeof row.due === 'string' && !anchor.text.includes(row.due)) {
        const date = row.due
        const possible = lines.filter(line => line.speaker === row.owner && line.text.includes(date))
        if (possible.length === 1) ids.add(possible[0].id)
      }
      if (row.owner === anchor.speaker) {
        const sameSpeaker = lines.filter(l => l.speaker === anchor.speaker)
        const corrections = sameSpeaker.filter(l => correction.test(l.text))
        for (const update of corrections) {
          const times = update.text.match(dates) ?? []
          const prior = sameSpeaker.filter(l => order.get(l.id)! < order.get(update.id)!)
          const match = prior.filter(l => times.some(t => l.text.includes(t)))
          if (match.length === 1 && (ids.has(match[0].id) || ids.has(update.id))) {
            ids.add(match[0].id)
            ids.add(update.id)
          }
        }
        // "Is last week's date still valid?" / "No, no deadline." The
        // assignment may be the only earlier turn by this speaker.
        if (row.due === null && sameSpeaker.length === 2 && anchor === sameSpeaker[0] &&
            correction.test(sameSpeaker[1].text) && /期限|交期|deadline|due date/iu.test(sameSpeaker[1].text)) {
          ids.add(sameSpeaker[1].id)
        }
      }
    }
    if (ids.size > 1) row.sourceLineIds = [...ids].sort((a,b) => order.get(a)! - order.get(b)!)
    else delete row.sourceLineIds
  }
  for (const rule of data.candidates) {
    if (rule.audiences) {
      rule.audiences = [...new Set(rule.audiences.map(a => a.trim().toLowerCase()))].sort()
    } else {
      const original = lines[order.get(rule.lineId)!].text
      if (/(?:只在|仅在|只给|仅给|发给|提供给|给).{0,5}合作伙伴|(?:for|in) (?:all |only )?partner (?:updates|reports|materials)/iu.test(original)) {
        rule.audiences = ['partners']
      }
    }
  }
}
