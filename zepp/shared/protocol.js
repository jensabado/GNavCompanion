export const BRIDGE_URL = 'http://127.0.0.1:8765/v1/state'
export const POLL_MS = 700

export const EMPTY_STATE = {
  version: 1,
  sessionId: '',
  updatedAt: 0,
  status: 'idle',
  maneuver: 'straight',
  maneuverLabel: 'Ready',
  roadName: '',
  distanceToStepMeters: 0,
  distanceToDestinationMeters: 0,
  timeToDestinationSeconds: 0,
  etaEpoch: 0,
  latitude: 0,
  longitude: 0,
  course: 0,
  routePoints: [],
}

export function normalizeState(value) {
  if (!value || typeof value !== 'object') return { ...EMPTY_STATE }
  return {
    ...EMPTY_STATE,
    ...value,
    routePoints: Array.isArray(value.routePoints) ? value.routePoints : [],
  }
}
