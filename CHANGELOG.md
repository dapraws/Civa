# Changelog

Every Civa release, newest first. Versions follow [Semantic Versioning](https://semver.org):
a new feature raises the middle number, a fix-only release raises the last one.

## [1.3.0] - 2026-12-05

### Added

- **Back Up and Restore.** Back Up saves every workspace in one file, so you can move to a new
  Mac or keep a copy somewhere safe. Restore adds the workspaces from a backup next to the ones
  you have; it never changes or replaces a workspace that is already there. A backup from a
  newer Civa is refused, a backup that fails leaves no file, and a restore that fails leaves no
  workspace behind.
- **A safety copy before a new version changes your data.** The first time a new version of
  Civa opens a workspace in a new format, it saves a copy of that workspace first. Show Safety
  Copies in Finder in Settings → Workspaces opens them. Civa never deletes these copies.
- **Job Link and Location** on every application, next to Company and Position.
- **Paste a job link or posting into a new application.** Paste a link and Civa reads the
  posting and fills Company, Position, Location, and Job Description. Paste the text of a
  posting and Civa makes its best guess. It only fills fields you left empty, so it never
  overwrites what you typed.
- **Apple Intelligence reads pasted job text** (optional, off until you turn it on in
  Settings → General). On a Mac with Apple Intelligence, Fill uses it to find the position,
  company, location, and the part of the posting worth keeping. It runs on this Mac and Civa
  never sends the text anywhere. Where it can't help, Fill works as before.
- **Section Style.** Choose Edit Section on a section to set its heading, order (title or
  organization first), one line or two, where the location goes, and a separator (`·`, `,`, `–`
  or `|`) that also joins location and dates on the right. Give each part a weight (Regular,
  Semibold or Bold), upright or italic, and black or gray. Achievements and certifications on
  one line sit tight. Reset to Template undoes it, and Remove Section… deletes a section after
  you confirm. Resumes saved with bold, italic, or regular still open as they were.
- **Justified text and sizes.** The ribbon sets Left or Justified text for the summary and
  bullets, and the size of your name (10 to 28 pt) and of section headings (10 to 16 pt).
  Hovering Body, Name, or Headings highlights the text that size changes.
- **Custom templates.** Save as Template in the Template menu keeps a resume's look. Start new
  resumes from it, make one the default for new resumes, and rename, update, or delete them in
  Manage Templates. Tailoring still keeps your Master Resume's look.
- **Choose a logo.** Click the logo next to a company or school name to pick one yourself:
  search for a brand or type its website. Useful when the name you use, like a branch's legal
  name, doesn't match the brand. The choice applies wherever that name appears, and the name on
  your resume stays as you typed it.

### Changed

- Privacy text now says that Civa checks for updates about once a day, which you can turn off
  in Settings → Updates, and that it opens a job link only when you paste one into an
  application.

### Fixed

- Pasting a job link from sites such as Grab and Philip Morris International now fills the
  posting: Civa reads job data whose type is written with an entity, and takes the company from
  the site name when the posting leaves it out.

## [1.2.0] - 2026-11-19

### Added

- **A board for your applications.** Applications opens on a board with one column per status:
  Wishlist, Applied, Assessment, Interview, and Offer, each with its count. Drag a card to
  another column to change its status; it saves right away. Turn on Show Closed to see
  Rejected and Withdrawn too.
- **Board or List.** Switch between the board and the list with details at the top of
  Applications. Civa remembers the one you used last.
- **Move a card without the mouse.** Use the arrow keys to move between cards, Return to open
  one, and ⌥⌘← or ⌥⌘→ to move it to the previous or next status. Right-click a card for
  Move to, or use the Move to actions in VoiceOver.

### Changed

- Clicking a status on the Dashboard opens Applications as a list filtered to that status.

## [1.1.0] - 2026-11-19

### Added

- **Updates inside Civa.** Choose Civa → Check for Updates…, or let Civa check about once a
  day. You read what's new and install with one click; Civa relaunches on the new version.
- **Review page.** Everything waiting on you sits in one list: Claude's suggestions and drafts,
  and imported records you haven't confirmed yet. Its count shows in the sidebar and on Civa's
  Dock icon.
- **A notification when Claude sends something** while Civa is in the background.
- **Update Header from Profile** in the resume editor copies your name, headline, contact
  details, and links from Personal Information.
- **Claude can do more in Civa**, still only as suggestions you apply:
  - Edit any text in your Career Profile: role, organization, degree, thesis, issuer, skill
    names, and more, so it can also translate a record field by field.
  - Edit your headline and summary directly.
  - Add Career Profile records and skills to a resume, take entries out, reorder sections and
    entries, and make a resume your Master Resume.
  - Draft resumes with the records and sections in the order it chooses.
  - Send records with the fields their category has: issuer, test score, issue and expiry
    dates, credential links, field of study, and grade.
  - See which of its suggestions you applied or dismissed.
  - See the titles of records you haven't confirmed yet. Their details stay private until you
    confirm them.

### Changed

- A suggestion from Claude for an education, achievement, certification, or skill record opens
  on that record.

### Fixed

- A long title no longer pushes its date to the next line. The date stays on the first line
  and the title wraps before it, in every template.
- Links in a resume header open the whole address, even when it wraps onto a second line.
  Headers print links in their short form, like `linkedin.com/in/name`.
- An invisible character from a PDF photo no longer sits in front of names. Civa removes it
  from imported text and from profiles imported earlier.
- Claude reads grades as resumes print them (3.30, not 3,30).

## [1.0.0] - 2026-11-18

### Added

- First release: Career Profile, resumes in four ATS-safe templates, job applications,
  documents, Ovi's tips, and Claude Desktop integration.
