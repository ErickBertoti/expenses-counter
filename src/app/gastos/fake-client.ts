import type { createClient } from "@/lib/server"

type Row = Record<string, unknown>
type Operation = { table: string; values: Row | null; filters: string[] }
type Failure = { code?: string; message: string }

/** In-memory stand-in for the few Supabase calls that tests need to see applied. */
export function fakeClient(
  tables: Record<string, Row[]>,
  fail: (operation: Operation) => Failure | null = () => null
) {
  function from(table: string) {
    const checks: ((row: Row) => boolean)[] = []
    const filters: string[] = []
    let values: Row | null = null
    let sort: { column: string; ascending: boolean } | null = null
    let max = Infinity

    function run() {
      const error = fail({ table, values, filters })
      if (error) return { data: null, error }
      const rows = tables[table].filter((row) => checks.every((check) => check(row)))
      if (values) rows.forEach((row) => Object.assign(row, values))
      if (sort) {
        const { column, ascending } = sort
        rows.sort(
          (a, b) =>
            String(a[column]).localeCompare(String(b[column])) * (ascending ? 1 : -1)
        )
      }
      return { data: rows.slice(0, max), error: null }
    }
    function where(name: string, check: (row: Row) => boolean) {
      filters.push(name)
      checks.push(check)
      return builder
    }
    const builder = {
      select: () => builder,
      update: (next: Row) => {
        values = next
        return builder
      },
      eq: (column: string, value: unknown) =>
        where(column, (row) => row[column] === value),
      in: (column: string, list: unknown[]) =>
        where(column, (row) => list.includes(row[column])),
      lte: (column: string, value: string) =>
        where(column, (row) => String(row[column]) <= value),
      order: (column: string, options?: { ascending?: boolean }) => {
        sort = { column, ascending: options?.ascending ?? true }
        return builder
      },
      limit: (count: number) => {
        max = count
        return builder
      },
      maybeSingle: async () => {
        const { data, error } = run()
        if (data && data.length > 1) return { data: null, error: { message: "many rows" } }
        return { data: data?.[0] ?? null, error }
      },
      then: (resolve: (result: ReturnType<typeof run>) => unknown) =>
        Promise.resolve(run()).then(resolve),
    }
    return builder
  }
  return {
    auth: { getUser: async () => ({ data: { user: { id: "owner" } } }) },
    from,
  } as unknown as Awaited<ReturnType<typeof createClient>>
}
