import { z } from "zod"

import { MAX_SPLIT_PEOPLE, NO_SPLIT, splitModes } from "./receivables"

export const splitDraftSchema = z.object({
  mode: z.enum(splitModes),
  rows: z
    .array(
      z.object({
        id: z.uuid().optional(),
        person: z.string().trim().max(80, "Use até 80 caracteres no nome."),
        value: z.string().max(30),
      })
    )
    .max(MAX_SPLIT_PEOPLE, `Divida entre no máximo ${MAX_SPLIT_PEOPLE} pessoas.`),
})

/** The split as the purchase form submits it: one field with JSON. */
export const splitFieldSchema = z
  .string()
  .optional()
  .transform((value, context) => {
    if (!value) return NO_SPLIT
    let draft: unknown = null
    try {
      draft = JSON.parse(value)
    } catch {}
    const parsed = splitDraftSchema.safeParse(draft)
    if (parsed.success) return parsed.data
    context.addIssue({
      code: "custom",
      message: parsed.error.issues[0]?.message ?? "Revise a divisão.",
    })
    return z.NEVER
  })
