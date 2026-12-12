import type { z } from 'zod'
import type { configuredModel } from './config.ts'
import { Problem } from './errors.ts'

export type Model = ReturnType<typeof configuredModel>

export async function modelJSON<T>(model:NonNullable<Model>,system:string,payload:unknown,schema:z.ZodType<T>):Promise<T> {
  const messages=[
    {role:'system',content:system},
    {role:'user',content:JSON.stringify(payload)}
  ]
  try {
    const res=await fetch(model.baseURL.replace(/\/+$/,'')+'/chat/completions',{
      method:'POST',redirect:'error',signal:AbortSignal.timeout(model.timeoutMs),
      headers:{'content-type':'application/json',...(model.key?{authorization:'Bearer '+model.key}:{})},
      body:JSON.stringify({model:model.name,messages,temperature:0,response_format:{type:'json_object'},
        ...(model.fast?{thinking:{type:'disabled'}}:{})})
    })
    if(!res.ok) throw Error('HTTP '+res.status)
    const data=await res.json() as {choices:{message:{content:string}}[]}
    return schema.parse(JSON.parse(data.choices[0].message.content))
  } catch {
    throw new Problem(502,'MODEL_UNAVAILABLE','Model request failed or returned invalid JSON. The saved notes have not changed.')
  }
}
