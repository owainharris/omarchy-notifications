'use strict'
const crypto = require('node:crypto')
const { renderTemplate, evaluateFilters } = require('./Policy')

function safeHeaders(headers = {}, item = {}) {
  const result = Object.create(null)
  const hidden = [item.authHeader, item.hmacHeader].map(k => String(k).toLowerCase())
  for (const [key, value] of Object.entries(headers)) {
    const name = key.toLowerCase()
    if (!hidden.includes(name) && /^(content-type|user-agent|x-github-(event|delivery)|x-event-type|content-length)$/.test(name))
      result[name] = value
  }
  return result
}

function flattenPayload({headers, query, body}) {
  const fields = []
  let budget = 512
  function visit(value, path, depth) {
    if (--budget < 0 || depth > 12 || path.length > 256) return
    if (value !== null && typeof value === 'object') {
      for (const key in value) {
        if (budget <= 0) break
        if (Object.hasOwn(value, key)) visit(value[key], path + '.' + key, depth + 1)
      }
    } else if (value !== undefined) {
      fields.push({path, value: typeof value === 'string' ? value.slice(0, 2048) : value, preview: String(value).slice(0, 120)})
    }
  }
  for (const [key, value] of Object.entries({headers: safeHeaders(headers), query, body})) visit(value, key, 0)
  return fields
}

function safeUrl(value) {
  if (!/^https?:\/\//i.test(value) || /[\s\\\x00-\x1f]/.test(value)) return ''
  try { return new URL(value).href } catch { return '' }
}

function equal(left, right) {
  const digest = s => crypto.createHash('sha256').update(s).digest()
  return typeof left === 'string' && typeof right === 'string' && crypto.timingSafeEqual(digest(left), digest(right))
}

function verifyAuth(item, secret, headers, bytes) {
  if (item.authMode === 'none') return true
  if (typeof secret !== 'string' || !secret) return false
  if (item.authMode === 'header') return equal(headers[item.authHeader.toLowerCase()], secret)
  if (item.authMode !== 'hmac') return false
  const rawSig = headers[item.hmacHeader.toLowerCase()]
  if (typeof rawSig !== 'string' || !rawSig.startsWith(item.hmacPrefix)) return false
  const signature = crypto.createHmac('sha256', secret).update(bytes).digest('hex')
  return equal(rawSig.slice(item.hmacPrefix.length).toLowerCase(), signature)
}

function rateLimiter(limit, windowMs) {
  let events = []
  return (key, now = Date.now()) => {
    events = events.filter(event => event.time > now - windowMs)
    if (events.filter(event => event.key === key).length >= limit) return false
    events.push({key, time: now})
    return true
  }
}

module.exports = { safeHeaders, flattenPayload, renderTemplate, evaluateFilters, equal, verifyAuth, safeUrl, rateLimiter }
