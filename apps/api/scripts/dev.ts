import { listener } from '../src/config.ts'
import { magpie, playground } from './playground.ts'

const {idleMs,...listen}=listener()
const model=process.argv.includes('--magpie') ? magpie() : undefined
const api=await playground(idleMs,model)
for (const signal of ['SIGINT','SIGTERM'] as const) process.once(signal,()=>void api.close())
try {
  const url=await api.listen(listen)
  console.log('MemoAnchor · disposable local EVM ·',model?.name??'text',url+'/health')
} catch (error) {
  await api.close()
  throw error
}
