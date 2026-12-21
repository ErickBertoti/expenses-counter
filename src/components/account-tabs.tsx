import Link from "next/link"
import { CreditCard, Wallet } from "lucide-react"

export function AccountTabs({ expenses = false }: { expenses?: boolean }) {
  return (
    <nav
      aria-label="Finanças"
      className="mb-5 flex rounded-xl border bg-muted p-1 text-sm font-medium sm:w-fit"
    >
      {[
        { href: "/", label: "Cartões", Icon: CreditCard, active: !expenses },
        { href: "/gastos", label: "Meus gastos", Icon: Wallet, active: expenses },
      ].map(({ href, label, Icon, active }) => (
        <Link
          key={href}
          href={href}
          aria-current={active ? "page" : undefined}
          className="flex flex-1 items-center justify-center gap-2 rounded-lg px-4 py-2 whitespace-nowrap text-muted-foreground hover:text-foreground aria-[current=page]:bg-card aria-[current=page]:text-foreground aria-[current=page]:shadow-sm sm:flex-auto"
        >
          <Icon size={16} />
          {label}
        </Link>
      ))}
    </nav>
  )
}
