# Dragon Island repository guide

## What this is

Offline single-player iOS game (Swift + SpriteKit + SwiftUI), iOS 18 minimum,
landscape only, iPhone and iPad. The active app lives in `DragonIsland/`.
Other folders (`server.py`, `nfl-stats`, `OpenHandsClient`,
`dc-legacy-private-server`) are unrelated experiments.

Everything below, including the hard rules, applies only to `DragonIsland/`.
`OpenHandsClient/` is a separate app with its own conventions; do not apply the
`DragonIsland` rules to it.

## Hard rules

- Keep every `.swift` file under 250 lines. Check with
  `wc -l DragonIsland/**/*.swift DragonIsland/*.swift`.
- Game definitions, element lists, habitat mappings and sprite metadata live in
  JSON under `DragonIsland/Resources/GameData/` or `tools/data/`.
- Never hand-write sprite coordinates. `tools/slice_assets.py` derives every
  frame from the source sheets using `manifest.json` plus alpha projection.
- Do not run `xcodebuild` in the Linux workspace. Validate Swift by review and
  let GitHub Actions build on macOS.
- UI stays uncluttered: no popup spam, promo banners, battle passes or
  live-ops calendars.

## Common commands

```bash
# Slice art + rebuild JSON (needs assets_input/dragon_game_assets_v3.zip)
python3 tools/slice_assets.py
python3 tools/slice_assets.py --report     # geometry only

# Inspect project spec / workflow syntax
python3 -c "import yaml; yaml.safe_load(open('project.yml'))"

# On macOS only
xcodegen generate
xcodebuild -project DragonIsland.xcodeproj -scheme DragonIsland \
  -sdk iphonesimulator -configuration Debug build
```

## Asset pipeline notes

- Source sheets are 4 rows × 6 columns for dragons: idle, walk, fly, action.
- `build_matte` keeps soft alpha near solid art and drops wide painted shadows,
  then un-blends colour to avoid a light halo.
- `strip_grid_lines` removes 1–3 px rules; animation crops are inset by 3 px so
  a cell rule never becomes a frame edge stripe.
- Every animation frame shares one canvas per dragon so SpriteKit texture swaps
  do not jitter.
- JSON output is deterministic; rerunning the script should produce the same
  names and order. `--keep` preserves existing imageset folders.

## iOS conventions

- `GameStateStore` is the single source of truth; it saves atomically to
  Application Support (`DragonIsland/island_save.json`) and reseeds on schema
  mismatch while keeping a `*.corrupt.json` backup.
- `IslandScene` owns the `SKCameraNode` and all touch handling. `IslandGrid`
  converts between tiles and isometric points. `IslandWorldBuilder` only turns
  save records into nodes.
- Sprite names follow `dragon_<id>_<state>_<frame>`, `habitat_<element>`,
  `building_<name>`, `farm_<stage>`, `indicator_<name>`, `icon_<name>`,
  `badge_<element>`, `island_starter_<n>`.
- `SpriteSheetLoader` reads `sprite_manifest.json`; if you add art, update the
  manifest and loader lookups together.
- Battle maths is pure in `Game/BattleEngine.swift`; `Game/BattleSession.swift`
  drives turns and payout. Every balance number (team size, element modifiers,
  cooldowns, XP and gold/food) lives in `Resources/GameData/battle_rules.json`.
- `TopHudView` opens `BattleView`; a win calls
  `GameStateStore.applyBattleRewards` and saves through the store.

## CI

`.github/workflows/build-ipa.yml` uses `macos-latest`, installs XcodeGen, builds
an unsigned Release app and uploads `DragonIsland-unsigned.ipa`. Signed-archive
steps and the required secrets are documented in comments at the bottom.

## OpenHandsClient (iOS client for the OpenHands V1 API)

`OpenHandsClient/` is a separate SwiftUI app (iOS 17, XcodeGen, display name
"Hands"). It talks to a running OpenHands server, not to the game. Build it on
macOS with `cd OpenHandsClient && xcodegen generate`, then open
`OpenHandsClient.xcodeproj` and sign with a personal team.

Verified server behaviour (self-hosted V1, checked against `/openapi.json`):

- Conversation ids are 32-char hex strings; `?ids=` accepts them directly.
- `POST /api/v1/app-conversations` takes `title`, `llm_model` and
  `initial_message` (`role`/`content`/`run`) and returns a start task. Poll
  `GET /api/v1/app-conversations/start-tasks?ids=<task>`; an already-consumed
  task returns `[null]`.
- `DELETE /api/v1/app-conversations/{id}` deletes the conversation and cleans
  up its sandbox when no other conversation shares it. This is the "close"
  action, and it also works for archived (`sandbox_status: MISSING`) records.
- `POST /api/v1/app-conversations/{id}/send-message` accepts
  `{"role":"user","content":[{"type":"text","text":...}],"run":true}`.
- Settings changes post `{"agent_settings_diff": {"llm": {...}}}`; profiles
  come from `GET /api/v1/settings/profiles` and the active one is activated
  with `POST /api/v1/settings/profiles/{name}/activate`.
- Secrets: `GET /api/v1/secrets/search`, `POST /api/v1/secrets`
  (`name`/`value`/`description`), `DELETE /api/v1/secrets/{name}`.
- Live events use the sandbox runtime, not the app server:
  `ws://<runtime host>:<runtime port>/sockets/events/<conversation id>` with
  query `resend_all=true` and `session_api_key=<key>`. When
  `conversation_url` points at localhost, rewrite the host to the app-server
  host and keep the runtime port.
- `GET /api/v1/conversation/{id}/events/search` exists, but this deployment
  returns an empty list, so it is only a fallback for history.
- The runtime port is often bound inside the server host. If the phone cannot
  reach it, the list and settings still work but replies never stream; expose
  the port or set a runtime host override in the app.
- `POST /api/v1/app-conversations` ignores the `title` field. The conversation
  starts as `Conversation <5 hex>` and the server renames it from the first
  user message, for example `🔧 General greeting and assistance`. `PATCH` with
  `{"title": ...}` works and persists. The app pins the chosen title in
  `TitlePinStore` and re-applies it on refresh for a short window.
- `reasoning_effort` lives at `agent_settings.llm.reasoning_effort` and accepts
  `none`, `low`, `medium`, `high`, `xhigh`. Set it with
  `POST /api/v1/settings {"agent_settings_diff":{"llm":{"reasoning_effort":...}}}`.
  `POST /api/v1/settings` returns the full settings with the value applied.
- There is no server endpoint for automatic titles; it is internal to the app
  server, so a client can only pin and re-apply a name.
- `.github/workflows/build-slawbot-ipa.yml` builds `OpenHandsClient` unsigned
  on `macos-latest` and uploads `SlawBot-unsigned-ipa`.
