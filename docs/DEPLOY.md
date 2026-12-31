# Running and releasing

## Play online on one machine

```
cd backend && npm install && npm run dev
```

That starts the API on port 8080 with an embedded database. In a second terminal, start the game server with the development secret:

```
set FREECITY_TICKET_SECRET=local-development-only
FreeCity.exe --headless -- --server --port 24680
```

The game uses this local API by default.

## Production

1. **Database.** Create a PostgreSQL database, then run `npm run migrate` in `backend/` with `DATABASE_URL` set.
2. **API.** Create a Vercel project with `backend/` as its root. Set `DATABASE_URL`, `FREECITY_TICKET_SECRET` (at least 16 characters; `openssl rand -hex 32`) and `FREECITY_GAME_SERVERS` (`host:port`, comma separated).
3. **Game servers.** Vercel can't host these, because they need long-running processes and UDP. Use any Windows virtual machine, open the UDP port, and start the server as above with the same secret.
4. **Point the game at your API.** Change the default `account.api` address in `game/core/settings.gd` before you build.
5. **Website.** Create a second Vercel project with `website/` as its root.

## Release a Windows installer

Set `config/version` in `game/project.godot`, update the Windows product version in `game/export_presets.cfg`, write `.github/release-notes.md`, then push a matching tag:

```
git tag v0.2.3 && git push origin v0.2.3
```

`.github/workflows/release.yml` tests the project, installs and starts the result on a clean machine, and publishes the installer to GitHub Releases as `FreeCity.exe`. Pushing a `release/*` branch does everything except publish.

To build locally, install the Windows export templates and Inno Setup 6:

```
godot --headless --path game --export-release Windows ../build/windows/FreeCity.exe
ISCC.exe /DVersion=0.2.3 installer\FreeCity.iss
```

The installer isn't code signed. Windows SmartScreen will warn people until you sign it with a certificate.
