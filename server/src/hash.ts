import { createHash } from 'node:crypto'

/** Gmail ignores dots and anything after a plus, so a ban does too. */
export function addressHash(email: string) {
  let [name, domain] = email.toLowerCase().split('@')
  name = name.split('+')[0]
  if (domain === 'googlemail.com') domain = 'gmail.com'
  if (domain === 'gmail.com') name = name.replaceAll('.', '')
  return createHash('sha256').update(`${name}@${domain}`).digest('hex')
}
