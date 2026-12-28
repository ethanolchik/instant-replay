// A small copy of the app's replay view. Everything on it follows from one number: the time.
const LENGTH = 12
const EVENTS = [
  [0.6, 'page', 'Open /basket'],
  [0.7, 'console log', 'basket loaded {items: 3}'],
  [2.6, 'action', 'Click “+”'],
  [5.4, 'action', 'Click “Place order”'],
  [5.42, 'error log', 'POST /api/checkout 500'],
  [5.43, 'error log', 'sqlite3.OperationalError: no such column: total'],
  [5.45, 'error log', "Uncaught TypeError: Cannot read properties of undefined (reading 'id')"],
]
const $ = id => document.getElementById(id)
const clock = t => `00:${t.toFixed(1).padStart(4, '0')}`
const make = (tag, className, text) => Object.assign(document.createElement(tag), { className, textContent: text ?? '' })

let time = 5.5
let frame = 0

const rows = EVENTS.map(([at, kind, text]) => {
  const button = make('button', kind)
  button.type = 'button'
  button.append(make('time', '', clock(at)), make('i'), make('span', '', text))
  button.onclick = () => { stop(); show(at + 0.01) }
  const item = document.createElement('li')
  item.append(button)
  $('events').append(item)
  const mark = make('i', kind)
  if (kind.startsWith('error')) mark.style.setProperty('--c', 'var(--dot)')
  mark.style.left = `${at / LENGTH * 100}%`
  $('marks').append(mark)
  return button
})
for (let i = 0; i < 12; i++) {
  const cell = document.createElement('div')
  if (i >= 5) cell.style.setProperty('--b', '#a9a297')
  $('film').append(cell)
}

function show(t) {
  time = Math.min(LENGTH, Math.max(0, t))
  const added = time >= 2.6, placed = time >= 5.4
  $('count').textContent = added ? 4 : 3
  $('qty').textContent = added ? 2 : 1
  $('total').textContent = added ? '68.50' : '46.50'
  $('plus').classList.toggle('on', added && time < 2.9)
  $('order').classList.toggle('on', placed)
  $('note').textContent = placed ? 'Placing order…' : '\u00a0'
  const current = EVENTS.findLastIndex(([at]) => at <= time)
  rows.forEach((row, i) => {
    row.classList.toggle('later', i > current)
    row.classList.toggle('now', i === current)
  })
  $('head').style.left = `${time / LENGTH * 100}%`
  $('scrub').value = time
  $('scrub').setAttribute('aria-valuetext', `${time.toFixed(1)} seconds${current < 0 ? '' : `, ${EVENTS[current][2]}`}`)
  $('clock').textContent = clock(time)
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
    show(time + (last ? (now - last) / 1000 : 0))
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
$('copy').onclick = async () => {
  try {
    await navigator.clipboard.writeText(document.querySelector('.install code').textContent)
    $('copy').textContent = 'Copied'
  } catch {
    getSelection().selectAllChildren(document.querySelector('.install code'))
    $('copy').textContent = 'Press ⌘C'
  }
  setTimeout(() => { $('copy').textContent = 'Copy' }, 1600)
}

show(5.5)
// Play up to the crash once, when the timeline is first in view.
if (!matchMedia('(prefers-reduced-motion: reduce)').matches) {
  show(1.6)
  const seen = new IntersectionObserver(([entry]) => {
    if (!entry.isIntersecting) return
    seen.disconnect()
    if (time === 1.6) play(5.5)
  }, { threshold: 1 })
  seen.observe($('scrub'))
}
