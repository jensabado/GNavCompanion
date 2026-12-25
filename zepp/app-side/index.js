import { BaseSideService } from '@zeppos/zml/base-side'
import {
  RELAY_URL,
  RELAY_TOKEN,
  LOCAL_BRIDGE_URL,
  POLL_MS,
  EMPTY_STATE,
  normalizeState,
} from '../shared/protocol'

async function fetchState(service, url, headers = {}) {
  const response = await service.fetch({
      url,
      method: 'GET',
      timeout: 1200,
      headers,
    })
    if (response?.status !== 200) throw new Error(`state endpoint status ${response?.status}`)
    // Zepp OS may return JSON response bodies as either a string or an
    // already-decoded object depending on the phone/watch model.
    const payload = typeof response.body === 'string'
      ? JSON.parse(response.body || '{}')
      : response.body
    return normalizeState(payload)
}

async function readPhoneState(service) {
  try {
    return await fetchState(service, RELAY_URL, {
      Authorization: `Bearer ${RELAY_TOKEN}`,
    })
  } catch (relayError) {
    try {
      // Localhost remains useful for development/simulator testing, but the
      // HTTPS relay is the production path because Zepp runs the side service
      // in its own phone-app sandbox.
      return await fetchState(service, LOCAL_BRIDGE_URL)
    } catch (localError) {
      service.error(
        'state bridge failed: relay=%s local=%s',
        relayError?.message || String(relayError),
        localError?.message || String(localError),
      )
      return { ...EMPTY_STATE, status: 'offline' }
    }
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
