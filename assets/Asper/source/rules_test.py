"""Offline check of AsperStalk's rules and DeepPath's routes over many mazes: `python3 rules_test.py <luau executable>`"""
import os, re, subprocess, sys
S = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "..", "src"); rd = lambda p: open(os.path.join(S, p)).read()
def mod(src): return "(function() " + re.sub(r'local (DeepConfig|DeepLayout) = require\(.*?\)\)\n', "", src.replace("--!strict", "")).replace("export type", "type") + "\nend)()\n"
V = """local Vector3 = {} do local M = {} M.__index = function(v, k) if k == "Magnitude" then return math.sqrt(v.X^2+v.Y^2+v.Z^2) elseif k == "Unit" then return v / v.Magnitude end return M[k] end
function Vector3.new(x,y,z) return setmetatable({X=x or 0,Y=y or 0,Z=z or 0}, M) end local n=Vector3.new
M.__add=function(a,b) return n(a.X+b.X,a.Y+b.Y,a.Z+b.Z) end M.__sub=function(a,b) return n(a.X-b.X,a.Y-b.Y,a.Z-b.Z) end M.__unm=function(a) return n(-a.X,-a.Y,-a.Z) end
M.__mul=function(a,b) if type(a)=="number" then a,b=b,a end return n(a.X*b,a.Y*b,a.Z*b) end M.__div=function(a,b) return n(a.X/b,a.Y/b,a.Z/b) end
function M.Dot(a,b) return a.X*b.X+a.Y*b.Y+a.Z*b.Z end function M.Lerp(a,b,t) return a+(b-a)*t end Vector3.zero=n(0,0,0) Vector3.zAxis=n(0,0,1) Vector3.yAxis=n(0,1,0) end
local Color3 = { fromRGB = function() return 0 end }
"""
T = """
assert(AsperStalk.selfTest(AsperConfig.STALK)) print("rules ok")
local n, worst, bad, long, none, slope, steps = 0, 0, 0, 0, 0, 0, 0
for seed = 1, 40 do
 local L = DeepLayout.new(seed * 7919 + 13)
 local pts = {}
 for _, s in DeepPath.samples(L, L:node(seed % 5 - 2, 3).pos, 170) do table.insert(pts, s) end
 math.randomseed(seed)
 for k = 1, 60 do
  local a, b = pts[math.random(#pts)], pts[math.random(#pts)]
  local path, len = DeepPath.route(L, a.pos, b.pos)
  if not path then none += 1 else
   n += 1 assert((path[1].pos - a.pos).Magnitude < 1e-3 and (path[#path].pos - b.pos).Magnitude < 1e-3)
   if len > (a.pos - b.pos).Magnitude * 6 + 160 then long += 1 end
   for i = 2, #path do local p, q = path[i-1].pos, path[i].pos local m = (q - p).Magnitude
    local h = math.sqrt((q.X-p.X)^2+(q.Z-p.Z)^2) if h > 2 then slope = math.max(slope, math.abs(q.Y-p.Y)/h) end
    for j = 0, math.ceil(m / 2) do local w = p:Lerp(q, m > 0 and math.min(1, j * 2 / m) or 0) local at = DeepPath.locate(L, w) steps += 1 worst = math.max(worst, at.out) if at.out > 0.3 then bad += 1 end end end
  end
 end
end
-- asking the way again every few steps, as he does, must still get him there
local tried, stuck = 0, 0
for seed = 1, 30 do
 local L = DeepLayout.new(seed * 104729 + 7) local pts = DeepPath.samples(L, L:node(seed % 5 - 2, 3).pos, 120) math.randomseed(seed)
 for k = 1, 25 do
  local at, goal = pts[math.random(#pts)].pos, pts[math.random(#pts)].pos local _, len = DeepPath.route(L, at, goal) local walked = 0 tried += 1
  while (goal - at).Magnitude > 1 and walked < len * 1.5 + 30 do
   local path = DeepPath.route(L, at, goal) local go = 7
   for i = 2, #path do local d = path[i].pos - at local m = d.Magnitude if m >= go then at += d / m * go go = 0 break end at = path[i].pos go -= m end
   walked += 7 - go if go == 7 then walked += 7 end
  end
  if (goal - at).Magnitude > 1 then stuck += 1 end
 end
end
print(("re-planned walks %d, never arrived %d"):format(tried, stuck)) assert(stuck == 0)
print(("routes %d, none %d, points %d, in the rock %d (worst %.2f studs), roundabout %d, steepest %.2f"):format(n, none, steps, bad, worst, long, slope))
assert(none == 0 and worst < 1.5 and bad < 20) -- (he cuts a corner at the mouth of a passage now and then; AsperBody:detour checks the real rock)
"""
src = V + "local DeepConfig = " + mod(rd("ReplicatedStorage/DeepConfig.luau")) + "local DeepLayout = " + mod(rd("ReplicatedStorage/DeepLayout.luau")) + "local DeepPath = " + mod(rd("ReplicatedStorage/DeepPath.luau")) + "local AsperConfig = " + mod(rd("ReplicatedStorage/AsperConfig.luau")) + "local AsperStalk = " + mod(rd("ServerScriptService/AsperStalk.luau")) + T
open("/tmp/asper_test.luau", "w").write(src); sys.exit(subprocess.run([sys.argv[1], "/tmp/asper_test.luau"]).returncode)
