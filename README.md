# OpenWhen Forever

Letters written on [OpenWhen](https://www.openwhen.cards) with **Keep it forever** open on their date even if OpenWhen no longer exists. This repository is how.

- **`index.html`** is the whole opener: one self-contained page, no server and no CDN. It is served by GitHub Pages at [albertnahas.github.io/openwhen-forever](https://albertnahas.github.io/openwhen-forever). Save it and it still works.
- **The `letters` branch** holds every forever letter, encrypted. It is replaced, not appended, every 30 minutes, so a letter its sender takes down leaves the branch. GitHub can keep a replaced commit reachable by its id for a while; what it holds stays locked the same way.

Nothing here can be read without the 22-character code printed on the letter's card. A letter with a date can't be read before that date by anyone, OpenWhen included, because its last lock is [drand](https://drand.love)'s timelock: the key for a date only exists once that date arrives.

## Opening a letter

Scan the backup QR on the card, or open the address above and type the code printed under it. Then:

- **Before its date** you see the title and a countdown.
- **On or after its date** the page fetches drand's signature for that moment and unseals the letter.
- **If the sender asked a question** you answer it first. The answer is the key, so a wrong one simply doesn't open it.

## The format, for opening one without this page

A card's code `C` is 16 random bytes, base64url. The file lives at `letters/l/<id>`, where `id` is the first 22 characters of base64url(SHA-256("openwhen-forever:" + C)).

A file reads `owf1.<iv>.<data>`, both base64url. Inside, in layers:

1. **AES-128-GCM** with key `C` and that iv. It decrypts to JSON: `title`, `unlockAt`, and either `inner` or `timelocked`.
2. **`timelocked`** is an [age](https://age-encryption.org) file sealed with [tlock](https://github.com/drand/tlock) to drand's quicknet chain (`52db9ba70e0cc0f6eaf7803dd07447a1f5477735fd3f661792ba94600c84e971`) at the round for `unlockAt`. Any tlock tool opens it once that round has passed, for example `tle -d`. It decrypts to the same JSON as `inner`.
3. **`inner`** is `{ "letter": { title, body, from } }`, or `{ "question": { prompt, options?, hint? }, "sealed": { salt, iv, data } }`. For the second, the answer is normalised (Unicode NFKD, accents dropped, lower case, punctuation removed, spaces collapsed, trimmed), lower-cased and trimmed again, then SHA-256 hex encoded. A choice question, and a letter written before 2026-11, uses the answer exactly as typed, lower-cased and trimmed, instead; that string through PBKDF2-SHA256 with `salt`, 600,000 rounds, is the AES-256-GCM key for `data`, which decrypts to the letter.

### Photos, sound and files

A letter may also have `whole`, next to `body`: `song`, `game`, `ask`, `ps` (either `{ text }`, or `{ opensAt, timelocked }`, a tlock file of its own), and `files` with `pack: { id, key }`. The text may end in spaces: they are padding.

The pack is at `letters/p/<id>`: 12 bytes of iv, then AES-256-GCM data with `key` (base64url) and the additional data `openwhen-forever-pack:1:<id>`. Decrypted, it is the `files` one after another, each `size` bytes long, then zeros. A pack is always 256 or 512 KB, or 1, 2, 4, 8, 12, 16 or 21 MB, so its size says little about what is inside. `lost: true` means the letter had files that aren't in its copy.

The source of all of this, and the app that seals the letters, is OpenWhen's code (`src/lib/forever/codec.ts`).
