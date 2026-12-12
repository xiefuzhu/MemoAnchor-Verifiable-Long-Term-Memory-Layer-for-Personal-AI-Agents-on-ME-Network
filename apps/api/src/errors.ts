export class Problem extends Error {
  status: number
  code: string
  details: Record<string, unknown>

  constructor(status: number, code: string, message: string, details: Record<string, unknown> = {}) {
    super(message)
    this.status = status
    this.code = code
    this.details = details
  }
}

export function conflict(code: string, message: string): never {
  throw new Problem(409, code, message)
}

export function unavailable(): never {
  throw new Problem(503, 'CHAIN_UNAVAILABLE', 'Could not verify the configured registry. Keep the draft and try again.')
}
