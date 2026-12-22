"use client"

import { useState } from "react"
import { toast } from "sonner"
import { changeAccount } from "./actions"

/** Sends one change, keeping the form open with a message if it is not saved. */
export function useAccountChange(close: () => void) {
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState("")

  async function send(payload: unknown, done: string) {
    setBusy(true)
    try {
      const message = await changeAccount(payload)
      if (message) {
        setError(message)
        return
      }
      toast.success(done)
      close()
    } catch {
      setError("Falha de conexão. Confira os registros antes de tentar novamente.")
    } finally {
      setBusy(false)
    }
  }
  return { busy, error, setError, send }
}
