# Implementing an environment wrapper for Bridge

Instructions for an AI/engineer building the **trainer side** that collects
experience from one or more Bridge environments. The canonical reference
implementation of the protocol is
`~/Godot/godot_rl_agents/godot_rl/core/godot_env.py` (class `GodotEnv`) —
read it alongside this guide. This document specifies exactly what Bridge sends
and expects, plus how to scale to several environments.

> **You usually do not need to reimplement the socket layer.** `GodotEnv`
> already speaks this protocol and works with Bridge unchanged. Prefer to *wrap*
> it (Section 6). The wire spec (Sections 3–5) is here so you can reimplement or
> debug it if your trainer can't depend on `godot_rl`.

---

## 1. Mental model: process = a vector of N environments

A single Bridge process hosts `N` agents (`AIController3D` nodes), each in its own
self-contained world. The `Sync` node discovers all of them and treats them as a
**vector**: it sends observations / rewards / dones as **arrays of length N**.

- `N` comes from `main.gd::NUM_ENVS` (default 4) or the `--n_envs=<N>`
  launch argument. The handshake reports it as `n_agents`.
- For more throughput, launch **K processes** (one per collector thread / Ray
  actor), each on its own TCP port. **Total environments = K × N.**

So a "wrapper that uses several Bridge environments" has two layers:

1. **Per-process** vector env over `N` agents (this is exactly `GodotEnv`).
2. **Vectorized aggregator** over `K` processes (Section 7) — stack the K arrays.

---

## 2. Launching a Bridge process

Connection model: **the trainer is the TCP server.** It binds a port and listens;
the Bridge process connects out to it. Launch the exported binary
(`build/bridge.x86_64`, see `README.md`) with:

| Argument | Read by | Meaning |
|---|---|---|
| `--port=<P>` | `sync.gd` | Port to connect back to (default `11008`). One per process. |
| `--game=<name>` | `main.gd` | The game to run (default `bridge`). |
| `--n_envs=<N>` | `main.gd` | In-process environment count (specific to this project). |
| `--speedup=<S>` | `sync.gd` | Multiplies physics tick rate + time scale (faster collection). |
| `--action_repeat=<R>` | `sync.gd` | Apply each action for R physics frames (default 1 in Bridge). |
| `--env_seed=<seed>` | `sync.gd` | RNG seed for terrain / cube placement. |
| `--map_seed=<seed>` | `main.gd` | The same map in every environment and episode. Leave it out for training. |
| `--headless` | engine | Run with no window. |
| `--disable-render-loop` | engine | Skip rendering (training). |

Example for collector `i`:

```bash
build/bridge.x86_64 --headless --disable-render-loop \
    --port=$((11008 + i)) --n_envs=8 --speedup=8 --env_seed=$i
```

`GodotEnv` builds this command for you; any unknown `kwarg` you pass is forwarded
as `--key=value`, which is how `n_envs=8` reaches `main.gd`.

---

## 3. Wire protocol

**Framing (both directions):** a 4-byte **little-endian** unsigned length, then
that many bytes of **UTF-8 JSON**. (See `_send_string` / `_get_data` in
`godot_env.py`; Godot's `StreamPeer.put_string`/`get_string` use the same
length-prefixed format.)

**Sequence** (trainer = server; messages the trainer sends are marked →, replies
from Bridge ←):

1. Accept the TCP connection.
2. → `{"type":"handshake","major_version":"0","minor_version":"7"}`
   (use the versions from `GodotEnv.MAJOR_VERSION/MINOR_VERSION`, which must match
   `sync.gd`'s; a mismatch only logs a warning).
3. → `{"type":"env_info"}`
   ← `{"type":"env_info","n_agents":N,"observation_space":[...],"action_space":[...],"agent_policy_names":[...]}`
   The space arrays have one entry **per agent** (all identical for Bridge).
4. Then loop with `reset` / `action` and read the matching reply (Section 4).
5. → `{"type":"close"}` to shut the process down.

---

## 4. Stepping & resetting

**Reset all agents:**

- → `{"type":"reset"}`
- ← `{"type":"reset","obs":[obs_0, …, obs_{N-1}],"info":[…]}`

**Step:**

- → `{"type":"action","action":<actions>}` (encoding in Section 5)
- ← `{"type":"step","obs":[…],"reward":[r_0,…],"done":[d_0,…],"info":[…]}`

`obs`, `reward`, `done`, `info` are all **length-N arrays**, index = agent.
`reward` is float, `done` is bool. (`GodotEnv.step_recv` returns
`done` for both the `terminated` and `truncated` slots; `info` tells them apart,
see below.)

**Autoreset semantics — important.** Bridge resets each sub-env **internally** the
moment that agent reports `done`: on a win, a collapse, when the blocks run out, or when the episode runs
longer than 1000 steps (`reset_after` in the addon's `AIController3D`).
`rl_agent_controller.gd::reset()` rebuilds that env's terrain + clears blocks.
You do **not** send a per-index reset. Treat it like a Gym auto-resetting vector
env: when `done[i]` is true, the `obs[i]` in that same reply already belongs to
env `i`'s **new** episode. Bookkeep the terminal transition on your side from the
`done` flag. (There is a known timing caveat flagged in `sync.gd:220`; the behavior
matches stock `godot_rl`, so reuse its conventions rather than inventing new ones.)
A `{"type":"reset"}` message resets **all** agents at once.

**`info`** says why an episode ended. Both values are false in every reply where
`done[i]` is false.

| Episode ended by | `is_success` | `timeout` |
|---|---|---|
| win | true | false |
| collapse | false | false |
| no blocks left | false | false |
| step limit | false | true |

A timeout is a truncation, not a result of the last action. The final observation of an
episode is never sent, whatever ended it.

---

## 5. Bridge's observation & action spaces

**Action space** (per agent): `{"act": {"size": 6, "action_type": "discrete"}}`
— a single `Discrete(6)`:

| value | effect |
|---|---|
| 0 / 1 | move cursor −x / +x |
| 2 / 3 | move cursor −z / +z |
| 4 | toggle block type (plate ↔ support) |
| 5 | place current block |

Every action changes the state, except placing while the blocks are not stable or when none are left:

- A cursor that moves past the edge of the terrain goes on at the opposite edge.
- A block can be placed on every column, in any order of types. It appears directly on top of the
  highest block, cube or ground of the column. Blocks can't be removed.
- An episode has 130 blocks, plates and supports together (`board.gd::MAX_BLOCKS`). After the last
  one, action 5 does nothing and `vector[8]` is 0. If the cubes are not linked once all blocks are
  stable, the episode ends as a loss. The number of blocks left is not in the observation.
- After a placement, the next block can be placed only when every block has stayed at or below
  0.15 m/s for 0.25 s without a break, which takes at least 15 physics frames. Until then action 5
  does nothing, and `vector[8]` is 0. The other actions work, and the steps count toward the step
  limit.

The bridge is complete when a chain of plates links the cubes. Only the uppermost
plate of each column counts, even if supports stand on it. Two of them are linked when their columns are
side by side and their heights differ by at most two layers (0.2 m), at any height. What counts is the
height where they were placed. A cube is linked to the uppermost plate of a column beside it if that
plate is at most two layers lower or higher than the cube's top. So a bridge can rise and fall in steps
of up to two layers, and one more plate on a finished bridge can break the link. Columns that touch only
at a corner don't link. To win, the structure must then stay still for 10 seconds. A block that moves more than 0.2 m from its place is a collapse.

**Action encoding on the wire.** The `action` field is a list **per agent** of
action-head dicts: `[{"act": 3}, {"act": 0}, …]` (length N, values are plain
ints). If you use `GodotEnv.step(action)`, it expects `action` as
`action[head][agent]` (one inner list per head) and transposes it for you — Bridge
has a single head, so pass `[[a_0, a_1, …, a_{N-1}]]`.

**The map.** A river runs along z between two flat banks, and one cube stands on each bank, right
at the river. The deck is the level of the cube tops.

**Observation space** (per agent), two parts:

```
{"grid_2d": {"size": [65, 25, 25], "space": "box"}, "vector": {"size": [9], "space": "box"}}
```

**`grid_2d`** is a 3D grid with the type of what fills each cell. Because the key contains `"2d"`,
the value on the wire is a **hex-encoded uint8 buffer**, not a JSON array. `GodotEnv` decodes it to
the shape above. By hand:

```python
import numpy as np
grid = np.frombuffer(bytes.fromhex(hex_string), dtype=np.uint8).reshape(65, 25, 25)
# C order: grid[layer, z, x], layer 0 is the lowest
```

A cell is 1 m × 1 m wide and 0.1 m high: a plate fills 1 cell, a support 10. The grid covers the
whole map, in **local** cells, so an environment's world offset doesn't change it. Its height is
counted from the deck: a plate level with the cube tops is always in layer 60 (`DECK_LAYER`). Layers 0 to 59
are below the deck, and layers 61 to 64 are above it. What is higher is not shown.

| value | cell |
|---|---|
| 0 | empty |
| 1 | ground |
| 2 | cube (blue and red look the same) |
| 3 | empty, but the next block would fill it: 1 cell for a plate, up to 10 for a support |
| 4 | uppermost plate of its column, linked to a cube by a chain of such plates |
| 5 | any other plate |
| 6 | support |

**`vector`** is a JSON array of 9 floats:

| index | value | range |
|---|---|---|
| 0, 1 | cursor x and z, divided by 24 | 0 to 1 |
| 2 | bottom of the next block, in layers above the deck layer, divided by 65 | −1 to 1 |
| 3 | selected block type: 0 = plate, 1 = support | 0 to 1 |
| 4 | largest distance of a block from the place where it was put, in m | 0 to 1 |
| 5 | largest speed of a block, in m/s | 0 to 1 |
| 6 | time that the finished bridge has stood still, as a fraction of the 10 s it has to | 0 to 1 |
| 7 | steps left, as a fraction of the step limit | 0 to 1 |
| 8 | 1 if a block can be placed now, 0 if the blocks are not stable yet or none are left | 0 or 1 |

**Caveats for training on this:**

- **The cell values are categories, not amounts.** Turn them into one-hot channels (7 per cell) or an
  embedding before the first convolution.
- **The layers can be used in two ways:** as the depth of a 3D convolution, or as channels of a 2D
  convolution, which is usually cheaper.
- **The deepest ground can lie just below the grid.** A column that is empty down to layer 0 has its
  ground directly under it.
- **The grid shows where blocks were placed,** not where they are after they moved. Only the vector
  shows motion.
- **Not in the obs:** `compute_gap`. Win / loss surface only via the `done` flag and
  `info.is_success` (Section 4).

---

## 6. Reuse `GodotEnv` for one process (recommended)

```python
from godot_rl.core.godot_env import GodotEnv

env = GodotEnv(
    env_path="…/godot-construction-envs/build/bridge",  # no suffix; .x86_64 appended on Linux
    port=11008,
    n_envs=8,                # forwarded as --n_envs=8
    speedup=8,
    show_window=False,       # adds --headless --disable-render-loop
    convert_action_space=False,
)
assert env.num_envs == 8            # == n_agents reported by Bridge
obs, info = env.reset()             # obs: list of {"grid_2d": np.uint8[65,25,25], "vector": [9 floats]}
action = [[a for _ in range(env.num_envs)]]   # one head, N agents
obs, reward, term, trunc, info = env.step(action)
env.close()
```

`env_path=None` connects to an editor session (press Play) instead of launching a
binary — handy for debugging, single process only.

---

## 7. Several environments: K collectors × N agents

Each collector owns one `GodotEnv` on a distinct port; aggregate their arrays.
The worked, correct reference for this is
`godot_rl/wrappers/stable_baselines_wrapper.py` (`StableBaselinesGodotEnv`) —
**copy its `step` plumbing rather than reinventing it.** The skeleton below is
schematic, to show the structure (ports, send-all-then-recv-all, flat
aggregation); the action-packing detail is deliberately left to Section 5 /
the SB3 wrapper:

```python
BASE_PORT = 11008

class BridgeVecEnv:
    """K Bridge processes × N in-process agents -> a flat vector of K*N envs."""
    def __init__(self, env_path, collectors=4, n_envs=8, **kw):
        self.envs = [
            GodotEnv(env_path=env_path, port=BASE_PORT + i, seed=i,
                     n_envs=n_envs, show_window=False,
                     convert_action_space=False, **kw)
            for i in range(collectors)
        ]
        self.num_envs = sum(e.num_envs for e in self.envs)
        self.per = self.envs[0].num_envs   # agents per process (== n_envs)

    def step(self, action):
        # Overlap network I/O: send to all, then receive from all. `action` must
        # be sliced/packed per collector in the layout GodotEnv.step expects
        # (Section 5 / StableBaselinesGodotEnv) — not shown here.
        for i, e in enumerate(self.envs):
            e.step_send(self._slice_for(action, i))
        obs, rew, term, trunc, info = [], [], [], [], []
        for e in self.envs:
            o, r, t, tr, inf = e.step_recv()
            obs += o; rew += r; term += t; trunc += tr; info += inf
        return obs, rew, term, trunc, info
```

- **Ports:** `BASE_PORT + collector_index`. Keep them unique across the whole
  trainer (Ray: derive from `worker_index`).
- **Threads vs Ray:** the per-collector body is identical — wrap `GodotEnv` in a
  `threading.Thread` target, or a `@ray.remote` actor. Sends/recvs overlap, so a
  thread blocked on a socket releases the GIL.
- **Action packing (`_slice_for`):** give each collector its `N`-agent slice in
  the same heads-major layout `GodotEnv.step` wants (Section 5). Mirror
  `StableBaselinesGodotEnv.step`, which slices `action[i*N:(i+1)*N]` from the
  policy's batched output.
- **Spaces:** every agent in every process has the same obs/action space, so the
  flat vector is homogeneous.

---

## 8. Checklist

- [ ] Build the binary (`README.md` → "Building the binary for a trainer").
- [ ] Trainer listens on `BASE_PORT + i`; launch one binary per collector with a
      matching `--port`.
- [ ] Handshake → `env_info`; read `n_agents` as the per-process env count.
- [ ] Decode `grid_2d` from hex to `uint8[65,25,25]`; send actions as per-agent
      `{"act": int}` (or `[[…]]` heads-major via `GodotEnv.step`).
- [ ] Treat each sub-env as auto-resetting on its `done`; full `reset` resets all.
- [ ] Aggregate K processes into one flat `K×N` vector.
