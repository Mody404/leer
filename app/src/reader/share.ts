import { toast } from '../ui/Toast'

export async function copyText(text: string, done = 'Copiado') {
  try { await navigator.clipboard.writeText(text); toast(done) } catch { toast('No se ha podido copiar') }
}

/** Opens the system's share panel; where there is none, copies the text. */
export async function shareText(title: string, text: string) {
  try {
    const { Share } = await import('@capacitor/share')
    if ((await Share.canShare()).value) { await Share.share({ title, text }); return }
  } catch (e) {
    if (/cancel|abort/i.test(String((e as Error)?.message ?? e))) return
  }
  await copyText(text, 'Notas copiadas')
}
