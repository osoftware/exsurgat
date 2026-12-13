# Proposal

## Why

An editor cannot offer a clear place to continue a nearly full score when the next staff does not exist until notation wraps. Applications need a shared, opt-in editing affordance instead of implementing their own rendering and hit testing.

## What Changes

- Provide a reusable, tool-requested continuation staff near the end of a full last line and an accessible insertion target after the final notation.
- Make the continuation staff available on a temporary editing page when the current page has no room.
- Keep the affordance transient and separate from source, normal layout, read-only rendering, and exports.
- Expose enough target and geometry information for different tools to preview and append their own notation.

## Capabilities

### New Capabilities

- `editing-continuation-staff`: Opt-in, transient score-continuation geometry, rendering, and interaction for editing tools.

### Modified Capabilities

None.

## Impact

- exsurgat score rendering, hit testing, pagination, and public tool APIs.
- Guido will consume this capability in its separate `improve-note-tool-continuation` change.
