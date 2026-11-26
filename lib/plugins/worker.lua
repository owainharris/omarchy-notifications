local json = dofile(arg[1])
local output = io.stdout
io.output(io.stderr)
print = function(...) local words = {...}; for i,v in ipairs(words) do words[i]=tostring(v) end; io.stderr:write(table.concat(words," "), "\n") end
local function send(t) output:write(json.encode(t), "\n"); output:flush() end
local function read() local line=io.stdin:read("*l"); if not line then os.exit() end; return json.decode(line) end
local seq = 0
local function call(method, ...)
  seq = seq + 1
  send({method=method,args={...},id=seq})
  local reply=read()
  assert(reply.id == seq, "mismatched reply")
  return reply.value, reply.error
end
local handlers, subs = {}, {}
events = {on=function(name, fn)
  assert(({["notification.created"]=true,["notification.updated"]=true,["settings.changed"]=true})[name] and type(fn)=="function")
  local slot={fn=fn}
  subs[name]=subs[name] or {}
  assert(call("events.subscribe", name, true))
  table.insert(subs[name],slot)
  return {dispose=function()
    slot.fn=nil
    for _, other in ipairs(subs[name]) do if other.fn then return end end
    assert(call("events.subscribe", name, false))
  end}
end}
commands = {handle=function(id,fn) assert(type(fn)=="function"); assert(call("commands.handle", id)); handlers[id]=fn end}
for namespace,methods in pairs({ui={"update"},settings={"get"},storage={"get","set","delete"},notifications={"post"},shortcuts={"register"},approvals={"resolve"}}) do
  _G[namespace]={}
  for _,method in ipairs(methods) do
    _G[namespace][method]=function(...) return call(namespace.."."..method,...) end
  end
end
send({api=1})
local init=read()
assert(init.api==1)
dofile(arg[2])
send({ready=true})
while true do
  local msg=read()
  if msg.command then assert(handlers[msg.command],"Unhandled command")(msg.data)
  else for _,slot in ipairs(subs[msg.event] or {}) do if slot.fn then slot.fn(json.decode(json.encode(msg.data))) end end end
  send({done=msg.id})
end
