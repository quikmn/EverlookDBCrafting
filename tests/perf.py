"""Time one completed craft offline: python -P tests/perf.py"""
import os
from lupa import lua51

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__))).replace("\\", "/")
lua = lua51.LuaRuntime(unpack_returned_tuples=True)
with open(f"{ROOT}/tests/wowmock.lua", encoding="utf-8") as f:
    lua.execute(f.read())
with open(f"{ROOT}/tests/perf.lua", encoding="utf-8") as f:
    run = lua.execute("return function(...) local f = assert(loadstring(...)); return f end")(f.read())
raise SystemExit(1 if run(ROOT, False) else 0)
