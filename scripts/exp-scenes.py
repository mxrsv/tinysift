"""Temporary MXR-156 measurement; removed before merge."""
import hashlib, importlib.util, os, pathlib, resource, subprocess, sys, time
spec = importlib.util.spec_from_file_location("rs", "scripts/render-scenes.py"); rs = importlib.util.module_from_spec(spec); sys.modules["rs"] = rs; spec.loader.exec_module(rs)
root = pathlib.Path(os.environ["RUNNER_TEMP"])
binaries = {t: str(root / t / "App.app/Contents/MacOS/Tiny") for t in ("release", "debug")}
scenes = subprocess.run(["bash", "-c", "source scripts/scenes.sh; printf '%s\\n' \"${ALL_SCENES[@]}\" | awk '!s[$0]++'"], capture_output=True, text=True).stdout.split()
picked = scenes[::4]; hashes = {}
def cpu():
    r = resource.getrusage(resource.RUSAGE_CHILDREN); return r.ru_utime, r.ru_stime
def render(kind, jobs, names, tag):
    out = root / f"r-{tag}"; out.mkdir()
    u, s = cpu(); t = time.time(); fails = rs.run_all(binaries[kind], out, names, jobs, 120, {}); u2, s2 = cpu(); wall = time.time() - t
    print(f"render {tag} jobs={jobs} n={len(names)} wall={wall:.1f}s per={wall/len(names):.2f} user={u2-u:.0f} sys={s2-s:.0f} fails={len(fails)} {fails[:2]}", flush=True)
    hashes[tag] = {p.stem: hashlib.sha256(p.read_bytes()).hexdigest() for p in out.glob("*.png")}
for name in ("board", "board-review", "settings-general", "popover-calm", "blocks-logos"):
    render("release", 1, [name], "single-" + name)
render("release", 3, picked, "release"); render("debug", 3, picked, "debug"); render("release", 3, picked, "release2")
for b in ("debug", "release2"):
    print("different pictures release", b, [n for n in picked if hashes["release"].get(n) != hashes[b].get(n)], flush=True)
for name in ("board", "board-review"):
    p = subprocess.Popen([binaries["release"], "--snapshot", str(root / "s.png"), name], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    time.sleep(0.15)
    r = subprocess.run(["sample", str(p.pid), "10", "1", "-mayDie", "-file", str(root / f"{name}.sample.txt")], capture_output=True, text=True); p.wait()
    text = (root / f"{name}.sample.txt").read_text() if (root / f"{name}.sample.txt").exists() else r.stdout + r.stderr
    print("SAMPLE", name, len(text)); print("\n".join(text.split("Binary Images")[0].splitlines()[:900]), flush=True)
