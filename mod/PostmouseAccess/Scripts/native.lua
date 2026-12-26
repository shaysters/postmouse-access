-- Calls into the bridge's native code (pm_native.c) and waits for its reply.
-- Run only on the game thread: the game stays paused until the reply comes,
-- which is what makes the native engine calls safe.
local Native = {}

local Speech = require("speech")
local REPLY = "\\\\.\\pipe\\PostmouseAccessReply"

-- UObject::ProcessEvent's slot in the vtable for UE 4.26.
Native.PE_INDEX = 68

function Native.addr(obj) return string.format("%x", obj:GetAddress()) end

function Native.tracer_args()
  local cdo = StaticFindObject("/Script/Engine.Default__KismetSystemLibrary")
  local fn = StaticFindObject("/Script/Engine.KismetSystemLibrary:LineTraceSingle")
  local pc = FindFirstOf("BP_PC_C")
  local ctx = pc and pc.Pawn
  if not cdo or not fn or not ctx then return nil end
  return Native.addr(cdo) .. "," .. Native.addr(fn) .. "," .. Native.addr(ctx) .. "," .. Native.PE_INDEX
end

-- Send a command and block until the reply line arrives (or timeout seconds).
function Native.call(cmd, timeout)
  Speech.raw(cmd)
  local deadline = os.clock() + (timeout or 30)
  local f
  repeat
    f = io.open(REPLY, "rb")
  until f or os.clock() > deadline
  if not f then return nil, "no reply" end
  local line = f:read("l")
  f:close()
  return line
end

-- Run a command on the game thread: write it to job.txt, call the bridge's
-- pm_job C function (from package.loadlib), read job_out.txt.
local jobFn, binDir = nil, nil
function Native.set_dir(dir) binDir = dir .. "bin" .. string.char(92) end
-- Keeps UE4SS's hooks from crashing the game (see on_fault in pm_native.c).
function Native.guard()
  local fn, err = package.loadlib(binDir .. "pm_speech.dll", "pm_guard")
  if not fn then return nil, tostring(err) end
  fn()
  return true
end

function Native.job(cmd)
  if not binDir then return nil, "no dir" end
  if not jobFn then
    local fn, err = package.loadlib(binDir .. "pm_speech.dll", "pm_job")
    if not fn then return nil, "loadlib: " .. tostring(err) end
    jobFn = fn
  end
  local f = io.open(binDir .. "job.txt", "wb")
  if not f then return nil, "cannot write job.txt" end
  f:write(cmd)
  f:close()
  os.remove(binDir .. "job_out.txt")
  jobFn()
  local o = io.open(binDir .. "job_out.txt", "rb")
  if not o then return nil, "no output" end
  local r = o:read("a")
  o:close()
  return (r:gsub("%s+$", ""))
end

return Native
