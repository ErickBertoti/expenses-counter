import { z } from "zod"
import type { Salary } from "./ledger"

const cents = z.number().int().positive().max(2147483647)
const day = z.number().int().min(1).max(31)
const metadataSchema = z.object({ salary: z.object({ amount_cents: cents, day }) })

/** The salary lives in the account's own metadata, so it needs no table. */
export function readSalary(metadata: unknown): Salary | null {
  return metadataSchema.safeParse(metadata).data?.salary ?? null
}
