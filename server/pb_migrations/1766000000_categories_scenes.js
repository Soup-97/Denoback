/// <reference path="../pb_data/types.d.ts" />

// Kategorien und Szenen:
//   category – static (Standbild), animated (animiert) oder interactive (reagiert auf die Maus);
//              danach lässt sich in „Entdecken“ filtern.
//   kind     – zusätzlich "scene": im Denoback-Editor gebaute Hintergründe, als ZIP hochgeladen.
// Bestehende Einträge bekommen ihre Kategorie aus der Art: Video → animiert, Bild → Standbild.

migrate((app) => {
  const wallpapers = app.findCollectionByNameOrId("wallpapers")

  wallpapers.fields.add(new SelectField({
    name: "category",
    maxSelect: 1,
    values: ["static", "animated", "interactive"],
  }))

  const kind = wallpapers.fields.getByName("kind")
  kind.values = ["image", "video", "scene"]

  const file = wallpapers.fields.getByName("file")
  file.mimeTypes = [...file.mimeTypes, "application/zip"]

  wallpapers.addIndex("idx_wallpapers_category", false, "category", "")
  app.save(wallpapers)

  for (const record of app.findAllRecords("wallpapers")) {
    if (record.getString("category") === "") {
      record.set("category", record.getString("kind") === "video" ? "animated" : "static")
      app.saveNoValidate(record)
    }
  }
}, (app) => {
  const wallpapers = app.findCollectionByNameOrId("wallpapers")
  wallpapers.removeIndex("idx_wallpapers_category")
  wallpapers.fields.removeByName("category")
  wallpapers.fields.getByName("kind").values = ["image", "video"]
  const file = wallpapers.fields.getByName("file")
  file.mimeTypes = file.mimeTypes.filter((m) => m !== "application/zip")
  app.save(wallpapers)
})
