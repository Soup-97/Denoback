/// <reference path="../pb_data/types.d.ts" />

// Terms of use and reports:
//   users.termsVersion / termsAcceptedAt – which terms were accepted and when. Hidden from the API and
//                                          filled in by the server only (see pb_hooks/denoback.pb.js).
//   reports – notices about wallpapers. Signed-in users can create them, only admins can read them.

migrate((app) => {
  const users = app.findCollectionByNameOrId("users")
  users.fields.add(new TextField({ name: "termsVersion", max: 20, hidden: true }))
  users.fields.add(new DateField({ name: "termsAcceptedAt", hidden: true }))
  app.save(users)

  const wallpapers = app.findCollectionByNameOrId("wallpapers")
  const reports = new Collection({
    type: "base",
    name: "reports",
    listRule: null,
    viewRule: null,
    createRule: "@request.auth.id != '' && @request.body.reporter = @request.auth.id && @request.body.status:isset = false",
    updateRule: null,
    deleteRule: null,
    fields: [
      { type: "relation", name: "wallpaper", required: true, maxSelect: 1, collectionId: wallpapers.id, cascadeDelete: true },
      { type: "relation", name: "reporter", required: true, maxSelect: 1, collectionId: users.id, cascadeDelete: true },
      { type: "select", name: "reason", required: true, maxSelect: 1, values: ["copyright", "illegal", "sexual", "hateful", "privacy", "other"] },
      { type: "text", name: "details", max: 1000 },
      { type: "select", name: "status", maxSelect: 1, values: ["open", "removed", "rejected"] },
      { type: "autodate", name: "created", onCreate: true, onUpdate: false },
      { type: "autodate", name: "updated", onCreate: true, onUpdate: true },
    ],
    indexes: [
      "CREATE UNIQUE INDEX idx_reports_wallpaper_reporter ON reports (wallpaper, reporter)",
    ],
  })
  app.save(reports)
}, (app) => {
  app.delete(app.findCollectionByNameOrId("reports"))
  const users = app.findCollectionByNameOrId("users")
  users.fields.removeByName("termsVersion")
  users.fields.removeByName("termsAcceptedAt")
  app.save(users)
})
