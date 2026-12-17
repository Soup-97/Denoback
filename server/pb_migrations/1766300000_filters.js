/// <reference path="../pb_data/types.d.ts" />

// More ways to filter wallpapers:
//   topics, colors – up to three each, chosen by the creator (the app suggests the colors)
//   width, height  – size of the picture or video in pixels; 0 for scenes, which fit every display

migrate((app) => {
  const wallpapers = app.findCollectionByNameOrId("wallpapers")
  wallpapers.fields.add(new SelectField({
    name: "topics", maxSelect: 3,
    values: ["nature", "space", "city", "animals", "abstract", "minimal", "anime", "gaming", "vehicles", "seasonal", "other"],
  }))
  wallpapers.fields.add(new SelectField({
    name: "colors", maxSelect: 3,
    values: ["red", "orange", "yellow", "green", "blue", "purple", "pink", "brown", "black", "gray", "white"],
  }))
  wallpapers.fields.add(new NumberField({ name: "width", min: 0, max: 32768, onlyInt: true }))
  wallpapers.fields.add(new NumberField({ name: "height", min: 0, max: 32768, onlyInt: true }))
  app.save(wallpapers)
}, (app) => {
  const wallpapers = app.findCollectionByNameOrId("wallpapers")
  for (const name of ["topics", "colors", "width", "height"]) wallpapers.fields.removeByName(name)
  app.save(wallpapers)
})
