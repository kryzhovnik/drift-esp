export function uuid() {
  if (window.isSecureContext) return crypto.randomUUID()
  return fallbackUuid()
}
