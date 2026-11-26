import test from 'node:test'
import assert from 'node:assert/strict'
import fs from 'node:fs/promises'
import os from 'node:os'
import path from 'node:path'
import { execFileSync } from 'node:child_process'

// Drives bin/webhook-ctl funnel-start / funnel-stop against a fake `tailscale`
// that keeps its serve config in a JSON file, so port selection can be checked
// without touching the real tailnet.
const root = path.join(import.meta.dirname, '..')
const host = 'box.tail0.ts.net'
const python3 = execFileSync('python3', ['-c', 'import sys; print(sys.executable)'], {encoding: 'utf8'}).trim()
const fullCaps = ['https', 'funnel', 'https://tailscale.com/cap/funnel-ports?ports=443,8443,10000']

const fakeTailscale = `#!/usr/bin/env python3
import json, os, sys
d = os.environ["FAKE_TS"]
args = [a for a in sys.argv[1:] if a != "--json"]
with open(os.path.join(d, "calls.log"), "a") as log:
    log.write(json.dumps(sys.argv[1:]) + "\\n")
def load(name):
    with open(os.path.join(d, name)) as f:
        return json.load(f)
if args == ["status"]:
    if os.path.exists(os.path.join(d, "status-fail")):
        sys.exit(1)
    print(json.dumps(load("status.json")))
elif args == ["serve", "status"]:
    if os.path.exists(os.path.join(d, "serve-fail")):
        sys.exit(1)
    print(json.dumps(load("serve.json")))
elif args and args[0] == "funnel":
    fail = os.path.join(d, "funnel-fail")
    if os.path.exists(fail):
        sys.stderr.write(open(fail).read())
        sys.exit(1)
    cfg = load("serve.json")
    port = next(a.split("=", 1)[1] for a in args if a.startswith("--https="))
    endpoint = "${host}:" + port
    if args[-1] == "off":
        # Without --set-path the real CLI drops every handler on the port.
        handlers = cfg.get("Web", {}).get(endpoint, {}).get("Handlers", {})
        if "--set-path=/" in args:
            handlers.pop("/", None)
        else:
            handlers.clear()
        if not handlers:
            for key, sub in (("TCP", port), ("Web", endpoint), ("AllowFunnel", endpoint)):
                (cfg.get(key) or {}).pop(sub, None)
    else:
        cfg.setdefault("TCP", {})[port] = {"HTTPS": True}
        cfg.setdefault("Web", {})[endpoint] = {"Handlers": {"/": {"Proxy": args[-1]}}}
        cfg.setdefault("AllowFunnel", {})[endpoint] = True
    with open(os.path.join(d, "serve.json"), "w") as f:
        json.dump(cfg, f)
`

function web(port, proxy) {
  return {[`${host}:${port}`]: {Handlers: {'/': {Proxy: proxy}}}}
}

async function setup(t, {serve = {}, caps = fullCaps, running = true, tailscale = true} = {}) {
  const dir = await fs.mkdtemp(path.join(os.tmpdir(), 'watchout-funnel-'))
  t.after(() => fs.rm(dir, {recursive: true, force: true}))
  const bin = path.join(dir, 'bin')
  await fs.mkdir(bin)
  await fs.writeFile(path.join(bin, 'systemctl'), '#!/bin/sh\nexit 1\n', {mode: 0o700})
  // Only the fakes and python3 are on PATH, so a real tailscale is never reached.
  await fs.symlink(python3, path.join(bin, 'python3'))
  if (tailscale) await fs.writeFile(path.join(bin, 'tailscale'), fakeTailscale, {mode: 0o700})
  await fs.writeFile(path.join(dir, 'status.json'), JSON.stringify({
    BackendState: running ? 'Running' : 'Stopped',
    Self: {DNSName: host + '.', CapMap: Object.fromEntries(caps.map(c => [c, null]))}
  }))
  await fs.writeFile(path.join(dir, 'serve.json'), JSON.stringify(serve))
  const env = {...process.env, FAKE_TS: dir, XDG_STATE_HOME: path.join(dir, 'state'),
    XDG_CONFIG_HOME: path.join(dir, 'config'), PATH: bin}
  const ctl = (...args) => JSON.parse(execFileSync(path.join(root, 'bin/webhook-ctl'), args, {env}))
  const serveConfig = async () => JSON.parse(await fs.readFile(path.join(dir, 'serve.json')))
  const calls = async () => (await fs.readFile(path.join(dir, 'calls.log'), 'utf8').catch(() => ''))
    .split('\n').filter(Boolean).map(line => JSON.parse(line)).filter(a => a[0] === 'funnel')
  return {dir, ctl, serveConfig, calls}
}

test('funnel-start picks 10000 first and never touches other served apps', async t => {
  const other = {TCP: {'443': {HTTPS: true}, '8443': {HTTPS: true}}, Web: {...web(443, 'http://127.0.0.1:3773'), ...web(8443, 'http://127.0.0.1:43127')}}
  const {ctl, serveConfig, calls} = await setup(t, {serve: other})
  const result = ctl('funnel-start', '--port', '8787')
  assert.equal(result.ok, true)
  assert.equal(result.funnelActive, true)
  assert.equal(result.funnelPort, 10000)
  assert.equal(result.funnelUrl, `https://${host}:10000`)
  assert.equal(result.suggestedBaseUrl, `https://${host}:10000`)
  assert.deepEqual(await calls(), [['funnel', '--bg', '--https=10000', 'http://127.0.0.1:8787']])
  const cfg = await serveConfig()
  assert.equal(cfg.Web[`${host}:443`].Handlers['/'].Proxy, 'http://127.0.0.1:3773')
  assert.equal(cfg.Web[`${host}:8443`].Handlers['/'].Proxy, 'http://127.0.0.1:43127')
})

test('funnel-start skips a port that serves another tailnet-only app', async t => {
  const {ctl, calls} = await setup(t, {serve: {TCP: {'10000': {HTTPS: true}}, Web: web(10000, 'http://127.0.0.1:9000')}})
  const result = ctl('funnel-start', '--port', '8787')
  assert.equal(result.funnelPort, 8443)
  assert.deepEqual(await calls(), [['funnel', '--bg', '--https=8443', 'http://127.0.0.1:8787']])
})

test('funnel-start treats raw TCP forwards as taken too', async t => {
  const {ctl} = await setup(t, {serve: {TCP: {'10000': {TCPForward: '127.0.0.1:22'}}}})
  assert.equal(ctl('funnel-start', '--port', '8787').funnelPort, 8443)
})

test('funnel-start reuses the port already proxying the listener', async t => {
  const {ctl, calls} = await setup(t, {serve: {TCP: {'443': {HTTPS: true}}, Web: web(443, 'http://localhost:8787')}})
  const result = ctl('funnel-start', '--port', '8787')
  assert.equal(result.ok, true)
  assert.equal(result.funnelUrl, `https://${host}`)
  assert.deepEqual(await calls(), [['funnel', '--bg', '--https=443', 'http://127.0.0.1:8787']])
})

test('funnel-start refuses when every Funnel port is in use', async t => {
  const busy = {TCP: {'443': {}, '8443': {}, '10000': {}}, Web: {...web(443, 'http://127.0.0.1:1'), ...web(8443, 'http://127.0.0.1:2'), ...web(10000, 'http://127.0.0.1:3')}}
  const {ctl, calls} = await setup(t, {serve: busy})
  const result = ctl('funnel-start', '--port', '8787')
  assert.equal(result.ok, false)
  assert.equal(result.errorCode, 'no-free-port')
  assert.equal(result.funnelActive, false)
  assert.deepEqual(await calls(), [])
})

test('funnel-start honours the tailnet funnel-ports attribute', async t => {
  const {ctl} = await setup(t, {caps: ['https', 'funnel', 'https://tailscale.com/cap/funnel-ports?ports=443']})
  assert.equal(ctl('funnel-start', '--port', '8787').funnelPort, 443)
})

test('funnel-start explains a missing, stopped or unconfigured Tailscale', async t => {
  const cases = [
    [{tailscale: false}, 'not-installed', /omarchy install service tailscale/],
    [{running: false}, 'not-running', /tailscale up/],
    [{caps: ['funnel']}, 'https-disabled', /HTTPS certificates/],
    [{caps: ['https']}, 'funnel-disabled', /access controls/],
  ]
  for (const [opts, code, message] of cases) {
    const {ctl, calls} = await setup(t, opts)
    const result = ctl('funnel-start', '--port', '8787')
    assert.equal(result.ok, false, code)
    assert.equal(result.errorCode, code)
    assert.match(result.error, message)
    assert.deepEqual(await calls(), [], code)
  }
})

test('funnel-start turns CLI failures into actionable errors', async t => {
  const {dir, ctl} = await setup(t)
  await fs.writeFile(path.join(dir, 'funnel-fail'), 'Access denied: serve config denied\n')
  assert.equal(ctl('funnel-start', '--port', '8787').errorCode, 'permission')
  await fs.writeFile(path.join(dir, 'funnel-fail'), 'Funnel is not enabled on your tailnet.\nTo enable, visit:\n\n https://login.tailscale.com/f/funnel?node=abc123\n')
  const approval = ctl('funnel-start', '--port', '8787')
  assert.equal(approval.errorCode, 'funnel-disabled')
  assert.equal(approval.actionUrl, 'https://login.tailscale.com/f/funnel?node=abc123')
})

test('funnel-stop turns off only the endpoint proxying the listener', async t => {
  const serve = {TCP: {'443': {HTTPS: true}, '10000': {HTTPS: true}},
    Web: {...web(443, 'http://127.0.0.1:3773'), ...web(10000, 'http://127.0.0.1:8787')},
    AllowFunnel: {[`${host}:10000`]: true, [`${host}:443`]: true}}
  const {ctl, serveConfig, calls} = await setup(t, {serve})
  const result = ctl('funnel-stop', '--port', '8787')
  assert.equal(result.ok, true)
  assert.equal(result.funnelActive, false)
  assert.equal(result.suggestedBaseUrl, 'http://127.0.0.1:8787')
  assert.deepEqual(await calls(), [['funnel', '--https=10000', '--set-path=/', 'off']])
  const cfg = await serveConfig()
  assert.equal(cfg.Web[`${host}:443`].Handlers['/'].Proxy, 'http://127.0.0.1:3773')
  assert.equal(cfg.AllowFunnel[`${host}:443`], true)
})

test('funnel-stop is a no-op without Tailscale or a Funnel', async t => {
  const {ctl, calls} = await setup(t, {tailscale: false})
  assert.equal(ctl('funnel-stop').ok, true)
  const second = await setup(t, {serve: {Web: web(10000, 'http://127.0.0.1:8787')}})
  assert.equal(second.ctl('funnel-stop', '--port', '8787').ok, true)
  assert.deepEqual(await second.calls(), [])
  assert.deepEqual(await calls(), [])
})

test('funnel-start does not publish a port that also serves other paths', async t => {
  const shared = {TCP: {'10000': {HTTPS: true}}, Web: {[`${host}:10000`]: {Handlers: {
    '/': {Proxy: 'http://127.0.0.1:8787'}, '/admin': {Proxy: 'http://127.0.0.1:9000'}}}}}
  const {ctl, calls} = await setup(t, {serve: shared})
  assert.equal(ctl('funnel-start', '--port', '8787').funnelPort, 8443)
  assert.deepEqual(await calls(), [['funnel', '--bg', '--https=8443', 'http://127.0.0.1:8787']])
})

test('funnel-stop removes only the listener handler and keeps its neighbours', async t => {
  const shared = {TCP: {'10000': {HTTPS: true}}, AllowFunnel: {[`${host}:10000`]: true},
    Web: {[`${host}:10000`]: {Handlers: {'/': {Proxy: 'http://127.0.0.1:8787'}, '/admin': {Proxy: 'http://127.0.0.1:9000'}}}}}
  const {ctl, serveConfig} = await setup(t, {serve: shared})
  assert.equal(ctl('funnel-stop', '--port', '8787').ok, true)
  assert.deepEqual((await serveConfig()).Web[`${host}:10000`].Handlers, {'/admin': {Proxy: 'http://127.0.0.1:9000'}})
})

test('funnel-start counts foreground serve sessions as busy', async t => {
  const {ctl} = await setup(t, {serve: {Foreground: {session1: {TCP: {'10000': {HTTPS: true}}}}}})
  assert.equal(ctl('funnel-start', '--port', '8787').funnelPort, 8443)
})

test('funnel changes nothing when the serve config cannot be read', async t => {
  const {dir, ctl, calls} = await setup(t)
  await fs.writeFile(path.join(dir, 'serve-fail'), '')
  for (const cmd of ['funnel-start', 'funnel-stop']) {
    const result = ctl(cmd, '--port', '8787')
    assert.equal(result.ok, false, cmd)
    assert.equal(result.errorCode, 'status-unreadable', cmd)
  }
  assert.deepEqual(await calls(), [])
})

test('funnel results describe the --port that was published', async t => {
  const {ctl} = await setup(t)
  const started = ctl('funnel-start', '--port', '9876')
  assert.equal(started.port, 9876)
  assert.equal(started.funnelActive, true)
  assert.equal(started.funnelUrl, `https://${host}:10000`)
  const stopped = ctl('funnel-stop', '--port', '9876')
  assert.equal(stopped.port, 9876)
  assert.equal(stopped.funnelActive, false)
})

test('no-free-port names the ports this tailnet allows', async t => {
  const {ctl} = await setup(t, {caps: ['https', 'funnel', 'https://tailscale.com/cap/funnel-ports?ports=443'],
    serve: {TCP: {'443': {HTTPS: true}}, Web: web(443, 'http://127.0.0.1:3773')}})
  const result = ctl('funnel-start', '--port', '8787')
  assert.equal(result.errorCode, 'no-free-port')
  assert.match(result.error, /\(443\)/)
  assert.doesNotMatch(result.error, /10000/)
})

test('funnel-stop does not report success when node status cannot be read', async t => {
  const {dir, ctl, calls} = await setup(t, {serve: {TCP: {'10000': {HTTPS: true}}, Web: web(10000, 'http://127.0.0.1:8787'),
    AllowFunnel: {[`${host}:10000`]: true}}})
  await fs.writeFile(path.join(dir, 'status-fail'), '')
  const result = ctl('funnel-stop', '--port', '8787')
  assert.equal(result.ok, false)
  assert.equal(result.errorCode, 'status-unreadable')
  assert.deepEqual(await calls(), [])
})

test('funnel-start reports the dedicated port, not an older shared Funnel', async t => {
  const shared = {TCP: {'10000': {HTTPS: true}}, AllowFunnel: {[`${host}:10000`]: true},
    Web: {[`${host}:10000`]: {Handlers: {'/': {Proxy: 'http://127.0.0.1:8787'}, '/admin': {Proxy: 'http://127.0.0.1:9000'}}}}}
  const {ctl} = await setup(t, {serve: shared})
  const result = ctl('funnel-start', '--port', '8787')
  assert.equal(result.funnelPort, 8443)
  assert.equal(result.funnelUrl, `https://${host}:8443`)
})

test('funnel-start never reuses a plain HTTP serve port', async t => {
  const {ctl, calls} = await setup(t, {serve: {TCP: {'10000': {HTTP: true}}, Web: web(10000, 'http://127.0.0.1:8787')}})
  assert.equal(ctl('funnel-start', '--port', '8787').funnelPort, 8443)
  assert.deepEqual(await calls(), [['funnel', '--bg', '--https=8443', 'http://127.0.0.1:8787']])
})

test('status never hides an active Funnel behind a tailnet-only endpoint', async t => {
  const serve = {TCP: {'10000': {HTTPS: true}, '8443': {HTTPS: true}}, AllowFunnel: {[`${host}:8443`]: true},
    Web: {...web(10000, 'http://127.0.0.1:8787'),
      [`${host}:8443`]: {Handlers: {'/': {Proxy: 'http://127.0.0.1:8787'}, '/admin': {Proxy: 'http://127.0.0.1:9000'}}}}}
  const {ctl} = await setup(t, {serve})
  const result = ctl('status')
  assert.equal(result.funnelActive, true)
  assert.equal(result.funnelUrl, `https://${host}:8443`)
})
