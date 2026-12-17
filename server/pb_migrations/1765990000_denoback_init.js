/// <reference path="../pb_data/types.d.ts" />

// Grundschema für die Denoback-Community:
//   wallpapers – hochgeladene Hintergründe (öffentlich lesbar, nur der Ersteller darf ändern/löschen)
//   favorites  – Favoriten pro Nutzer (nur für den Nutzer selbst sichtbar)
// Die eingebaute Sammlung "users" wird nur so geändert, dass Namen von Erstellern
// öffentlich lesbar sind. E-Mail-Adressen bleiben verborgen (emailVisibility = false).

migrate((app) => {
  const users = app.findCollectionByNameOrId("users")
  users.viewRule = ""
  app.save(users)

  const wallpapers = new Collection({
    type: "base",
    name: "wallpapers",
    listRule: "",
    viewRule: "",
    // Nur angemeldet, nur im eigenen Namen, Download-Zähler darf nicht vorgegeben werden.
    createRule: "@request.auth.id != '' && @request.body.author = @request.auth.id && @request.body.downloads:isset = false",
    updateRule: "author = @request.auth.id && @request.body.author:isset = false && @request.body.downloads:isset = false",
    deleteRule: "author = @request.auth.id",
    fields: [
      { type: "text", name: "title", required: true, min: 2, max: 80 },
      { type: "text", name: "description", max: 500 },
      { type: "text", name: "tags", max: 200 },
      { type: "select", name: "kind", required: true, maxSelect: 1, values: ["image", "video"] },
      {
        type: "file", name: "file", required: true, maxSelect: 1,
        maxSize: 300 * 1024 * 1024,
        mimeTypes: [
          "video/mp4", "video/quicktime", "video/x-m4v",
          "image/jpeg", "image/png", "image/heic", "image/heif", "image/webp",
        ],
      },
      {
        type: "file", name: "thumbnail", required: true, maxSelect: 1,
        maxSize: 5 * 1024 * 1024,
        mimeTypes: ["image/jpeg", "image/png", "image/webp"],
        thumbs: ["480x300", "960x600"],
      },
      { type: "relation", name: "author", required: true, maxSelect: 1, collectionId: users.id, cascadeDelete: true },
      { type: "number", name: "downloads", min: 0, onlyInt: true },
      { type: "autodate", name: "created", onCreate: true, onUpdate: false },
      { type: "autodate", name: "updated", onCreate: true, onUpdate: true },
    ],
    indexes: [
      "CREATE INDEX idx_wallpapers_created ON wallpapers (created)",
      "CREATE INDEX idx_wallpapers_downloads ON wallpapers (downloads)",
      "CREATE INDEX idx_wallpapers_author ON wallpapers (author)",
    ],
  })
  app.save(wallpapers)

  const favorites = new Collection({
    type: "base",
    name: "favorites",
    listRule: "user = @request.auth.id",
    viewRule: "user = @request.auth.id",
    createRule: "@request.auth.id != '' && @request.body.user = @request.auth.id",
    updateRule: null,
    deleteRule: "user = @request.auth.id",
    fields: [
      { type: "relation", name: "user", required: true, maxSelect: 1, collectionId: users.id, cascadeDelete: true },
      { type: "relation", name: "wallpaper", required: true, maxSelect: 1, collectionId: wallpapers.id, cascadeDelete: true },
      { type: "autodate", name: "created", onCreate: true, onUpdate: false },
    ],
    indexes: [
      "CREATE UNIQUE INDEX idx_favorites_user_wallpaper ON favorites (user, wallpaper)",
    ],
  })
  app.save(favorites)
}, (app) => {
  app.delete(app.findCollectionByNameOrId("favorites"))
  app.delete(app.findCollectionByNameOrId("wallpapers"))
  const users = app.findCollectionByNameOrId("users")
  users.viewRule = "id = @request.auth.id"
  app.save(users)
})
