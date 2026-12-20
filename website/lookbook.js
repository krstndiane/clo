const $ = selector => document.querySelector(selector)
const names = ['Blue Oxford', 'Striped knit', 'Red cardigan', 'Wide-leg jeans', 'Ivory trousers', 'Black skirt', 'Loafers', 'Sneakers', 'Mary Janes']
const valid = key => typeof key === 'string' && /^[012][345][678]$/.test(key)
const key = () => outfit.join('')
const picture = id => '<span class="piece" data-id="' + id + '"></span>'
const describe = ids => [...ids].map(id => names[id]).join(', ')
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

function update(message = '') {
  updateDial()
  updatePacking()
  persist()
  placeCards()
  $('#save').setAttribute('aria-pressed', saved.has(key()))
  $('#save span').textContent = saved.has(key()) ? 'Saved' : 'Save look'
  $('#count').textContent = saved.size
  $('#status').textContent = message
  $('#save').setAttribute('aria-label', 'Save ' + describe(outfit))
}

$('#save').onclick = () => {
  const removing = saved.delete(key())
  if (!removing) saved.add(key())
  update()
  $('#status').textContent = removing ? 'Look removed.' : persistent ? 'Saved in this browser.' : 'Saved for this visit only.'
}

function openCloset(look, anchor = 1) {
  drawer.close()
  setView(false)
  if (look) {
    outfit = [...look].map(Number)
    kept = outfit.map((_, i) => i === anchor)
    turnTo(outfit[anchor])
    update(describe(outfit))
  }
  $('#studio').focus({preventScroll: true})
  $('.stage').scrollIntoView({block: 'center'})
}

function choosePiece(id) {
  const category = Math.floor(id / 3)
  outfit[category] = id
  kept[category] = true
  turnTo(id)
  update()
}

const plans = [
  ['Morning lecture', '037', 'Wide-leg jeans and sneakers for the walk across campus.'],
  ['Class presentation', '046', 'Tuck the shirt into ivory trousers and add loafers.'],
  ['After class', '058', 'Roll up the sleeves and pair a black skirt with Mary Janes.']
]
for (const [title, look, note] of plans) {
  const button = document.createElement('button')
  button.innerHTML = `<span class="pair">${picture(look[1])}${picture(look[2])}</span>
    <span><strong>${title}</strong>${note}</span><svg aria-hidden="true"><use href="#arrow"/></svg>`
  button.setAttribute('aria-label', 'Try ' + title + ' with ' + describe(look))
  button.onclick = () => openCloset(look, 0)
  $('#plans').append(button)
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

document.querySelectorAll('[data-look]').forEach(button => {
  button.onclick = () => openCloset(button.dataset.look)
})
$('#return').onclick = () => openCloset()
for (const button of document.querySelectorAll('.saved')) button.onclick = () => {
  renderSaved()
  $('#packing details').open = button.id === 'pack-link'
  drawer.showModal()
  drawer.scrollTop = 0
}

const reduce = matchMedia('(prefers-reduced-motion: reduce)')
const rail = $('#rail')
const count = names.length
const wrap = value => ((value % count) + count) % count
let target = outfit[Math.max(0, kept.indexOf(true))]
let position = target
let drag, frame
let browsing = true
let spiral = 0
const layouts = [
  [24, 31, 49, -9],
  [73, 45, 65, 7],
  [32, 79, 34, -16]
]

const cards = names.map((name, id) => {
  const card = document.createElement('button')
  card.innerHTML = picture(id)
  card.onclick = () => {
    if (browsing) {
      choosePiece(id)
      setView(false)
    } else {
      turnTo(id)
      setView(true)
    }
  }
  rail.append(card)
  return card
})

function updateDial() {
  const id = wrap(target)
  const i = Math.floor(id / 3)
  $('#choose span').textContent = names[id]
  $('#choose small').textContent = kept[i] && outfit[i] === id ? 'Release piece' : 'Keep in outfit'
  cards.forEach((card, n) => {
    const category = Math.floor(n / 3)
    const worn = outfit[category] === n
    card.setAttribute('aria-current', String(browsing && n === id))
    card.inert = !browsing && !worn
    card.tabIndex = browsing ? (n === id ? 0 : -1) : (worn ? 0 : -1)
    card.setAttribute('aria-label', (browsing ? 'Keep ' : 'Browse from ') + names[n])
  })
}

function setView(next) {
  if (next === browsing) return
  browsing = next
  cancelAnimationFrame(frame)
  position = target
  $('#browse').setAttribute('aria-pressed', browsing)
  $('#flat').setAttribute('aria-pressed', !browsing)
  $('.dial').hidden = !browsing
  $('.save-action').hidden = browsing
  rail.classList.toggle('browsing', browsing)
  updateDial()
  scrollRail()
  placeCards()
  if (!next && rail.contains(document.activeElement)) $('#flat').focus({preventScroll: true})
}

$('#browse').onclick = () => setView(true)
$('#flat').onclick = () => setView(false)

function placeCards() {
  const w = rail.clientWidth
  const h = rail.clientHeight
  cards.forEach((card, id) => {
    const category = Math.floor(id / 3)
    const worn = outfit[category] === id
    const [left, top, size, tilt] = layouts[category]
    const angle = (id - position) * 2 * Math.PI / count + spiral * Math.PI * 1.5
    const depth = (1 + Math.cos(angle)) / 2
    const radius = 1 - Math.abs(spiral) * .65
    const x = Math.sin(angle) * w * .39 * radius
    const y = ((depth - .5) * h * .61 + Math.sin(angle) * h * .035) * radius
    const turn = Math.sin(angle) * 58
    const ring = browsing || !worn
    card.style.transform = ring
      ? `translate(-50%, -50%) translate(${x}px,${y}px) scale(${(.54 + depth ** 1.7 * .46) * radius}) rotateY(${turn}deg)`
      : `translate(-50%, -50%) translate(${(left-50)*w/100}px,${(top-50)*h/100}px) rotate(${tilt}deg) scale(${(id===5 ? 49 : size)/30})`
    card.style.opacity = browsing || worn ? 1 : 0
    card.style.zIndex = ring ? Math.round(depth * 100) : 101
  })
}

function turnTo(id) {
  target += wrap(id - target + 4) - 4
  updateDial()
  if (!browsing) { position = target; return }
  cancelAnimationFrame(frame)
  const from = position
  const start = performance.now()
  function settle(now) {
    const t = reduce.matches ? 1 : Math.min(1, (now - start) / 550)
    position = target + (from - target) * (1 - t) ** 4
    placeCards()
    if (t < 1) frame = requestAnimationFrame(settle)
  }
  frame = requestAnimationFrame(settle)
}

$('#prev').onclick = () => turnTo(target - 1)
$('#next').onclick = () => turnTo(target + 1)
$('#choose').onclick = () => {
  const id = wrap(target)
  const category = Math.floor(id / 3)
  if (outfit[category] !== id || !kept[category]) return choosePiece(id)
  kept[category] = false
  update()
}
rail.onkeydown = event => {
  if (!browsing || !['ArrowLeft', 'ArrowRight'].includes(event.key)) return
  event.preventDefault()
  turnTo(target + (event.key === 'ArrowLeft' ? -1 : 1))
  cards[wrap(target)].focus({preventScroll: true})
}
rail.onpointerdown = event => {
  if (!browsing || !event.isPrimary || event.button !== 0) return
  drag = {id: event.pointerId, x: event.clientX, from: position}
}
rail.onpointermove = event => {
  if (drag?.id !== event.pointerId) return
  const dx = event.clientX - drag.x
  if (!drag.active && Math.abs(dx) < 7) return
  drag.active = true
  rail.setPointerCapture(event.pointerId)
  cancelAnimationFrame(frame)
  position = drag.from - dx / (rail.clientWidth * .26)
  target = Math.round(position)
  updateDial()
  placeCards()
}
rail.onpointerup = rail.onpointercancel = event => {
  if (drag?.id !== event.pointerId) return
  if (drag.active) turnTo(target)
  drag = null
}

const phones = $('.phones')
phones.scrollLeft = (phones.scrollWidth - phones.clientWidth) / 2

const studio = $('#studio')

function scrollRail() {
  const bounds = studio.getBoundingClientRect()
  const offset = innerHeight / 2 - bounds.top - bounds.height / 2
  const rest = Math.max(0, (innerHeight - bounds.height) / 2) + innerHeight * .1
  const fraction = Math.sign(offset) * Math.min(1, Math.max(0, Math.abs(offset) - rest) / (bounds.height * .54))
  const next = reduce.matches || !browsing ? 0 : fraction * Math.sqrt(Math.abs(fraction))
  if (next === spiral) return
  spiral = next
  placeCards()
}

new ResizeObserver(() => {
  scrollRail()
  placeCards()
}).observe(rail)
window.addEventListener('scroll', scrollRail, {passive: true})
reduce.addEventListener('change', scrollRail)
update()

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
  const h = Math.min(height, w * 2.95 * fold + open * 2 * t)
  const stagger = Math.max(0, height - h - 52) * .34 * t
  strip.style.setProperty('--step', stagger + 'px')
  strip.style.setProperty('--panel', w + 'px')
  strip.style.setProperty('--lift', -22 * t + 'px')
  strip.style.setProperty('--photo', Math.max(w, h / 2) + 'px')
  strip.style.setProperty('--cut', h + 'px')
  strip.style.gap = gap + 'px'
  strip.style.setProperty('--reveal', Math.max(0, 5 * t - 4))
  strip.classList.toggle('labelled', t > .95)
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
  start = section.offsetTop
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
