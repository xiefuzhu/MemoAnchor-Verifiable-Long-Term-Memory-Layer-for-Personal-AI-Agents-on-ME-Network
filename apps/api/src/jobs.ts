import type { ExtractRequest, ExtractionJob, Hex } from '../../../packages/schema/index.ts'
import { type Model, defaultTimeoutMs, extractMeeting } from './extract.ts'
import { Problem } from './errors.ts'
import { hashOf } from './hashing.ts'
import type { Store } from './store.ts'

// One local publisher per database. A refresh can reattach to the same job.
// Keep failed input for explicit retry, then let the extraction own the transcript.
export function extractionJobs(store: Store, model?: Model) {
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
    if (job.status === 'running' && !active.has(jobId)) {
      job = { ...job, status: 'failed', finishedAt: now(),
        error: { code: 'EXTRACTION_INTERRUPTED', message: 'The publisher restarted. Retry the saved meeting.' } }
      put.run(jobId, JSON.stringify(job), row.input)
    }
    return { job, input: row.input as string | null }
  }
  function start(jobId: Hex, req: ExtractRequest): ExtractionJob {
    const running = { jobId, status: 'running' as const, startedAt: now(), timeoutMs: model?.timeoutMs ?? defaultTimeoutMs }
    const input = JSON.stringify(req)
    put.run(jobId, JSON.stringify(running), input)
    active.add(jobId)
    const { signal } = shutdown
    void extractMeeting(req, model && { ...model, signal }).then(result => {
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
  return {
    stop: () => shutdown.abort(),
    get: (id: Hex) => read(id).job,
    submit(req: ExtractRequest) {
      const id = hashOf('extract-job', [model?.baseURL ?? '', model?.name ?? '', !!model?.llama, req])
      return lookup.get(id) ? read(id).job : start(id, req)
    },
    retry(id: Hex) {
      const { job, input } = read(id)
      return job.status === 'failed' && input ? start(id, JSON.parse(input)) : job
    }
  }
}
