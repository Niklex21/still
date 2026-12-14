# Still icon

Open `AppIcon.icon` in Icon Composer to edit the Mac app icon. Three SVGs keep the back card, blue card and capture marks sharp at small sizes. Icon Composer supplies the sky-blue base, shadows and outer shape. Keep the foreground transparent outside the cards. A pre-rounded tile with its own margin can leave a second frame around the design in the Dock.

`scripts/build.sh` uses Xcode’s asset compiler to produce the layered asset catalog and the matching `.icns` fallback. It merges the icon metadata before signing the app. Check the packaged app in light, dark and tinted appearances and at normal and magnified Dock sizes.

## Original artwork

`StillIcon.png` is the original image generation source and a visual search fixture for command-line tests. `StillMark.png` is the freestanding mark for use inside the app.

Initial prompt: A single macOS app icon for a minimal screenshot app called Still. Pale icy-blue rounded-square porcelain base, two floating snapshot tiles, a cobalt-blue front tile with ivory corner crop marks and a small mint dot. Soft upper-left lighting, subtle dimension, transparent outer margin. No text, camera lens, mountains, or busy detail. Readable at 32 pixels.

Final refinement prompt: Keep the snapshot tiles, cobalt composition, frosted base, scale, and lighting. Remove floating fragments, speckles, halos, and stray shadows outside the rounded-square base. Use a smooth antialiased outer edge and transparent pixels outside the silhouette. Preserve centered composition and margin; no text.
