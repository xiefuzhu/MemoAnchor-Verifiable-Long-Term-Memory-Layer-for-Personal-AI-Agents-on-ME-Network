import type { Hex, Meeting, MeetingJob, NoteEdit, NoteSummary, Routes } from '../schema/index.ts'

type Options = { base?: string; owner?: Hex; agentId?: string; signal?: AbortSignal }
type Progress = (job: Extract<MeetingJob, { status: 'running' }>) => void
type Submit = { title?: string; meetingId?: string; audience?: string; onProgress?: Progress }

// A paste has stable line IDs and can be resubmitted after a disconnect.
// For diarized imports pass the original Meeting with its own source IDs.
async function fromText(text: string, options: Submit): Promise<Meeting> {
  const title = options.title?.trim() || '会议纪要'
  const lines = text.split(/\r?\n/).map(s => s.trim()).filter(Boolean).map((s, i) => {
    const pair = /^([^\d:：][^:：]{0,39})[:：]\s*(.+)$/u.exec(s)
    return { id: 'L' + (i + 1), speaker: pair?.[1].trim() || 'Transcript', text: pair?.[2] ?? s }
  })
  const key = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(JSON.stringify({ title, lines })))
  const meetingId = options.meetingId || Array.from(new Uint8Array(key), b => b.toString(16).padStart(2,'0')).join('')
  return { title, meetingId, lines }
}

/** Browser or Node 24. No signing, wallet prompts, storage or UI side effects. */
export async function meetingClient(options: Options = {}) {
  const { base = 'http://127.0.0.1:8787', signal } = options
  async function call<K extends keyof Routes>(route: K, data: Routes[K][0]): Promise<Routes[K][1]> {
    const [method, path] = route.split(' ')
    const url = new URL(path, base)
    if (method === 'GET' && data) url.search = new URLSearchParams(data as Record<string,string>).toString()
    const response = await fetch(url, method === 'GET' ? { signal } : {
      signal, method, headers: { 'content-type':'application/json' }, body: JSON.stringify(data)
    })
    const value = await response.json()
    if (!response.ok) throw Object.assign(Error(value.message), value, { status: response.status })
    return value
  }
  const owner = options.owner ?? (await call('GET /health', undefined)).demoOwner
  if (!owner) throw Error('Use the connected account address for a persistent workspace.')
  const scope = { owner, agentId: options.agentId ?? 'meetings' }

  async function finish(job: MeetingJob, progress?: Progress) {
    while (job.status === 'running') {
      progress?.(job)
      await new Promise(resolve => setTimeout(resolve, 650))
      job = await call('GET /meetings/jobs', { jobId: job.jobId })
    }
    if (job.status === 'failed') throw Object.assign(Error(job.error.message), job.error, { jobId: job.jobId })
    return job
  }
  return {
    scope,
    async meet(input: string | Meeting, opts: Submit = {}) {
      const meeting = typeof input === 'string' ? await fromText(input, opts) : input
      return finish(await call('POST /meetings/jobs', { ...scope, meeting, audience: opts.audience }), opts.onProgress)
    },
    async resume(jobId: Hex, progress?: Progress) {
      return finish(await call('GET /meetings/jobs', { jobId }), progress)
    },
    async retry(jobId: Hex, progress?: Progress) {
      return finish(await call('POST /meetings/jobs/retry', { jobId }), progress)
    },
    notes: () => call('GET /notes', scope),
    page: (id: string) => call('GET /note', { ...scope, id }),
    save: (note: NoteEdit, extractionId?: Hex) => call('POST /notes', { ...scope, note, extractionId }),
    undo: ({id,revisionId}: Pick<NoteSummary,'id'|'revisionId'>) => call('POST /notes/undo', { ...scope, id, revisionId }),
    prepareAnchor: () => call('POST /notes/anchor', scope)
  }
}
