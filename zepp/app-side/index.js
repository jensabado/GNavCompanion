import { BaseSideService } from '@zeppos/zml/base-side'
import { BRIDGE_URL, POLL_MS, EMPTY_STATE, normalizeState } from '../shared/protocol'

async function readPhoneState(service) {
  try {
    const response = await service.fetch({
      url: BRIDGE_URL,
      method: 'GET',
      timeout: 1200,
    })
    if (response?.status !== 200) throw new Error(`bridge status ${response?.status}`)
    // Zepp OS may return JSON response bodies as either a string or an
    // already-decoded object depending on the phone/watch model.
    const payload = typeof response.body === 'string'
      ? JSON.parse(response.body || '{}')
      : response.body
    return normalizeState(payload)
  } catch (error) {
    service.error('bridge read failed: %s', error?.message || String(error))
    return { ...EMPTY_STATE, status: 'offline' }
  }
}

AppSideService(
  BaseSideService({
    state: {
      pollTimer: null,
      lastSignature: '',
    },

    onInit() {
      this.log('GNav side service started')
      this.pollTimer = setInterval(async () => {
        const next = await readPhoneState(this)
        const signature = `${next.updatedAt}:${next.status}:${next.maneuver}:${next.distanceToStepMeters}`
        if (signature === this.state.lastSignature) return
        this.state.lastSignature = signature
        try {
          await this.call({ type: 'NAV_STATE', state: next })
        } catch (error) {
          this.error('watch update failed: %s', error?.message || String(error))
        }
      }, POLL_MS)
    },

    onRequest(request, response) {
      if (request?.method !== 'get.state') {
        response({ message: 'unknown method' })
        return
      }
      readPhoneState(this).then((state) => response(null, state), (error) => response(error))
    },

    onDestroy() {
      if (this.state.pollTimer) clearInterval(this.state.pollTimer)
      this.state.pollTimer = null
      this.log('GNav side service stopped')
    },
  }),
)
