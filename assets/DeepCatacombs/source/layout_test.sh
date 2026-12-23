python3 - <<'P'
cfg=open('/root/src/DeepConfig.luau').read(); lay=open('/root/src/DeepLayout.luau').read(); v=open('/root/src/test_layout.luau').read()
body='local function vecmod() %s end\nlocal Vector3 = vecmod()\nlocal Color3 = {fromRGB=function() return 0 end}\nlocal DeepConfig = (function() %s end)()\nlocal DeepLayout = (function() %s end)()\n'%(v,cfg,re.sub('x','x',lay) if 0 else lay.replace('--!strict','').replace('local DeepConfig = require(script.Parent:WaitForChild("DeepConfig"))','').replace('export type','type'))
open('/root/src/_t.luau','w').write(body+open('/root/src/_test_body.luau').read())
P
~/luau/luau /root/src/_t.luau
