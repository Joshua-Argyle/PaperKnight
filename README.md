# PaperKnight

Two Paper Knights share a turn against the Red Stapler on an office desk. Each player controls one knight. The host controls the stapler during the enemies' turn.

## Run and test locally

The project uses Elixir 1.20.5, Erlang/OTP 29, Phoenix 1.8.18, and LiveView 1.1.35. From the directory containing `mix.exs`:

```sh
mix local.hex --force
mix local.rebar --force
mix deps.get
mix phx.server
```

Use `mix.bat` in PowerShell if Windows blocks `mix.ps1`.

1. Open `http://localhost:4000` in a regular browser window. Enter your name, select **Create battle**, and copy the room code.
2. Open the same URL in a different browser profile or a private window. Enter the second player's name and room code, then select **Join battle**. Tabs in the same profile share a seat.
3. On the heroes' turn, move or pass from both windows. After both living knights spend or pass both actions and their animations finish, the host controls the stapler. Player 2 can watch and the host can pass to bring the heroes back.
4. Refresh the guest window to confirm that its seat and battle progress survive. Use **Return to lobby** and visit the same room again to reconnect. Check an invalid code and a third browser session to see the lobby errors.
5. Finish the battle and select **Restart battle** in the host window. Both windows return to the starting positions in the same room.

Run `mix test` for engine and multiplayer LiveView tests. Add `?debug=1` to a room URL to show the battlefield positions.

| Key | Action |
| --- | --- |
| Left / Right arrow | Move |
| A / D | Previous / next target |
| Space | First attack |
| Enter | Second attack, when available |
| Q | Pass tactical action |
| E | Pass offensive action |
| P | Pass both remaining actions |

Each action has a clickable control. Each living fighter can use or pass one tactical and one offensive action per team turn. Teammates can act while the other knight animates. Attack buttons show their range in battlefield positions.

## Multiplayer architecture

- `Paperknight.Rooms` generates room codes and registers one temporary `Battle` GenServer per room under a DynamicSupervisor.
- The lobby establishes a signed browser session. The battle server assigns and validates seats, monitors connected views, and publishes snapshots to a room-specific PubSub topic when a command or timer changes state.
- Each LiveView chooses its own target. The character rules, factory, and state machine remain in `lib/paperknight.ex`. The server maps seat 1 to the enemy on the enemies' turn, so future AI can replace that controller.
- A refresh or temporary disconnect preserves the seat in the same browser. A room closes after both players have been disconnected for about 15 minutes. Seats stay reserved until the room closes, and a disconnected player's turn can pause progress until they return.
- Rooms live in memory. Restarts, deployments, and free-instance spin-downs erase active battles. Run one Render instance. No database or accounts are required.

## Deploy to Render

1. Create an empty GitHub repository. Use the PaperKnight project directory as the repository root so `render.yaml` and `Dockerfile` are at the top level. From that directory:

   ```sh
   git add .
   git status --short
   git commit -m "Add PaperKnight multiplayer and Render deployment"
   git remote add origin https://github.com/YOUR-ACCOUNT/YOUR-REPO.git
   git push -u origin main
   ```

   Confirm that `priv/static/art/`, `priv/static/assets/`, `mix.lock`, and the deployment files are staged. Keep local `.env` files, generated assets, `_build`, and `deps` out of Git.

2. In the Render dashboard, select **New > Blueprint**. Connect GitHub, choose the repository and `main` branch, and deploy the root `render.yaml`. Confirm the plan shows **Free** with one instance. Render generates `SECRET_KEY_BASE` and supplies `RENDER_EXTERNAL_HOSTNAME` and `PORT`. Set `PHX_HOST` to the hostname only if you need to override the Render hostname, such as for a custom domain.
3. Wait for the Docker build and the `/health` check to pass. Open the assigned HTTPS URL and repeat the two-browser test. Render terminates TLS and forwards LiveView WebSockets. [Render Blueprint reference](https://render.com/docs/blueprint-spec) · [Render WebSockets](https://render.com/docs/websocket)

The Docker build fetches production dependencies, compiles the app, fingerprints the static files with `mix phx.digest`, and assembles a release. The container starts it with `bin/paperknight start`. Phoenix and LiveView provide their browser bundles through their dependency directories. No Node build is required.
