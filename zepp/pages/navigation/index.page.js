import { BasePage } from '@zeppos/zml/base-page'
import { createWidget, widget, align, prop, text_style } from '@zos/ui'
import { setPageBrightTime, setWakeUpRelaunch } from '@zos/display'
import { EMPTY_STATE, normalizeState } from '../../shared/protocol'

const W = 466
const H = 466
const MAP_H = 330
const MAP_CENTER_X = W / 2
// Keep the rider marker in the lower part of the map, like a turn-by-turn
// navigation view. The map is translated/rotated around this point.
const MAP_CENTER_Y = 280

let pageRef

function radians(value) {
  return value * Math.PI / 180
}

function project(point, state, scale) {
  const latScale = 111320
  const lonScale = Math.cos(radians(state.latitude)) * latScale
  let x = (point.longitude - state.longitude) * lonScale
  let y = (state.latitude - point.latitude) * latScale
  // Keep the rider's heading pointing up: screen-space map rotation is the
  // inverse of the phone's clockwise compass course.
  const angle = -radians(state.course || 0)
  const rotatedX = x * Math.cos(angle) - y * Math.sin(angle)
  const rotatedY = x * Math.sin(angle) + y * Math.cos(angle)
  return {
    x: MAP_CENTER_X + rotatedX / scale,
    y: MAP_CENTER_Y + rotatedY / scale,
  }
}

function formatDistance(meters) {
  if (!meters || meters < 1) return '--'
  if (meters < 1000) return `${Math.round(meters)} m`
  return `${(meters / 1000).toFixed(meters < 10000 ? 1 : 0)} km`
}

function formatTime(seconds) {
  if (!seconds || seconds < 1) return '--'
  const minutes = Math.max(1, Math.round(seconds / 60))
  if (minutes < 60) return `${minutes} min`
  return `${Math.floor(minutes / 60)} h ${minutes % 60} min`
}

function drawArrow(canvas, direction) {
  const x = MAP_CENTER_X
  const y = MAP_CENTER_Y
  canvas.setPaint({ color: 0x1b73e8, line_width: 8 })
  canvas.drawLine({ x1: x, y1: y + 30, x2: x, y2: y - 24 })
  canvas.drawLine({ x1: x, y1: y - 24, x2: x - 18, y2: y - 2 })
  canvas.drawLine({ x1: x, y1: y - 24, x2: x + 18, y2: y - 2 })
  canvas.setPaint({ color: 0xffffff, line_width: 3 })
  canvas.drawCircle({ center_x: x, center_y: y, radius: 10 })
  canvas.drawText({ text: direction || '', x: x - 45, y: y + 42, color: 0xffffff, text_size: 18 })
}

function drawMap(canvas, state) {
  canvas.clear({ x: 0, y: 0, w: W, h: MAP_H })
  canvas.drawRect({ x1: 0, y1: 0, x2: W, y2: MAP_H, color: 0x101820 })
  if (state.status === 'offline' || !state.latitude || !state.longitude) {
    // Do not draw a large placeholder circle: on the round Active 2 display
    // it looks like a second oversized moon and makes the screen confusing.
    canvas.drawCircle({ center_x: MAP_CENTER_X, center_y: 220, radius: 30, color: 0x303a44 })
    canvas.drawCircle({ center_x: MAP_CENTER_X, center_y: 220, radius: 10, color: 0x596774 })
    return
  }

  const route = state.routePoints || []
  let scale = 3.0
  if (route.length > 1) {
    const first = route[0]
    const last = route[route.length - 1]
    const span = Math.max(
      Math.abs(last.latitude - first.latitude) * 111320,
      Math.abs(last.longitude - first.longitude) * Math.cos(radians(state.latitude)) * 111320,
    )
    // The polyline is projected in meters. A dynamic scale keeps short and
    // long routes readable without letting the route disappear off-screen.
    scale = Math.max(2, Math.min(80, span / 170))
  }

  canvas.setPaint({ color: 0x30404f, line_width: 2 })
  for (let i = 0; i < 7; i += 1) {
    const y = 30 + i * 45
    canvas.drawLine({ x1: 0, y1: y, x2: W, y2: y })
  }
  for (let i = 0; i < 7; i += 1) {
    const x = i * 78
    canvas.drawLine({ x1: x, y1: 0, x2: x, y2: MAP_H })
  }

  if (route.length > 1) {
    canvas.setPaint({ color: 0x4da3ff, line_width: 8 })
    for (let i = 1; i < route.length; i += 1) {
      const a = project(route[i - 1], state, scale)
      const b = project(route[i], state, scale)
      if ((a.x < -30 && b.x < -30) || (a.x > W + 30 && b.x > W + 30) || (a.y < -30 && b.y < -30) || (a.y > MAP_H + 30 && b.y > MAP_H + 30)) continue
      canvas.drawLine({ x1: a.x, y1: a.y, x2: b.x, y2: b.y })
    }
  }

  drawArrow(canvas, state.maneuverLabel)
}

function makeText(options) {
  return createWidget(widget.TEXT, {
    color: options.color ?? 0xffffff,
    text_size: options.textSize ?? 24,
    align_h: align.CENTER_H,
    align_v: align.CENTER_V,
    text_style: text_style.NONE,
    ...options,
  })
}

Page(
  BasePage({
    state: { nav: EMPTY_STATE },

    build() {
      pageRef = this
      this.canvas = createWidget(widget.CANVAS, { x: 0, y: 0, w: W, h: MAP_H })
      // The Active 2 is circular even though the logical canvas is 466x466.
      // Centering the lower labels keeps them inside the circular safe area.
      this.turnText = makeText({ x: 30, y: 325, w: 406, h: 36, text: 'READY', textSize: 28 })
      this.roadText = makeText({ x: 40, y: 362, w: 386, h: 28, text: 'Open GNav on iPhone', textSize: 19, color: 0xc8d1da })
      this.distanceText = makeText({ x: 40, y: 395, w: 386, h: 29, text: '', textSize: 26 })
      this.tripText = makeText({ x: 40, y: 423, w: 386, h: 24, text: '', textSize: 17, color: 0xc8d1da })
      this.statusText = makeText({ x: 40, y: 399, w: 386, h: 26, text: 'Waiting for iPhone', textSize: 17, color: 0x9aa7b4 })
      this.renderState(EMPTY_STATE)
    },

    onInit() {
      setPageBrightTime({ brightTime: 60000 })
      setWakeUpRelaunch({ relaunch: true })
      this.request({ method: 'get.state' }).then((state) => this.renderState(normalizeState(state))).catch(() => {})
    },

    onCall(message) {
      if (message?.type === 'NAV_STATE') this.renderState(normalizeState(message.state))
    },

    renderState(state) {
      this.state.nav = state
      if (!this.canvas) return
      drawMap(this.canvas, state)
      const active = state.status === 'enroute' || state.status === 'rerouting'
      this.turnText.setProperty(prop.TEXT, active ? String(state.maneuverLabel || 'STRAIGHT').toUpperCase() : String(state.status || 'READY').toUpperCase())
      this.roadText.setProperty(prop.TEXT, active ? (state.roadName || 'Continue') : 'Open GNav on iPhone')
      this.distanceText.setProperty(prop.TEXT, active ? formatDistance(state.distanceToStepMeters) : '')
      this.tripText.setProperty(prop.TEXT, active ? `${formatDistance(state.distanceToDestinationMeters)} · ${formatTime(state.timeToDestinationSeconds)}` : '')
      this.statusText.setProperty(prop.TEXT, active ? '' : state.status === 'offline' ? 'Phone bridge unavailable' : 'Waiting for navigation')
    },

    onDestroy() {
      pageRef = null
      setWakeUpRelaunch({ relaunch: false })
    },
  }),
)
