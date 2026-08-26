# PIAC unit tests

## Running

```bash
lua5.4 tests/run_tests.lua           # run the suite
lua5.4 -lluacov tests/run_tests.lua && luacov   # run with line coverage
```

Requires Lua 5.4 and (for coverage) `luacov`:

```bash
sudo apt-get install -y lua5.4 luarocks liblua5.4-dev
sudo luarocks --lua-version=5.4 --lua-dir=/usr install luacov
```

Run from the repository root, or set `PIAC_ROOT` to it.

## How it works

PIAC is a single in-game script: every function is a `local`, and the file ends
with a boot sequence followed by `while true do ... ic.yield() end`. Requiring it
would therefore hang and there is nothing to import.

`tests/harness.lua` reads the source, truncates it just before the
`-- ==================== BOOT` marker and appends a `return { ... }` table. The
appended code is compiled as part of the same chunk, so it can see every
top-level local; functions are exposed directly and mutable state through
getter/setter closures. The script itself needs no test hooks.

`tests/mocks.lua` provides the game environment (`ss.ui`, `ic`, `util`,
`mem_read`/`mem_write`, `device_list`): device readings are scripted with
`env.set_batch(...)`, writes are recorded in `env.writes` / `env.mem_writes`, and
the UI mock keeps a flat element table so tests can assert on rendered props
(`env.element(id)`) and invoke callbacks (`env.fire("on_click", id, ...)`).
Each `harness.load()` returns a fresh script against a fresh environment.

## Coverage

Baseline was 0% — the repository had no tests. The suite now covers 98.25% of
the script's lines (1571/1599). What is left uncovered:

- the boot sequence and the `while true` main loop (lines 2138-2171), which are
  by construction not loaded by the harness;
- `log_action`'s body, dead while `DEBUG_LOG_ENABLED = false`;
- one unreachable re-populate branch in the dropdown `on_toggle` handler
  (`render_settings` already rebuilds the cache when it is `nil`).

### Known display quirk found while testing

`sDisplayActive = solidForceState ~= nil and solidForceState or (solidOnCount > 0)`
collapses to the `solidOnCount` branch when the force state is `false`, so a
generator that has just been forced off still reads `ON` until the game reports
it stopped. The same pattern is used for the gas generators. Current behaviour is
pinned by a test rather than changed, since this suite is test-only.
