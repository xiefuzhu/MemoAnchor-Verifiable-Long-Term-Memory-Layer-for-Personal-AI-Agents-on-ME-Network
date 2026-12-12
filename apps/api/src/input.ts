import { z } from 'zod'
import type { Hex } from '../../../packages/schema/index.ts'
export const hash = z.string().regex(/^0x[0-9a-fA-F]{64}$/).transform(s => s.toLowerCase() as Hex)
