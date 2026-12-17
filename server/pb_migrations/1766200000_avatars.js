/// <reference path="../pb_data/types.d.ts" />

// Profile pictures: only small photos (no SVG or GIF), with square previews for the app.

migrate((app) => {
  const users = app.findCollectionByNameOrId("users")
  const avatar = users.fields.getByName("avatar")
  avatar.maxSelect = 1
  avatar.maxSize = 2 * 1024 * 1024
  avatar.mimeTypes = ["image/jpeg", "image/png", "image/webp"]
  avatar.thumbs = ["128x128"]
  app.save(users)
}, (app) => {
  const users = app.findCollectionByNameOrId("users")
  const avatar = users.fields.getByName("avatar")
  avatar.maxSize = 0
  avatar.mimeTypes = ["image/jpeg", "image/png", "image/svg+xml", "image/gif", "image/webp"]
  avatar.thumbs = []
  app.save(users)
})
