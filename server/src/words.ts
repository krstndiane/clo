// Slurs, sexual words and strong insults, English and Filipino. Short on purpose: people and reports catch the rest.
// Don't add words clothes use (a "nude" top, "thong" sandals, a "tanga" bikini), other meanings ("summa cum laude"), or words people use for themselves ("bakla").

/** Blocked as a word of its own. Too short or too common inside other words to match anywhere. */
const whole = ['cunt', 'dick', 'fag', 'rape', 'slut', 'tits', 'porn', 'hoe', 'kys', 'bobo', 'gago', 'tite', 'puke', 'puki', 'pekpek', 'iyot', 'jakol', 'burat', 'ulol', 'hindot', 'pokpok', 'pakyu', 'retard', 'retarded']

/** Blocked anywhere, because no ordinary word contains them. */
const anywhere = ['fuck', 'nigger', 'nigga', 'faggot', 'whore', 'pornhub', 'putangina', 'tangina', 'kantot', 'kantutan', 'hindutan', 'hitler', 'killyourself']

/** Blocked even when split into words. */
const phrases = ['putangina', 'tangina', 'killyourself', 'pakyu']

const swaps: Record<string, string> = { '0': 'o', '1': 'i', '3': 'e', '4': 'a', '5': 's', '7': 't', '@': 'a', $: 's', '!': 'i' }

/** Accents, look-alikes and invisible characters undone. Numbers stay numbers, and a closing "!" stays a "!". */
const plain = (s: string) =>
  s.normalize('NFKD').replace(/[\p{M}\p{Cf}]/gu, '').toLowerCase()
    .replace(/\S+/g, (word) => (/\p{L}/u.test(word) ? word.replace(/[!@$]+$/, '').replace(/[013457@$!]/g, (c) => swaps[c]) : word))

/** "fuuuck" could be "fuck" or "fuuck". Try both. */
const readings = (s: string) => [plain(s).replace(/(.)\1{2,}/g, '$1'), plain(s).replace(/(.)\1{2,}/g, '$1$1')]

export function hasBadWord(text: string) {
  return readings(text).some((s) => {
    const words = s.split(/[^\p{L}]+/u).filter(Boolean)
    // "f u c k", "f.u.c.k"
    const spelled = s.replace(/(?<=\b\p{L})[^\p{L}]+(?=\p{L}\b)/gu, '').split(/[^\p{L}]+/u)
    // Two or three words in a row that only make one together.
    const joined = words.flatMap((_, i) => [words.slice(i, i + 2).join(''), words.slice(i, i + 3).join('')])
    return [...words, ...spelled].some((w) => whole.includes(w) || anywhere.some((bad) => w.includes(bad))) || joined.some((w) => phrases.includes(w))
  })
}

/** Names that sound like they're us. */
const ours = ['clo', 'cloapp', 'cloteam', 'closupport', 'admin', 'administrator', 'moderator', 'support']

/** A username has no spaces to hide behind, so any part of it counts. */
export function isBadName(name: string) {
  return readings(name).some((s) => {
    const letters = s.replace(/[^a-z]/g, '')
    return ours.includes(letters) || whole.includes(letters) || anywhere.some((bad) => letters.includes(bad)) || s.split(/[^a-z]+/).some((w) => whole.includes(w))
  })
}
