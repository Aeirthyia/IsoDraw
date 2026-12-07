# IsoDraw privacy

IsoDraw is a local-first map editor. The application does not upload map content, add analytics, use a shared database, or require an account. The web host serves application files only. Browser Save uses Godot's user:// storage backed by the browser's local storage system (IndexedDB). Export downloads a PNG, JSON, or ZIP to the user's device; Import reads only a file the user chooses. Native Save uses the app's local data folder.

Separate browser profiles/devices normally have separate saves. Anyone with access to the same browser profile, or trusted code running on the same web origin, may be able to access local storage. A public GitHub Pages site is not a private cloud account. Clearing site data or using a private browsing session can lose saved maps. Export JSON backups. GitHub may process normal hosting request information under its own privacy policy. No map content is sent by IsoDraw's application code.
