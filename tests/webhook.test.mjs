import test from 'node:test'
import assert from 'node:assert/strict'
import fs from 'node:fs/promises'
import os from 'node:os'
import path from 'node:path'
import { createHmac } from 'node:crypto'
import { spawn, execFileSync } from 'node:child_process'
import { once } from 'node:events'
import { createInterface } from 'node:readline'
import engine from '../lib/WebhookEngine.js'
import actions from '../lib/ActionsEngine.js'
import policy from '../lib/Policy.js'

const root = path.join(import.meta.dirname, '..')
const hook = policy.normalizePolicy({webhooks: {items: [{id: 'demo', token: 'hook-token', authMode: 'header', authHeader: 'X-Partner-Key',
  mapping: {summary: '{{body.title}}', url: 'body.url', workspace: 'P3', urgency: 'critical', body: '{{headers.x-github-event}}'}}]}}).webhooks.items[0]

test('policy migrates disabled and only persists allowed config fields', () => {
  assert.deepEqual(policy.normalizePolicy({}).webhooks, {enabled:false, port:8787, baseUrl:'', items:[]})
  const normalized = policy.normalizePolicy({webhooks:{port:70000, items:[{...hook, secret:'private'}]}})
  assert.equal(normalized.webhooks.port, 8787)
  assert.equal(normalized.webhooks.items[0].secret, undefined)
})
test('flattening bounds structure and previews, and excludes credential headers', () => {
  const fields = engine.flattenPayload({headers:{Authorization:'hidden', cookie:'hidden', 'x-webhook-key':'hidden',
    'x-hub-signature-256':'hidden', 'X-Github-Event':'opened'}, body:{array:[false, 'a'.repeat(5000)]}})
  assert.deepEqual(fields.map(f => f.path), ['body.array.0','body.array.1','headers.x-github-event'])
  assert.equal(fields[0].value, false)
  assert.equal(fields[1].preview.length, 120)
  const deep = Array.from({length:10000}).reduce(node => ({node}), {})
  assert.ok(engine.flattenPayload({body:[deep, ...Array(5000).fill('v')]}).length < 512)
})
test('templates resolve only own paths, sanitize markup, and restrict URLs', () => {
  const ctx = {body:{pull_request:{title:'<b>Hello</b> &amp; welcome'}, count:0}}
  assert.equal(engine.renderTemplate('{{body.pull_request.title}} {{body.count}} {{body.missing}}', ctx), 'Hello & welcome 0')
  assert.equal(engine.renderTemplate('&lt;b&gt;Hello&lt;/b&gt;', ctx), 'Hello')
  assert.equal(engine.renderTemplate('body.constructor', ctx), '')
  assert.equal(engine.safeUrl('javascript:alert(1)'), '')
  assert.equal(engine.safeUrl('https://example.org/item'), 'https://example.org/item')
})
test('filters support scalar values, existence and AND semantics', () => {
  const ctx = {body:{n:0, msg:'hello', flag:false}}
  const rules = [['n','eq','0'], ['n','neq','1'], ['msg','contains','ell'], ['flag','exists','']]
    .map(([key,op,value]) => ({path:'body.'+key, op, value}))
  assert.equal(engine.evaluateFilters(rules,ctx), true)
  assert.equal(engine.evaluateFilters([],ctx), true)
  assert.equal(engine.evaluateFilters([...rules,{path:'body.missing',op:'exists'}],ctx), false)
})
test('header and HMAC authentication reject missing credentials and changed bytes', () => {
  const raw = Buffer.from('{"a": 1}\n')
  for (const mode of ['header','hmac']) {
    const item = {...hook, authMode:mode}
    const name = (mode === 'header' ? item.authHeader : item.hmacHeader).toLowerCase()
    const value = mode === 'header' ? 'secret' : 'sha256='+createHmac('sha256','secret').update(raw).digest('hex')
    assert.equal(engine.verifyAuth(item,'secret',{[name]:value},raw), true)
    assert.equal(engine.verifyAuth(item,'wrong',{[name]:value},raw), false)
    assert.equal(engine.verifyAuth(item,'',{},raw), false)
    assert.equal(engine.verifyAuth(item,'secret',{},raw), false)
    if (mode === 'hmac') assert.equal(engine.verifyAuth(item,'secret',{[name]:value},raw.subarray(0,-1)),false)
  }
})
test('rate limits have independent keys and release events at the window boundary', () => {
  const admit = engine.rateLimiter(2,100)
  assert.deepEqual([admit('x',0),admit('x',5),admit('x',99),admit('y',99),admit('x',100),admit('x',101)], [true,true,false,true,true,false])
})

test('standalone HTTP listener authenticates, captures once, filters and dispatches', async t => {
  const dir = await fs.mkdtemp(path.join(os.tmpdir(),'notify-hooks-'))
  t.after(() => fs.rm(dir,{recursive:true,force:true}))
  const env = {...process.env, XDG_STATE_HOME:dir}
  const state = path.join(dir,'kudos-notifications')
  const bin = path.join(dir,'bin')
  await fs.mkdir(bin)
  await fs.mkdir(state)
  await fs.symlink(path.join(root,'lib'),path.join(dir,'lib'))
  await fs.copyFile(path.join(root,'bin/kudos-notify-webhook'),path.join(bin,'kudos-notify-webhook'))
  await fs.writeFile(path.join(bin,'omarchy-notify'), '#!/usr/bin/env node\nrequire("fs").writeFileSync(process.env.XDG_STATE_HOME+"/argv",JSON.stringify({argv:process.argv.slice(2),fields:JSON.parse(require("fs").readFileSync(0,"utf8"))}))',{mode:0o700})
  const ctl = (args,input) => JSON.parse(execFileSync(path.join(root,'bin/webhook-ctl'),args,{env,input}))
  ctl(['secret-set','demo'],'my-secret')
  assert.equal(ctl(['secret-has','demo']),true)
  assert.equal((await fs.stat(path.join(state,'webhook-secrets.json'))).mode & 0o777,0o600)
  const config = {webhooks:{enabled:true,items:[{...hook,filters:[{path:'body.title',op:'exists'}]}]}}
  config.actions = {version:1,rules:['body.title','headers.x-partner-key','body.missing'].map((field,i) => ({
    id:'rule-'+i,match:{source:'webhook',filters:[{path:field,op:'exists'}]},action:{type:'clipboard',template:''}
  }))}
  await fs.writeFile(path.join(state,'policy.json'),JSON.stringify(config))
  const proc = spawn(process.execPath,[path.join(bin,'kudos-notify-webhook'),'--port','0'],{env})
  const closed = once(proc,'exit')
  t.after(async () => { proc.kill(); await closed })
  const [port] = await once(createInterface({input:proc.stdout}),'line')
  const base = 'http://127.0.0.1:'+port+'/hooks/'
  const post = (body,headers={},token=hook.token) => fetch(base+token,{method:'POST',body,
    headers:{'x-partner-key':'my-secret','content-type':'application/json','x-github-event':'push',...headers}})
  assert.equal((await post('{}',{},'missing')).status,404)
  assert.equal((await post('{}',{'x-partner-key':'no'})).status,401)
  assert.equal((await post('x'.repeat(65537))).status,413)
  const stream = new ReadableStream({start(controller) {
    controller.enqueue(new Uint8Array(65536))
    controller.enqueue(new Uint8Array(1))
    controller.close()
  }})
  const oversized = await fetch(base+hook.token,{method:'POST',body:stream,duplex:'half'})
  assert.equal(oversized.status,413)
  assert.deepEqual(await (await post('{}'+' '.repeat(65534))).json(),{filtered:true})
  ctl(['capture',hook.id])
  const cap = await post('title=test',{'content-type':'application/x-www-form-urlencoded'})
  assert.deepEqual(await cap.json(),{captured:true})
  const sample = ctl(['sample',hook.id])
  assert.equal(sample.fields.find(f => f.path === 'body.title').value,'test')
  assert.equal(JSON.stringify(sample).includes('my-secret'),false)
  assert.deepEqual(await (await post('{}')).json(),{filtered:true})
  assert.deepEqual(await (await post(JSON.stringify({title:'<b>Built</b>',url:'https://example.com/release'}),{'X-WatchOut-Origin':'action'})).json(),{delivered:true})
  const delivery = JSON.parse(await fs.readFile(path.join(dir,'argv')))
  assert.deepEqual(delivery.argv,['send-stdin'])
  const args = delivery.fields
  const evidence = JSON.parse(args.find(a => a.startsWith('--action-evidence=')).split('=')[1])
  assert.equal(evidence.length,1)
  assert.deepEqual(Object.keys(evidence[0]).sort(),['fingerprint','ruleId'])
  assert.equal(evidence[0].ruleId,'rule-0')
  assert.ok(args.includes('--origin=action') && args.includes('--webhook-id=demo'))
  assert.ok(!JSON.stringify(args).includes('my-secret'))
  assert.deepEqual(args.slice(-3),['--','Built','push'])
  for (const arg of ['--open-url=https://example.com/release','--page=3','--urgency=critical','--category=x-watchout.webhook']) assert.ok(args.includes(arg))
  assert.equal(JSON.parse(await fs.readFile(path.join(state,'webhook-stats.json'))).demo.deliveryCount,1)
  // Send the request through the real outbound handler and listener, retaining the D-Bus argv at the boundary.
  const runner = path.join(root,'bin/action-runner')
  execFileSync(runner,['set-secret','forward'],{env:{...env,XDG_DATA_HOME:dir},input:JSON.stringify({secret:'my-secret'})})
  const forward = policy.normalizeActionRule({id:'forward',action:{type:'webhook-forward',url:base+hook.token,
    mapping:{title:'{{summary}}'},header:'X-Partner-Key'}})
  const child = spawn(runner,['run'],{env:{...env,XDG_DATA_HOME:dir}})
  const chunks = []
  child.stdout.on('data',c => chunks.push(c))
  child.stdin.end(JSON.stringify({version:1,rule:forward,notification:{summary:'Forwarded'},trigger:{mode:'manual'}}))
  assert.equal((await once(child,'exit'))[0],0)
  assert.equal(JSON.parse(Buffer.concat(chunks)).message,'HTTP 200')
  const forwarded = JSON.parse(await fs.readFile(path.join(dir,'argv')))
  assert.deepEqual(forwarded.argv,['send-stdin'])
  const returned = forwarded.fields
  assert.ok(returned.includes('--origin=action') && returned.includes('Forwarded'))
  const origin = returned.find(a => a.startsWith('--origin=')).slice('--origin='.length)
  assert.equal(actions.matches(forward,{source:'webhook',summary:'Forwarded',body:''},[],origin),false)
  for (let i=0;i<20;i++) await post('{}')
  assert.equal((await post('{}')).status,429)
  ctl(['secret-delete',hook.id])
  assert.equal(ctl(['secret-has',hook.id]),false)
})
