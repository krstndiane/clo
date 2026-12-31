// How much of Neon's free month is used. When data out reaches 5 GB, everything stops until the next month.
// neon api /projects/<id> | npm run -s usage
let text = ''
for await (const chunk of process.stdin) text += chunk
const { project: p } = JSON.parse(text)
const share = (used, limit, unit) => `${used.toFixed(1)} of ${limit} ${unit} (${Math.round((used / limit) * 100)}%)`
const out = p.data_transfer_bytes / 1e9
console.log('Data out      ', share(out, 5, 'GB'))
console.log('Database hours', share(p.compute_time_seconds / 3600, 100, 'hours'))
console.log('Month ends    ', p.consumption_period_end.slice(0, 10))
if (out > 2.5) { console.log('\nOver half of the data is gone. See step 8 of docs/neon-build-brief.md.'); process.exitCode = 1 }
