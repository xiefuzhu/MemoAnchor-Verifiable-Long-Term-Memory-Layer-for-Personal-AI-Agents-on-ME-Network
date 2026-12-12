import type { Decision, Draft, Extraction, Rule } from '../../../packages/schema/index.ts'
import { sources } from './sources.ts'

const escape = (s: string) => s.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')
export const aliasKey = (s: string) => s.replace(/[\s\u200b]+/gu,'').toLowerCase()
const spelling = (s: string) => [...aliasKey(s)].map(escape).join('[\\s\\u200b]*')

// One pass over the original text: renamed products never trigger another alias.
export function renameFor(rules: Rule[], preserve: string[] = []) {
  const names = new Map<string,string>()
  for (const rule of rules) if (rule.id === 'publicName') names.set(aliasKey(rule.from), rule.to)
  if (!names.size) return (text: string) => text
  // Longer, source-backed phrases disambiguate other uses of a product name.
  // A verbatim exemption can never cancel the mapping of the bare alias.
  for (const phrase of preserve) {
    const key = aliasKey(phrase)
    if (key && !names.has(key)) names.set(key, '')
  }
  const alternatives = [...names.keys()].sort((a,b) => b.length-a.length).map(k =>
    (/^[a-z0-9]/i.test(k) ? '(?<![a-z0-9_])' : '') + spelling(k) +
    (/[a-z0-9]$/i.test(k) ? '(?![a-z0-9_])' : ''))
  const pattern = new RegExp(alternatives.join('|'), 'giu')
  return (text: string) => text.replace(pattern, (raw: string) => names.get(aliasKey(raw)) || raw)
}

export function disclosureFor(e: Extraction) {
  // Only source-backed policy and explicit private flags are authoritative.
  // The same rules cover generated content, edits and quoted source fragments.
  const restrictions = e.restrictions ?? []
  const terms = [...new Set(restrictions.flatMap(r => r.terms ?? []))].filter(t => aliasKey(t))
  const secrets = terms.length ? new RegExp(terms.sort((a,b) => b.length-a.length).map(spelling).join('|'), 'giu') : null
  const snippets = [...new Set([...restrictions.map(r => r.text),
    ...e.meeting.lines.filter(l => l.private).map(l => l.text)])].sort((a,b) => b.length-a.length)
  const literal = snippets.length ? new RegExp(snippets.map(escape).join('|'), 'giu') : null
  function clean(s: string) {
    const stripped = literal ? s.replace(literal, '') : s
    const safe = stripped === s ? s : stripped.replace(/([。；;！？!?])(?:\s*[。；;])+/gu, '$1').replace(/^[。；;]\s*/u, '')
    return secrets ? safe.replace(secrets, '[redacted]') : safe
  }
  const filteredLineIds: string[] = []
  const quotes = new Map<string, string>()
  for (const line of e.meeting.lines) {
    const quote = line.private ? '' : clean(line.text).trim()
    if (quote !== line.text) filteredLineIds.push(line.id)
    if (quote) quotes.set(line.id, quote)
  }
  function visible(row: Decision) {
    return sources(row).every(id => quotes.has(id)) && Boolean(clean(row.text).trim())
  }
  function apply(draft: Draft): Draft {
    const citations = draft.citations.flatMap(({lineId}) => {
      const quote = quotes.get(lineId)
      return quote ? [{ lineId, quote }] : []
    })
    return { body: clean(draft.body), citations }
  }
  return { clean, visible, apply, filteredLineIds }
}
