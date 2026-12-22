import Link from "next/link"
import { CreditCard, HandCoins, Wallet } from "lucide-react"

const tabs = [
  { href: "/", label: "Cartões", Icon: CreditCard },
  { href: "/gastos", label: "Meus gastos", Icon: Wallet },
  { href: "/receber", label: "A receber", Icon: HandCoins },
] as const

export function AccountTabs({ active }: { active: (typeof tabs)[number]["href"] }) {
  return (
    <nav
      aria-label="Finanças"
      className="mb-5 flex rounded-xl border bg-muted p-1 text-sm font-medium sm:w-fit"
    >
      {tabs.map(({ href, label, Icon }) => (
        <Link
          key={href}
          href={href}
          aria-current={active === href ? "page" : undefined}
          className="flex flex-1 items-center justify-center gap-2 rounded-lg px-2 py-2 sm:px-4 whitespace-nowrap text-muted-foreground hover:text-foreground aria-[current=page]:bg-card aria-[current=page]:text-foreground aria-[current=page]:shadow-sm sm:flex-auto"
        >
          <Icon size={16} className="hidden sm:block" />
          {label}
        </Link>
      ))}
    </nav>
  )
}
