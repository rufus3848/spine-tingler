"""Asper's scripts as one model file (a rojo build), to bring them into Studio in one go: `python3 pack.py <rojo> out.rbxm [AsperHunt=other_file]`"""
import json, os, subprocess, sys
S = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "..", "src")); swap = dict(a.split("=") for a in sys.argv[3:])
FILES = {"ReplicatedStorage": ["AsperConfig.luau", "AsperSound.luau", "AsperVisions.luau", "DeepPath.luau", "AsperClipData", "ObserverClipData"], "ServerScriptService": ["AsperStalk.luau", "AsperBody.luau", "AsperHunt.luau", "AsperAI.server.luau"], "StarterPlayerScripts": ["AsperClient.client.luau"]}
tree = {"$className": "Model"}
for where, names in FILES.items(): tree[where] = {"$className": "Folder", **{n.split(".")[0]: {"$path": swap.get(n.split(".")[0]) or os.path.join(S, where, n)} for n in names}}
json.dump({"name": "AsperScripts", "tree": tree}, open("/tmp/asper.project.json", "w")); subprocess.run([sys.argv[1], "build", "/tmp/asper.project.json", "-o", sys.argv[2]], check=True)
