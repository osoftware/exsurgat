# editing-continuation-staff Specification

## Purpose

Provide reusable, transient continuation targets for tools editing a chant score.

## Requirements

### Requirement: Tool-scoped continuation
An editing tool SHALL be able to request or decline continuation affordances independently for each rendered view. Continuation SHALL be disabled by default.

#### Scenario: Opting in and out
- **WHEN** an editing view switches between a tool that requests continuation and one that does not
- **THEN** continuation affordances appear only for the requesting tool

#### Scenario: Independent views
- **WHEN** two views share a document and only one view requests continuation
- **THEN** the other view SHALL remain unaffected

### Requirement: Trailing insertion target
When continuation is requested, the editor SHALL provide a hit-testable append target after the final notation wherever there is space on the last staff.

#### Scenario: Trailing space is available
- **WHEN** the pointer enters the available space immediately following the final notation
- **THEN** the active tool receives an append target identifying the end of the score

### Requirement: Near-full continuation staff
For a finite-width last staff, the editor SHALL display a hit-testable continuation staff when the final notation is an explicit line break or when the distance from the final notation's right edge to the staff's right edge is less than two standard punctum notehead widths at the current score scale.

#### Scenario: Below the threshold
- **WHEN** continuation is requested and less than two notehead widths remain on the last staff
- **THEN** an empty continuation staff appears after the last staff

#### Scenario: At or above the threshold
- **WHEN** at least two notehead widths remain on the last staff and the final notation is not an explicit line break
- **THEN** the continuation staff is not displayed

#### Scenario: Explicit line break
- **WHEN** continuation is requested and the final notation is an explicit line break
- **THEN** an empty continuation staff appears after the last staff regardless of the remaining width

#### Scenario: Unlimited-width layout
- **WHEN** the score uses an unwrapped, unlimited-width layout
- **THEN** no near-full continuation staff is displayed

### Requirement: Ghost staff fade
The continuation staff SHALL use a diagonal linear fade with a maximum opacity of 30% of normal. The fade SHALL NOT affect insertion previews or the staff's hit area.

#### Scenario: Ghost staff is drawn
- **WHEN** the continuation staff is rendered
- **THEN** the fade starts at 30% of normal opacity at the upper-left of the staff drawing bounds and decreases toward the right and bottom

#### Scenario: Preview and hit testing
- **WHEN** the pointer hovers or clicks anywhere within the continuation staff's hit area, including transparent areas
- **THEN** the staff remains interactive and the insertion preview uses its normal opacity

### Requirement: Continuation target geometry
The continuation staff SHALL provide the active tool with a hit target and coordinates sufficient to preview an insertion at the selected staff position and append it after the final notation.

#### Scenario: Hover and click
- **WHEN** a pointer hovers or clicks the continuation staff
- **THEN** the active tool receives its position and an end-of-score target

### Requirement: Temporary continuation page
When the continuation staff does not fit in the remaining content area of a paginated last page, the editing view SHALL make it accessible on a temporary next page.

#### Scenario: Last page has no room
- **WHEN** the continuation staff is needed but cannot fit on the last page
- **THEN** a temporary next page containing the continuation staff is displayed or navigable in the current page arrangement

#### Scenario: Continuation page no longer needed
- **WHEN** continuation is disabled or the temporary page is no longer needed
- **THEN** the temporary page is removed from the editing view

### Requirement: Transient editing state
Continuation affordances SHALL NOT alter the document source, actual score notation, or exported and read-only score output.

#### Scenario: Export while continuation is visible
- **WHEN** a score is exported while an editing view displays continuation affordances
- **THEN** the output contains neither the continuation staff nor a temporary page

#### Scenario: Layout and tool changes
- **WHEN** the document, width, page geometry, or active tool changes
- **THEN** continuation geometry and targets are recomputed or removed without retaining stale previews
