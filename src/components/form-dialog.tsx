"use client"

import { useEffect, useRef, type ReactNode } from "react"
import { X } from "lucide-react"
import { Button } from "@/components/ui/button"

export function FormDialog({
  title,
  busy,
  close,
  submit,
  children,
}: {
  title: string
  busy: boolean
  close: () => void
  submit: (form: HTMLFormElement) => void
  children: ReactNode
}) {
  const ref = useRef<HTMLDialogElement>(null)
  useEffect(() => {
    ref.current?.showModal()
    ref.current?.querySelector("input")?.focus()
  }, [])
  return (
    <dialog
      ref={ref}
      aria-label={title}
      onCancel={(event) => {
        event.preventDefault()
        if (!busy) close()
      }}
      className="fixed inset-0 m-auto max-h-[92dvh] w-[calc(100%-2rem)] max-w-md rounded-2xl bg-card p-5 text-card-foreground shadow-xl backdrop:bg-black/50"
    >
      <form
        className="grid gap-4 text-sm [&_label]:grid [&_label]:gap-1.5 [&_label_input]:h-11"
        onSubmit={(event) => {
          event.preventDefault()
          submit(event.currentTarget)
        }}
      >
        <div className="flex items-center justify-between">
          <h2 className="text-lg font-semibold">{title}</h2>
          <Button
            type="button"
            variant="ghost"
            disabled={busy}
            onClick={close}
            aria-label="Fechar"
          >
            <X />
          </Button>
        </div>
        {children}
      </form>
    </dialog>
  )
}
