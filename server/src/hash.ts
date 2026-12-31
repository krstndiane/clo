import { createHash } from 'node:crypto'

/** Where "name+anything" is the same mailbox. */
const plusAliases = ['gmail.com', 'outlook.com', 'hotmail.com', 'live.com', 'icloud.com', 'me.com', 'proton.me', 'protonmail.com', 'fastmail.com']

/** One hash for every spelling of the same mailbox, so a ban covers them all. */
export function addressHash(email: string) {
  let [name, domain] = email.toLowerCase().split('@')
  if (domain === 'googlemail.com') domain = 'gmail.com'
  if (plusAliases.includes(domain)) name = name.split('+')[0]
  if (domain === 'gmail.com') name = name.replaceAll('.', '')
  return createHash('sha256').update(`${name}@${domain}`).digest('hex')
}
