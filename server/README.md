# Denoback Server

The community server for Denoback: accounts, uploaded wallpapers, search, favorites and download counts.
It is built on [PocketBase](https://pocketbase.io) (MIT license), a single binary with a database,
authentication and file storage.

| File | Contents |
| --- | --- |
| `pb_migrations/…_denoback_init.js` | `wallpapers` and `favorites` collections with access rules |
| `pb_migrations/…_categories_scenes.js` | `category` field and editor scenes |
| `pb_migrations/…_terms_reports.js` | Accepted terms per user, `reports` collection |
| `pb_migrations/…_avatars.js` | Limits for profile pictures (JPEG, PNG or WebP, up to 2 MB) |
| `pb_migrations/…_filters.js` | Topics, colors and picture size for the filters in Discover |
| `pb_hooks/denoback.pb.js` | Route `POST /api/denoback/wallpapers/{id}/download` (counts downloads), terms check on sign-up |
| `Dockerfile` | Builds the image with a pinned PocketBase version |

## Access rules

- **Wallpapers** are visible to everyone. Uploading requires an account and only in your own name. Only the creator can
  edit or delete. Nobody can set the download count directly.
- **Favorites** can only be seen and changed by their owner.
- **Users**: name and profile picture are public (shown with wallpapers), the email address is not. Signing up requires accepting the terms; the server stores the version and time.
  Deleting an account also deletes its wallpapers, favorites and reports.
- **Reports** can be sent by signed-in users, once per wallpaper. Only admins can read them, in the dashboard under
  *Collections → reports*.

If you run your own server, replace the legal pages in `docs/` and the links in `Sources/Denoback/Legal.swift` with your own.

## Deploy with Coolify

1. **+ New → Public Repository** and enter this repository’s URL (private repositories work through a GitHub App).
2. **Build Pack:** `Dockerfile`, **Base Directory:** `/server`, **Port:** `8090`.
3. Add **Persistent Storage** with the destination `/pb/pb_data`. Without it, data and uploads are lost on every deploy.
4. Assign a **domain**, e.g. `https://denoback.your-domain.com` (Coolify handles HTTPS).
5. **Deploy**. On first start the server creates the collections automatically.
6. **Create an admin account** in the container’s Coolify terminal:
   ```
   /pb/pocketbase superuser upsert admin@your-domain.com A-STRONG-PASSWORD --dir=/pb/pb_data
   ```
   The admin dashboard is then available at `https://denoback.your-domain.com/_/`.
7. Build Denoback with this domain: `DENOBACK_SERVER_URL=https://<domain> ./scripts/build-app.sh`.

### Recommended

- **Large uploads:** videos can be up to 300 MB. If another proxy sits in front of Coolify (e.g. Cloudflare), it must allow requests that large.
- **Email (SMTP):** set it up under *Settings → Mail settings* so password reset and email verification work.
- **Backups:** enable automatic backups under *Settings → Backups*, or back up the `/pb/pb_data` volume.
- **Rate limits:** enable them under *Settings → Application* to slow down abuse.

## Run locally

Download PocketBase for macOS from the [releases](https://github.com/pocketbase/pocketbase/releases), unpack it into `server/bin/`, then:

```bash
cd server && ./bin/pocketbase serve --dir=pb_data --migrationsDir=pb_migrations --hooksDir=pb_hooks
```

Start Denoback against it: `open build.noindex/Denoback.app --args -DenobackServerURL http://127.0.0.1:8090`

## Migrations

The files in `pb_migrations/` run automatically on startup, in name order:

- `1765990000_denoback_init.js` – `wallpapers` and `favorites` collections
- `1766000000_categories_scenes.js` – `category` field (static/animated/interactive) and scenes from the editor
  (`kind = scene`, file as ZIP); existing records get their category automatically
