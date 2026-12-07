# IsoDraw

![IsoDraw icon](icon.png)

Simple way to layout your isometric map. Support for export png and json.

A local-first isometric terrain layout editor built with Godot 4.7. Draw full or quarter tiles, choose colors and elevations, resize the grid, rotate, pan and zoom. Supports mouse and touch, undo/redo, local save/load, JSON import and three export formats: PNG, JSON, and PNG + JSON in one ZIP.

## Get started

- Source: open `project.godot` in Godot 4.7 and run the main scene.
- Desktop: after a release is published, download the appropriate Windows or Linux ZIP from the repository's Releases page. Extract before running.
- Android: install the signed APK when published. See `PUBLISHING.md` for the Android build/signing setup.
- Web: after Pages is deployed, open the repository's GitHub Pages site in a WebGL 2-compatible browser. Install/offline availability depends on browser support and the PWA export working.

## Map privacy

Your maps are local to your browser profile or device, not shared on GitHub. No account, analytics, map server or shared database is implemented. Export JSON to back up your maps or move them between platforms. See [privacy notes](PRIVACY.md).

## Controls and file format

Paint, recolor, change elevation, erase. Brushes: ¼, 1×1, 2×2, 3×3, 4×4. Grid dimensions: 1–128 full tiles per axis. Elevation: H0–H256. Move hand switches drag to camera movement; right/middle mouse drag also pans; pinch or mouse wheel zooms. Use the Load icon for local save or Import JSON. The JSON schema is compatible with previous Isometric Tile Studio V1/V2 map formats. PNG dimensions are limited to 4096 pixels per axis; choose JSON for larger maps. Empty maps can export JSON. Save is a single local slot.

## Publishing

See [publishing instructions](PUBLISHING.md). Source package and workflows are prepared, but published builds and device testing are not yet verified.
