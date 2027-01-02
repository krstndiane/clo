const $ = selector => document.querySelector(selector)
const closet = {
  top: ['Cream linen shirt', 'White ribbed tee', 'Sand overshirt', 'Sage rain jacket', 'Beige cardigan', 'Brown knit polo', 'Black mock neck', 'Striped knit'],
  bottom: ['Washed jeans', 'Grey cargo shorts', 'Black midi skirt'],
  shoes: ['Canvas sneakers', 'Brown loafers', 'Black Mary Janes']
}
const kinds = Object.keys(closet)
// A look is one digit per kind: top, bottom, shoes.
const valid = look => typeof look === 'string' && /^[0-7][0-2][0-2]$/.test(look)
const pieces = look => [...look].map((n, row) => kinds[row] + '-' + n)
const nameOf = id => { const [kind, n] = id.split('-'); return closet[kind][n] }
const picture = id => `<img class="piece" src="${id}.webp" alt="" draggable="false">`
const describe = look => pieces(look).map(nameOf).join(', ')
const key = () => outfit.join('')
const reduce = matchMedia('(prefers-reduced-motion: reduce)')
const drawer = $('#saved')
let outfit = [0, 0, 0]
let kept = [false, true, false]
let saved = new Set()
let packed = new Set()
let persistent = true
try {
  const state = JSON.parse(localStorage.getItem('clo-closet') || '{}')
  if (Array.isArray(state.packed)) packed = new Set(state.packed)
  if (valid(state.look)) outfit = [...state.look].map(Number)
  if (Array.isArray(state.saved)) saved = new Set(state.saved.filter(valid))
  if (/^[01]{3}$/.test(state.keep)) kept = [...state.keep].map(v => v === '1')
} catch {
  persistent = false
}

function persist() {
  try {
    localStorage.setItem('clo-closet', JSON.stringify({packed: [...packed], look: key(), keep: kept.map(Number).join(''), saved: [...saved]}))
  } catch {
    persistent = false
  }
}

function update(message = '') {
  const look = key()
  updatePacking()
  persist()
  $('#save').setAttribute('aria-pressed', saved.has(look))
  $('#save span').textContent = saved.has(look) ? 'Saved' : 'Save look'
  $('#save').setAttribute('aria-label', (saved.has(look) ? 'Remove saved look, ' : 'Save look, ') + describe(look))
  $('#count').textContent = saved.size
  $('#status').textContent = message
  $('#names').textContent = describe(look)
  $('#shuffle').disabled = kept.every(Boolean)
  ;[...$('#tops').children].forEach((button, n) => button.setAttribute('aria-pressed', n === outfit[0]))
  rails.forEach(rail => rail.label())
}

// Each rail loops, so it never runs out while you swipe.
const near = (value, size) => ((value % size) + size * 1.5) % size - size / 2
const rails = kinds.map((kind, row) => {
  const count = closet[kind].length
  const el = document.createElement('div')
  el.className = 'rail ' + kind
  el.innerHTML = '<div class="track"></div><button class="keep"></button>'
  const [track, keep] = el.children
  const cards = closet[kind].map((_, n) => {
    const card = document.createElement('div')
    card.className = 'hung'
    card.innerHTML = (row ? '' : '<svg class="hanger"><use href="#hook"/></svg>') + picture(kind + '-' + n)
    track.append(card)
    return card
  })
  track.tabIndex = 0
  track.setAttribute('role', 'slider')
  track.setAttribute('aria-label', kind[0].toUpperCase() + kind.slice(1))
  track.setAttribute('aria-valuemin', 1)
  track.setAttribute('aria-valuemax', count)
  let position = outfit[row]
  // Where a glide will end, so quick presses add up.
  let goal = position
  let frame, drag

  function draw() {
    const width = track.clientWidth
    cards.forEach((card, n) => {
      const offset = near(n - position, count)
      const far = Math.abs(offset)
      card.style.transform = `translateX(${offset * width * .62}px)`
      card.style.opacity = Math.max(0, 1 - far * 1.25)
      card.style.visibility = far < .8 ? 'visible' : 'hidden'
    })
  }
  function glide(to, time) {
    cancelAnimationFrame(frame)
    goal = to
    const from = position
    const start = performance.now()
    const step = now => {
      const t = reduce.matches ? 1 : Math.min(1, Math.max(0, now - start) / time)
      position = to + (from - to) * (1 - t) ** 3
      draw()
      if (t < 1) frame = requestAnimationFrame(step)
      else position = goal = ((to % count) + count) % count
    }
    step(start)
  }
  const settle = to => {
    glide(to, 420)
    outfit[row] = ((to % count) + count) % count
    update()
  }

  track.onkeydown = event => {
    const by = {ArrowLeft: -1, ArrowDown: -1, ArrowRight: 1, ArrowUp: 1}[event.key]
    if (!by) return
    event.preventDefault()
    settle(goal + by)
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
    position = drag.from - dx / (track.clientWidth * .62)
    draw()
  }
  track.onpointerup = event => {
    if (drag?.id !== event.pointerId) return
    const {active, speed} = drag
    drag = null
    if (active) return settle(Math.round(position - Math.max(-.6, Math.min(.6, speed))))
    // A tap on either side steps that way.
    const box = track.getBoundingClientRect()
    settle(goal + (event.clientX < box.left + box.width / 2 ? -1 : 1))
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
  $('#rails').append(el)
  new ResizeObserver(draw).observe(el)
  return {
    spin(n, time = 500) {
      glide(goal + near(n - goal, count), time)
    },
    label() {
      const name = closet[kind][outfit[row]]
      track.setAttribute('aria-valuenow', outfit[row] + 1)
      track.setAttribute('aria-valuetext', name)
      keep.textContent = kept[row] ? 'Kept' : 'Keep'
      keep.setAttribute('aria-pressed', kept[row])
      keep.setAttribute('aria-label', 'Keep ' + name)
    }
  }
})

closet.top.forEach((name, n) => {
  const button = document.createElement('button')
  button.setAttribute('aria-label', name)
  button.innerHTML = picture('top-' + n)
  button.onclick = () => {
    outfit[0] = n
    rails[0].spin(n)
    update()
  }
  $('#tops').append(button)
})

$('#shuffle').onclick = () => {
  const before = key()
  do outfit = outfit.map((n, row) => kept[row] ? n : Math.floor(Math.random() * closet[kinds[row]].length))
  while (key() === before)
  rails.forEach((rail, row) => { if (!kept[row]) rail.spin(outfit[row], 600 + row * 150) })
  update()
}

$('#save').onclick = () => {
  const removing = saved.delete(key())
  if (!removing) saved.add(key())
  update(removing ? 'Look removed.' : persistent ? 'Saved in this browser.' : 'Saved for this visit only.')
}

function openCloset(look) {
  drawer.close()
  if (look) {
    outfit = [...look].map(Number)
    kept = [false, false, false]
    rails.forEach((rail, row) => rail.spin(outfit[row]))
    update()
  }
  $('#closet').focus({preventScroll: true})
  $('#closet').scrollIntoView({behavior: reduce.matches ? 'auto' : 'smooth'})
}

function updatePacking() {
  $('#packing').hidden = !saved.size
  const items = [...new Set([...saved].flatMap(pieces))].sort((a, b) => kinds.indexOf(a.split('-')[0]) - kinds.indexOf(b.split('-')[0]))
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
    label.append(input, nameOf(id))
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
    row.innerHTML = `<button class="open" aria-label="Open ${describe(look)}">${pieces(look).map(picture).join('')}</button>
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

$('#return').onclick = () => openCloset()
$('#open-saved').onclick = () => {
  renderSaved()
  drawer.showModal()
  drawer.scrollTop = 0
}
update()
