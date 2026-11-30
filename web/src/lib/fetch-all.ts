/**
 * Fetch ALL rows from a Supabase query builder by paging through
 * PostgREST's default 1,000-row cap. Without this, analytics, KPIs and
 * CSV exports silently truncate once a table passes 1,000 rows.
 *
 * Usage:
 *   const rows = await fetchAll((from, to) =>
 *     supabase.from("appointments").select("*").order("start_time").range(from, to)
 *   );
 */
export async function fetchAll<T>(
  buildQuery: (from: number, to: number) => PromiseLike<{ data: T[] | null; error: unknown }>
): Promise<T[]> {
  const PAGE = 1000;
  const all: T[] = [];
  for (let from = 0; ; from += PAGE) {
    const { data, error } = await buildQuery(from, from + PAGE - 1);
    if (error) throw error;
    if (!data || data.length === 0) break;
    all.push(...data);
    if (data.length < PAGE) break;
  }
  return all;
}
