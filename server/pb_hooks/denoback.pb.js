/// <reference path="../pb_data/types.d.ts" />

// Zählt einen Download. Eigene Route, weil Nutzer fremde Einträge sonst nicht ändern dürfen.
routerAdd("POST", "/api/denoback/wallpapers/{id}/download", (e) => {
  const id = e.request.pathValue("id")
  let record
  try {
    record = e.app.findRecordById("wallpapers", id)
  } catch (_) {
    throw new NotFoundError("Wallpaper not found.")
  }
  record.set("downloads", record.getInt("downloads") + 1)
  e.app.saveNoValidate(record)
  return e.json(200, { downloads: record.getInt("downloads") })
})
