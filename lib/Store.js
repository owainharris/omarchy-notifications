.pragma library

var instance = null

function set(svc) {
  instance = svc
}

function get() {
  return instance
}

function clear(svc) {
  if (instance === svc) instance = null
}
