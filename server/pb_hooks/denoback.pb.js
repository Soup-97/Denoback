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

// New accounts must accept the terms of use. The server records the version and time itself,
// so neither can be made up by the client.
onRecordCreateRequest((e) => {
  if (!e.hasSuperuserAuth()) {
    const version = String(e.requestInfo().body["acceptedTerms"] || "")
    if (!/^\d{4}-\d{2}-\d{2}$/.test(version)) {
      throw new BadRequestError("Please accept the Terms of Use to create an account. You may need to update Denoback.")
    }
    e.record.set("termsVersion", version)
    e.record.set("termsAcceptedAt", new DateTime())
  }
  e.next()
}, "users")

// Every new report starts as "open".
onRecordCreateRequest((e) => {
  e.record.set("status", "open")
  e.next()
}, "reports")
