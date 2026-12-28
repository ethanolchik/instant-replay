// A small copy of the app's replay view. Everything on it follows from one number: the time.
const LENGTH = 12
const BROKE = 5.4
const EVENTS = [
  [0.6, 'page', 'Open /basket'],
  [0.7, 'log', 'basket loaded {items: 3}'],
  [2.6, 'click', 'Click “+”'],
  [BROKE, 'click', 'Click “Place order”'],
  [5.42, 'request', 'POST /api/checkout 500', true],
  [5.43, 'error', 'no such column: total', true],
  [5.45, 'error', "Cannot read properties of undefined (reading 'id')", true],
]
const $ = id => document.getElementById(id)
const clock = t => `00:${t.toFixed(1).padStart(4, '0')}`
const still = matchMedia('(prefers-reduced-motion: reduce)').matches

const rows = EVENTS.map(([at, kind, text, bad]) => {
  const item = document.createElement('li')
  item.innerHTML = `<button type="button" class="${kind}${bad ? ' bad' : ''}"><time>${clock(at)}</time><i><svg><use href="#i-${kind}"/></svg></i><span></span></button>`
  const button = item.firstChild
  button.lastChild.textContent = text
  button.onclick = () => { stop(); show(at + 0.01) }
  $('events').append(item)
  const mark = document.createElement('i')
  mark.className = `${kind}${bad ? ' bad' : ''}`
  mark.style.left = `${at / LENGTH * 100}%`
  $('marks').append(mark)
  return button
})
for (let i = 0; i < 12; i++) $('film').append(Object.assign(document.createElement('div'), { className: i > 5 ? 'after' : '' }))
for (let i = 0; i < 16; i++) $('reel').append(document.createElement('div'))

let time = 0, frame = 0

function show(t) {
  time = Math.min(LENGTH, Math.max(0, t))
  const added = time >= 2.6, placed = time >= BROKE
  $('count').textContent = added ? 4 : 3
  $('qty').textContent = added ? 2 : 1
  $('total').textContent = added ? '68.50' : '46.50'
  $('plus').classList.toggle('on', added && time < 2.9)
  $('order').classList.toggle('on', placed)
  $('note').textContent = placed ? 'Placing order…' : '\u00a0'
  $('demo').classList.toggle('broken', placed)
  const current = EVENTS.findLastIndex(([at]) => at <= time)
  rows.forEach((row, i) => {
    row.classList.toggle('later', i > current)
    row.classList.toggle('now', i === current)
  })
  $('head').style.left = `${time / LENGTH * 100}%`
  $('scrub').value = time
  $('scrub').setAttribute('aria-valuetext', `${time.toFixed(1)} seconds${current < 0 ? '' : `, ${EVENTS[current][2]}`}`)
  $('clock').textContent = clock(time)
  sky.targetTime = time
  sky.targetBroken = placed ? 1 : 0
  sky.redraw?.()
}

function stop() {
  cancelAnimationFrame(frame)
  $('play').classList.remove('playing')
  $('play').ariaLabel = 'Play'
}

function play(until = LENGTH) {
  stop()
  $('play').classList.add('playing')
  $('play').ariaLabel = 'Pause'
  let last
  const step = now => {
    show(time + (last ? Math.min(0.25, (now - last) / 1000) : 0))
    last = now
    if (time < until) frame = requestAnimationFrame(step)
    else stop()
  }
  frame = requestAnimationFrame(step)
}

$('scrub').oninput = event => { stop(); $('demo').classList.add('touched'); show(+event.target.value) }
$('play').onclick = () => {
  if ($('play').classList.contains('playing')) return stop()
  if (time >= LENGTH) show(0)
  play()
}

for (const box of document.querySelectorAll('.install')) {
  const code = box.querySelector('code'), button = box.querySelector('button')
  button.onclick = async () => {
    try {
      await navigator.clipboard.writeText(code.textContent)
      button.textContent = 'Copied'
    } catch {
      getSelection().selectAllChildren(code)
      button.textContent = 'Press ⌘C'
    }
    setTimeout(() => { button.textContent = 'Copy' }, 1600)
  }
}

function whenSeen(element, threshold, run) {
  const seen = new IntersectionObserver(([entry]) => {
    if (!entry.isIntersecting) return
    seen.disconnect()
    run()
  }, { threshold })
  seen.observe(element)
}
if (still) show(7)
else {
  show(1.6)
  // Play past the crash once, when the timeline is first in view.
  whenSeen($('scrub'), 1, () => { if (time === 1.6) play(7) })
  $('terminal').classList.add('waiting')
  whenSeen($('terminal'), 0.4, () => $('terminal').classList.remove('waiting'))
}
