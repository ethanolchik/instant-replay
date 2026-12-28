// Star trails around a point, like a long photo of the night sky. The replay's time sets how long
// they are, so rewinding the replay rewinds the sky. They turn red once the bug has happened.
const sky = { time: 1.6, broken: 0, targetTime: 1.6, targetBroken: 0 }

const FRAGMENT = `
precision highp float;
uniform vec2 size, pole, hole;
uniform float scale, turn, trail, broken, fade;
float hash(float n) { return fract(sin(n * 127.1) * 43758.5453); }
void main() {
  vec2 at = vec2(gl_FragCoord.x, size.y * scale - gl_FragCoord.y) / scale;
  float down = at.y / size.y;
  vec3 color = mix(vec3(.020, .035, .085), vec3(.075, .215, .340), smoothstep(.0, .60, down));
  color = mix(color, vec3(.300, .050, .075), broken * .8 * smoothstep(.0, .60, down));
  vec2 p = at - pole;
  float r = length(p), angle = atan(p.y, p.x);
  vec2 q = p / hole;
  float clear = mix(.05, 1., smoothstep(.72, 1.15, length(q)));
  vec3 light = vec3(0.);
  for (float k = -1.; k <= 1.; k++) {
    float id = floor(r / 5.) + k;
    float h = hash(id + 3.);
    float d = abs(r - (id + .15 + .7 * h) * 5.);
    float width = mix(.5, 1.1, hash(id + 71.));
    float line = exp(-d * d / (width * width));
    for (float j = 0.; j < 4.; j++) {
      float s = hash(id * 4. + j + 11.);
      float bright = pow(hash(id * 9. + j + 5.), 2.6);
      float len = trail * mix(.45, 1.3, hash(id + j * 31.));
      float along = mod(angle - s * 6.28318 - turn, 6.28318);
      float body = step(along, len) * pow(along / len, 1.4);
      float gap = (along - len) * r;
      float star = exp(-(gap * gap + d * d) / 2.6);
      float tint = hash(id * 2. + j * 7.);
      vec3 hue = tint > .86 ? vec3(1., .28, .30) : mix(vec3(.62, .80, 1.), vec3(1., .95, .88), tint);
      hue = mix(hue, vec3(1., .30, .30), broken * .8);
      light += hue * bright * (line * body * .95 + star * 1.1);
    }
  }
  color += light * clear * smoothstep(1., .7, down);
  color = mix(color, vec3(.0275, .0392, .0667), smoothstep(fade, 1., down));
  color += (hash(dot(gl_FragCoord.xy, vec2(.0131, .0717))) - .5) / 200.;
  gl_FragColor = vec4(color, 1.);
}`

function drawSky(canvas, around, holeSize, fade, follows) {
  const gl = canvas.getContext('webgl', { antialias: false, alpha: false })
  if (!gl) return canvas.remove()
  const program = gl.createProgram()
  for (const [type, source] of [[gl.VERTEX_SHADER, 'attribute vec2 a; void main() { gl_Position = vec4(a, 0., 1.); }'], [gl.FRAGMENT_SHADER, FRAGMENT]]) {
    const shader = gl.createShader(type)
    gl.shaderSource(shader, source)
    gl.compileShader(shader)
    gl.attachShader(program, shader)
  }
  gl.linkProgram(program)
  if (!gl.getProgramParameter(program, gl.LINK_STATUS)) return canvas.remove()
  gl.useProgram(program)
  gl.bindBuffer(gl.ARRAY_BUFFER, gl.createBuffer())
  gl.bufferData(gl.ARRAY_BUFFER, new Float32Array([-1, -1, 3, -1, -1, 3]), gl.STATIC_DRAW)
  gl.enableVertexAttribArray(0)
  gl.bindAttribLocation(program, 0, 'a')
  gl.vertexAttribPointer(gl.getAttribLocation(program, 'a'), 2, gl.FLOAT, false, 0, 0)
  const at = name => gl.getUniformLocation(program, name)
  const [turn, trail, broken] = ['turn', 'trail', 'broken'].map(at)

  function measure() {
    const box = canvas.getBoundingClientRect(), text = around.getBoundingClientRect()
    const scale = Math.min(devicePixelRatio, 1.5)
    canvas.width = box.width * scale
    canvas.height = box.height * scale
    gl.viewport(0, 0, canvas.width, canvas.height)
    gl.uniform2f(at('size'), canvas.width / scale, canvas.height / scale)
    gl.uniform2f(at('pole'), text.left + text.width / 2 - box.left, text.top + text.height / 2 - box.top)
    gl.uniform2f(at('hole'), ...holeSize(text))
    gl.uniform1f(at('scale'), scale)
    gl.uniform1f(at('fade'), fade)
  }

  const still = matchMedia('(prefers-reduced-motion: reduce)')
  let visible = false, frame = 0
  function draw(now) {
    frame = 0
    const ease = still.matches ? 1 : 0.12
    if (follows) {
      sky.time += (sky.targetTime - sky.time) * ease
      sky.broken += (sky.targetBroken - sky.broken) * ease
    }
    const opening = still.matches ? 1 : 1 - Math.pow(1 - Math.min(1, now / 2200), 3)
    const time = follows ? sky.time : 6
    gl.uniform1f(turn, time * 0.045 + (still.matches ? 0 : now / 90000))
    gl.uniform1f(trail, opening * (0.16 + time * 0.1))
    gl.uniform1f(broken, follows ? sky.broken : 0)
    gl.drawArrays(gl.TRIANGLES, 0, 3)
    if (!still.matches) next()
  }
  function next() { if (visible && !frame) frame = requestAnimationFrame(draw) }
  // Drawn once even when it's off screen, so scrolling to it doesn't stutter.
  new ResizeObserver(() => { measure(); frame ||= requestAnimationFrame(draw) }).observe(canvas)
  new IntersectionObserver(([entry]) => { visible = entry.isIntersecting; next() }).observe(canvas)
  if (follows) sky.redraw = next
}

drawSky(document.getElementById('sky'), document.querySelector('.intro'), box => [box.width * 0.52, box.height * 0.54], 0.72, true)
drawSky(document.getElementById('sky-end'), document.querySelector('.end img'), () => [62, 62], 0.7, false)
