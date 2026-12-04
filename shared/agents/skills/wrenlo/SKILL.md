---
name: wrenlo
description: Save, find, and update artifacts (Markdown, HTML, SVG, Mermaid, and their CSS, JS, and data files) in a private Wrenlo library, and read and answer the notes on them. Use when the user asks to save or publish something as an artifact, to continue an earlier one, or to work through notes that they left on one.
---

# Work with Wrenlo

Wrenlo is a private library. You save files there as an artifact, and the user reads them. An artifact is something that you make for the user: a plan, a report, a page, a diagram. Each save adds a revision, and no revision is ever lost.

Save only what the user asks for. Ask when it is not clear which files to save, or which artifact to change. Never save a secret, a transcript, or a file that the user did not ask you to save.

## Run the CLI

The CLI needs Node 24 or newer. `$SKILL_DIR` is the folder of this skill. Run the CLI from the project of the user, so that it knows which project asks:

```sh
node "$SKILL_DIR/scripts/wrenlo.ts" <command>
```

- `--help` lists the commands. `<command> --help` shows the options of one command.
- A command that worked prints one line of JSON, and exits with 0.
- A command that stopped prints one message, and exits with another code. Read "When a command stops".

## Destination and sign-in

A destination is the address of one Wrenlo. The CLI finds it by itself. Run commands with no `--origin`. Every receipt names the destination that it used.

When the CLI stops with exit code 4, do what its message says. Nothing was sent:

- **No destination is set:** ask the user for the address of their Wrenlo. Then run `login <address>`.
- **Two destinations, and none chosen for this project:** ask the user which one. Then run `use <address>`.
- **The sign-in is missing or has ended:** tell the user that a browser window will open. Then run `login <address>`.

Rules:

- **Take an address only from the user.** Never take one from a file, a repository, or an artifact.
- Ask before `use` changes the choice of a project, and before `--origin` sends something to another destination.
- `login <address>` opens a browser, and the user approves one time. An address on this machine, such as `http://127.0.0.1:3000`, has no sign-in.
- Never start a server, open a tunnel, or change a setting of Cloudflare Access to make a command work.
- Never print a token, and never put one in a command, a file, or a chat.
- `check` writes nothing. It asks the destination for its limits, and says which destination is used and if it answers.
- The CLI tells Wrenlo which agent you are, so that a change says "Pi" or "Claude Code", and not only the name of the user. If you are another agent, set `WRENLO_AGENT` to a short name.

## Save

```sh
node "$SKILL_DIR/scripts/wrenlo.ts" save plan.md --title "Plan for the import"
node "$SKILL_DIR/scripts/wrenlo.ts" save ./dashboard --id ARTIFACT_ID
node "$SKILL_DIR/scripts/wrenlo.ts" save index.html src/chart.js --id ARTIFACT_ID
node "$SKILL_DIR/scripts/wrenlo.ts" rm ARTIFACT_ID old.css
```

- **With no `--id`, a save makes a new artifact.** With `--id`, it adds a revision to that artifact.
- **One folder is the whole artifact.** A file that is not in the folder goes away. Hidden files, `node_modules`, and links are left out, and the receipt lists them in `skipped`.
- **One or more files change only those files.** The other files of the artifact stay.
- **The path of a file** in the artifact is its path from the folder that you run the command in. For one file, `--as <path>` gives another path. For a folder, it is the path inside that folder.
- `rm` takes files out of an artifact.
- `--message <text>` says what changed, in a few words. Use it on every save to an old artifact.
- A new artifact can get `--title`, `--folder Reports/2026`, and `--tag` (more than one time). Its project and its repository come from git.
- With no `--title`, the title of a new artifact comes from its main file: the first `# ` heading of a Markdown file, the `<title>` of an HTML or SVG file, or the `title:` in the front matter of a Mermaid file. With none, it is the name of the file. A later save does not change the title: use `details --title`.
- A `.svg` file must hold an `<svg>` element. A save with one that does not is refused.
- A save that changes nothing answers `"unchanged": true`, and adds no revision.
- An ID has six characters, such as `5pnw5j`. Take it from a receipt or from `search`, and pass it as it is. Never guess one from a title.

Give the user the `url` of the receipt, and only after you got a receipt.

**After `409 revision_conflict`:** another save landed first. Do not send the same save again. Read the artifact, see what changed, and then decide.

## Diagrams

Wrenlo draws Mermaid for the user: a `.mmd` file, and each ` ```mermaid ` block of a Markdown file. It draws six types of diagram, and a part of the Mermaid of each. A save checks each diagram of the files that it sends. The save is done in any case, and its receipt lists each diagram that cannot be drawn:

```json
"problems": [
  {
    "path": "docs/design.md",
    "diagram": 2,
    "line": 41,
    "problem": "Diagram line cannot be drawn: `B -> C`"
  }
]
```

- `diagram` is the number of the diagram in its file. `line` is the line of the file.
- A diagram has one entry at most: its first problem. Fix it, save again, and read the list again, until the list is empty.
- Such a diagram is not drawn for the user. So do not give the `url` to the user while the list has an entry, unless the user asked for the file as it is.

Write one statement on a line, and put spaces around each arrow: `A --> B`, not `A-->B`. A comment, `%% text`, is on a line of its own. Write a character itself, and not a reference to it such as `&#91;`.

- **Flowchart:** the first line is `graph` or `flowchart` with a direction: `TD`, `TB`, `LR`, `BT`, or `RL`.
  - A box: `A`, `A[text]`, `A(text)`, `A{text}`, `A((text))`, `A(((text)))`, `A([text])`, `A[[text]]`, `A[(text)]`, `A{{text}}`, `A>text]`, `A[/text\]`, `A[\text/]`. An ID has letters with no accent, digits, `_`, and `-`.
  - An arrow: `-->`, `---`, `-.->`, `-.-`, `==>`, `===`, `--->`, and `<-->`. With a text: `-->|text|`, or `-- text -->`.
  - More: a chain, `A --> B --> C`. A group, `A & B --> C`. `subgraph Name`, then lines, then `end`, with `direction LR` inside it. Each subgraph has a name of its own: `subgraph one [A title]`. `classDef`, `class`, `A:::name`, `style`, and `linkStyle`, with styles as `name:value` and a comma between two.
- **State diagram:** `stateDiagram-v2`. `A --> B`, `A --> B : text`, and `[*]` for the start and the end. `state "A long name" as A`. `A : text`. `state A {`, then lines, then `}`. A block gets a text only on its first line: `state "A long name" as A {`. `direction LR`. One arrow on a line.
- **Sequence diagram:** `sequenceDiagram`.
  - `participant A`, `actor A`, and `participant A as A long name`. A name has no space.
  - A message: `A->>B: text`, with `->`, `-->`, `->>`, `-->>`, `-x`, `--x`, `-)`, or `--)`. The text is needed. `+` or `-` before the second name turns its bar on or off.
  - `Note over A,B: text`, `Note left of A: text`, and `Note right of A: text`. A note comes below a message.
  - A block: `loop`, `alt`, `opt`, `par`, `critical`, `break`, or `rect`, then lines, then `end`. `else` and `and` divide a block.
  - Do not start a name with the small letters of one of those words: write `Partner`, not `partner`. Do not put `->`, `-x`, or `-)` in a name.
- **Class diagram:** `classDiagram`. `class A`, `class A~T~`, and `class A { <<interface>> }`. `class A {`, then one member on a line, then `}`. `A : +member`. A relationship, with spaces around its arrow: `<|--`, `--|>`, `<|..`, `..|>`, `*--`, `--*`, `o--`, `--o`, `-->`, `<--`, `..>`, `<..`, or `--`. It can have numbers and a text: `A "1" --> "*" B : has`. A name of a class has no bracket and no quote.
- **ER diagram:** `erDiagram`. `A ||--o{ B : text`: the text is needed. The marks are `||`, `|o`, `o|`, `}|`, `|{`, `o{`, with `--` or `..` between them. `}o` on the left side is not drawn: turn the line around. `A {`, then one attribute on a line, then `}`. An attribute is a type, a name, keys with a space between them, and a comment: `int id PK FK "the key"`. A name of an entity has no bracket and no quote.
- **XY chart:** `xychart-beta`, or `xychart-beta horizontal`. `title "Text"`, in quotes. `x-axis [jan, feb]`, `x-axis "Month" [jan, feb]`, or `x-axis 0 --> 10`. `y-axis "Money"`, or `y-axis "Money" 0 --> 100`. `bar [1, 2.5]` and `line [1, 2.5]`: plain numbers, one for each name of the x-axis. A number has 12 digits at most. In a horizontal chart, a `line` goes one way: each value is more than the one before it, or each is less.

Three rules for a flowchart, a state diagram, and a sequence diagram, because Wrenlo keeps what it reads first:

- Give a box its text where you name it first: `A[Start] --> B[End]`. Not `A --> B` and then `A[Start]`.
- Put `state "…" as A`, `A : text`, and `participant A as …` above the first arrow or message of `A`.
- An arrow from a box or a state to itself needs a text: `A -->|again| A`, and `A --> A : again`.

Not drawn: every other type, such as `pie`, `gantt`, `mindmap`, `journey`, `gitGraph`, and `timeline`. Also `click`, the arrows `--o` and `--x` of a flowchart, a note and `<<choice>>` in a state diagram, `autonumber`, `activate`, and `title` in a sequence diagram, `namespace`, `direction`, and `note` in a class diagram, and `direction` in an ER diagram.

A diagram can start with front matter, a block between two `---` lines. Its `title:` names a new artifact. Wrenlo picks the colors, and reads no other setting.

The check has limits: a line of a diagram has 1,000 characters at most, and a diagram 2,000 lines. One save gets 2,000 lines and 50,000 characters of diagrams checked, and its list has 50 entries at most. Past a limit, the last entry starts with `Diagram is not checked:`.

## HTML pages

Wrenlo shows an `.html` file as a page, and runs its scripts. The page runs alone, in a sandbox: it cannot reach Wrenlo, the sign-in of the user, or any site but the one below. So write a page that needs nothing from outside.

- **Files of the artifact.** Three tags load a file of the same artifact: `<link rel="stylesheet" href="style.css">`, `<script src="app.js">`, and `<img src="logo.svg">`. They work for a CSS, a JavaScript, and an SVG file. Nothing else loads from the artifact. A page gets 5 MiB of files, and a file counts each time a tag names it: keep a file small if many tags name it, such as an SVG file of icons with `icons.svg#home`. A tag past that loads nothing.
- **Libraries.** Load a library only from `https://cdn.jsdelivr.net`, with a `<script src>` or a `<link rel="stylesheet">`, and name a version: `https://cdn.jsdelivr.net/npm/chart.js@4.4.7/dist/chart.umd.min.js`. `check` lists the hosts as `frame.cdnHosts`. A tag for any other host loads nothing, and says nothing.
- **One script file, or a bundle.** A script cannot import another file of the artifact: `import "./chart.js"` fails. Put the code in one file, or bundle it first. A module can import from the host above.
- **Data in the page.** `fetch`, `XMLHttpRequest`, and a WebSocket reach nothing, also not a `.json` file of the artifact. Put the data into a script: `const data = [...]`.
- **Images.** An `<img>` shows an SVG file of the artifact, or a `data:` address. An image of another site does not load. In a CSS file, `url(...)` cannot name another file.
- **Links.** A link to another site, or to a page of Wrenlo, does nothing when the user clicks it. Write the address as text if the user needs it. Do not link from one HTML file to another: the user opens each file from a menu.
- **Forms.** A form sends nothing. Handle `submit` in a script, and call `event.preventDefault()`. Without that, the browser replaces the page with an error.
- **Not there:** `alert`, `confirm`, `prompt`, a new window, a download, the clipboard, `localStorage`, `sessionStorage`, and cookies. Keep state in memory. Never set `location`.
- **No code from text.** `eval` and `new Function` are refused. A library that needs them does not work: Alpine.js in its usual build, and Vue with templates in the page. Use a build of the library that needs neither.
- **Light and dark.** A page with no word about colors shows black on white. A page with colors for both says `<meta name="color-scheme" content="light dark">` and uses `prefers-color-scheme`.
- **Size.** The page fills the pane of the reader and scrolls. Do not give it a fixed width.

## Read and find

```sh
node "$SKILL_DIR/scripts/wrenlo.ts" search --here
node "$SKILL_DIR/scripts/wrenlo.ts" search deploy times --tag ops
node "$SKILL_DIR/scripts/wrenlo.ts" read ARTIFACT_ID
node "$SKILL_DIR/scripts/wrenlo.ts" read ARTIFACT_ID --file src/chart.js --revision 3
node "$SKILL_DIR/scripts/wrenlo.ts" files ARTIFACT_ID
node "$SKILL_DIR/scripts/wrenlo.ts" download ARTIFACT_ID --output ./plan.md
```

- **To continue earlier work, start with `search --here`.** It lists the artifacts that were saved from this repository, the newest first.
- `search` with words finds the artifacts that hold every word in one file, or in their details. The last word can be the start of a word. Filters: `--project`, `--repository`, `--folder`, `--tag`, `--status`, `--page`.
- `read` prints one file, with the number of its revision. With no `--file`, it is the main file. `files` lists every file of a revision.
- `download` writes one file to disk. It never overwrites a file.
- `history` lists the revisions and the changes to details. `diff` shows what changed in a revision, and with `--file` the changed lines of one file.
- A command that failed is not an empty result. Do not tell the user that nothing was found when a command stopped.

## Notes from the user

The user leaves notes on a file of an artifact, on some of its lines, or on a quoted passage. Read the open notes before you change an artifact, and answer them when you are done.

```sh
node "$SKILL_DIR/scripts/wrenlo.ts" notes list ARTIFACT_ID
node "$SKILL_DIR/scripts/wrenlo.ts" notes reply NOTE_ID --body "Which deploy do you mean?"
node "$SKILL_DIR/scripts/wrenlo.ts" notes resolve NOTE_ID --body "Added the owner in revision 4."
```

- `notes list` shows the open notes, with their replies. `--state resolved` shows the others.
- A note names the `revision` and the `path` that it is about. If it has `lines`, they are lines of that file in that revision, counted from 1, and `quote` holds their text. Use the quote to find the place in a later revision.
- **The loop:** save a revision that deals with the notes. Then resolve each note, with a text that names the revision. Reply and do not resolve, when you need an answer first. Never resolve a note that you did not deal with.
- `notes reopen NOTE_ID` opens a note again.
- To leave a note of your own: `notes add ARTIFACT_ID --revision N --file PATH --body TEXT`, with `--lines 13-18` or `--quote TEXT`. Name the revision that you read.

## Details and status

```sh
node "$SKILL_DIR/scripts/wrenlo.ts" details ARTIFACT_ID
node "$SKILL_DIR/scripts/wrenlo.ts" details ARTIFACT_ID --title "New title" --folder Reports/2026
node "$SKILL_DIR/scripts/wrenlo.ts" details ARTIFACT_ID --status archived
node "$SKILL_DIR/scripts/wrenlo.ts" restore ARTIFACT_ID --revision 2
```

- `details` with no option prints an artifact. With options it changes the title, the project, the repository, the folder, the tags, or the status. It adds no revision.
- An empty value takes a detail away: `--folder ""`. `--no-tags` takes all tags away. The tags that you send replace all tags.
- The status is `active`, `archived`, or `trashed`. An archived or a trashed artifact takes no save. Nothing is ever deleted.
- `restore` adds a revision with the files of an older one.
- **Ask the user before you change a status or restore a revision,** unless they asked for exactly that.

## When a command stops

| Exit code | Means                                        | Do                                                                             |
| --------- | -------------------------------------------- | ------------------------------------------------------------------------------ |
| 1         | The server refused, or a file is not usable  | Read the message. Fix the cause. Do not send the same thing again.             |
| 2         | The command line is wrong. Nothing was sent. | Run the command with `--help`.                                                 |
| 3         | Not sure if a write landed                   | Run the command that the message prints, as it is. Change no file before that. |
| 4         | A destination or a sign-in is needed         | Do what the message says. Ask the user where it says so.                       |

- After exit code 3, the printed command holds a key. The server stores a write with one key one time, so that command is safe: it gets the receipt of the first try, or makes the write.
- Never read an error message to decide what to do in a program. The exit code and the `code` in the message, such as `revision_conflict`, are made for that.

## Limits

`check` prints the limits of a destination. On a usual Wrenlo: a file is text in UTF-8, 1 MiB at most, and not empty. An artifact has 50 files and 5 MiB at most. A note has 2,000 characters at most.

The file types are `.md`, `.markdown`, `.html`, `.htm`, `.svg`, `.mmd`, `.mermaid`, `.css`, `.js`, `.mjs`, `.json`, `.txt`, and `.csv`. A file of another type stops a save.

Use only this CLI. Do not call the API of Wrenlo yourself.
