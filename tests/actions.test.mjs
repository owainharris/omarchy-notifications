import test from 'node:test'
import assert from 'node:assert/strict'
import fs from 'node:fs/promises'
import os from 'node:os'
import path from 'node:path'
import http from 'node:http'
import vm from 'node:vm'
import {spawn} from 'node:child_process'
import {once} from 'node:events'
import {fileURLToPath} from 'node:url'
import Policy from '../lib/Policy.js'
import Actions from '../lib/ActionsEngine.js'

const root = fileURLToPath(new URL('../',import.meta.url))
const clip = {type:'clipboard',template:'{{body}}'}
const rule = (extra = {}) => Policy.normalizeActionRule({id:'build',action:clip,...extra})
const note = {key:'k',source:'desktop',app:'Teams',appKey:'teams',webhookId:'',urgency:'low',
  summary:'Build Failed',body:'"\n$(something) {{summary}}',ts:1}
const trigger = {mode:'manual',runId:'r',ts:2}
async function fixture(t) {
  const dir = await fs.mkdtemp(path.join(os.tmpdir(),'watchout-'))
  t.after(() => fs.rm(dir,{recursive:true,force:true}))
  const env = {...process.env,XDG_DATA_HOME:dir,CAPTURE:path.join(dir,'capture'),PATH:dir+':'+process.env.PATH}
  async function command(args,body) {
    const p = spawn(path.join(root,'bin/action-runner'),args,{env})
    const chunks = []
    p.stdout.on('data',b => chunks.push(b))
    p.stdin.end(JSON.stringify(body || {}))
    await once(p,'close')
    return JSON.parse(Buffer.concat(chunks))
  }
  const file = (loc,script) => fs.writeFile(path.join(dir,loc),script,{mode:0o700})
  const run = action => command(['run'],{version:1,rule:rule({action}),notification:{...note,private:'omit'},trigger})
  return {dir,command,run,file,env}
}

test('policy defaults, strict rules, provenance and interruption across restart', () => {
  assert.deepEqual(Policy.normalizePolicy({}).actions,{version:1,rules:[]})
  assert.equal(rule().autoRun,false)
  assert.equal(rule().cooldownMs,10000)
  assert.equal(rule().maxPerMinute,6)
  assert.equal(rule({match:{source:'app'}}),null)
  assert.equal(rule({match:{text:{field:'body',mode:'regex',value:'['}}}),null)
  const records = Array.from({length:10},(_,i) => ({runId:i,ruleId:'build',mode:'manual',status:'running',ts:i}))
  const stored = Policy.toHistoryRecord({...note,origin:'action',actionRuns:records})
  assert.equal(stored.actionRuns.length,8)
  assert.equal(stored.actionRuns[0].runId,'2')
  assert.equal(stored.actionRuns[0].status,'running')
  const loaded = Policy.fromHistoryRecord(stored)
  assert.equal(loaded.origin,'action')
  assert.equal(loaded.source,'desktop')
  assert.equal(loaded.actionRuns[0].message,'Interrupted by restart.')
  assert.equal(Policy.fromHistoryRecord({}).source,'')
})

test('matchers combine source, normalized identity, urgency, text and fingerprinted evidence', () => {
  const match = (m,n = note) => Actions.matches(rule({match:m}),n,[],'')
  assert.ok(match({source:'desktop',appKey:'teams',urgency:'low',text:{field:'summary',mode:'contains',value:'FAIL'}}))
  assert.ok(match({source:'app',appKey:'teams'}))
  assert.ok(match({source:'any'},{...note,source:''}))
  assert.ok(!match({source:'desktop'},{...note,source:''}))
  const m = {source:'webhook',webhookId:'h',filters:[{path:'body.branch',op:'eq',value:'main'}]}
  const r = rule({match:m})
  const n = {...note,source:'webhook',webhookId:'h'}
  const evidence = [{ruleId:r.id,fingerprint:Actions.fingerprint(r.match)}]
  assert.equal(Actions.matches(r,n,evidence,''),true)
  assert.equal(Actions.matches(r,n,evidence,'action'),false)
  assert.equal(Actions.matches(r,n,[],''),false)
  assert.equal(Actions.matches(rule({match:{...m,urgency:'low'}}),n,evidence,''),false)
})

test('clipboard and default AI preserve argument and data boundaries', async t => {
  const {dir,file,run,env} = await fixture(t)
  await file('wl-copy','#!/bin/sh\ncat > "$CAPTURE"')
  await file('omarchy-agent-prompt','#!/usr/bin/env node\nrequire("fs").writeFileSync(process.env.CAPTURE,JSON.stringify(process.argv.slice(2)))')
  assert.equal((await run(clip)).status,'completed')
  assert.equal(await fs.readFile(env.CAPTURE,'utf8'),note.body)
  assert.equal((await run({...clip,template:''})).status,'completed')
  assert.equal(await fs.readFile(env.CAPTURE,'utf8'),'')
  const a = {type:'default-ai',template:'Summarize {{body}}',skill:''}
  assert.equal((await run(a)).status,'completed')
  assert.deepEqual(JSON.parse(await fs.readFile(env.CAPTURE)),[Actions.aiPrompt(a,note)])
  assert.ok(Actions.aiPrompt(a,note).endsWith(JSON.stringify({body:note.body})))
  await fs.rm(path.join(dir,'wl-copy'))
  await fs.symlink(process.execPath,path.join(dir,'node'))
  env.PATH = dir
  assert.equal((await run(clip)).status,'failed')
})

test('scripts require trusted files and exchange only the versioned envelope', async t => {
  const {dir,command,file,run} = await fixture(t)
  const script = name => run({type:'script',name,root:'user'})
  for (const id of ['word-count','report-summary']) {
    assert.equal((await command(['install-example',id])).status,'completed')
    const result = await script(id)
    assert.equal(result.notify,true)
    assert.equal(result.message,id === 'word-count' ? '5 words' : 'Teams: Build Failed')
  }
  const folder = path.join(dir,'watchout/actions')
  const id = 'sample.sh'
  assert.equal((await command(['create-script',id])).status,'completed')
  assert.equal((await fs.stat(path.join(folder,id))).mode & 0o777,0o700)
  await file('watchout/actions/'+id,'#!/bin/sh\ncat > "$CAPTURE"')
  assert.equal((await script(id)).status,'completed')
  assert.deepEqual(JSON.parse(await fs.readFile(path.join(dir,'capture'))),{version:1,notification:note,trigger,rule:{id:'build',name:'build'}})
  await fs.symlink(path.join(folder,id),path.join(folder,'linked'))
  assert.equal((await script('linked')).status,'failed')
  assert.equal((await script('../escape')).status,'failed')
  assert.equal((await command(['list-scripts'])).scripts.length,3)
  await fs.chmod(path.join(folder,id),0o755)
  assert.equal((await script(id)).status,'failed')
  await fs.chmod(folder,0o777)
  assert.equal((await script('word-count')).status,'failed')
  await fs.chmod(folder,0o700)
  await fs.rename(folder,folder+'-elsewhere')
  await fs.symlink(folder+'-elsewhere',folder)
  assert.equal((await script('word-count')).status,'failed')
})

test('script output limits, display truncation and deadline kill the process group', async t => {
  const {dir,command,file,run} = await fixture(t)
  await command(['create-script','sample'])
  const go = async code => {
    await file('watchout/actions/sample','#!/bin/sh\n'+code)
    return run({type:'script',name:'sample',root:'user'})
  }
  for (const redirect of ['',' >&2']) assert.match((await go('head -c 16385 /dev/zero'+redirect)).message,/limit/)
  assert.equal((await go('echo bogus')).status,'failed')
  assert.equal((await go('exit 2')).status,'failed')
  assert.equal((await go("echo '"+JSON.stringify({message:'x'.repeat(300)})+"'")).message.length,240)
  assert.match((await go('sleep 60 & echo $! > "$CAPTURE"; wait')).message,/timed out/)
  const pid = (await fs.readFile(path.join(dir,'capture'),'utf8')).trim()
  const state = await fs.readFile('/proc/'+pid+'/stat','utf8').catch(() => '')
  assert.ok(!state || state.split(' ')[2] === 'Z')
})

test('scripts run with action provenance so notifications they send never re-trigger rules', async t => {
  const {command,file,run} = await fixture(t)
  await command(['create-script','origin'])
  await file('watchout/actions/origin','#!/bin/sh\nprintf \'{"message":"%s"}\' "$WATCHOUT_ORIGIN"\n')
  assert.equal((await run({type:'script',name:'origin',root:'user'})).message,'action')
})

test('forward sends mapped JSON with provenance and private secret; reports status only', async t => {
  const {command,dir,run} = await fixture(t)
  const requests = []
  const server = http.createServer(async (req,res) => {
    const chunks = []
    for await (const c of req) chunks.push(c)
    requests.push({headers:req.headers,body:JSON.parse(Buffer.concat(chunks))})
    res.writeHead(Number(req.url.slice(1)),{location:'/200'})
    res.end('private response')
  }).listen(0,'127.0.0.1')
  await once(server,'listening')
  t.after(() => server.close())
  const endpoint = 'http://127.0.0.1:'+server.address().port
  const a = {type:'webhook-forward',url:endpoint+'/200',header:'Authorization',mapping:{nested:['{{body}}']}}
  await command(['set-secret','build'],{secret:'private-token'})
  assert.equal((await fs.stat(path.join(dir,'watchout/secrets/build'))).mode & 0o777,0o600)
  for (const status of [200,302,403]) {
    const result = await run({...a,url:endpoint+'/'+status})
    assert.deepEqual(result,{version:1,status:status === 200 ? 'completed' : 'failed',message:'HTTP '+status})
  }
  assert.equal(requests.length,3)
  assert.deepEqual(requests[0].body,{nested:[note.body]})
  assert.equal(requests[0].headers.authorization,'private-token')
  assert.equal(requests[0].headers['x-watchout-origin'],'action')
  assert.equal((await run({...a,url:'http://example.invalid/'})).status,'failed')
  assert.equal(rule({action:{...a,header:'X-WatchOut-Origin'}}),null)
  const secret = path.join(dir,'watchout/secrets/build')
  await fs.chmod(secret,0o644)
  assert.equal((await run(a)).status,'failed')
  await fs.rename(secret,secret+'-original')
  await fs.symlink(secret+'-original',secret)
  assert.equal((await run(a)).status,'failed')
  await command(['delete-secret','build'])
  assert.equal((await run(a)).status,'failed')
})

test('regex worker rejects invalid expressions and bounds expensive matches', async t => {
  const {command} = await fixture(t)
  const regex = (pattern,text) => command(['validate-regex'],{pattern,text})
  assert.equal((await regex('^build','Build Failed')).matched,true)
  assert.equal((await regex('[')).status,'failed')
  assert.equal((await regex('(a+)+$','a'.repeat(800)+'!')).timedOut,true)
})

// Exercise the implementation used by Service, with controlled clocks and child exits.
async function serviceHarness(r) {
  const src = await fs.readFile(path.join(root,'Service.qml'),'utf8')
  const policySrc = await fs.readFile(path.join(root,'lib/Policy.js'),'utf8')
  const policyLib = vm.createContext({})
  vm.runInContext(policySrc,policyLib)
  const jobs = []
  let now = 100000
  const s = vm.createContext({Policy:policyLib,Actions,entries:[],policy:Policy.normalizePolicy({actions:{version:1,rules:[r]}}),
    actionQueue:[],actionApprovals:[],actionActive:[],actionStarts:{},actionSkippedCount:0,actionSequence:0,
    pluginBridge:{decide(){return {}},event(){}},pluginAppKey(){return ""},
    maxItems:400,service:{currentPage:1},soundEnabled:false,bannerDurationMs:1000,keepBannersUntilActed:false,
    keySeed:0,nowTick:0,showBanner(){},removeThumb(){},
    disabledRegex:{},actionRegexCache:{},saveHistory(){},Date:{now:() => now},
    actionCommand(args,body,done){jobs.push({args,body,done})}})
  for (const name of ['entryByKey','matchEntry','requestRegex','matchingActionsFor','automaticActions','runAction',
    'showActionResult','publishEntry','wakeDueSnoozes','rejected','submitAction','denyAction','approveAction','recordAction','pumpActions','launchAction']) {
    const start = src.indexOf('  function '+name+'(')
    assert.ok(start >= 0)
    vm.runInContext(src.slice(start,src.indexOf('\n  }',start)+4),s)
  }
  return {s,jobs,advance:ms => now += ms}
}

test('100 fresh deliveries bound FIFO work and late completions stay with their original key', async () => {
  const {s,jobs} = await serviceHarness(rule({autoRun:true,cooldownMs:0,maxPerMinute:100}))
  for (let i = 0; i < 100; i++) {
    const e = {...note,key:'k'+i}
    s.entries.push(e)
    s.automaticActions(e)
  }
  assert.equal(jobs.length,2)
  assert.equal(s.actionQueue.length,32)
  assert.equal(s.actionSkippedCount,66)
  assert.match(s.runAction('k0','build'),/pending/)
  s.entries[0] = {...note,key:'replacement'}
  for (let i=0; i<34; i++) {
    assert.equal(jobs[i].body.notification.key,'k'+i)
    jobs[i].done({status:'completed'})
    assert.ok(s.actionActive.length <= 2)
  }
  assert.equal(s.entries[0].actionRuns,undefined)
  assert.equal(s.entries[1].actionRuns[0].status,'completed')
  const result = {...note,origin:'action'}
  s.entries.push(result)
  s.automaticActions(result)
  assert.equal(s.matchingActionsFor(result.key).length,0)
  assert.equal(jobs.length,34)
})

test('manual and automatic work share cooldown and rolling limit', async () => {
  const {s,jobs,advance} = await serviceHarness(rule({autoRun:true,cooldownMs:1000,maxPerMinute:2}))
  s.entries = [note]
  assert.equal(s.runAction('k','build'),'')
  jobs[0].done({status:'completed'})
  s.automaticActions(note)
  assert.equal(s.actionSkippedCount,1)
  advance(1000)
  s.automaticActions(note)
  jobs[1].done({status:'completed'})
  advance(1000)
  assert.match(s.runAction('k','build'),/Minute/)
  advance(58000)
  assert.equal(s.runAction('k','build'),'')
})

test('automatic AI dispatches without an approval', async () => {
  const {s,jobs} = await serviceHarness(rule({autoRun:true,action:{type:'default-ai',template:'Explain {{body}}'}}))
  s.entries = [note]
  s.automaticActions(note)
  assert.equal(s.actionApprovals.length,0)
  assert.equal(jobs.length,1)
  assert.equal(jobs[0].body.trigger.mode,'automatic')
})

test('AI approvals expire outside the worker slots and recheck edited rules', async () => {
  const {s,jobs,advance} = await serviceHarness(rule({action:{type:'default-ai',template:'Explain {{summary}}'}}))
  s.entries = [note]
  s.runAction('k','build')
  assert.equal(jobs.length,0)
  assert.ok(s.actionApprovals[0].prompt.includes(JSON.stringify({summary:note.summary})))
  advance(60000)
  assert.match(s.approveAction(s.actionApprovals[0].approvalId),/expired/)
  s.runAction('k','build')
  s.policy.actions.rules[0] = {...s.policy.actions.rules[0],name:'Changed'}
  s.approveAction(s.actionApprovals[0].approvalId)
  assert.equal(jobs.length,0)
  s.runAction('k','build')
  s.approveAction(s.actionApprovals[0].approvalId)
  assert.equal(jobs.length,1)
})

test('fresh muted deliveries run once, while replacement, wake and managed results produce zero runs', async () => {
  const {s,jobs} = await serviceHarness(rule({autoRun:true,cooldownMs:0}))
  s.policy.globalMute.banners = true
  const first = {...note,actions:[],urgency:0}
  s.publishEntry(first,[],false,100000)
  assert.equal(jobs.length,1)
  const replacement = {...first,key:'replacement',snoozedUntil:100}
  s.publishEntry(replacement,[],true,100000)
  s.wakeDueSnoozes()
  jobs[0].done({status:'completed',notify:true,message:'5 words'})
  assert.equal(s.entries[0].origin,'action')
  assert.equal(s.entries[0].body,'5 words')
  assert.equal(s.entries[1].actionRuns,undefined)
  assert.equal(s.matchingActionsFor(s.entries[0].key).length,0)
  assert.equal(jobs.length,1)
  s.entries = [Policy.fromHistoryRecord(Policy.toHistoryRecord(replacement))]
  assert.equal(jobs.length,1)
  assert.equal(s.runAction(replacement.key,'build'),'')
  assert.equal(jobs.length,2)
})
