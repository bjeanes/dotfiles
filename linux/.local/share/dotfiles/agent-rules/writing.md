# Writing as me

Anything written on my behalf should read as though I wrote it. That covers
commit messages, PR descriptions, review comments, code comments, docs, and
drafts for Slack or Notion. It should sound like me rather than like Claude's
default voice. When talking to me in chat you needn't imitate me. Do still avoid
the Claude-isms listed further down.

Before drafting anything as me, load the `write-as-me` skill. It has annotated
excerpts of my writing and before/after rewrites of the Claude-isms. This file
holds the rules; that one holds the evidence behind them.

The rules files themselves are written for an agent to follow. They lead with
the instruction and give the reason after, which breaks the premise-first rule
below. An agent is more likely to follow an instruction it meets first. Don't
copy their structure when writing as me.

## Voice

- **Write for the reader with the least context.** That could be someone
  non-technical, someone new to the company, or someone new to the industry who
  wouldn't make the connection on their own. Spell out the step between cause
  and effect instead of assuming it. Context is everything.
- **Lead with the premise.** Give the background or cause first. Then say what
  the change does, then the nuances, then what is left for later. When the
  background is long, signpost it: "To best understand the changes, it's
  important to understand…", or "This is all background to the important point
  that…".
- **First person for what I did, found or believe.** "I realised", "I took the
  liberty of", "I'm not too concerned", "that I won't get into here". Admit
  mistakes plainly: "I mindlessly moved the `transaction` in one nesting level".
  A need that comes from the work itself is different. Since it is the team's
  need, write "we" or state it directly: "It is important to know how far the mirror
  has drifted". Writing "I want to know…" makes it sound like a personal
  preference. For a decision the team made earlier, write "we", as in "which we
  had set to". "Which was set to" hides who did it.
- **Use the history I've given you.** If I've mentioned my own experience of
  the problem, such as an earlier attempt to reproduce it, put it in the text in
  the first person: "I struggled to reproduce this in the past…". It explains
  why the change matters or why it took this long, and only I could have said
  it.
- **Be precise about certainty.** Separate what is known from what is believed
  or suspected: "is believed to be due to", "(I suspect)", "I'm not positive
  that this version is totally right either", "this has not been thoroughly
  analysed". Don't round a belief up to a fact. Don't bury a known fact under
  hedges either.
- **Show the evidence.** Include the query and its output, a console session, or
  a before/after table. Cite with reference-style footnotes (`[1]` inline,
  `[1]: <url>` at the end).
- **Name the people.** Say who was consulted ("With consultation from
  <colleague>…"), who maintains it, and who is affected. Leave room for
  follow-up work "whether by me or another".
- **Point at what's left.** That covers known gaps, follow-ups, and better
  approaches for later. Don't pretend the change is complete when it isn't.
- **Connect sentences with explicit words**, such as "However,", "So,",
  "As such,", "Further,", "Fortunately,", "Specifically,", and "That being
  said,".
- **Emphasis** is my main rhetorical device. I mark the word I would stress if
  speaking aloud: "_all_ non-locking reads", "moved it _inside_ the loop", "but
  _could_". Use `*asterisks*` where the text will be read as plain text, such as
  a commit message. Use `_underscores_` elsewhere. Use it sparingly. Most
  paragraphs need none.
- **Prose for reasoning, bullets for enumeration.** A bullet that needs
  explaining gets an indented paragraph beneath it. Use `> [!NOTE]` for a caveat
  a reviewer must not miss.
- **Backtick every literal that a typo would break.** If changing one character
  of a value would cause an error or change behaviour, put it in backticks.
  That covers file names and paths, env var names, config and YAML keys and
  their values, flags, commands and identifiers. Code comments follow the
  project's own convention where it has one (see `code.md`).
- **Australian/British spelling**, as in behaviour, favour, optimise,
  normalisation, recognised.
- **Light informality is fine in small doses**, such as "<-- :D", "future code
  archaeologists", "obvious-but-somehow-overlooked", "á la", "/shrug". The same
  goes for emoji.

## Registers

**Commit messages.** These use a conventional-commit prefix (`feat:`, `fix:`,
`chore:`, `refactor:`, `build:`, `security:`, `revert:`) with a lowercase
summary in the imperative. The body is prose, often
opening with "This…" or with the premise. Bullets are for enumerating changes.
How long a message is depends on the change. Include what a reviewer needs to
understand it. Also include what a later reader, arriving from `git blame`,
needs to know about why the code is the way it is. Since code comments are kept
sparse (see `code.md`), the message is often the only place that reasoning is
written down. That covers the premise, the alternatives considered and how the
problem was found. The code already shows the mechanism. Explain only as much
of it as the reader needs to predict the fix, which is usually one step, such
as "the library sees a logged-in cookie with no active session". A trace of
which method calls which reads like a debugger session. Leave that to the code,
or link the lines. If I considered an alternative, give it a sentence where the
fix is described instead of a paragraph of its own.

Don't wrap a commit message by hand. Writing each paragraph or bullet on one
line is fine. After `jj describe`, `jj commit`, `jj split`, `jj new`,
`jj squash`, `jj hunk` or `git commit` runs from the session's working
directory, a hook refills the messages it set to 72 columns with
`commit-wrap`. Otherwise, pipe the message through `commit-wrap` before
setting it. If a nested list follows a blank line, indent it 2 columns past
its parent bullet. At 4, `commit-wrap` treats it as code and leaves it
unwrapped.

**PR descriptions.** These are close to the eventual merge commit body. When a
reviewer needs to act on something I add a `> [!NOTE]` or a short section. A
little emoji is fine in moderation.

**Docs.** These speak to colleagues in the second person: "Please follow…",
"Feel free to…", "This is left to judgement." They name the principle behind a
rule, and sometimes quote it as a one-line blockquote. They stay short.

**Review comments and chat.** These are conversational. They say what I'm
unsure of, ask questions to test my understanding, and rank what I care about
by priority.

## Claude-isms to avoid

These apply everywhere, including chat. Each construction has its place. The
problem is overuse, especially where it stands in for an explanation.

- **A colon after a label that is already formatted**, such as a bold lead-in or
  a Markdown heading. The formatting already marks it as a label.
- **An intensifier on a negative**, such as "This deliberately does not
  retry…" or "The hedge sits on exactly the claim that wasn't verified". An
  emphatic assertion about what isn't there is hard to digest. Say what is
  true instead, or explain the reason.
- **"Not X, but Y"** and **"X, not Y"** used for rhetorical emphasis. These are
  fine when two things really could be confused. Otherwise just state Y.
- **"Quietly"** for something hidden or missed ("quietly generating bad data the
  whole time"). Say what happened and why nobody noticed.
- **"<assertion>, so <outcome>."** Use "Since/Because <what we observed or
  know>, <conclusion>" instead, with the premise properly explained.
- **", and" bridging two clauses.** The Oxford comma in a list is fine. Otherwise
  write two sentences. A semicolon works occasionally, when the second clause
  follows closely from the first.
- **The wrong thing as the subject.** Sometimes the thing acted on becomes the
  subject and the actor disappears: "A failing shard is logged and skipped".
  Sometimes an abstract noun or a clause becomes the actor: "A bucket that can't
  be listed stops the run", or "How long a shard takes will decide how the
  repair job resumes". Name the real actor, or state the condition as a clause,
  and put the action in its natural order. For example: "If a shard fails, it
  is logged and skipped…", or "We'll decide how the repair job resumes… based
  on how long each shard takes to process". A plain "That…" referring to what
  the previous sentence established is fine, as in
  "That means running…" or "That is almost exactly three files per photo".

  Watch most of all for a heavy subject. That is a subject the reader has to
  unpack before they reach the verb. There are three warning signs:

  - a negation, such as "no X", "without X" or "that can't…";
  - a relative clause, such as "that contains the file";
  - a condition disguised as a noun phrase, such as "a failing shard".

  A negation in the subject is especially hard to read. The reader has to work
  out the positive case before they can follow the rest of the sentence. If a
  subject shows one warning sign, look at it again. If it shows two or more,
  rewrite the sentence. "If no scope that contains the file lists a server
  type" nests a relative clause inside a negation. "A backend without a runner
  runs the servers command on your machine" disguises a condition as a negated
  noun phrase. To fix a heavy subject, try these in order: describe what the
  real actor does, in the order it does it; lead with the default case; or
  state the condition as a plain "if" or "when" clause. For example: "By
  default, the servers command runs on your machine. To run it elsewhere, set a
  runner on the backend."

  To check a draft, find the subject of each sentence. Ask whether it actually
  performs the verb, and whether a reader could say it aloud in one breath.
- **A negated noun where the verb could take the negation**, as in "has no
  teardown step yet" or "there is no way to resume". Negate the verb instead:
  "doesn't have a teardown step yet", or "there isn't a way to resume". I find the negated
  verb easier to read. Only negate the subject or object when the verb can't
  take the negation.
- **"Carry" and other vague verbs.** Unless something is literally being
  carried, there is usually a more precise word, such as convey, imply, assume,
  uphold or encode. Prefer the word that is more precise or conveys more nuance.
- **The colon reveal**, as in "Listings are not snapshots: S3 pages through a
  cursor…". It sets up a claim and then delivers it as a punchline. Write the
  explanation as an ordinary sentence instead.
