
local cross=function(o,a,b) return (a.X-o.X)*(b.Z-o.Z)-(a.Z-o.Z)*(b.X-o.X) end
local function hit(p,q,a,b) local d1,d2,d3,d4=cross(a,b,p),cross(a,b,q),cross(p,q,a),cross(p,q,b) return d1*d2<0 and d3*d4<0 end
local function dseg(p,a,b) local ab=b-a ab=Vector3.new(ab.X,0,ab.Z) local t=math.clamp((Vector3.new(p.X-a.X,0,p.Z-a.Z)):Dot(ab)/math.max(1e-6,ab:Dot(ab)),0,1) local q=Vector3.new(a.X+ab.X*t-p.X,0,a.Z+ab.Z*t-p.Z) return q.Magnitude end
local tot={cells=0,walls=0,cross=0,hub=0,foreign=0,steep=0,maxslope=0,minang=9,minlen=99,unreach=0,wet=0,mindepth=0,gap=0} local pois,deg={}, {} local examples={}
local function note(k,...) tot[k]+=1 if tot[k]<=4 then table.insert(examples,k.." "..table.concat({...}," ")) end end
for seed=1,40 do
 local L=DeepLayout.new(seed*7919+13) local R=11
 local cells={} for x=-R,R do for y=0,R do table.insert(cells,L:node(x,y)) end end
 -- determinism, any order
 local L2=DeepLayout.new(seed*7919+13) local n2=L2:node(5,7) assert((n2.pos-L:node(5,7).pos).Magnitude==0 and n2.poi==L:node(5,7).poi)
 -- reach: flood over open links
 local seen,q={["0,0"]=true},{{0,0}} while #q>0 do local c=table.remove(q) for _,s in {{1,0},{0,1},{-1,0},{0,-1}} do local x,y=c[1]+s[1],c[2]+s[2] if math.abs(x)<=R and y>=0 and y<=R and L:link(c[1],c[2],x,y)=="open" and not seen[x..","..y] then seen[x..","..y]=true table.insert(q,{x,y}) end end end
 local W={} for _,n in cells do W[n.key]=L:walls(n) end
 for _,n in cells do
  tot.cells+=1 pois[n.poi]=(pois[n.poi] or 0)+1 deg[n.exits]=(deg[n.exits] or 0)+1 if n.wet then tot.wet+=1 tot.mindepth=math.min(tot.mindepth,n.pos.Y) end
  if not seen[n.key] then note("unreach",seed,n.key) end
  local inner=math.abs(n.x)<R and n.y<R
  for i,a in n.arms do local b=n.arms[i%#n.arms+1] if #n.arms>1 then local d=(b.theta-a.theta)%(2*math.pi) tot.minang=math.min(tot.minang,d) end tot.minlen=math.min(tot.minlen,a.len-n.radius)
   local sl=math.abs(a.y-n.pos.Y)/(a.len-a.slopeFrom) tot.maxslope=math.max(tot.maxslope,sl) if sl>.42 then note("steep",seed,n.key,sl) end end
  if inner then
   for dx=-1,1 do for dy=-1,1 do local w=W[(n.x+dx)..","..(n.y+dy)] if w then for _,s in w do
     for _,a in n.arms do if not a.entry and hit(n.pos,n.pos+(Vector3.new(a.stop.X,0,a.stop.Z)-Vector3.new(n.pos.X,0,n.pos.Z))*.98,s.a,s.b) then note("cross",seed,n.key,dx,dy,n.radius,(function() local o={} for _,a in n.arms do table.insert(o,string.format("%.2f/%.1f/%.0f%s",a.theta,a.half,a.len,a.blocked and "x" or "")) end return table.concat(o," ") end)()) end
        -- a foreign wall standing inside this passage
        if (dx~=0 or dy~=0) and not a.blocked then for t=.1,.9,.1 do local p=n.pos:Lerp(Vector3.new(a.stop.X,0,a.stop.Z),t) if dseg(p,s.a,s.b)<a.half*.9 then note("foreign",seed,n.key,dx,dy,a.kind,n.poi) break end end end end
     if dseg(n.pos,s.a,s.b)<math.min(n.radius*.9, (dx==0 and dy==0) and 1.5 or 99) then note("hub",seed,n.key,dx,dy,n.poi,n.radius,dseg(n.pos,s.a,s.b),#n.arms,(function() local o={} for _,a in n.arms do table.insert(o,string.format("%.2f/%.1f/%.0f%s",a.theta,a.half,a.len,a.blocked and "x" or "")) end return table.concat(o," ") end)()) end
   end end end end
   -- the two halves of every passage meet
   for _,a in n.arms do if a.to and not a.blocked then local m=L:node(a.to[1],a.to[2]) local ok=false for _,b in m.arms do if b.to and b.to[1]==n.x and b.to[2]==n.y then ok=(b.stop-a.stop).Magnitude<1e-6 and b.half==a.half and b.height==a.height end end if not ok then note("gap",seed,n.key) end end end
  end
  tot.walls+=#W[n.key]
 end
 local f=L:faceCells() assert(#f==5) local s={} for _,c in f do local n=L:node(c[1],c[2]) assert(n.face and seen[n.key]) s[n.key]=true if n.wet then table.insert(examples,"wet face "..seed) end if n.exits>3 then table.insert(examples,"busy face "..seed.." "..n.exits) end end local k=0 for _ in s do k+=1 end assert(k==5)
end
for k,v in tot do print(k,v) end print("--") for k,v in pois do print(k,v) end print("--") for k,v in deg do print("exits",k,v) end for _,e in examples do print(e) end
