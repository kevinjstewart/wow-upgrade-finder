# WowUp Hub Screenshots (`.previews`)

Place in-game screenshot images (`.png`, `.jpg`, or `.webp`) in this directory on the branch/commit tagged for a release.

When the WowUp Hub indexes a tagged GitHub release, it automatically pulls image files from `.previews/` to display in the WowUp client and on the addon's Hub page.

- **Addon Icon:** Set a **Social Preview** image in your GitHub repository settings (*Settings → General → Social preview*). WowUp Hub uses that image (or your GitHub avatar if unset) as the addon icon.
- **Release Packaging:** `.previews/` is only used by the WowUp Hub web/app directory and is excluded from the downloadable addon `.zip`.
