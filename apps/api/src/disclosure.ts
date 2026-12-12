import type { Decision, Draft, Extraction, Meeting, Restriction, Rule } from '../../../packages/schema/index.ts'
import { sources } from './sources.ts'

// Source-side fallback for explicit handling instructions, even when the model
// omits a restricted sentence from its decisions but cites the whole utterance.
const privateNotice = /仅(?:供|限)?内部|内部(?:专用|保密|可见|流转)|(?:不[得要能可许]?|严禁|禁止|切勿|勿|不可)(?:出现在|写进|列入|放入|发给|向)?(?:任何|本次|给)?(?:对外|外发|外传|外泄|公开|披露)|(?:对外|外发)(?:稿|材料|摘要|纪要).{0,6}(?:不得|不能|不要|禁止)|\b(?:confidential|internal[ -]only|for internal use only|not for (?:publication|distribution|external)|(?:never|do not|don't|must not) (?:publish|disclose|share externally|include in (?:external|public)))\b/iu
const phrases = (s: string) => s.split(/(?<=[。！？!?；;\n])|(?<=\.\s)/u)
const tokens = /[a-z0-9][\w.+-]*@[\w.-]+\.[a-z]{2,}|(?=[\w./-]*\d)[a-z0-9]+(?:[-_./][a-z0-9]+)+|[a-z]{2,}\d[\w-]*|\d{5,}/giu
const turnover = /回款|(?:交易|收款)?流水|营收|销售额|营业额|收入数据|\b(?:turnover|revenue|receipts|sales figures|gross sales)\b/iu
const currency = /(?:[¥￥$€£]|\b(?:USD|CNY|RMB|EUR|GBP)\b)\s*\d[\d,]*(?:\.\d+)?(?:\s*(?:[千万亿]元?|元))?|\d[\d,]*(?:\.\d+)?\s*(?:[千万亿]元?|元|美元|人民币|USD|CNY|RMB|EUR|GBP)/giu
function termsIn(text: string) {
  const terms = [...text.match(tokens) ?? [], ...text.match(currency) ?? []]
  for (const match of text.matchAll(/[“「"‘]([^”」"’\n]{2,120})[”」"’]/gu)) terms.push(match[1])
  return terms
}

export function collectRestrictions(meeting: Meeting, supplied: Restriction[] = []) {
  const rules: Restriction[] = []
  function add(lineId: string, text: string, terms: string[] = []) {
    const match = rules.find(r => r.lineId === lineId && (r.text.includes(text) || text.includes(r.text)))
    const all = [...new Set([...match?.terms ?? [], ...termsIn(text), ...terms])]
    if (match) {
      if (text.length > match.text.length) match.text = text
      if (all.length) match.terms = all
    } else rules.push({ lineId, text, ...(all.length ? { terms: all } : {}) })
  }
  for (const line of meeting.lines) {
    if (line.private) add(line.id, line.text)
    else for (const part of phrases(line.text)) if (privateNotice.test(part)) add(line.id, part.trim())
  }
  for (const rule of supplied) {
    // Some providers return a whole mixed utterance as the private span.
    // Preserve separate public sentences and only withhold the restricted part.
    const parts = phrases(rule.text).filter(p => p.trim())
    const explicit = parts.filter(p => privateNotice.test(p))
    if (explicit.length && parts.length > explicit.length) {
      for (const part of explicit) add(rule.lineId, part.trim(), rule.terms?.filter(t => part.includes(t)))
    } else add(rule.lineId, rule.text, rule.terms)
  }
  return rules
}

const escape = (s: string) => s.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')
export const aliasKey = (s: string) => s.replace(/[\s\u200b]+/gu,'').toLowerCase()
const spelling = (s: string) => [...aliasKey(s)].map(escape).join('[\\s\\u200b]*')
const address = /^(?:\s*(?:大道|大街|路(?!线|径|演|程)|街|巷|弄|胡同|道口|小区|广场)|\s+(?:street|st|road|rd|avenue|ave|boulevard|blvd|lane|ln|drive|dr)\b)/iu

// One pass over the original text: renamed products never trigger another alias.
export function renameFor(rules: Rule[]) {
  const names = new Map<string,string>()
  for (const rule of rules) if (rule.id === 'publicName') names.set(aliasKey(rule.from), rule.to)
  if (!names.size) return (text: string) => text
  const alternatives = [...names.keys()].sort((a,b) => b.length-a.length).map(k =>
    (/^[a-z0-9]/i.test(k) ? '(?<![a-z0-9_])' : '') + spelling(k) +
    (/[a-z0-9]$/i.test(k) ? '(?![a-z0-9_])' : ''))
  const pattern = new RegExp(alternatives.join('|'), 'giu')
  return (text: string) => text.replace(pattern, (raw: string, start: number) =>
    address.test(text.slice(start + raw.length)) ? raw : names.get(aliasKey(raw)) ?? raw)
}

export function disclosureFor(e: Extraction) {
  const restrictions = collectRestrictions(e.meeting, e.restrictions)
  // A later instruction can restrict amounts in earlier evidence. Match the
  // amount in its financial context, then suppress repeats even in edited text.
  const restricted = restrictions.flatMap(r => r.terms ?? [])
  if (restrictions.some(r => turnover.test(r.text))) {
    for (const line of e.meeting.lines) {
      for (const part of phrases(line.text)) {
        if (turnover.test(part)) restricted.push(...part.match(currency) ?? [])
      }
    }
  }
  const terms = [...new Set(restricted)].filter(t => aliasKey(t))
  const secrets = terms.length ? new RegExp(terms.sort((a,b) => b.length-a.length).map(spelling).join('|'), 'giu') : null
  const snippets = [...new Set(restrictions.map(r => r.text))].sort((a,b) => b.length-a.length)
  const literal = snippets.length ? new RegExp(snippets.map(escape).join('|'), 'giu') : null
  function clean(s: string) {
    const stripped = literal ? s.replace(literal, '') : s
    const safe = phrases(stripped).filter(p => !privateNotice.test(p)).join('')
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
