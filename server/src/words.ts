// Slurs, sexual words and strong insults, English and Filipino. Short on purpose: people and reports catch the rest.
// Don't add words clothes use (a "nude" top, "thong" sandals), or words people use for themselves ("bakla").

/** Blocked as a word of its own. Too short or too common inside other words to match anywhere. */
const whole = ['cunt', 'cum', 'dick', 'fag', 'rape', 'slut', 'tits', 'porn', 'hoe', 'kys', 'bobo', 'tanga', 'gago', 'tite', 'puke', 'puki', 'pekpek', 'iyot', 'jakol', 'burat', 'ulol', 'hindot', 'pokpok']

/** Blocked anywhere, because no ordinary word contains them. */
const anywhere = ['fuck', 'nigger', 'nigga', 'faggot', 'whore', 'pornhub', 'putangina', 'tangina', 'kantot', 'kantutan', 'hindutan', 'pakyu', 'retard', 'hitler', 'killyourself']

const swaps: Record<string, string> = { '0': 'o', '1': 'i', '3': 'e', '4': 'a', '5': 's', '7': 't', '@': 'a', $: 's', '!': 'i' }
/** Accents and look-alike characters undone, and letters stretched out ("fuuuck") pulled back. */
const plain = (s: string) =>
  s.normalize('NFKD').replace(/\p{M}/gu, '').toLowerCase().replace(/[013457@$!]/g, (c) => swaps[c]).replace(/(.)\1{2,}/g, '$1')

export function hasBadWord(text: string) {
  const words = plain(text).split(/[^\p{L}]+/u)
  return words.some((w) => whole.includes(w)) || anywhere.some((bad) => words.some((w) => w.includes(bad)))
    // "f u c k", "f.u.c.k"
    || anywhere.some((bad) => plain(text).replace(/(?<=\b\p{L})[^\p{L}]+(?=\p{L}\b)/gu, '').includes(bad))
}

/** Names that sound like they're us. */
const ours = ['clo', 'cloapp', 'cloteam', 'closupport', 'admin', 'administrator', 'moderator', 'support']

/** A username has no spaces to hide behind, so any part of it counts. */
export function isBadName(name: string) {
  const letters = plain(name).replace(/[^a-z]/g, '')
  return ours.includes(letters) || anywhere.some((bad) => letters.includes(bad)) || plain(name).split(/[^a-z]+/).some((w) => whole.includes(w)) || whole.includes(letters)
}
