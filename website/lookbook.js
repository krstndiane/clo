const $ = selector => document.querySelector(selector)
const names = ['Blue Oxford', 'Striped knit', 'Red cardigan', 'Wide-leg jeans', 'Ivory trousers', 'Black skirt', 'Loafers', 'Sneakers', 'Mary Janes', 'White uniform blouse', 'Navy uniform skirt']
const kinds = ['top', 'bottom', 'shoes']
const valid = key => typeof key === 'string' && /^[012][345][678]$/.test(key)
const key = () => outfit.join('')
const picture = id => `<img class="piece" src="piece-${id}.webp" alt="" draggable="false">`
const figure = look => `<span class="fit">${[...look].map(picture).join('')}</span>`
const describe = ids => [...ids].map(id => names[id]).join(', ')
const reduce = matchMedia('(prefers-reduced-motion: reduce)')
const drawer = $('#saved')
let outfit = [0, 3, 6]
let kept = [false, true, false]
let saved = new Set()
let packed = new Set()
let persistent = true
try {
  const state = JSON.parse(localStorage.getItem('clo-demo') || '{}')
  if (Array.isArray(state.packed)) packed = new Set(state.packed)
  if (valid(state.look)) outfit = [...state.look].map(Number)
  if (Array.isArray(state.saved)) saved = new Set(state.saved.filter(valid))
  if (/^[01]{3}$/.test(state.keep)) kept = [...state.keep].map(v => v === '1')
} catch {
  persistent = false
}

function persist() {
  try {
    localStorage.setItem('clo-demo', JSON.stringify({packed: [...packed], look: key(), keep: kept.map(Number).join(''), saved: [...saved]}))
  } catch {
    persistent = false
  }
}

const plans = [
  ['Morning lecture', '037', 'Easy shoes for the walk across campus.'],
  ['Class presentation', '046', 'Tuck the shirt in and you’re set.'],
  ['Rain at 4 PM', '136', 'Closed shoes may help.'],
  ['After class', '258', 'Swap the jeans for a skirt.']
]

function update(message = '') {
  const look = key()
  updatePacking()
  persist()
  $('#save').setAttribute('aria-pressed', saved.has(look))
  $('#save span').textContent = saved.has(look) ? 'Saved' : 'Save look'
  $('#save').setAttribute('aria-label', (saved.has(look) ? 'Remove saved look, ' : 'Save look, ') + describe(outfit))
  $('#count').textContent = saved.size
  $('#status').textContent = message
  $('#names').textContent = describe(outfit)
  $('#note').textContent = plans.find(plan => plan[1] === look)?.[2] || 'Here is an idea for today.'
  $('#shuffle').disabled = kept.every(Boolean)
  for (const button of $('#plans').children) button.setAttribute('aria-pressed', button.dataset.plan === look)
  for (const button of $('#wall').children) {
    button.setAttribute('aria-pressed', button.dataset.wall === look)
    button.classList.toggle('loved', saved.has(button.dataset.wall))
  }
  rails.forEach((rail, i) => rail.label(i))
}

// Each rail repeats its three pieces, so it never runs out while you swipe.
const copies = 9
const near = (value, size) => ((value % size) + size * 1.5) % size - size / 2
const rails = kinds.map((kind, row) => {
  const el = document.createElement('div')
  el.className = 'rail ' + kind
  el.innerHTML = '<div class="track"></div><button class="keep"></button>'
  const track = el.firstElementChild
  const keep = el.lastElementChild
  const cards = Array.from({length: copies}, (_, n) => {
    const card = document.createElement('div')
    card.className = 'hung'
    card.innerHTML = (row < 2 ? '<svg class="hanger"><use href="#hook"/></svg>' : '') + picture(row * 3 + n % 3)
    track.append(card)
    return card
  })
  track.tabIndex = 0
  track.setAttribute('role', 'slider')
  track.setAttribute('aria-label', kind[0].toUpperCase() + kind.slice(1))
  track.setAttribute('aria-valuemin', 1)
  track.setAttribute('aria-valuemax', 3)
  let position = outfit[row] - row * 3
  let frame, drag

  function draw() {
    const slot = cards[0].offsetWidth
    cards.forEach((card, n) => {
      const offset = near(n - position, copies)
      const far = Math.min(1, Math.abs(offset))
      card.style.transform = `translateX(${offset * slot}px)`
      card.style.opacity = 1 - far * .58
    })
  }
  function choose(id, message) {
    outfit[row] = id
    update(message)
  }
  function glide(to, time) {
    cancelAnimationFrame(frame)
    const from = position
    const start = performance.now()
    const step = now => {
      const t = reduce.matches ? 1 : Math.min(1, (now - start) / time)
      position = to + (from - to) * (1 - t) ** 3
      draw()
      if (t < 1) frame = requestAnimationFrame(step)
      else position = ((to % copies) + copies) % copies
    }
    step(start)
  }
  const turn = by => {
    const to = Math.round(position) + by
    glide(to, 420)
    choose(row * 3 + ((to % 3) + 3) % 3)
  }

  track.onkeydown = event => {
    const by = {ArrowLeft: -1, ArrowDown: -1, ArrowRight: 1, ArrowUp: 1}[event.key]
    if (!by) return
    event.preventDefault()
    turn(by)
  }
  track.onpointerdown = event => {
    if (!event.isPrimary || event.button !== 0) return
    drag = {id: event.pointerId, x: event.clientX, from: position, last: event.clientX, time: event.timeStamp, speed: 0}
  }
  track.onpointermove = event => {
    if (drag?.id !== event.pointerId) return
    // The button was let go outside the rail.
    if (!event.buttons) { drag = null; return }
    const dx = event.clientX - drag.x
    if (!drag.active) {
      if (Math.abs(dx) < 6) return
      // Take over from wherever a spin has got to.
      cancelAnimationFrame(frame)
      drag.active = true
      drag.x = event.clientX
      drag.from = position
      track.setPointerCapture(event.pointerId)
      return
    }
    drag.speed = (event.clientX - drag.last) / Math.max(1, event.timeStamp - drag.time)
    drag.last = event.clientX
    drag.time = event.timeStamp
    position = drag.from - dx / cards[0].offsetWidth
    draw()
  }
  const settle = to => {
    glide(to, 420)
    choose(row * 3 + ((to % 3) + 3) % 3)
  }
  track.onpointerup = event => {
    if (drag?.id !== event.pointerId) return
    const {active, speed} = drag
    drag = null
    if (active) return settle(Math.round(position - Math.max(-1.4, Math.min(1.4, speed * 1.1))))
    const box = track.getBoundingClientRect()
    const by = Math.round((event.clientX - box.left - box.width / 2) / cards[0].offsetWidth)
    if (by) settle(Math.round(position) + by)
  }
  // Scrolling the page past the closet cancels the pointer. Only a real drag changes the piece.
  track.onpointercancel = event => {
    if (drag?.id !== event.pointerId) return
    if (drag.active) settle(Math.round(position))
    drag = null
  }
  keep.onclick = () => {
    kept[row] = !kept[row]
    update()
  }
  $('#closet').append(el)
  new ResizeObserver(draw).observe(el)
  return {
    // Spins forward through whole sets before landing, like flicking through hangers.
    spin(id, spins = 0) {
      const goal = id - row * 3
      const base = Math.round(position)
      glide(base + ((goal - base) % 3 + 3) % 3 + spins * 3, 500 + spins * 420)
    },
    label() {
      const name = names[outfit[row]]
      track.setAttribute('aria-valuenow', outfit[row] - row * 3 + 1)
      track.setAttribute('aria-valuetext', name)
      keep.textContent = kept[row] ? 'Kept' : 'Keep'
      keep.setAttribute('aria-pressed', kept[row])
      keep.setAttribute('aria-label', 'Keep ' + name)
    }
  }
})

function wear(look, spins = 0) {
  outfit = [...look].map(Number)
  rails.forEach((rail, i) => rail.spin(outfit[i], spins && spins + i))
}

for (const [title, look] of plans) {
  const button = document.createElement('button')
  button.dataset.plan = look
  button.textContent = title
  button.onclick = () => {
    kept = [false, false, false]
    wear(look, 1)
    update()
  }
  $('#plans').append(button)
}

$('#shuffle').onclick = () => {
  const before = key()
  let next
  do next = outfit.map((id, i) => kept[i] ? id : i * 3 + Math.floor(Math.random() * 3))
  while (next.join('') === before)
  outfit = next
  rails.forEach((rail, i) => { if (!kept[i]) rail.spin(outfit[i], 1 + i) })
  update()
}

$('#save').onclick = () => {
  const removing = saved.delete(key())
  if (!removing) saved.add(key())
  update(removing ? 'Look removed.' : persistent ? 'Saved in this browser.' : 'Saved for this visit only.')
}

function openCloset(look, anchor) {
  drawer.close()
  if (look) {
    kept = [0, 1, 2].map(i => i === anchor)
    wear(look)
    update()
  }
  $('#studio').focus({preventScroll: true})
  $('#plans').scrollIntoView({block: 'start', behavior: reduce.matches ? 'auto' : 'smooth'})
}

for (const top of [0, 1, 2]) for (const bottom of [3, 4, 5]) for (const shoes of [6, 7, 8]) {
  const look = `${top}${bottom}${shoes}`
  const button = document.createElement('button')
  button.dataset.wall = look
  button.setAttribute('aria-label', 'Open ' + describe(look) + ' in the closet')
  button.innerHTML = figure(look)
  button.onclick = () => openCloset(look)
  $('#wall').append(button)
}

const week = [
  ['Monday', '33°, sunny', '157', 'Light top for the heat.'],
  ['Tuesday', 'Rain at 4 PM', '036', 'Closed shoes may help.'],
  ['Wednesday', 'Campus rules', '246', 'Every piece is OK for campus.'],
  ['Thursday', '31°, cloudy', '148', 'Resting Monday’s sneakers.'],
  ['Friday', 'Uniform day', [9, 10, 8], 'Nothing to pick. Enjoy the easy morning.']
]
$('#days').innerHTML = week.map(([day, why, look, note]) => `<li><svg class="hanger" aria-hidden="true"><use href="#hook"/></svg>
  ${figure(look).replace('class="fit"', `class="fit" role="img" aria-label="${describe(look)}"`)}<div><h3>${day}</h3><b>${why}</b><p>${note}</p></div></li>`).join('')

// Headings rise and the week's clothes swing, once each, as they scroll into view.
if (!reduce.matches) {
  const seen = new IntersectionObserver(entries => {
    for (const {isIntersecting, target} of entries) {
      if (!isIntersecting) continue
      seen.unobserve(target)
      target.classList.add('seen')
    }
  }, {rootMargin: '0px 0px -10%'})
  for (const heading of document.querySelectorAll('.lead, #promise > div, #faq h2')) {
    heading.classList.add('rise')
    seen.observe(heading)
  }
  for (const day of $('#days').children) seen.observe(day)
}

for (const step of $('#steps').children) step.onclick = () => {
  for (const other of $('#steps').children) other.setAttribute('aria-expanded', other === step)
  ;[...$('#phone').children].forEach((shot, i) => shot.classList.toggle('on', i === +step.dataset.shot))
}

function updatePacking() {
  $('#packing').hidden = !saved.size
  $('#pack-link').hidden = !saved.size
  const items = [...new Set([...saved].join(''))].sort()
  packed = new Set(items.filter(id => packed.has(id)))
  const title = () => {
    const count = saved.size + (saved.size === 1 ? ' outfit' : ' outfits')
    $('#pack-title').textContent = count + ' · ' + packed.size + ' of ' + items.length + ' pieces packed'
  }
  title()
  $('#checklist').replaceChildren()
  for (const id of items) {
    const label = document.createElement('label')
    const input = document.createElement('input')
    input.type = 'checkbox'
    input.checked = packed.has(id)
    input.onchange = () => {
      if (input.checked) packed.add(id)
      else packed.delete(id)
      title()
      persist()
    }
    label.append(input, names[id])
    $('#checklist').append(label)
  }
}

function renderSaved() {
  $('#storage').textContent = !saved.size ? 'Save a look in the closet to find it here.' :
    persistent ? 'Saved in this browser. Select a look to edit it.' : 'Available for this visit only.'
  $('#collection').replaceChildren()
  for (const look of [...saved].reverse()) {
    const row = document.createElement('div')
    row.className = 'row'
    row.innerHTML = `<button class="open" aria-label="Open ${describe(look)}">${[...look].map(picture).join('')}</button>
      <button aria-label="Remove ${describe(look)}">Remove</button>`
    row.firstElementChild.onclick = () => openCloset(look)
    row.lastElementChild.onclick = () => {
      saved.delete(look)
      update()
      renderSaved()
      ;($('#collection button') || $('#return')).focus()
    }
    $('#collection').append(row)
  }
}

const describePlan = async () => {
  const plan = $('#plan :checked')
  $('#plan-note').textContent = plan.value
  // Fade only once the photo is ready to show.
  await $(`.closets [data-for="${plan.id}"]`)?.decode().catch(() => {})
  if (plan.checked) $('.aparador').dataset.plan = plan.id
}
$('#plan').onchange = describePlan
// Browsers can bring back an earlier pick.
addEventListener('pageshow', describePlan)

document.querySelectorAll('[data-look]').forEach(button => {
  button.onclick = () => openCloset(button.dataset.look, 1)
})
$('#return').onclick = () => openCloset()
for (const button of document.querySelectorAll('.saved')) button.onclick = () => {
  renderSaved()
  $('#packing details').open = button.id === 'pack-link'
  drawer.showModal()
  drawer.scrollTop = 0
}
update()

// The open section's link hangs from the rail. Same spring and pendulum as the app's tag bar.
{
  const nav = $('header nav')
  const links = [...nav.querySelectorAll('a')]
  const tag = nav.querySelector('.tag')
  const sections = links.map(link => $(link.hash))
  let current = -1, x = 0, v = 0, angle = 0, spin = 0, last = 0, moving = false
  const goal = () => links[current].offsetLeft + links[current].offsetWidth / 2
  const draw = () => { tag.style.transform = `translateX(${x}px) rotate(${angle}rad)` }
  function swing(now) {
    if (current < 0) { moving = false; return }
    const h = Math.min(1 / 30, (now - last) / 1000) / 8
    last = now
    for (let i = 0; i < 8; i++) {
      const push = 230 * (goal() - x) - 27 * v
      v += push * h
      x += v * h
      spin += (-150 * Math.sin(angle) - 6.5 * spin + push * .0105 * Math.cos(angle)) * h
      angle = Math.max(-.5, Math.min(.5, angle + spin * h))
    }
    if (Math.abs(goal() - x) < .1 && Math.abs(v) < 1 && Math.abs(angle) < .002 && Math.abs(spin) < .01) { x = goal(); v = angle = spin = 0; moving = false }
    draw()
    if (moving) requestAnimationFrame(swing)
  }
  const size = () => tag.style.setProperty('--w', links[current].offsetWidth + 'px')
  function refit() {
    hang()
    if (current < 0) return
    size()
    if (!moving) { x = goal(); draw() }
  }
  function hang() {
    let next = -1
    sections.forEach((section, i) => { if (section.getBoundingClientRect().top < innerHeight * .45) next = i })
    // Phones hide some links. No tag there rather than the wrong one.
    if (next >= 0 && !links[next].offsetWidth) next = -1
    if (next === current) return
    const fresh = current < 0
    if (current >= 0) links[current].removeAttribute('aria-current')
    current = next
    tag.classList.toggle('out', next >= 0)
    if (next < 0) return
    links[next].setAttribute('aria-current', 'true')
    tag.firstElementChild.textContent = links[next].textContent
    size()
    if (fresh || reduce.matches) { moving = false; x = goal(); v = angle = spin = 0; draw() }
    else if (!moving) { moving = true; last = performance.now(); requestAnimationFrame(swing) }
  }
  addEventListener('scroll', hang, {passive: true})
  addEventListener('resize', refit)
  document.fonts.ready.then(refit)
  hang()
}

// Browsers count a control under the sticky header as visible, so bring it out when tabbing back.
addEventListener('focusin', ({target}) => {
  if (target.closest('header, dialog, #studio:focus') || !target.matches(':focus-visible')) return
  const hidden = $('header').getBoundingClientRect().bottom + 6 - target.getBoundingClientRect().top
  if (hidden > 0) scrollBy(0, -hidden - 20)
})

const spread = $('.spread')
const strip = $('.triptych')
const cuts = strip.querySelectorAll('clipPath path')
let distance, start, width, height

// Unit coordinates let the same cuts fit the tall phone and wide desktop editions.
function shape(paths, t) {
  const fold = 1 - t
  const r = .49 * fold
  const u = 1 - r
  const edge = .32 + .18 * t
  const lip = 1 - edge
  const notch = .39 + .61 * t
  paths[0].setAttribute('d', `M1 ${edge} H${1-.35*fold} Q${notch} ${edge} ${notch} .5 Q${notch} ${lip} ${1-.35*fold} ${lip} H1 V${1-edge*fold} Q1 1 .5 1 Q0 1 0 ${u} V${r} Q0 0 .5 0 Q1 0 1 ${edge*fold}Z`)
  paths[1].setAttribute('d', `M0 0 H${1-.32*fold} L${1-.5*fold} ${.7*fold} H1 V1 H0Z`)
  const x = .5 - .105 * fold
  const y = .5 - .21 * fold
  paths[2].setAttribute('d', `M.5 0 Q1 0 1 ${r} V${u} Q1 1 .5 1 Q0 1 0 ${u} V${r} Q0 0 .5 0Z M.5 ${y} Q${1-x} ${y} ${1-x} .5 Q${1-x} ${1-y} .5 ${1-y} Q${x} ${1-y} ${x} .5 Q${x} ${y} .5 ${y}Z`)
}

function cover(progress) {
  const t = progress * progress * (3 - 2 * progress)
  shape(cuts, t)
  const fold = 1 - t
  const gap = 1 + 7 * fold
  const panel = Math.min((width - gap * 2) / 3, height * .68)
  const open = Math.min(panel, (height - 50) / 2)
  const w = panel * fold + open * t
  // Taller letters on phones, where there is more room below.
  const tall = width < 700 ? 4 : 2.95
  const h = Math.min(height, w * tall * fold + open * 2 * t)
  const stagger = Math.max(0, height - h - 52) * .34 * t
  strip.style.setProperty('--step', stagger + 'px')
  strip.style.setProperty('--panel', w + 'px')
  strip.style.setProperty('--lift', -22 * t + 'px')
  strip.style.setProperty('--photo', Math.max(w, h / 2) + 'px')
  strip.style.setProperty('--cut', h + 'px')
  strip.style.gap = gap + 'px'
  strip.style.setProperty('--reveal', Math.max(0, 5 * t - 4))
  spread.classList.toggle('labelled', t > .95)
}

let previous
function draw() {
  const progress = distance ? Math.max(0, Math.min(1, (scrollY - start) / distance)) : 0
  if (progress === previous) return
  previous = progress
  cover(reduce.matches ? Number(progress > .5) : progress)
}

function measure() {
  const section = $('#looks')
  start = section.offsetTop - parseFloat(getComputedStyle(spread).top)
  distance = section.offsetHeight - spread.offsetHeight
  width = strip.clientWidth
  height = strip.clientHeight
  previous = undefined
  draw()
}

new ResizeObserver(measure).observe(strip)
window.addEventListener('resize', measure)
const endmark = $('.endmark')
const letters = endmark.querySelector('svg')
let lastFold

function closeLookbook() {
  const {top, height} = endmark.getBoundingClientRect()
  const visible = (innerHeight - top) / Math.min(height, innerHeight)
  const progress = reduce.matches ? 1 : Math.min(1, Math.max(0, (visible - .1) / .86))
  if (lastFold === progress) return
  lastFold = progress
  const t = progress * progress * (3 - 2 * progress)
  letters.style.strokeWidth = 12 + 20 * t
  letters.style.transform = 'scaleX(' + (.94 + .06 * t) + ')'
}

window.addEventListener('scroll', () => {
  closeLookbook()
  if (distance) draw()
}, {passive: true})
new ResizeObserver(closeLookbook).observe(document.body)
window.addEventListener('resize', closeLookbook)
reduce.addEventListener('change', closeLookbook)
closeLookbook()
reduce.addEventListener('change', measure)
measure()
