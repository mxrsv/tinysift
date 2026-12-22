"""Temporary MXR-156 measurement; removed before merge."""
import hashlib, os, pathlib, resource, shutil, subprocess, sys, time
sys.path.insert(0, "scripts")
import importlib.util
spec = importlib.util.spec_from_file_location("rs", "scripts/render-scenes.py"); rs = importlib.util.module_from_spec(spec); sys.modules["rs"] = rs; spec.loader.exec_module(rs)
binary = os.path.abspath("macos/.build/TinySift Dev.app/Contents/MacOS/Tiny")
scenes = subprocess.run(["bash", "-c", "source scripts/scenes.sh; printf '%s\\n' \"${ALL_SCENES[@]}\" | awk '!s[$0]++'"], capture_output=True, text=True).stdout.split()
picked = scenes[::6]
print("cpus", os.cpu_count(), subprocess.run("sysctl -n hw.perflevel0.physicalcpu hw.ncpu hw.memsize", shell=True, capture_output=True, text=True).stdout.split(), "scenes", len(scenes), len(picked), flush=True)
root = pathlib.Path(os.environ["RUNNER_TEMP"]); hashes = {}
def cpu():
    r = resource.getrusage(resource.RUSAGE_CHILDREN); return r.ru_utime, r.ru_stime
def render(jobs, names, tag):
    out = root / f"r-{tag}"; out.mkdir()
    u, s = cpu(); t = time.time()
    fails = rs.run_all(binary, out, names, jobs, 120, {})
    u2, s2 = cpu(); wall = time.time() - t
    print(f"render {tag} jobs={jobs} n={len(names)} wall={wall:.1f}s per={wall/len(names):.2f} user={u2-u:.0f} sys={s2-s:.0f} fails={len(fails)}", flush=True)
    hashes[tag] = {p.stem: hashlib.sha256(p.read_bytes()).hexdigest() for p in out.glob("*.png")}
    return out
render(1, picked[:4], "one")
three = render(3, picked, "j3"); render(6, picked, "j6"); render(10, picked, "j10"); render(3, picked, "j3b")
for a, b in [("j3", "j3b"), ("j3", "j6"), ("j3", "j10")]:
    print("different pictures", a, b, [n for n in hashes[a] if hashes[a][n] != hashes[b].get(n)], flush=True)
def ocr(folders, tag):
    u, s = cpu(); t = time.time()
    ps = [subprocess.Popen([binary, "--read-scene-text", str(f)], stdout=open(root / f"o-{tag}-{i}", "w"), stderr=subprocess.DEVNULL) for i, f in enumerate(folders)]
    codes = [p.wait() for p in ps]
    u2, s2 = cpu()
    print(f"ocr {tag} procs={len(folders)} wall={time.time()-t:.1f}s user={u2-u:.0f} sys={s2-s:.0f} codes={codes}", flush=True)
ocr([three], "cold"); ocr([three], "warm")
parts = []
for i in range(3):
    d = root / f"part{i}"; d.mkdir(); parts.append(d)
for i, n in enumerate(sorted(hashes["j3"])):
    for x in (".png", ".scene.txt"): shutil.copy(three / (n + x), parts[i % 3])
ocr(parts, "split")
def blocks(paths):
    return sorted(b for p in paths for b in p.read_text().split("Scene: ")[1:])
print("split reads the same:", blocks([root / "o-warm-0"]) == blocks([root / f"o-split-{i}" for i in range(3)]))
p = subprocess.Popen([binary, "--snapshot", str(root / "s.png"), "board"], stdout=subprocess.DEVNULL)
subprocess.run(["sample", str(p.pid), "8", "2", "-mayDie", "-file", str(root / "sample.txt")], capture_output=True); p.wait()
print("\n".join((root / "sample.txt").read_text().splitlines()[:260]))
