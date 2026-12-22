import { revalidatePath } from "next/cache"

export function revalidateFinances() {
  revalidatePath("/", "page")
  revalidatePath("/gastos", "page")
  revalidatePath("/receber", "page")
}
