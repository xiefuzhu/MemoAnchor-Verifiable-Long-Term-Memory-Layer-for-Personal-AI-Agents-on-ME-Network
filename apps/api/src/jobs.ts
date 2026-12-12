import type { ExtractRequest, ExtractionJob, Hex, ReviewRequest } from '../../../packages/schema/index.ts'
import { type Model, defaultTimeoutMs, extractMeeting } from './extract.ts'
import { Problem } from './errors.ts'
import { hashOf } from './hashing.ts'
import type { Agent } from './agent.ts'
import { memoryHints, reviewMeeting, type VerifiedMemory } from './review.ts'

type Input = ExtractRequest | ReviewRequest

// One local publisher per database. A refresh can reattach to the same job.
// Keep failed input for explicit retry, then let the extraction own the transcript.
export function extractionJobs(agent: Agent, model?: Model) {
  const store = agent.store
  const db = store.db
  db.exec('CREATE TABLE IF NOT EXISTS extraction_jobs (id TEXT PRIMARY KEY, state TEXT, input TEXT)')
  const lookup = db.prepare('SELECT state, input FROM extraction_jobs WHERE id=?')
  const put = db.prepare('INSERT OR REPLACE INTO extraction_jobs VALUES (?,?,?)')
  const active = new Set<Hex>()
  const shutdown = new AbortController()
  const now = () => new Date().toISOString()
  const read = (jobId: Hex) => {
    const row = lookup.get(jobId)
    if (!row) throw new Problem(404, 'NO_JOB', 'Unknown extraction job.')
    let job = JSON.parse(row.state as string) as ExtractionJob
    job.stage ??= 'extract'
    if (job.status === 'running' && !active.has(jobId)) {
      job = { ...job, status: 'failed', finishedAt: now(),
        error: { code: 'EXTRACTION_INTERRUPTED', message: 'The publisher restarted. Retry the saved meeting.' } }
      put.run(jobId, JSON.stringify(job), row.input)
    }
    return { job, input: row.input as string | null }
  }
  async function perform(req: Input, memory?: VerifiedMemory) {
    const { signal } = shutdown
    if ('extractionId' in req) {
      if (!model?.reviewer) throw new Problem(503, 'REVIEW_UNCONFIGURED', 'Configure REVIEW_MODEL_NAME for the review stage.')
      return reviewMeeting(req, store.extraction(req.extractionId), memory!, { ...model.reviewer, signal })
    }
    return extractMeeting(req, model && { ...model, signal }, memory && memoryHints(memory, req.context!.audience))
  }
  function start(jobId: Hex, req: Input, memory?: VerifiedMemory): ExtractionJob {
    const stage: ExtractionJob['stage'] = 'extractionId' in req ? 'review' : 'extract'
    const route = stage === 'review' ? model?.reviewer : model
    const running = { stage, status: 'running' as const, jobId, startedAt: now(), timeoutMs: route?.timeoutMs ?? defaultTimeoutMs }
    const input = JSON.stringify(req)
    put.run(jobId, JSON.stringify(running), input)
    active.add(jobId)
    const { signal } = shutdown
    void perform(req, memory).then(result => {
      if (signal.aborted) return
      const state: ExtractionJob = { ...running, status: 'succeeded', finishedAt: now(), extractionId: result.extractionId }
      store.transaction(() => {
        store.saveExtraction(result)
        put.run(jobId, JSON.stringify(state), null)
      })
    }).catch(err => {
      if (signal.aborted) return
      const error = err instanceof Problem ? { code: err.code, message: err.message } :
        { code: 'INTERNAL', message: 'Could not complete the extraction.' }
      put.run(jobId, JSON.stringify({ ...running, status: 'failed', finishedAt: now(), error }), input)
    }).finally(() => active.delete(jobId))
    return running
  }
  async function submit(req: Input, retry?: Hex) {
    const review = 'extractionId' in req
    const ctx = review ? req : req.context
    const memory = ctx && await agent.memoryFor(ctx)
    const route = review ? model?.reviewer : model
    const id = hashOf(review ? 'meeting-review-v2' : 'meeting-job-v4', [review ? 'review' : 'extract', route?.baseURL ?? '', route?.name ?? '',
      !!route?.llama, !!route?.fast, memory?.root ?? '', req])
    if (retry && id !== retry) throw new Problem(409, 'JOB_CHANGED', 'The model or memory changed. Submit a new job.')
    if (lookup.get(id) && (!retry || read(id).job.status !== 'failed')) return read(id).job
    return start(id, req, memory)
  }
  return {
    stop: () => shutdown.abort(),
    get: (id: Hex) => read(id).job,
    submit,
    retry(id: Hex) {
      const { job, input } = read(id)
      return job.status === 'failed' && input ? submit(JSON.parse(input), id) : job
    }
  }
}
