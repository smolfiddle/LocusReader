# Feature: first_run

Surface: one-time banner shown at the top of Picker/Recents on first launch;
permanently dismissed after the first successful open. Not a separate screen.
(D8) (§3.4.6) (AC-63) (AC-64)

## Contract

- `bannerDismissed()` reads dismissal state on launch;
  `setBannerDismissed()` is called on the first successful `open`. (D8)
- The banner title is `A quiet place to read`, guidance opens with `Open books,
  comics, and image folders in place`, and the dismiss control is labeled
  `Dismiss first-run notice`. Guidance points to the single `Browse files`
  entry ("Tap "Browse files" to open a book or folder from your device or
  folders you added. No copies are kept, and nothing leaves your device.").
  It adds no launcher icon or library control. (D36) (D8) (D1) (D41) (D317)
  (AC-63)
- Banner visibility is part of the Picker/Recents surface, not a fifth
  surface. (D8) (D41) (AC-70)

## States

- Empty: banner absent after permanent dismissal, including on subsequent
  launches. (D8) (AC-64)
- Loading: dismissal state being read at launch. (D8) (D44)
- Error: state-read failure is appended to the local diagnostic log without
  implicit dismissal. (D44) (D8)

Accessibility: TalkBack label, ≥48dp touch target, and dynamic type on the
banner action. (D42) (DC-5)

The first-run dismiss control uses the shared 48dp square bevel icon button under D331.
