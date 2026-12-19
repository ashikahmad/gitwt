# gitwt icon

The icon shows a main line with two worktrees branching off it. A vertical line runs between a ring at the bottom (the root) and a ring at the top. One worktree leaves to the left and one to the right, each on a rounded elbow: a quarter turn, a short flat run, then a quarter turn up into its ring. The right-hand worktree, the higher one, ends in a green ring, meaning it's done.

## Files

| File | Weight | Colours |
|---|---|---|
| [`icon.svg`](../icon.svg) | main | auto |
| [`assets/icon/gitwt-icon-light.svg`](../assets/icon/gitwt-icon-light.svg) | main | light |
| [`assets/icon/gitwt-icon-dark.svg`](../assets/icon/gitwt-icon-dark.svg) | main | dark |
| [`assets/icon/gitwt-icon-small.svg`](../assets/icon/gitwt-icon-small.svg) | small | auto |
| [`assets/icon/gitwt-icon-small-light.svg`](../assets/icon/gitwt-icon-small-light.svg) | small | light |
| [`assets/icon/gitwt-icon-small-dark.svg`](../assets/icon/gitwt-icon-small-dark.svg) | small | dark |

The main auto icon stays at the repo root as `icon.svg`, so older links to it keep working.

## Which to use where

- **64 px and up** (README, site hero, docs logo): the main icon. **16–32 px** (favicons, tabs, the site's header): the small icon. Both weights come from the same drawing. The small one has a thicker line (15 instead of 11) and bigger rings (radius 17 instead of 14), so it still reads at favicon size.
- **On GitHub:** a `<picture>` with the dark file as the `prefers-color-scheme: dark` source and the light file as the `<img>`, so the icon follows GitHub's own theme. The README does this.
- **On a page that follows the system's colour scheme:** the auto file. The site does this: `site/prepare.sh` copies `icon.svg`, and copies the small auto file as `icon-small.svg`.
- **On a page with its own theme toggle:** show the light or dark file under the page's theme rules, so the icon follows the toggle.
- **Where only one fixed image fits** (a social card, a store listing): the light file on a light background, the dark file on a dark one.

## Light, dark and auto

- **Light:** black tile, white glyph.
- **Dark:** inverted, with a white tile and a black glyph.
- **Auto:** one file that holds both, switched by a `prefers-color-scheme` media query inside the SVG. An auto file shown in an `<img>` follows the viewer's system setting, not a page's own toggle.

## Colours

| Part | Light | Dark |
|---|---|---|
| Tile | `#000000` | `#ffffff` |
| Glyph | `#ffffff` | `#000000` |
| Done ring | `#a3e635` (lime) | `#1a7f37` (GitHub green) |

Each green suits its tile: lime is 13.9:1 against black, and GitHub green is 5.1:1 against white.

## Safe circle

The tile is a 128 × 128 square with corners of radius 28. It is flat, with no border drawn on it. The glyph is centred and fits inside a circle of radius 50, so cropping the icon to a circle or rounding its corners more only trims the tile, never the glyph. Don't add a border or an outline: most places clip the icon, which would cut it off.
