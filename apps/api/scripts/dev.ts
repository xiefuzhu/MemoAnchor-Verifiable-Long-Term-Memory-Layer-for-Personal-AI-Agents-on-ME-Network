import { listener } from '../src/config.ts'
import { magpie, playground } from './playground.ts'

const {idleMs,...listen}=listener()
const model=process.argv.includes('--magpie') ? magpie() : undefined
const withPass=process.argv.includes('--pass')
const api=await playground(idleMs,model,withPass)
for (const signal of ['SIGINT','SIGTERM'] as const) process.once(signal,()=>void api.close())
try {
  const url=await api.listen(listen)
  if (withPass) console.log('ME Pass SANDBOX · simulated identity and authorization · login required')
  console.log('MemoAnchor · disposable local EVM ·',model?.name??'text',url+'/health')
} catch (error) {
  await api.close()
  throw error
}
