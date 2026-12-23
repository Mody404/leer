/** What books are put in order by: accents, capitals and the signs at the beginning do not count. The apps work out the same to find a letter. */
export function sortKey(text: string): string {
  const s = text.normalize('NFD').replace(/\p{M}/gu, '').toLowerCase()
  return s.replace(/^[^\p{L}\p{N}]+/u, '') || s
}
export const sortKeys = (b: { title: string; author_sort: string }) => ({ sort_title: sortKey(b.title), sort_author: sortKey(b.author_sort) })
