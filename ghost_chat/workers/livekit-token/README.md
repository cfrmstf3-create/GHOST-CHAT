# Ghost Chat LiveKit token Worker

This free Cloudflare Worker serves two authenticated features: LiveKit voice tokens and the server tabletop games (Classic Okey, 101 Okey and Tavla). It verifies Firebase Authentication ID tokens and checks server membership through Firestore REST using the caller's token. Game lobbies and authoritative game state are stored in SQLite-backed Durable Objects; private hands are returned only to the requesting seated player. LiveKit credentials stay in Cloudflare Worker secrets.

## Configure and deploy

1. Use a Wrangler-supported Node.js release (Node.js 26 is supported by current Wrangler) and sign in to Cloudflare from this folder:

   ```cmd
   npm install --save-dev wrangler@latest
   npx wrangler login
   ```

2. Check `wrangler.jsonc`: `LIVEKIT_URL` must be the `wss://` URL from the same LiveKit project as the API keys. Add the exact web app origin to `ALLOWED_ORIGINS` if needed (comma-separated). Native Flutter clients do not send an Origin header.

   ```cmd
   npm test
   npx wrangler deploy
   ```

   This first deployment creates the Worker; it returns 503 until both secrets are configured.

3. Add the LiveKit API key. Run this command and enter the value in the prompt:

   ```cmd
   npx wrangler secret put LIVEKIT_API_KEY
   ```

   Then add the API secret separately:

   ```cmd
   npx wrangler secret put LIVEKIT_API_SECRET
   ```

   Each command deploys a new Worker version. Do not paste values into chat or source files.

4. Set the deployed URL in the app build. Replace `accountname` with the subdomain shown in Wrangler's deploy output:

   ```cmd
   cd ..\..
   flutter run --dart-define=GHOST_LIVEKIT_TOKEN_ENDPOINT=https://ghost-chat-livekit-token.accountname.workers.dev
   ```

Voice token requests use `POST /token` with `{"room":"call_<id>","name":"optional"}` and return `{token,url,room,identity}`. Game requests use `POST /games` with `serverId`, `action`, and action-specific fields (`eventId`, `game`, `title`, `move`). Supported actions are `list`, `create`, `join`, `leave`, `start`, `get`, `move`, and `cancel`. Both APIs require `Authorization: Bearer <Firebase ID token>`; server membership and ban status are rechecked for every game request.

The Flutter desktop app uses `https://ghost-chat-livekit-token.cfrmstf.workers.dev/games` by default. Set `--dart-define=GHOST_GAME_API_ENDPOINT=<URL>/games` for another Worker environment. `npm test` first compiles the shared TypeScript game engine into a Worker-compatible module, then runs the Worker tests.

## Limits and security

Cloudflare's Workers Free plan includes 100,000 incoming requests/day. Durable Objects have a separate free quota; the desktop turn-based table refreshes every five seconds to limit usage. These are platform quotas, not a capacity guarantee for LiveKit voice/media. Keep Firebase ID tokens and LiveKit API secrets private. Firebase ID tokens are checked for signature and standard claims; revocation is not queried on every request.
