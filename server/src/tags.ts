// The insides of an epub are read without understanding them whole. Some are broken and some are made to do harm: each of these
// goes through the text once, however many tags are left open in it.

/** The tags of that name, as they are written. What says "<" again has not closed the one before. */
export const tags = (xml: string, name: string) => [...xml.matchAll(new RegExp(`<(?:[\\w.-]{1,20}:)?${name}\\s[^<>]*>`, 'gi'))].map(m => m[0])
/** What a tag says under a name, as it is written. An apostrophe does not close what quotes have opened. */
export const said = (tag: string, name: string) => { const m = new RegExp(`\\s${name}\\s*=\\s*(?:"([^"]*)"|'([^']*)')`, 'i').exec(tag); return m?.[1] ?? m?.[2] ?? '' }
/** Where each one of that name begins and ends, and what is inside. */
function* spans(xml: string, name: string) {
  const open = new RegExp(`<${name}(?:\\s[^<>]*)?>`, 'gi'), close = new RegExp(`</${name}\\s*>`, 'gi')
  for (let a = open.exec(xml); a; a = open.exec(xml)) {
    close.lastIndex = open.lastIndex
    const z = close.exec(xml)
    if (!z) return
    yield { from: a.index, to: close.lastIndex, inside: xml.slice(open.lastIndex, z.index) }
    open.lastIndex = close.lastIndex
  }
}
export const insides = (xml: string, name: string) => [...spans(xml, name)].map(s => s.inside)
export function without(xml: string, name: string): string {
  let out = '', at = 0
  for (const s of spans(xml, name)) { out += xml.slice(at, s.from); at = s.to }
  return out + xml.slice(at)
}
export const bare = (html: string, gap = '') => html.replace(/<[^<>]+>/g, gap)
