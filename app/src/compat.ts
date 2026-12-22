// Fills in what iOS 16 lacks (Object.groupBy and Map.groupBy arrived in iOS 17.4). Imported first in main.tsx.
const O = Object as any, M = Map as any

if (!M.groupBy) {
  M.groupBy = <T, K>(items: Iterable<T>, key: (item: T, index: number) => K): Map<K, T[]> => {
    const out = new Map<K, T[]>()
    let i = 0
    for (const item of items) {
      const k = key(item, i++)
      const group = out.get(k)
      if (group) group.push(item)
      else out.set(k, [item])
    }
    return out
  }
}
if (!O.groupBy) {
  O.groupBy = <T>(items: Iterable<T>, key: (item: T, index: number) => PropertyKey) => {
    const out = Object.create(null)
    let i = 0
    for (const item of items) (out[key(item, i++)] ??= []).push(item)
    return out
  }
}
export {}
