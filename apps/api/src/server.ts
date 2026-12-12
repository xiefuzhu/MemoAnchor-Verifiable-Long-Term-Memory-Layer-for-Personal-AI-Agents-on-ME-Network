import Fastify from 'fastify'
import { BaseError } from 'viem'
import { ZodError } from 'zod'
import { Agent } from './agent.ts'
import { verifyReceipt, verifyReceiptInput } from './receipt.ts'
import { exportBackup, verifyBackup, verifyBackupInput } from './backup.ts'
import { Problem } from './errors.ts'
import { extractMeeting, type Model } from './extract.ts'
import { extractionJobs } from './jobs.ts'
import { memoryHints } from './review.ts'
import { notebook, notePage } from './notes.ts'
import { lookupIdentity } from './identity.ts'
import * as input from './input.ts'
import type { ExtractionJob, Health, Hex, Tx } from '../../../packages/schema/index.ts'

export type ServerOptions = {
  agent: Agent; model?: Model; rest?: string; webOrigin?: string; readOnly?: boolean
  mode?: Health['mode']
  local?: { owner: Hex; send: (tx: Tx) => Promise<Hex> }
}

export function createServer(options: ServerOptions) {
  const { agent, model, rest, local, readOnly = false } = options
  const app = Fastify({ bodyLimit: 16 * 1024 * 1024, logger: false })
  const allowed = new Set(['http://localhost:5173', 'http://127.0.0.1:5173', options.webOrigin])
  app.addHook('onRequest', async (req, reply) => {
    const origin = req.headers.origin
    if (origin) {
      if (!allowed.has(origin)) throw new Problem(403, 'ORIGIN', 'Unexpected browser origin.')
      reply.header('Access-Control-Allow-Origin', origin).header('Vary', 'Origin')
        .header('Access-Control-Allow-Methods', 'GET, POST, OPTIONS')
        .header('Access-Control-Allow-Headers', 'Content-Type')
    }
    if (req.method === 'OPTIONS') return reply.code(204).send()
  })
  app.setErrorHandler((error, _request, reply) => {
    if (error instanceof Problem) {
      return reply.code(error.status).send({ code: error.code, message: error.message, ...error.details })
    }
    if (error instanceof ZodError) {
      const issue = error.issues[0]
      return reply.code(400).send({ code: 'INPUT', message: issue.path.join('.') + ' ' + issue.message })
    }
    if (error instanceof BaseError) {
      return reply.code(503).send({ code: 'CHAIN_UNAVAILABLE', message: 'Cannot read the configured network. Keep the draft.' })
    }
    const status = (error as {statusCode?:number}).statusCode
    if (status && status < 500) return reply.code(status).send({ code: 'REQUEST', message: 'Check JSON format and size.' })
    console.error('Local error:', error instanceof Error ? error.name : 'unknown')
    return reply.code(500).send({ code: 'INTERNAL', message: 'Unable to process the local request.' })
  })
  app.get('/health', async (): Promise<Health> => ({
    ...agent.chain.target, mode: options.mode ?? (local ? 'local' : 'me'), demoOwner: local?.owner,
    modelConfigured: Boolean(model), readOnly, ...(!readOnly && model?.reviewer ? { reviewModel: model.reviewer.name } : {})
  }))
  app.get('/identity', async req => lookupIdentity(input.identityQuery.parse(req.query).owner, rest))
  app.get('/history', async req => agent.history(input.scope.parse(req.query)))
  app.get('/notes', async req => {
    const scope = input.scope.parse(req.query)
    return notebook(scope, await agent.verifiedHistory(scope), agent.store.localNotes(scope))
  })
  app.get('/note', async req => {
    const scope = input.noteRef.parse(req.query)
    return notePage(scope, await agent.verifiedHistory(scope), agent.store.localNotes(scope))
  })
  app.get('/extraction', async req => agent.store.extraction(input.extractionRef.parse(req.query).extractionId))
  app.get('/operation', async req => agent.saved(input.operation.parse(req.query)))
  app.get('/receipt', async (req, reply) => {
    const op = input.operation.parse(req.query)
    const receipt = agent.store.receipt(op, op.operationId)
    reply.header('Content-Disposition', 'attachment; filename="memoanchor-' + op.operationId + '.json"')
    return receipt
  })
  app.post('/verify', async req => {
    if (req.body && typeof req.body === 'object' && 'receipt' in req.body) {
      return verifyReceipt(agent.chain, verifyReceiptInput.parse(req.body))
    }
    return verifyBackup(agent, verifyBackupInput.parse(req.body), readOnly)
  })
  if (!readOnly) {
    agent.reviewEnabled = !!model?.reviewer
    const jobs = extractionJobs(agent, model)
    app.addHook('onClose', async () => jobs.stop())
    app.post('/notes', async req => agent.saveNote(input.saveNote.parse(req.body)))
    app.post('/notes/undo', async req => agent.undoNote(input.undoNote.parse(req.body)))
    app.post('/notes/anchor', async req => {
      const scope = input.scope.parse(req.body)
      const parent = (await agent.verifiedHistory(scope)).length
      return agent.version({ ...scope, parent, change: { kind:'notes' } })
    })
    for (const stage of ['extract', 'review', 'meetings']) {
      const view = (job: ExtractionJob) =>
        stage === 'meetings' && job.status === 'succeeded' ? { ...job, result: agent.store.extraction(job.extractionId) } : job
      const path = '/' + stage + '/jobs'
      app.post(path, async (req, reply) => {
        const payload = stage === 'meetings' ? input.meetingJob.parse(req.body)
          : stage === 'review' ? input.reviewRequest.parse(req.body) : input.extract.parse(req.body)
        const job = await jobs.submit(payload)
        return reply.code(job.status === 'running' ? 202 : 200).send(view(job))
      })
      app.get(path, async req => view(jobs.get(input.jobRef.parse(req.query).jobId)))
      app.post(path + '/retry', async (req, reply) => {
        const job = await jobs.retry(input.jobRef.parse(req.body).jobId)
        return reply.code(job.status === 'running' ? 202 : 200).send(view(job))
      })
    }
    app.post('/backup', async req => exportBackup(agent, input.backupRequest.parse(req.body)))
    app.post('/extract', async req => {
      const data = input.extract.parse(req.body)
      const memory = data.context && memoryHints(await agent.memoryFor(data.context), data.context.audience)
      return agent.store.saveExtraction(await extractMeeting(data, model, memory))
    })
    app.post('/versions', async req => agent.version(input.versionRequest.parse(req.body)))
    app.post('/preview', async req => agent.preview(input.previewRequest.parse(req.body)))
    app.post('/approve', async req => agent.approve(input.operation.parse(req.body)))
    app.post('/confirm', async req => agent.confirm(input.confirm.parse(req.body)))
    if (local) app.post('/dev/send', async req => {
      const op = input.operation.parse(req.body)
      if (op.owner !== local.owner) throw new Problem(403, 'DEMO_OWNER', 'Use the local demo account.')
      return { txHash: await local.send(await agent.localTransaction(op)) }
    })
  }
  return app
}
